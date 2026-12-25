//! Command entry for the display recorder.

#[path = "../clock.rs"]
mod clock;
#[path = "../desktop_restart.rs"]
mod desktop_restart;

use desktop_restart::{parse, record, USAGE};

/// Record the display into the given directory.
/// Parameters: none; arguments come from the process.
/// Returns: none; exits two for bad arguments and one for a failed recording.
fn main() {
    let args = std::env::args().skip(1).collect::<Vec<_>>();
    let request = match parse(&args) {
        Ok(Some(request)) => request,
        Ok(None) => {
            println!("{USAGE}");
            return;
        }
        Err(error) => {
            eprintln!("{USAGE}\ndesktop-restart-record: error: {error}");
            std::process::exit(2);
        }
    };
    match record(&request) {
        Ok(path) => eprintln!("{}", path.display()),
        Err(error) => {
            eprintln!("desktop-restart-record: {error}");
            std::process::exit(1);
        }
    }
}
