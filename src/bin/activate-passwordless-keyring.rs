//! Next-boot entry point that activates a staged passwordless keyring.

#[path = "../clock.rs"]
mod clock;
#[path = "../keyring_activation.rs"]
mod keyring_activation;

use std::path::PathBuf;

/// Read a non-empty directory from the environment.
/// Parameters: name - variable name. Returns: its path when set.
fn directory(name: &str) -> Option<PathBuf> {
    std::env::var_os(name)
        .filter(|value| !value.is_empty())
        .map(PathBuf::from)
}

/// Activate the staged keyring of the current user.
/// Parameters: none. Returns: none; exits one after a failure.
fn main() {
    let result = directory("HOME")
        .ok_or_else(|| "HOME is not set".to_string())
        .and_then(|home| {
            let state = directory("XDG_STATE_HOME").unwrap_or_else(|| home.join(".local/state"));
            keyring_activation::activate(&keyring_activation::Paths::new(&home, &state))
        });
    if let Err(error) = result {
        eprintln!("activate-passwordless-keyring: {error}");
        std::process::exit(1);
    }
}
