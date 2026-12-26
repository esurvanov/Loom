use std::{panic, sync::Once};

unsafe extern "C" {
    safe fn abort() -> !;
}

static TOLD: Once = Once::new();

pub fn tell_the_program() {
    TOLD.call_once(|| {
        let report = panic::take_hook();
        panic::set_hook(Box::new(move |info| {
            report(info);
            if info.location().is_some_and(|place| place.file().ends_with("panicking.rs")) {
                abort();
            }
        }));
    });
}

#[cfg(test)]
mod tests {
    use super::tell_the_program;
    use std::{
        env, panic,
        process::{Command, Output, Stdio, exit},
    };

    const CHILD: &str = "LOOM_FATAL_PANIC";
    const SIGABRT: i32 = 22;
    const NOTICED: i32 = 77;

    unsafe extern "C" {
        safe fn signal(signal: i32, handler: extern "C" fn(i32)) -> usize;
    }

    extern "C" fn noticed(_: i32) {
        exit(NOTICED);
    }

    extern "C" fn draws() {
        panic!("a fault in a drawing");
    }

    fn child(name: &str) -> Output {
        let (_, module) = module_path!().split_once("::").unwrap();
        Command::new(env::current_exe().unwrap())
            .args(["--exact", "--nocapture"])
            .arg(format!("{module}::{name}"))
            .env(CHILD, "1")
            .stdout(Stdio::null())
            .output()
            .unwrap()
    }

    #[test]
    fn the_program_hears_of_a_panic_that_ends_it() {
        if env::var_os(CHILD).is_some() {
            signal(SIGABRT, noticed);
            tell_the_program();
            tell_the_program();
            return draws();
        }
        let ended = child("the_program_hears_of_a_panic_that_ends_it");
        let said = String::from_utf8_lossy(&ended.stderr);
        assert_eq!(ended.status.code(), Some(NOTICED), "{said}");
        assert_eq!(said.matches("a fault in a drawing").count(), 1, "{said}");
    }

    #[test]
    fn a_panic_that_is_caught_ends_nothing() {
        if env::var_os(CHILD).is_some() {
            signal(SIGABRT, noticed);
            tell_the_program();
            assert!(panic::catch_unwind(|| panic!("a picture that can't be read")).is_err());
            return;
        }
        let ended = child("a_panic_that_is_caught_ends_nothing");
        assert!(ended.status.success(), "{}", String::from_utf8_lossy(&ended.stderr));
    }
}
