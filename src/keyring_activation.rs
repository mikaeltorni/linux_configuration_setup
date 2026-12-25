//! Swap in a staged Login keyring before the keyring daemon starts.
//!
//! Only file names are ever logged, never keyring contents.

use std::ffi::OsStr;
use std::fs::{self, DirBuilder, OpenOptions, Permissions};
use std::io;
use std::os::unix::fs::{DirBuilderExt, OpenOptionsExt, PermissionsExt};
use std::path::{Path, PathBuf};
use std::thread;
use std::time::Duration;

use crate::clock;

/// Directories and files taking part in one activation.
pub struct Paths {
    keyrings: PathBuf,
    pending: PathBuf,
    backups: PathBuf,
    marker: PathBuf,
}

impl Paths {
    /// Derive every location from the user's directories.
    /// Parameters: home - user home; state_home - XDG state directory.
    /// Returns: activation paths.
    pub fn new(home: &Path, state_home: &Path) -> Self {
        let state = state_home.join("linux-configuration-setup");
        Self {
            keyrings: home.join(".local/share/keyrings"),
            pending: state.join("passwordless-keyring-pending"),
            backups: state.join("keyring-backups"),
            marker: state.join("passwordless-keyring-v1"),
        }
    }
}

/// Describe a failed file operation.
/// Parameters: action - attempted work; path - affected file. Returns: error converter.
fn failed<'a>(action: &'a str, path: &'a Path) -> impl Fn(io::Error) -> String + 'a {
    move |error| format!("cannot {action} {}: {error}", path.display())
}

/// Write one line in the installer's log format.
/// Parameters: level - severity; message - text. Returns: none.
fn log(level: &str, message: &str) {
    let time = clock::local(clock::now().0, "%Y-%m-%d %H:%M:%S");
    eprintln!("[{time}] [{level}] {message}");
}

/// List keyring files and the default-keyring file present in a directory.
/// Parameters: directory - keyring directory. Returns: sorted paths or a read error.
fn keyring_files(directory: &Path) -> Result<Vec<PathBuf>, String> {
    let mut files = Vec::new();
    for entry in fs::read_dir(directory).map_err(failed("read", directory))? {
        let path = entry.map_err(failed("read", directory))?.path();
        let name = path.file_name().unwrap_or_default().to_string_lossy();
        let is_keyring = name.ends_with(".keyring") && !name.starts_with('.');
        if is_keyring || name == "default" {
            files.push(path);
        }
    }
    files.sort();
    Ok(files)
}

/// Create a private directory and its parents.
/// Parameters: directory - path to create. Returns: filesystem status.
fn private_directory(directory: &Path) -> Result<(), String> {
    DirBuilder::new()
        .recursive(true)
        .mode(0o700)
        .create(directory)
        .and_then(|()| fs::set_permissions(directory, Permissions::from_mode(0o700)))
        .map_err(failed("create", directory))
}

/// Copy a file into a new owner-only file and flush it to disk.
/// Parameters: source - readable file; target - path that must not exist.
/// Returns: filesystem status.
fn copy_private(source: &Path, target: &Path) -> io::Result<()> {
    let mut input = fs::File::open(source)?;
    let mut output = OpenOptions::new()
        .write(true)
        .create_new(true)
        .mode(0o600)
        .open(target)?;
    io::copy(&mut input, &mut output)?;
    output.sync_all()
}

/// Move a file, copying it when the target is on another filesystem.
/// Parameters: source - existing file; target - new path. Returns: filesystem status.
fn move_file(source: &Path, target: &Path) -> io::Result<()> {
    match fs::rename(source, target) {
        Err(error) if error.raw_os_error() == Some(libc::EXDEV) => {
            copy_private(source, target)?;
            fs::remove_file(source)
        }
        result => result,
    }
}

/// Choose a backup directory name that is not in use yet.
/// Parameters: backups - parent directory. Returns: unused path.
fn unused_backup(backups: &Path) -> PathBuf {
    loop {
        let time = clock::local(clock::now().0, "%Y%m%d-%H%M%S");
        let candidate = backups.join(format!("pre-passwordless-{time}"));
        if fs::symlink_metadata(&candidate).is_err() {
            return candidate;
        }
        thread::sleep(Duration::from_secs(1));
    }
}

/// Files changed so far, so that a failure can be undone.
#[derive(Default)]
struct Changes {
    moved: Vec<(PathBuf, PathBuf)>,
    installed: Vec<PathBuf>,
}

impl Changes {
    /// Back up current files and install the staged ones.
    /// Parameters: self - change record; current - live files; staged - replacements;
    /// backup - backup directory; keyrings - live directory. Returns: first failure, if any.
    fn apply(
        &mut self,
        current: &[PathBuf],
        staged: &[PathBuf],
        backup: &Path,
        keyrings: &Path,
    ) -> Result<(), String> {
        for source in current {
            let target = backup.join(source.file_name().unwrap_or(OsStr::new("default")));
            move_file(source, &target).map_err(failed("back up", source))?;
            self.moved.push((source.clone(), target));
        }
        for source in staged {
            let target = keyrings.join(source.file_name().unwrap_or(OsStr::new("default")));
            self.installed.push(target.clone());
            copy_private(source, &target).map_err(failed("install", source))?;
        }
        Ok(())
    }

    /// Put the original files back.
    /// Parameters: self - recorded changes. Returns: none; failures are logged.
    fn undo(&self) {
        for path in &self.installed {
            if let Err(error) = fs::remove_file(path) {
                if error.kind() != io::ErrorKind::NotFound {
                    log("ERROR", &failed("remove", path)(error));
                }
            }
        }
        for (original, saved) in &self.moved {
            if let Err(error) = move_file(saved, original) {
                log("ERROR", &failed("restore", original)(error));
            }
        }
    }
}

/// Install the staged keyring once and keep the originals as a backup.
/// Parameters: paths - activation locations.
/// Returns: success, also when nothing is staged; otherwise the reason, with originals restored.
pub fn activate(paths: &Paths) -> Result<(), String> {
    if !paths.pending.join("ready").is_file() {
        return Ok(());
    }
    if !paths.pending.join("login.keyring").is_file() {
        return Err("the staged keyring has no login.keyring".to_string());
    }
    let selected = paths.pending.join("default");
    let name = fs::read_to_string(&selected).map_err(failed("read", &selected))?;
    if name.trim_end_matches('\n') != "login" {
        return Err("the staged default keyring is not login".to_string());
    }
    log("INFO", "Activating staged passwordless Login keyring");

    let backup = unused_backup(&paths.backups);
    private_directory(&paths.keyrings)?;
    private_directory(&backup)?;
    let current = keyring_files(&paths.keyrings)?;
    let staged = keyring_files(&paths.pending)?;
    let mut changes = Changes::default();
    if let Err(error) = changes.apply(&current, &staged, &backup, &paths.keyrings) {
        changes.undo();
        return Err(format!("{error}; the original keyrings were restored"));
    }

    OpenOptions::new()
        .write(true)
        .create(true)
        .truncate(true)
        .mode(0o600)
        .open(&paths.marker)
        .map_err(failed("write", &paths.marker))?;
    fs::remove_dir_all(&paths.pending).map_err(failed("remove", &paths.pending))?;
    log("INFO", "Passwordless Login keyring activated");
    Ok(())
}
