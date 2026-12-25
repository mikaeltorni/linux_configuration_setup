//! Public checks for the next-boot keyring activator, using plain text files.

use std::fs;
use std::os::unix::fs::PermissionsExt;
use std::path::{Path, PathBuf};
use std::process::{Command, Output};

const PENDING: &str = "state/linux-configuration-setup/passwordless-keyring-pending";
const MARKER: &str = "state/linux-configuration-setup/passwordless-keyring-v1";
const LIVE: &str = ".local/share/keyrings";

/// Write files below a private home.
/// Parameters: root - home; files - relative names and text. Returns: none.
fn write(root: &Path, files: &[(&str, &str)]) {
    println!("root={root:?} files={files:?}");
    for (name, text) in files {
        let path = root.join(name);
        fs::create_dir_all(path.parent().unwrap()).unwrap();
        fs::write(path, text).unwrap();
    }
    println!("()");
}

/// Stage a complete replacement keyring.
/// Parameters: root - home. Returns: none.
fn stage(root: &Path) {
    println!("root={root:?}");
    for (name, text) in [
        ("login.keyring", "new"),
        ("default", "login"),
        ("ready", ""),
    ] {
        write(root, &[(&format!("{PENDING}/{name}"), text)]);
    }
    println!("()");
}

/// Run the activator for a private home.
/// Parameters: root - home. Returns: captured result.
fn activate(root: &Path) -> Output {
    println!("root={root:?}");
    let result = Command::new(env!("CARGO_BIN_EXE_activate-passwordless-keyring"))
        .env("HOME", root)
        .env("XDG_STATE_HOME", root.join("state"))
        .output()
        .unwrap();
    println!("{result:?}");
    result
}

/// Read a file below the home.
/// Parameters: root - home; name - relative path. Returns: file text.
fn read(root: &Path, name: &str) -> String {
    println!("root={root:?} name={name:?}");
    let text = fs::read_to_string(root.join(name)).unwrap();
    println!("{text:?}");
    text
}

/// List backup directories.
/// Parameters: root - home. Returns: paths, empty when none exist.
fn backups(root: &Path) -> Vec<PathBuf> {
    println!("root={root:?}");
    let found = fs::read_dir(root.join("state/linux-configuration-setup/keyring-backups"))
        .map(|entries| entries.map(|entry| entry.unwrap().path()).collect())
        .unwrap_or_default();
    println!("{found:?}");
    found
}

/// Activation replaces the keyrings once, privately, and keeps the originals.
/// Parameters: none. Returns: none.
#[test]
fn activation_installs_once_and_keeps_originals() {
    println!("parameters=none");
    for with_default in [true, false] {
        let home = tempfile::tempdir().unwrap();
        let root = home.path();
        stage(root);
        write(
            root,
            &[
                (&format!("{LIVE}/login.keyring"), "old"),
                (&format!("{LIVE}/work.keyring"), "work"),
                (&format!("{LIVE}/user.keystore"), "untouched"),
            ],
        );
        if with_default {
            write(root, &[(&format!("{LIVE}/default"), "work")]);
        }
        for _ in 0..2 {
            assert!(activate(root).status.success(), "default: {with_default}");
        }
        assert_eq!(read(root, &format!("{LIVE}/login.keyring")), "new");
        assert_eq!(read(root, &format!("{LIVE}/default")), "login");
        assert_eq!(read(root, &format!("{LIVE}/user.keystore")), "untouched");
        assert!(!root.join(LIVE).join("work.keyring").exists());
        for (name, mode) in [("", 0o700), ("login.keyring", 0o600), ("default", 0o600)] {
            let found = fs::metadata(root.join(LIVE).join(name)).unwrap();
            assert_eq!(found.permissions().mode() & 0o777, mode, "{name}");
        }
        let saved = backups(root);
        assert_eq!(saved.len(), 1);
        assert_eq!(read(&saved[0], "login.keyring"), "old");
        assert_eq!(read(&saved[0], "work.keyring"), "work");
        assert_eq!(saved[0].join("default").exists(), with_default);
        assert!(root.join(MARKER).is_file());
        assert!(!root.join(PENDING).exists());
    }
    println!("()");
}

/// A home without any keyring directory receives the staged one.
/// Parameters: none. Returns: none.
#[test]
fn activation_works_in_an_empty_home() {
    println!("parameters=none");
    let home = tempfile::tempdir().unwrap();
    stage(home.path());
    assert!(activate(home.path()).status.success());
    assert_eq!(read(home.path(), &format!("{LIVE}/login.keyring")), "new");
    println!("()");
}

/// An incomplete stage changes nothing; without the ready file it is not an error.
/// Parameters: none. Returns: none.
#[test]
fn incomplete_stages_leave_keyrings_alone() {
    println!("parameters=none");
    for (removed, default, code) in [
        ("ready", "login", 0),
        ("login.keyring", "login", 1),
        ("default", "login", 1),
        ("", "work", 1),
    ] {
        let home = tempfile::tempdir().unwrap();
        let root = home.path();
        stage(root);
        write(root, &[(&format!("{LIVE}/login.keyring"), "old")]);
        write(root, &[(&format!("{PENDING}/default"), default)]);
        if !removed.is_empty() {
            fs::remove_file(root.join(PENDING).join(removed)).unwrap();
        }
        let result = activate(root);
        assert_eq!(result.status.code(), Some(code), "{removed}: {result:?}");
        assert_eq!(read(root, &format!("{LIVE}/login.keyring")), "old");
        assert!(backups(root).is_empty(), "{removed}");
        assert!(!root.join(MARKER).exists(), "{removed}");
    }
    println!("()");
}

/// A failed install puts every original back and keeps the stage for a retry.
/// Parameters: none. Returns: none.
#[test]
fn failed_install_restores_the_originals() {
    println!("parameters=none");
    let home = tempfile::tempdir().unwrap();
    let root = home.path();
    stage(root);
    // A directory cannot be copied as a file, and it sorts after login.keyring.
    fs::create_dir(root.join(PENDING).join("z.keyring")).unwrap();
    write(
        root,
        &[
            (&format!("{LIVE}/login.keyring"), "old"),
            (&format!("{LIVE}/default"), "work"),
        ],
    );
    let result = activate(root);
    assert_eq!(result.status.code(), Some(1), "{result:?}");
    assert_eq!(read(root, &format!("{LIVE}/login.keyring")), "old");
    assert_eq!(read(root, &format!("{LIVE}/default")), "work");
    assert!(!root.join(LIVE).join("z.keyring").exists());
    assert!(!root.join(MARKER).exists());
    assert!(root.join(PENDING).join("ready").exists());
    println!("()");
}
