import json
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
import xml.etree.ElementTree as ET

import drive
import motion


class MotionTests(unittest.TestCase):
    def test_curve(self):
        self.assertEqual(motion.curve([[x, 0, 1, 1, 1] for x in range(10)]), "linear")

    def test_findings(self):
        frame = lambda x: {"tile": [x, 0, 4, 4, 1]}
        values = [1, 2, 60, 61, 62, 63, 64, 65, 66]
        frames = [dict(visible=frame(x), content=0) for x in values]
        frames[0]["content"] = 1
        frames[1]["content"] = 2
        frames[2]["content"] = 1
        report = motion.analyze(frame(0), frames, {}, ["tile"], 2)
        self.assertEqual({item["rule"] for item in report["warnings"]},
                         {"content flash", "jump", "jump at interruption", "unexpected movement", "still moving at cutoff"})
        frames[1]["visible"] = {}
        issues = [item["rule"] for item in motion.analyze(frame(0), frames, {})["warnings"]]
        self.assertIn("flash", issues)
        self.assertIn("empty frame", issues)

    def test_transition_and_interruption(self):
        with tempfile.TemporaryDirectory() as folder:
            page = Path(folder) / "motion.loom"
            page.write_text('''
state open = false
VStack {
    Button("Move") { withAnimation(0.3) { open = !open } }.id("move")
    Rect().frame(width: open ? 190 : 40, height: 30).background(.accent).opacity(open ? 0.4 : 1).id("tile")
}.fillWidth()
''', encoding="utf-8")
            def run(*extra):
                args = [sys.executable, "-B", drive.__file__, str(page), "--motion", "--duration", "700",
                        "--json", "--steps", '[{"press":"move"}]', *extra]
                report = json.loads(subprocess.check_output(args, timeout=100))["steps"][0]["motion"]
                self.assertEqual(report["frames"], 42)
                return next(move for move in report["movements"] if move["id"] == "tile")
            strip = Path(folder) / "strip.svg"
            move = run("--strip", str(strip))
            images = ET.parse(strip).findall("{http://www.w3.org/2000/svg}image")
            self.assertEqual(len(images), 5)
            self.assertGreater(len({image.attrib["href"] for image in images}), 2)
            self.assertAlmostEqual(move["durationMs"], 300, delta=17)
            self.assertEqual((move["start"][2], move["end"][2]), (40, 190))
            interrupted = run("--interrupt", '{"press":"move"}', "--interrupt-at", "150")
            self.assertEqual(interrupted["start"], interrupted["end"])


if __name__ == "__main__":
    unittest.main()
