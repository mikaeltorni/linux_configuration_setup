//! Snapshot of processes, input devices and the display taken during a stall.

use std::fs;
use std::io::{BufRead, BufReader};
use std::path::{Path, PathBuf};
use std::process::{Command, Stdio};
use std::thread;
use std::time::{Duration, SystemTime};

use crate::clock;

const TOP_PROCESSES: usize = 20;
const INPUT_LINES: usize = 80;
const UINPUT_LINES: usize = 20;
const UINPUT_WINDOW: Duration = Duration::from_secs(10 * 60);
const UINPUT_LOG: &str = "phrase_automation.log";
/// Text journald prints when the NVIDIA driver probes the first display.
pub const DFP_CONNECTED: &str = "DFP-0): connected";

/// Select the matching lines of one command's output while it streams.
/// Parameters: argv - program and arguments; wanted - line filter.
/// Returns: matching lines, or none when the command is unavailable.
fn matching(argv: &[&str], wanted: fn(&str) -> bool) -> Vec<String> {
    let child = Command::new(argv[0])
        .args(&argv[1..])
        .stdin(Stdio::null())
        .stdout(Stdio::piped())
        .stderr(Stdio::null())
        .spawn();
    let Ok(mut child) = child else {
        return Vec::new();
    };
    let mut lines = Vec::new();
    if let Some(output) = child.stdout.take() {
        for raw in BufReader::new(output).split(b'\n').map_while(Result::ok) {
            let line = String::from_utf8_lossy(&raw);
            if wanted(&line) {
                lines.push(line.into_owned());
            }
        }
    }
    let _ = child.wait();
    lines
}

/// Recognize journal lines about input devices and dropped events.
/// Parameters: line - journal text. Returns: true when it belongs in the snapshot.
fn is_input_event(line: &str) -> bool {
    [
        "config/udev: Adding input",
        "config/udev: Removing input",
        "section-interceptor",
        "section-wheel",
        "Adding input device MFG",
        "SYN_DROPPED",
        "lagging behind",
    ]
    .iter()
    .any(|text| line.contains(text))
}

/// Keep the end of a list.
/// Parameters: lines - ordered lines; count - maximum kept. Returns: the last lines.
fn last(lines: Vec<String>, count: usize) -> Vec<String> {
    let skipped = lines.len().saturating_sub(count);
    lines.into_iter().skip(skipped).collect()
}

/// Collect recently changed virtual-input logs below one directory.
/// Parameters: directory - search root; found - destination paths. Returns: none.
fn recent_logs(directory: &Path, found: &mut Vec<PathBuf>) {
    let Ok(entries) = fs::read_dir(directory) else {
        return;
    };
    for entry in entries.flatten() {
        let Ok(kind) = entry.file_type() else {
            continue;
        };
        if kind.is_dir() {
            recent_logs(&entry.path(), found);
        } else if entry.file_name() == UINPUT_LOG {
            let recent = entry
                .metadata()
                .and_then(|data| data.modified())
                .is_ok_and(|changed| {
                    SystemTime::now()
                        .duration_since(changed)
                        .map_or(true, |age| age < UINPUT_WINDOW)
                });
            if recent {
                found.push(entry.path());
            }
        }
    }
}

/// Report virtual keyboards created or closed in the last ten minutes.
/// Parameters: home - user home holding the project checkouts. Returns: report lines.
fn uinput_events(home: &Path) -> Vec<String> {
    let mut logs = Vec::new();
    for root in [
        "projects/linux_keyboard_workflows",
        "projects/.worktrees/linux_keyboard_workflows",
    ] {
        recent_logs(&home.join(root), &mut logs);
    }
    let mut report = Vec::new();
    for log in logs {
        let bytes = fs::read(&log).unwrap_or_default();
        let hits = String::from_utf8_lossy(&bytes)
            .lines()
            .filter(|line| line.contains("uinput_created") || line.contains("uinput_closed"))
            .map(str::to_string)
            .collect::<Vec<_>>();
        if !hits.is_empty() {
            report.push(format!("-- {} --", log.display()));
            report.extend(last(hits, UINPUT_LINES));
        }
    }
    report
}

/// Format an epoch second like `date -Iseconds`.
/// Parameters: seconds - Unix time. Returns: local ISO 8601 text with a zone offset.
pub fn iso(seconds: i64) -> String {
    let mut text = clock::local(seconds, "%Y-%m-%dT%H:%M:%S%z");
    if text.len() > 2 {
        text.insert(text.len() - 2, ':');
    }
    text
}

/// Build the snapshot text. Slow commands run at the same time.
/// Parameters: reason - trigger text; home - user home; captured - Unix time.
/// Returns: complete episode text.
pub fn snapshot(reason: &str, home: &Path, captured: i64) -> String {
    let all: fn(&str) -> bool = |_| true;
    // The process list runs first so the other probes do not appear in it.
    let mut top = matching(
        &["ps", "-eo", "pid,pcpu,rss,stat,comm,args", "--sort=-pcpu"],
        all,
    );
    top.truncate(TOP_PROCESSES);
    let gpu = thread::spawn(move || {
        matching(
            &[
                "nvidia-smi",
                "--query-gpu=utilization.gpu,memory.used,memory.total,pstate",
                "--format=csv",
            ],
            all,
        )
    });
    let probes = thread::spawn(|| {
        matching(
            &["journalctl", "--since", "60 sec ago", "--no-pager"],
            |line| line.contains(DFP_CONNECTED),
        )
        .len()
    });
    let input = thread::spawn(|| {
        matching(
            &["journalctl", "--since", "2 min ago", "--no-pager"],
            is_input_event,
        )
    });
    let mut workflows = matching(
        &[
            "tmux",
            "display-message",
            "-p",
            "-t",
            "phrase_automation:app",
            "#{pane_start_command}",
        ],
        all,
    );
    workflows.extend(matching(
        &["tmux", "show-environment", "-t", "phrase_automation"],
        |line| line.contains("PHRASE"),
    ));
    workflows.extend(matching(&["pgrep", "-af", "python3 main.py"], |line| {
        !line.contains("grep")
    }));
    let first_line = |path: &str| {
        let text = fs::read_to_string(path).unwrap_or_default();
        text.lines()
            .next()
            .map(str::to_string)
            .into_iter()
            .collect()
    };
    let sections: [(&str, Vec<String>); 8] = [
        ("load", first_line("/proc/loadavg")),
        ("pressure cpu", first_line("/proc/pressure/cpu")),
        ("gpu", gpu.join().unwrap_or_default()),
        ("top cpu", top),
        ("Linux Keyboard Workflows", workflows),
        (
            "DFP last 60s",
            vec![probes.join().unwrap_or_default().to_string()],
        ),
        (
            "udev/input last 2 min",
            last(input.join().unwrap_or_default(), INPUT_LINES),
        ),
        (
            "recent uinput_created (live + worktrees, 10 min)",
            uinput_events(home),
        ),
    ];
    let mut text = format!(
        "=== desktop stall episode ===\ncaptured_at: {}\nreason: {reason}\n\n",
        iso(captured)
    );
    for (title, lines) in sections {
        text.push_str(&format!("=== {title} ===\n"));
        for line in lines {
            text.push_str(&line);
            text.push('\n');
        }
    }
    text
}
