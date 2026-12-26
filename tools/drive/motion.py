import base64
from pathlib import Path


def distance(a, b):
    return max(abs(x - y) * (100 if i == 4 else 1) for i, (x, y) in enumerate(zip(a, b)))


def curve(samples):
    if len(samples) < 4:
        return "instant" if len(samples) <= 2 else "short"
    start, end = samples[0], samples[-1]
    axis = max(range(5), key=lambda i: abs(end[i] - start[i]) * (100 if i == 4 else 1))
    span = end[axis] - start[axis]
    if not span:
        return "return"
    points = [(r[axis] - start[axis]) / span for r in samples]
    if min(points) < -.04 or max(points) > 1.04:
        return "overshoot"
    functions = {"linear": lambda t: t, "ease-in": lambda t: t*t, "ease-out": lambda t: 1-(1-t)**2,
                 "ease-in-out": lambda t: t*t*(3-2*t)}
    def error(name):
        return sum((p - functions[name](i / (len(points)-1)))**2 for i, p in enumerate(points)) / len(points)
    best = min(functions, key=error)
    return best if error(best) < .012 else "custom"


def ms(frame):
    return round(frame * 1000 / 60)


def analyze(start, batches, rest, still=(), interrupt=None):
    frames = [start] + [b["visible"] for b in batches]
    issues = []
    tracks = []
    def warn(kind, item, index):
        issues.append(dict(rule=kind, element=item, ms=ms(index)))
    for i in range(1, len(frames)-1):
        if frames[i-1] and not frames[i] and frames[i+1]:
            warn("empty frame", "screen", i)
        if i > 1 and batches[i-2]["content"] == batches[i]["content"] != batches[i-1]["content"]:
            warn("content flash", "screen", i)
    for item in sorted(set().union(*frames)):
        path = [frame.get(item) for frame in frames]
        for i in range(1, len(path)-1):
            if bool(path[i-1]) == bool(path[i+1]) != bool(path[i]):
                warn("flash", item, i)
                break
        changes = [(i, distance(a, b)) for i, (a, b) in enumerate(zip(path, path[1:]), 1)
                   if a and b and distance(a, b) > .1]
        if not changes:
            continue
        begin, end = changes[0][0]-1, changes[-1][0]
        samples = [r for r in path[begin:end+1] if r]
        peak, jump = max(changes, key=lambda v: v[1])
        typical = sorted(v for _, v in changes)[len(changes)//2]
        if jump > max(12, typical * 5) or len(changes) == 1 and jump > 12:
            warn("jump", item, peak)
        if interrupt is not None and any(abs(i - interrupt) <= 1 and d > max(6, typical * 3) for i, d in changes):
            warn("jump at interruption", item, interrupt)
        if end == len(path)-1 and sum(i >= end-4 for i, _ in changes) >= 4:
            warn("still moving at cutoff", item, end)
        if item in still:
            warn("unexpected movement", item, begin+1)
        if item in rest and path[-1] and end < len(path)-3 and distance(path[-1][:4], rest[item]) > 2:
            warn("end differs from layout", item, end)
        for axis in range(5):
            deltas = [b[axis]-a[axis] for a, b in zip(samples, samples[1:])]
            signs = [d > 0 for d in deltas if abs(d) > (.02 if axis == 4 else 1)]
            if sum(a != b for a, b in zip(signs, signs[1:])) >= 3:
                warn("repeated reversals", item, begin+1)
                break
        tracks.append(dict(id=item, startMs=ms(begin), durationMs=ms(end-begin),
                           start=[round(x, 2) for x in samples[0]], end=[round(x, 2) for x in samples[-1]],
                           curve=curve(samples)))
    tracks.sort(key=lambda track: (track["id"].startswith("@"), track["startMs"], track["id"]))
    return dict(movements=tracks, warnings=issues, frames=len(batches), elapsedMs=ms(len(batches)))


def sample(session, options, last, n):
    cut = None
    batches = []
    if last and options.interrupt:
        cut = round(options.interrupt_at * .06) if options.interrupt_at else round(options.duration * .06) // 2
        if not 0 < cut < round(options.duration * .06):
            raise ValueError("interrupt time must be inside the recording")
        if n <= cut:
            session.exchange(dict(action="sample", value=n))
            return session.frames, None
        session.exchange(dict(action="sample", value=cut))
        batches.extend(session.frames)
        session.act(options.interrupt)
    session.exchange(dict(action="sample", value=n-len(batches)))
    batches.extend(session.frames)
    if not batches:
        raise ValueError("this LoomDesktop build does not provide motion samples")
    return batches, cut


def measure(session, start, options, last):
    batches, cut = sample(session, options, last, round(options.duration * .06))
    rest = {r["id"]: r["frame"] for r in session.rows if r.get("id") and r.get("visible")}
    result = analyze(start, batches, rest, options.still, cut)
    if options.reduced_motion:
        for track in result["movements"]:
            if track["durationMs"] > 17:
                result["warnings"].append(dict(rule="movement with reduced motion", element=track["id"], ms=track["startMs"]))
    return result

def strip(drive, command, setup, options, temp):
    path = Path(options.strip)
    if path.suffix.lower() != ".svg" or path.exists():
        raise ValueError("--strip needs a new .svg file")
    count = round(options.duration * .06)
    parts = ['<svg xmlns="http://www.w3.org/2000/svg" width="950" height="340" viewBox="0 0 950 340">',
             '<rect width="950" height="340" fill="#162130"/>']
    for i in range(5):
        frame = round(count*i/4)
        tile = temp / f"frame-{i}.png"
        def replay(session):
            for step in options.steps[:-1]:
                session.act(step)
                sample(session, options, False, count)
            if options.steps:
                session.act(options.steps[-1])
            if frame:
                sample(session, options, True, frame)
        drive([*command, "--out", tile], setup, [], focus=options.focus, replay=replay)
        data = base64.b64encode(tile.read_bytes()).decode("ascii")
        parts.append(f'<image x="{i*190+5}" y="5" width="180" height="305" href="data:image/png;base64,{data}"/>')
        parts.append(f'<text x="{i*190+95}" y="330" font-family="sans-serif" font-size="13" text-anchor="middle" fill="white">{ms(frame)} ms</text>')
    with path.open("x", encoding="utf-8") as output:
        output.write("".join(parts) + "</svg>")
