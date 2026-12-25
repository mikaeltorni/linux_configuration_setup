//! Idle display-off delays for the normal and the muted system.
//!
//! The live value is GNOME's session idle-delay in seconds. The two configured
//! values are whole minutes in a small state file. The watcher applies the one
//! that matches the mute state.

use std::fs;
use std::io::ErrorKind;
use std::path::{Path, PathBuf};
use std::process::{Command, Stdio};

const SCHEMA: &str = "org.gnome.desktop.session";
const KEY: &str = "idle-delay";
const MAX_MINUTES: u32 = u32::MAX / 60;
const DEFAULT_MUTED_MINUTES: u32 = 1;

/// Command whose configured value is read or written.
#[derive(Clone, Copy, PartialEq)]
pub enum Kind {
    Normal,
    Muted,
}

/// Failure with the exit status it should produce.
pub struct Failure {
    pub status: i32,
    pub message: String,
}

impl Kind {
    /// Name the command. Parameters: self - kind. Returns: command name.
    fn name(self) -> &'static str {
        match self {
            Kind::Normal => "idl",
            Kind::Muted => "idlm",
        }
    }

    /// Name the state-file entry. Parameters: self - kind. Returns: entry name.
    fn entry(self) -> &'static str {
        match self {
            Kind::Normal => "IDL_MINUTES",
            Kind::Muted => "IDLM_MINUTES",
        }
    }

    /// Describe the accepted forms. Parameters: self - kind. Returns: usage text.
    fn usage(self) -> &'static str {
        match self {
            Kind::Normal => {
                "Usage: idl [MINUTES]
  idl        print the current idle display-off delay
  idl N      monitors sleep after N idle minutes (wake on mouse/keyboard)
  idl 0      disable idle sleep (never blank from inactivity)"
            }
            Kind::Muted => {
                "Usage: idlm [MINUTES]
  idlm       print the configured muted idle display-off delay
  idlm N     while the system is muted, monitors sleep after N idle minutes
  idlm 0     disable idle sleep while muted"
            }
        }
    }

    /// Select the kind for a mute state.
    /// Parameters: muted - whether audio is muted. Returns: matching kind.
    fn for_mute(muted: bool) -> Self {
        if muted {
            Kind::Muted
        } else {
            Kind::Normal
        }
    }
}

/// Read a whole-minute count whose seconds fit the setting.
/// Parameters: text - decimal digits. Returns: minutes, or nothing when unsuitable.
fn minutes(text: &str) -> Option<u32> {
    if text.is_empty() || !text.bytes().all(|byte| byte.is_ascii_digit()) {
        return None;
    }
    text.parse().ok().filter(|value| *value <= MAX_MINUTES)
}

/// Configured minute counts kept in the state file.
pub struct State {
    path: PathBuf,
}

impl State {
    /// Use a state file. Parameters: path - file, which may be missing. Returns: state.
    pub fn new(path: PathBuf) -> Self {
        Self { path }
    }

    /// Read the last usable value of an entry.
    /// Parameters: self - state; kind - entry owner. Returns: minutes when configured.
    fn get(&self, kind: Kind) -> Option<u32> {
        let text = fs::read_to_string(&self.path).ok()?;
        let prefix = format!("{}=", kind.entry());
        text.lines()
            .filter_map(|line| line.strip_prefix(&prefix))
            .next_back()
            .and_then(minutes)
    }

    /// Replace one entry atomically and keep every other line.
    /// Parameters: self - state; kind - entry owner; value - minutes.
    /// Returns: filesystem status.
    fn set(&self, kind: Kind, value: u32) -> std::io::Result<()> {
        let old = match fs::read_to_string(&self.path) {
            Err(error) if error.kind() != ErrorKind::NotFound => return Err(error),
            result => result.unwrap_or_default(),
        };
        let prefix = format!("{}=", kind.entry());
        let mut text: String = old
            .lines()
            .filter(|line| !line.starts_with(&prefix))
            .map(|line| format!("{line}\n"))
            .collect();
        text.push_str(&format!("{prefix}{value}\n"));
        fs::create_dir_all(self.path.parent().unwrap_or(Path::new(".")))?;
        let mut temporary = self.path.clone().into_os_string();
        temporary.push(format!(".{}", std::process::id()));
        fs::write(&temporary, text)
            .and_then(|()| fs::rename(&temporary, &self.path))
            .inspect_err(|_| {
                let _ = fs::remove_file(&temporary);
            })
    }
}

/// Run a query command quietly.
/// Parameters: program - executable; arguments - its arguments.
/// Returns: its text, empty after a failure, or nothing when it is not installed.
fn query(program: &str, arguments: &[&str]) -> Option<String> {
    let result = Command::new(program)
        .args(arguments)
        .stdin(Stdio::null())
        .stderr(Stdio::null())
        .output();
    match result {
        Ok(output) if output.status.success() => {
            Some(String::from_utf8_lossy(&output.stdout).into_owned())
        }
        Err(error) if error.kind() == ErrorKind::NotFound => None,
        _ => Some(String::new()),
    }
}

/// Ask PulseAudio or PipeWire, then ALSA, whether output is muted.
/// Parameters: none. Returns: true when muted; an unknown state counts as unmuted.
fn muted() -> bool {
    match query("pactl", &["get-sink-mute", "@DEFAULT_SINK@"]) {
        Some(text) => text.contains("Mute: yes"),
        None => query("amixer", &["get", "Master"]).is_some_and(|text| text.contains("[off]")),
    }
}

/// Read the live delay. Parameters: none. Returns: seconds when available.
fn live_seconds() -> Option<u32> {
    query("gsettings", &["get", SCHEMA, KEY])?
        .split_whitespace()
        .next_back()?
        .parse()
        .ok()
}

/// Write the live delay.
/// Parameters: seconds - new delay, zero to disable. Returns: whether it was accepted.
fn apply(seconds: u32) -> bool {
    Command::new("gsettings")
        .args(["set", SCHEMA, KEY, &format!("uint32 {seconds}")])
        .stdin(Stdio::null())
        .status()
        .is_ok_and(|status| status.success())
}

/// Describe a delay. Parameters: kind - command shown first; seconds - delay.
/// Returns: one line of text.
fn describe(kind: Kind, seconds: u32) -> String {
    let name = kind.name();
    match (seconds / 60, seconds % 60) {
        (0, 0) => {
            format!("{name}: idle display-off disabled (monitors never sleep from inactivity)")
        }
        (minutes, 0) => format!(
            "{name}: monitors sleep after {minutes} idle minute(s) ({seconds} s); mouse/keyboard wakes them"
        ),
        _ => format!("{name}: monitors sleep after {seconds} s; mouse/keyboard wakes them"),
    }
}

/// Print or change a configured delay. A change takes effect at once only when
/// the mute state matches the command.
/// Parameters: kind - command; arguments - operands; state - configured values.
/// Returns: the line to print, or a failure with its exit status.
pub fn command(kind: Kind, arguments: &[String], state: &State) -> Result<String, Failure> {
    let name = kind.name();
    let argument = match arguments {
        [] => "",
        [only] => only.as_str(),
        _ => {
            return Err(Failure {
                status: 2,
                message: kind.usage().to_string(),
            })
        }
    };
    if argument.is_empty() {
        let configured = state
            .get(kind)
            .map_or("(unset)".to_string(), |value| value.to_string());
        let audio = if muted() { "muted" } else { "unmuted" };
        let live = live_seconds().map_or("?".to_string(), |value| value.to_string());
        return Ok(format!(
            "{name}: configured {configured} minute(s); system {audio}; live delay {live} s"
        ));
    }
    let value = minutes(argument).ok_or_else(|| Failure {
        status: 2,
        message: format!(
            "{name}: MINUTES must be a non-negative whole number (max {MAX_MINUTES}); try `{name} 0` to disable\n{}",
            kind.usage()
        ),
    })?;
    state.set(kind, value).map_err(|error| Failure {
        status: 1,
        message: format!("{name}: cannot save {}: {error}", state.path.display()),
    })?;
    if kind != Kind::for_mute(muted()) {
        return Ok(format!(
            "{name}: recorded {value} minute(s); the live delay follows the mute state"
        ));
    }
    if !apply(value * 60) {
        return Err(Failure {
            status: 1,
            message: format!(
                "{name}: gsettings rejected the write (is a GNOME session bus available?)"
            ),
        });
    }
    Ok(describe(kind, value * 60))
}

/// Apply the matching delay after a change of the mute state.
/// Parameters: last - state handled before; state - configured values.
/// Returns: state now handled; unchanged after a rejected write, so the next call retries.
pub fn tick(last: Option<bool>, state: &State) -> Option<bool> {
    let now = muted();
    if last == Some(now) {
        return last;
    }
    let seconds = match (state.get(Kind::for_mute(now)), now) {
        (Some(value), _) => value * 60,
        (None, true) => DEFAULT_MUTED_MINUTES * 60,
        // Without a configured value the live delay stays, in whole minutes.
        (None, false) => live_seconds().unwrap_or(0) / 60 * 60,
    };
    if !apply(seconds) {
        return last;
    }
    println!("{}", describe(Kind::Normal, seconds));
    Some(now)
}
