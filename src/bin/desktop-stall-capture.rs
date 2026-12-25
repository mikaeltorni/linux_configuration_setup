//! Service entry for the desktop stall watcher.

#[path = "../clock.rs"]
mod clock;
#[path = "../desktop_stall.rs"]
mod desktop_stall;
#[path = "../stall_episode.rs"]
mod stall_episode;

use desktop_stall::{parse, Settings, Watcher};

/// Follow the journal, or write one snapshot with `--dump-now [REASON]`.
/// Parameters: none; arguments come from the process.
/// Returns: none; exits one after an operation error.
fn main() {
    let args = std::env::args().skip(1).collect::<Vec<_>>();
    let action = parse(&args);
    let result =
        Settings::from_environment().and_then(|settings| Watcher::new(settings).run(action));
    if let Err(error) = result {
        eprintln!("desktop-stall-capture: {error}");
        std::process::exit(1);
    }
}
