//! Public checks for the stall watcher and the display recorder.

use std::fs;
use std::os::unix::fs::PermissionsExt;
use std::path::Path;
use std::process::{Command, Output};

const WATCHER: &str = env!("CARGO_BIN_EXE_desktop-stall-capture");
const RECORDER: &str = env!("CARGO_BIN_EXE_desktop-restart-record");
const PROBE: &str = "2026-09-15T11:44:28+03:00 host NVIDIA(GPU-0): Samsung (DFP-0): connected\n";

/// Put quiet stand-ins for the desktop probes first on PATH.
/// Parameters: root - private fixture directory. Returns: PATH value.
fn probe_path(root: &Path) -> String {
    println!("root={root:?}");
    let bin = root.join("bin");
    fs::create_dir_all(&bin).unwrap();
    for (name, body) in [
        ("nvidia-smi", "echo fixture-gpu"),
        ("tmux", "exit 1"),
        (
            "journalctl",
            "echo 'host NVIDIA(GPU-0): X (DFP-0): connected'; echo 'libinput: lagging behind'; echo ordinary",
        ),
    ] {
        let path = bin.join(name);
        fs::write(&path, format!("#!/bin/sh\n{body}\n")).unwrap();
        fs::set_permissions(&path, fs::Permissions::from_mode(0o755)).unwrap();
    }
    let result = format!("{}:{}", bin.display(), std::env::var("PATH").unwrap());
    println!("{result}");
    result
}

/// Run the watcher over a saved journal.
/// Parameters: root - private fixture directory; journal - journal text;
/// settings - extra environment pairs. Returns: captured process result.
fn follow(root: &Path, journal: &str, settings: &[(&str, &str)]) -> Output {
    println!("root={root:?} journal={journal:?} settings={settings:?}");
    let source = root.join("journal");
    fs::write(&source, journal).unwrap();
    let result = Command::new(WATCHER)
        .env("HOME", root)
        .env("PATH", probe_path(root))
        .env("CFG_STALL_STATE_DIR", root.join("state"))
        .env("CFG_STALL_JOURNAL_CMD", format!("cat {}", source.display()))
        .envs(settings.iter().copied())
        .output()
        .unwrap();
    println!("{result:?}");
    result
}

/// Read the reasons recorded in the stall log.
/// Parameters: root - private fixture directory. Returns: reasons in order.
fn reasons(root: &Path) -> Vec<String> {
    println!("root={root:?}");
    let log = fs::read_to_string(root.join("state/stall.log")).unwrap();
    let result = log
        .lines()
        .filter(|line| line.contains(" dumped episode "))
        .map(|line| line.split_once(".txt (").unwrap().1.trim_end_matches(')'))
        .map(str::to_string)
        .collect();
    println!("{result:?}");
    result
}

/// Each journal trigger produces its own reason; ordinary lines produce none.
/// Parameters: none. Returns: none.
#[test]
fn journal_triggers_name_their_reason() {
    println!("parameters=none");
    let device = |name: &str| format!("host (II) config/udev: Adding input device {name}\n");
    let cases = [
        (PROBE.repeat(4), vec![]),
        (
            PROBE.repeat(6),
            vec!["dfp_probe_loop count=5 second=2026-09-15T11:44:28"],
        ),
        // Four probes in each of two seconds stay below the threshold.
        (
            PROBE.repeat(4) + &PROBE.replace(":28+", ":29+").repeat(4),
            vec![],
        ),
        ("libinput: SYN_DROPPED\n".into(), vec!["libinput_drop"]),
        ("event lagging behind\n".into(), vec!["libinput_drop"]),
        (device("section-interceptor"), vec!["pa_uinput_hotplug"]),
        (
            device("section-wheel-interceptor"),
            vec!["pa_uinput_hotplug"],
        ),
        (device("MFG Crosswind"), vec!["crosswind_xorg_add"]),
        (device("Ordinary keyboard"), vec![]),
    ];
    for (journal, expected) in cases {
        let root = tempfile::tempdir().unwrap();
        let result = follow(root.path(), &journal, &[]);
        assert!(result.status.success(), "{journal:?} {result:?}");
        assert_eq!(reasons(root.path()), expected, "{journal:?}");
    }
    println!("()");
}

/// The cooldown allows one dump, invalid text is tolerated and a bad number is refused.
/// Parameters: none. Returns: none.
#[test]
fn cooldown_and_settings_are_honored() {
    println!("parameters=none");
    let root = tempfile::tempdir().unwrap();
    let drops = "SYN_DROPPED\nSYN_DROPPED\n";
    follow(root.path(), drops, &[]);
    assert_eq!(reasons(root.path()), ["libinput_drop"]);
    follow(root.path(), drops, &[("CFG_STALL_COOLDOWN_SEC", "0")]);
    assert_eq!(reasons(root.path()).len(), 3);
    follow(root.path(), PROBE, &[("CFG_STALL_DFP_THRESHOLD", "1")]);
    assert_eq!(reasons(root.path()).len(), 4);
    let before = fs::read_to_string(root.path().join("state/stall.log")).unwrap();
    let refused = follow(root.path(), drops, &[("CFG_STALL_COOLDOWN_SEC", "soon")]);
    assert_eq!(refused.status.code(), Some(1));
    let after = fs::read_to_string(root.path().join("state/stall.log")).unwrap();
    assert_eq!(after, before);
    println!("()");
}

/// A manual dump writes every section and updates the latest link.
/// Parameters: none. Returns: none.
#[test]
fn dump_now_writes_a_complete_episode() {
    println!("parameters=none");
    let root = tempfile::tempdir().unwrap();
    let project = root.path().join("projects/linux_keyboard_workflows/.log");
    fs::create_dir_all(&project).unwrap();
    fs::write(
        project.join("phrase_automation.log"),
        "a uinput_created\nnoise\n",
    )
    .unwrap();
    for (arguments, reason) in [
        (vec!["--dump-now", "unit test"], "unit test"),
        (vec!["--dump-now"], "manual"),
    ] {
        let result = Command::new(WATCHER)
            .args(&arguments)
            .env("HOME", root.path())
            .env("PATH", probe_path(root.path()))
            .env("CFG_STALL_STATE_DIR", root.path().join("state"))
            .output()
            .unwrap();
        assert!(result.status.success(), "{result:?}");
        let latest = root.path().join("state/latest.txt");
        assert!(fs::read_link(&latest).unwrap().starts_with("episodes"));
        let text = fs::read_to_string(&latest).unwrap();
        assert!(text.contains(&format!("\nreason: {reason}\n")), "{text}");
        assert!(text.contains("=== gpu ===\nfixture-gpu\n"), "{text}");
        assert!(text.contains("=== DFP last 60s ===\n1\n"), "{text}");
        assert!(
            text.contains("=== udev/input last 2 min ===\nlibinput: lagging behind\n==="),
            "{text}"
        );
        assert!(text.ends_with("--\na uinput_created\n"), "{text}");
        assert!(text.contains("=== load ===\n") && text.contains("=== top cpu ===\n"));
    }
    println!("()");
}

/// A Shell restart starts one recording while an earlier one still runs.
/// Parameters: none. Returns: none.
#[test]
fn shell_restart_starts_one_recording() {
    println!("parameters=none");
    let root = tempfile::tempdir().unwrap();
    let recorder = root.path().join("record");
    let calls = root.path().join("calls");
    let body = format!(
        "#!/bin/sh\necho \"$1\" >>'{}'\nexec sleep 2\n",
        calls.display()
    );
    fs::write(&recorder, body).unwrap();
    fs::set_permissions(&recorder, fs::Permissions::from_mode(0o755)).unwrap();
    let line = "host polkitd[1]: Unregistered Authentication Agent for unix-session:2 (system)\n";
    let journal = line.replace("Unregistered", "Registered") + line + line;
    let command = recorder.to_str().unwrap();
    let result = follow(root.path(), &journal, &[("CFG_STALL_RECORD_CMD", command)]);
    assert!(result.status.success(), "{result:?}");
    for _ in 0..50 {
        if fs::read_to_string(&calls).is_ok_and(|text| text.ends_with("\n")) {
            break;
        }
        std::thread::sleep(std::time::Duration::from_millis(20));
    }
    let expected = format!("{}\n", root.path().join("state/restarts").display());
    assert_eq!(fs::read_to_string(&calls).unwrap(), expected);
    let missing = follow(root.path(), line, &[("CFG_STALL_RECORD_CMD", "/missing")]);
    assert!(missing.status.success(), "{missing:?}");
    println!("()");
}

/// Bad recorder arguments and a missing display fail without creating files.
/// Parameters: none. Returns: none.
#[test]
fn recorder_rejects_bad_requests() {
    println!("parameters=none");
    let root = tempfile::tempdir().unwrap();
    let output = root.path().join("out");
    let path = output.to_str().unwrap();
    let cases: [(&[&str], i32); 7] = [
        (&[], 2),
        (&[path, "extra"], 2),
        (&[path, "--seconds"], 2),
        (&[path, "--seconds", "soon"], 2),
        (&[path, "--unknown"], 2),
        (&["--help"], 0),
        (&[path, "--seconds", "1"], 1),
    ];
    for (arguments, status) in cases {
        let result = Command::new(RECORDER)
            .args(arguments)
            .env_remove("DISPLAY")
            .output()
            .unwrap();
        assert_eq!(
            result.status.code(),
            Some(status),
            "{arguments:?} {result:?}"
        );
        assert!(!output.exists(), "{arguments:?}");
    }
    println!("()");
}

/// Stops a private X server when a test ends or fails.
struct Server(std::process::Child);

impl Drop for Server {
    /// End the server process.
    /// Parameters: self - running server. Returns: none.
    fn drop(&mut self) {
        println!("server={:?}", self.0.id());
        let _ = self.0.kill();
        let _ = self.0.wait();
        println!("()");
    }
}

/// The recorder names the strips that change on a private X server.
/// Skipped when neither XVFB nor PATH provides Xvfb.
/// Parameters: none. Returns: none.
#[test]
fn recorder_writes_screen_changes() {
    println!("parameters=none");
    let program = std::env::var("XVFB").unwrap_or_else(|_| "Xvfb".to_string());
    let root = tempfile::tempdir().unwrap();
    let display_file = root.path().join("display");
    let started = Command::new(program)
        .args(["-displayfd", "1", "-screen", "0", "800x600x24"])
        .args(["-nolisten", "tcp"])
        .stdout(fs::File::create(&display_file).unwrap())
        .stderr(std::process::Stdio::null())
        .spawn();
    let Ok(child) = started else {
        println!("SKIP: Xvfb is not installed");
        return;
    };
    let _server = Server(child);
    let mut number = String::new();
    for _ in 0..100 {
        number = fs::read_to_string(&display_file).unwrap();
        if number.ends_with('\n') {
            break;
        }
        std::thread::sleep(std::time::Duration::from_millis(50));
    }
    let display = format!(":{}", number.trim());
    let output = root.path().join("out");
    let recorder = Command::new(RECORDER)
        .arg(&output)
        .args(["--seconds", "3"])
        .env("DISPLAY", &display)
        .stderr(std::process::Stdio::piped())
        .spawn()
        .unwrap();
    std::thread::sleep(std::time::Duration::from_millis(1500));
    let painted = Command::new("xsetroot")
        .args(["-solid", "red"])
        .env("DISPLAY", &display)
        .status()
        .unwrap();
    assert!(painted.success());
    let result = recorder.wait_with_output().unwrap();
    assert!(result.status.success(), "{result:?}");
    let path = String::from_utf8(result.stderr).unwrap();
    let text = fs::read_to_string(path.trim()).unwrap();
    println!("{text}");
    let mut lines = text.lines();
    assert_eq!(
        lines.next(),
        Some("# areas: screen/top screen/middle screen/bottom")
    );
    let columns = lines.next().unwrap().split('\t').count();
    let rows = lines
        .map(|line| line.split('\t').collect::<Vec<_>>())
        .collect::<Vec<_>>();
    assert!(rows.len() >= 4);
    assert!(rows.iter().all(|row| row.len() == columns));
    assert!(rows.iter().all(|row| row[6].parse::<u64>().is_ok()));
    let changed = rows.iter().filter(|row| row[7] != "-").collect::<Vec<_>>();
    assert_eq!(changed.len(), 1, "{rows:?}");
    assert_eq!(changed[0][7], "screen/top,screen/middle,screen/bottom");
    println!("()");
}
