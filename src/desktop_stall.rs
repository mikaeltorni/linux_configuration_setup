//! Journal watcher that records rare NVIDIA and input stalls.
//!
//! The service writes its own output to the journal it follows, so per-line
//! work here stays silent: printing each line would feed the watcher forever.

use std::fs::{self, OpenOptions};
use std::io::{BufRead, BufReader, Write};
use std::os::unix::fs::{symlink, PermissionsExt};
use std::path::{Path, PathBuf};
use std::process::{Child, Command, Stdio};

use crate::clock;
use crate::stall_episode::{iso, snapshot, DFP_CONNECTED};

const SHELL_RESTART: &str = "Unregistered Authentication Agent for unix-session";
const DEFAULT_JOURNAL: &str = "journalctl -f -n 0 --no-pager -o short-iso";
const DEFAULT_COOLDOWN: i64 = 60;
const DEFAULT_THRESHOLD: u64 = 5;
/// Width of `YYYY-mm-ddTHH:MM:SS` at the start of a short-iso journal line.
const SECOND_WIDTH: usize = 19;

/// Operation selected on the command line.
pub enum Action {
    DumpNow(String),
    Follow,
}

/// Settings read once from the environment.
pub struct Settings {
    home: PathBuf,
    state: PathBuf,
    cooldown: i64,
    threshold: u64,
    recorder: PathBuf,
    journal: String,
}

/// Watcher state kept between journal lines.
pub struct Watcher {
    settings: Settings,
    last_dump: i64,
    probe_second: String,
    probe_count: u64,
    recording: Option<Child>,
}

/// Select the operation. Unknown words follow the journal, as the service does.
/// Parameters: args - arguments without the program name. Returns: selected action.
pub fn parse(args: &[String]) -> Action {
    match args.first().map(String::as_str) {
        Some("--dump-now") => Action::DumpNow(
            args.get(1)
                .filter(|reason| !reason.is_empty())
                .cloned()
                .unwrap_or_else(|| "manual".to_string()),
        ),
        _ => Action::Follow,
    }
}

/// Read a non-empty environment variable.
/// Parameters: name - variable name. Returns: its text when set and not empty.
fn variable(name: &str) -> Option<String> {
    std::env::var(name).ok().filter(|value| !value.is_empty())
}

/// Read a whole number setting.
/// Parameters: name - variable name; default - value when unset.
/// Returns: the number, or an error naming the variable.
fn number<T: std::str::FromStr>(name: &str, default: T) -> Result<T, String> {
    match variable(name) {
        Some(text) => text
            .parse()
            .map_err(|_| format!("{name} must be a whole number, got {text:?}")),
        None => Ok(default),
    }
}

impl Settings {
    /// Read the CFG_STALL_* settings.
    /// Parameters: none. Returns: settings, or an error for a missing home or bad number.
    pub fn from_environment() -> Result<Self, String> {
        let home = PathBuf::from(variable("HOME").ok_or("HOME is not set")?);
        let state = match variable("CFG_STALL_STATE_DIR") {
            Some(path) => PathBuf::from(path),
            None => variable("XDG_STATE_HOME")
                .map_or_else(|| home.join(".local/state"), PathBuf::from)
                .join("desktop-stall"),
        };
        let recorder = variable("CFG_STALL_RECORD_CMD").map_or_else(
            || home.join(".local/libexec/linux-configuration-setup/desktop-restart-record"),
            PathBuf::from,
        );
        Ok(Self {
            state,
            cooldown: number("CFG_STALL_COOLDOWN_SEC", DEFAULT_COOLDOWN)?,
            threshold: number("CFG_STALL_DFP_THRESHOLD", DEFAULT_THRESHOLD)?,
            recorder,
            journal: variable("CFG_STALL_JOURNAL_CMD")
                .unwrap_or_else(|| DEFAULT_JOURNAL.to_string()),
            home,
        })
    }
}

/// Test whether a file can be started.
/// Parameters: path - candidate program. Returns: true for an executable file.
fn is_executable(path: &Path) -> bool {
    fs::metadata(path).is_ok_and(|data| data.is_file() && data.permissions().mode() & 0o111 != 0)
}

impl Watcher {
    /// Start with no earlier triggers.
    /// Parameters: settings - environment settings. Returns: a new watcher.
    pub fn new(settings: Settings) -> Self {
        Self {
            settings,
            last_dump: 0,
            probe_second: String::new(),
            probe_count: 0,
            recording: None,
        }
    }

    /// Append one line to the stall log and stderr.
    /// Parameters: self - watcher; message - text to record. Returns: filesystem status.
    fn log(&self, message: &str) -> Result<(), String> {
        let line = format!("{} {message}\n", iso(clock::now().0));
        eprint!("{line}");
        fs::create_dir_all(&self.settings.state)
            .and_then(|()| {
                OpenOptions::new()
                    .create(true)
                    .append(true)
                    .open(self.settings.state.join("stall.log"))
            })
            .and_then(|mut file| file.write_all(line.as_bytes()))
            .map_err(|error| format!("cannot write the stall log: {error}"))
    }

    /// Write one snapshot and point latest.txt at it.
    /// Parameters: self - watcher; reason - trigger text. Returns: filesystem status.
    fn dump(&mut self, reason: &str) -> Result<(), String> {
        let (now, _) = clock::now();
        self.last_dump = now;
        let episodes = self.settings.state.join("episodes");
        let name = format!("{}.txt", clock::local(now, "%Y%m%d-%H%M%S"));
        let target = episodes.join(&name);
        fs::create_dir_all(&episodes)
            .and_then(|()| fs::write(&target, snapshot(reason, &self.settings.home, now)))
            .map_err(|error| format!("cannot write {}: {error}", target.display()))?;
        let latest = self.settings.state.join("latest.txt");
        let _ = fs::remove_file(&latest);
        let _ = symlink(Path::new("episodes").join(&name), &latest);
        self.log(&format!("dumped episode {} ({reason})", target.display()))
    }

    /// Dump unless another dump happened within the cooldown.
    /// Parameters: self - watcher; reason - trigger text. Returns: filesystem status.
    fn trigger(&mut self, reason: &str) -> Result<(), String> {
        if clock::now().0 - self.last_dump < self.settings.cooldown {
            return Ok(());
        }
        self.dump(reason)
    }

    /// Record the display in the background, one recording at a time.
    /// Parameters: self - watcher. Returns: status; a missing recorder is not an error.
    fn start_recording(&mut self) -> Result<(), String> {
        if let Some(child) = &mut self.recording {
            if matches!(child.try_wait(), Ok(None)) {
                return Ok(());
            }
        }
        if !is_executable(&self.settings.recorder) {
            return Ok(());
        }
        let started = fs::create_dir_all(&self.settings.state)
            .and_then(|()| fs::File::create(self.settings.state.join("restart-record.log")))
            .and_then(|output| Ok((output.try_clone()?, output)))
            .and_then(|(output, errors)| {
                Command::new(&self.settings.recorder)
                    .arg(self.settings.state.join("restarts"))
                    .stdin(Stdio::null())
                    .stdout(output)
                    .stderr(errors)
                    .spawn()
            });
        self.recording = Some(started.map_err(|error| format!("cannot start recorder: {error}"))?);
        self.log("recording the display after a GNOME Shell restart")
    }

    /// Classify one journal line and act on a stall trigger.
    /// Parameters: self - watcher; line - journal text. Returns: action status.
    fn process(&mut self, line: &str) -> Result<(), String> {
        if line.contains(SHELL_RESTART) {
            self.start_recording()?;
        }
        if line.contains(DFP_CONNECTED) {
            let second = line.chars().take(SECOND_WIDTH).collect::<String>();
            if second == self.probe_second {
                self.probe_count += 1;
            } else {
                self.probe_second = second;
                self.probe_count = 1;
            }
            if self.probe_count >= self.settings.threshold {
                let reason = format!(
                    "dfp_probe_loop count={} second={}",
                    self.probe_count, self.probe_second
                );
                self.probe_count = 0;
                return self.trigger(&reason);
            }
            return Ok(());
        }
        let contains = |text: &str| line.contains(text);
        if contains("SYN_DROPPED") || contains("lagging behind") {
            self.trigger("libinput_drop")
        } else if contains("Adding input device section-interceptor")
            || contains("Adding input device section-wheel-interceptor")
        {
            self.trigger("pa_uinput_hotplug")
        } else if contains("Adding input device MFG") {
            self.trigger("crosswind_xorg_add")
        } else {
            Ok(())
        }
    }

    /// Stream the journal command until it ends.
    /// Parameters: self - watcher. Returns: an error when the command cannot run or fails.
    fn follow(&mut self) -> Result<(), String> {
        self.log("watching journal for NVIDIA/input stall triggers")?;
        let mut words = self.settings.journal.split_whitespace();
        let program = words.next().ok_or("CFG_STALL_JOURNAL_CMD is empty")?;
        let mut child = Command::new(program)
            .args(words)
            .stdout(Stdio::piped())
            .spawn()
            .map_err(|error| format!("cannot start {program}: {error}"))?;
        let output = child.stdout.take().ok_or("journal output is missing")?;
        for raw in BufReader::new(output).split(b'\n') {
            let raw = raw.map_err(|error| format!("cannot read the journal: {error}"))?;
            if let Err(error) = self.process(&String::from_utf8_lossy(&raw)) {
                eprintln!("desktop-stall-capture: {error}");
            }
        }
        let status = child.wait().map_err(|error| error.to_string())?;
        if status.success() {
            Ok(())
        } else {
            Err(format!("journal command ended with {status}"))
        }
    }

    /// Run the selected operation.
    /// Parameters: self - watcher; action - parsed operation. Returns: operation status.
    pub fn run(&mut self, action: Action) -> Result<(), String> {
        match action {
            Action::DumpNow(reason) => self.dump(&reason),
            Action::Follow => self.follow(),
        }
    }
}
