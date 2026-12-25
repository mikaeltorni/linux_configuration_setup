//! Record whether the desktop keeps updating after a GNOME Shell restart.
//!
//! Stores times, counters and names of changed screen areas, never screen contents.

use std::collections::BTreeMap;
use std::fmt::Write as _;
use std::fs;
use std::io::Write;
use std::path::{Path, PathBuf};
use std::process::Command;
use std::thread;
use std::time::{Duration, Instant};

use x11rb::connection::Connection;
use x11rb::protocol::screensaver::ConnectionExt as _;
use x11rb::protocol::xproto::{ConnectionExt as _, ImageFormat, Window};
use x11rb::rust_connection::RustConnection;

use crate::clock;

const INTERVAL: Duration = Duration::from_millis(500);
const KEEP_RECORDINGS: usize = 20;
const STRIP_HEIGHT: i32 = 48;
const DEFAULT_SECONDS: f64 = 90.0;
const COLUMNS: &str =
    "time\tconsole\tshell_state\tshell_wait\tshell_cpu_ticks\tx_reply_ms\tinput_idle_ms\tchanged";
pub const USAGE: &str = "usage: desktop-restart-record [-h] [--seconds SECONDS] directory";

/// Parsed recording request.
pub struct Request {
    directory: PathBuf,
    duration: Duration,
}

/// One named strip of a monitor.
#[derive(Debug, PartialEq)]
struct Area {
    name: String,
    x: i32,
    y: i32,
    width: i32,
}

/// Read-only X11 connection.
struct Screen {
    connection: RustConnection,
    root: Window,
}

/// Parse the recorder arguments.
/// Parameters: args - arguments without the program name.
/// Returns: a request, none when help was requested, or a usage error.
pub fn parse(args: &[String]) -> Result<Option<Request>, String> {
    let mut directory = None;
    let mut seconds = DEFAULT_SECONDS.to_string();
    let mut rest = args.iter();
    while let Some(argument) = rest.next() {
        if argument == "-h" || argument == "--help" {
            return Ok(None);
        } else if argument == "--seconds" {
            seconds = rest
                .next()
                .ok_or("argument --seconds: expected one argument")?
                .clone();
        } else if let Some(value) = argument.strip_prefix("--seconds=") {
            seconds = value.to_string();
        } else if argument.starts_with('-') || directory.is_some() {
            return Err(format!("unrecognized arguments: {argument}"));
        } else {
            directory = Some(PathBuf::from(argument));
        }
    }
    let value = seconds
        .parse::<f64>()
        .map_err(|_| format!("argument --seconds: invalid float value: '{seconds}'"))?;
    let duration = Duration::try_from_secs_f64(value.max(0.0))
        .map_err(|_| format!("argument --seconds: unsupported length: '{seconds}'"))?;
    let directory = directory.ok_or("the following arguments are required: directory")?;
    Ok(Some(Request {
        directory,
        duration,
    }))
}

impl Screen {
    /// Connect to the display named by DISPLAY.
    /// Parameters: none. Returns: an open connection or an error.
    fn open() -> Result<Self, String> {
        let (connection, number) =
            x11rb::connect(None).map_err(|error| format!("Cannot open the X display: {error}"))?;
        let root = connection.setup().roots[number].root;
        Ok(Self { connection, root })
    }

    /// Time one X server round trip.
    /// Parameters: self - open connection. Returns: milliseconds or a connection error.
    fn reply_ms(&self) -> Result<f64, String> {
        let start = Instant::now();
        self.connection
            .get_input_focus()
            .map_err(|error| error.to_string())?
            .reply()
            .map_err(|error| error.to_string())?;
        Ok(start.elapsed().as_secs_f64() * 1000.0)
    }

    /// Read the time since X last received input.
    /// Parameters: self - open connection. Returns: milliseconds, or none when unsupported.
    fn idle_ms(&self) -> Option<u32> {
        let cookie = self.connection.screensaver_query_info(self.root).ok()?;
        Some(cookie.reply().ok()?.ms_since_user_input)
    }

    /// Checksum one strip without keeping its pixels.
    /// Parameters: self - open connection; area - strip to read.
    /// Returns: checksum, or none when the strip cannot be read.
    fn checksum(&self, area: &Area) -> Option<u32> {
        let image = self
            .connection
            .get_image(
                ImageFormat::Z_PIXMAP,
                self.root,
                i16::try_from(area.x).ok()?,
                i16::try_from(area.y).ok()?,
                u16::try_from(area.width).ok()?,
                STRIP_HEIGHT as u16,
                u32::MAX,
            )
            .ok()?
            .reply()
            .ok()?;
        Some(crc32fast::hash(&image.data))
    }
}

/// Parse a monitor geometry such as `1920x1080+0+0`.
/// Parameters: text - geometry word. Returns: width, height, x and y.
fn geometry(text: &str) -> Option<[i32; 4]> {
    let (width, rest) = text.split_once('x')?;
    let mut numbers = rest.split('+');
    let values = [
        width.parse().ok()?,
        numbers.next()?.parse().ok()?,
        numbers.next()?.parse().ok()?,
        numbers.next()?.parse().ok()?,
    ];
    Some(values)
}

/// Choose three strips on every connected monitor.
/// Parameters: xrandr - output of `xrandr --current`. Returns: strips in monitor order.
fn screen_areas(xrandr: &str) -> Vec<Area> {
    let mut areas = Vec::new();
    for line in xrandr.lines() {
        let mut words = line.split(' ');
        let (Some(name), Some("connected")) = (words.next(), words.next()) else {
            continue;
        };
        let size = match words.next() {
            Some("primary") => words.next(),
            word => word,
        };
        let Some([width, height, x, y]) = size.and_then(geometry) else {
            continue;
        };
        for (part, top) in [
            ("top", 0),
            ("middle", height / 2),
            ("bottom", height - STRIP_HEIGHT),
        ] {
            areas.push(Area {
                name: format!("{name}/{part}"),
                x,
                y: y + top,
                width,
            });
        }
    }
    areas
}

/// Read a small kernel status file.
/// Parameters: path - file to read. Returns: trimmed text, or "-" when unreadable or empty.
fn read_status(path: &str) -> String {
    let bytes = fs::read(path).unwrap_or_default();
    let text = String::from_utf8_lossy(&bytes).trim().to_string();
    if text.is_empty() {
        "-".to_string()
    } else {
        text
    }
}

/// Read the state of this user's oldest GNOME Shell process.
/// Parameters: none. Returns: tab-separated state, kernel wait location and CPU ticks.
fn shell_status() -> String {
    // SAFETY: getuid has no preconditions and cannot fail.
    let user = unsafe { libc::getuid() }.to_string();
    let found = Command::new("pgrep")
        .args(["-o", "-x", "-u", &user, "gnome-shell"])
        .output()
        .map(|output| String::from_utf8_lossy(&output.stdout).trim().to_string())
        .unwrap_or_default();
    if !found.is_empty() {
        let stat = read_status(&format!("/proc/{found}/stat"));
        // The process name may contain spaces, so count fields after its last ")".
        let fields = stat
            .rsplit(')')
            .next()
            .unwrap_or_default()
            .split_whitespace()
            .collect::<Vec<_>>();
        if fields.len() > 12 {
            let ticks = |index: usize| fields[index].parse::<u64>().unwrap_or(0);
            let wait = read_status(&format!("/proc/{found}/wchan"));
            return format!("{}\t{wait}\t{}", fields[0], ticks(11) + ticks(12));
        }
    }
    "absent\t-\t-".to_string()
}

/// Delete all but the newest recordings.
/// Parameters: directory - recording directory. Returns: filesystem status.
fn prune(directory: &Path) -> std::io::Result<()> {
    let mut recordings = fs::read_dir(directory)?
        .flatten()
        .map(|entry| entry.path())
        .filter(|path| path.extension().is_some_and(|extension| extension == "tsv"))
        .collect::<Vec<_>>();
    recordings.sort();
    let excess = recordings.len().saturating_sub(KEEP_RECORDINGS);
    recordings.iter().take(excess).try_for_each(fs::remove_file)
}

/// Sample the desktop and write one row per sample.
/// Parameters: request - parsed directory and length. Returns: path of the recording.
pub fn record(request: &Request) -> Result<PathBuf, String> {
    let screen = Screen::open()?;
    let xrandr = Command::new("xrandr")
        .arg("--current")
        .output()
        .map_err(|error| format!("cannot run xrandr: {error}"))?;
    if !xrandr.status.success() {
        return Err(format!("xrandr failed with {}", xrandr.status));
    }
    let areas = screen_areas(&String::from_utf8_lossy(&xrandr.stdout));
    let failed = |error: std::io::Error| format!("cannot write the recording: {error}");
    fs::create_dir_all(&request.directory).map_err(failed)?;
    let started = clock::local(clock::now().0, "%Y%m%d-%H%M%S.tsv");
    let path = request.directory.join(started);
    let mut output = fs::File::create(&path).map_err(failed)?;
    let names = areas.iter().map(|area| area.name.as_str());
    let names = names.collect::<Vec<_>>().join(" ");
    output
        .write_all(format!("# areas: {names}\n# {COLUMNS}\n").as_bytes())
        .map_err(failed)?;
    let mut previous = BTreeMap::new();
    let start = Instant::now();
    while start.elapsed() < request.duration {
        let (seconds, millis) = clock::now();
        let reply = screen.reply_ms()?;
        let mut changed = Vec::new();
        for area in &areas {
            let current = screen.checksum(area);
            let before = previous.insert(area.name.as_str(), current);
            if before.is_some_and(|before| before != current) {
                changed.push(area.name.as_str());
            }
        }
        let mut row = format!(
            "{}.{millis:03}\t{}\t{}\t{reply:.1}\t",
            clock::local(seconds, "%H:%M:%S"),
            read_status("/sys/class/tty/tty0/active"),
            shell_status(),
        );
        let idle = screen.idle_ms();
        let _ = write!(row, "{}\t", idle.map_or("-".into(), |ms| ms.to_string()));
        row.push_str(&if changed.is_empty() {
            "-".to_string()
        } else {
            changed.join(",")
        });
        row.push('\n');
        output.write_all(row.as_bytes()).map_err(failed)?;
        thread::sleep(INTERVAL);
    }
    prune(&request.directory).map_err(failed)?;
    Ok(path)
}

#[cfg(test)]
mod tests {
    use super::*;

    /// Strips cover primary, offset and rotated monitors and skip unused outputs.
    /// Parameters: none. Returns: none.
    #[test]
    fn strips_follow_connected_monitors() {
        println!("parameters=none");
        let areas = screen_areas(
            "Screen 0: minimum 8 x 8, current 5360 x 1440\n\
             DP-0 connected primary 3440x1440+1920+0 (normal left) 800mm x 335mm\n\
             \x20  3440x1440 59.97*+\n\
             HDMI-0 connected 1920x1080+0+360 left (normal) 1mm x 1mm\n\
             DP-1 disconnected (normal left)\n\
             DP-2 connected (normal left inverted)\n",
        );
        let expected = [
            ("DP-0/top", 1920, 0, 3440),
            ("DP-0/middle", 1920, 720, 3440),
            ("DP-0/bottom", 1920, 1392, 3440),
            ("HDMI-0/top", 0, 360, 1920),
            ("HDMI-0/middle", 0, 900, 1920),
            ("HDMI-0/bottom", 0, 1392, 1920),
        ]
        .map(|(name, x, y, width)| Area {
            name: name.to_string(),
            x,
            y,
            width,
        });
        assert_eq!(areas, expected);
        println!("()");
    }

    /// Only the newest twenty recordings stay; other files are untouched.
    /// Parameters: none. Returns: none.
    #[test]
    fn prune_keeps_the_newest_recordings() {
        println!("parameters=none");
        let directory = tempfile::tempdir().unwrap();
        for index in 0..23 {
            fs::write(
                directory
                    .path()
                    .join(format!("20260101-0000{index:02}.tsv")),
                "",
            )
            .unwrap();
        }
        fs::write(directory.path().join("notes.txt"), "").unwrap();
        prune(directory.path()).unwrap();
        let mut names = fs::read_dir(directory.path())
            .unwrap()
            .map(|entry| entry.unwrap().file_name().into_string().unwrap())
            .collect::<Vec<_>>();
        names.sort();
        assert_eq!(names.len(), 21, "{names:?}");
        assert_eq!(names[0], "20260101-000003.tsv");
        assert_eq!(names[20], "notes.txt");
        println!("()");
    }
}
