//! The idl and idlm commands and their mute watcher, selected by program name.

#[path = "../idle_timeout.rs"]
mod idle_timeout;

use std::path::{Path, PathBuf};
use std::thread;
use std::time::Duration;

use idle_timeout::{command, tick, Kind, State};

const POLL: Duration = Duration::from_secs(5);

/// Find the state file.
/// Parameters: none. Returns: configured path or the default below HOME.
fn state_path() -> PathBuf {
    let set = |name| std::env::var_os(name).filter(|value| !value.is_empty());
    set("CFG_IDL_CONFIG_FILE").map_or_else(
        || {
            Path::new(&set("HOME").unwrap_or_default())
                .join(".config/linux-configuration-setup/idle-timeout.env")
        },
        PathBuf::from,
    )
}

/// Run the command named by the program file.
/// Parameters: none; arguments come from the process. Returns: none; exits after a failure.
fn main() {
    let mut arguments = std::env::args();
    let program = arguments.next().unwrap_or_default();
    let arguments: Vec<String> = arguments.collect();
    let state = State::new(state_path());
    let name = Path::new(&program).file_name().unwrap_or_default();
    let kind = match name.to_str() {
        Some("idl") => Kind::Normal,
        Some("idlm") => Kind::Muted,
        Some("idlm-watcher") => {
            let mut last = None;
            loop {
                last = tick(last, &state);
                thread::sleep(POLL);
            }
        }
        _ => {
            eprintln!("idle-timeout: run this program as idl, idlm or idlm-watcher");
            std::process::exit(2);
        }
    };
    match command(kind, &arguments, &state) {
        Ok(text) => println!("{text}"),
        Err(failure) => {
            eprintln!("{}", failure.message);
            std::process::exit(failure.status);
        }
    }
}
