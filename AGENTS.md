# Clean Installation Compatibility

The `linux-configuration` skill owns the clean-install and root-optional
installer rules; they are not restated here. Repository-specific installer
facts:

Window-count badges are owned by `linux_taskbar_window_count`; keep GNOME
desktop settings work in this repository focused on configuration outside that
extension.

## Installer performance

For targeted desktop component updates, use `bash install.sh --detect`
and verify prerequisite versions before reuse. If detection fails or a
prerequisite is missing, stale or uncertain, run its setup and verify again.
Honor explicit updates and reinstalls. Skip unrelated setup.

Batch compatible targets per Cargo workspace and profile in
one `cargo build --locked` invocation. Let Cargo schedule jobs and reuse
its cache. Show progress and lock waits on stderr, keeping stdout clean.
Measure link-time optimization costs before changing release settings.

Verify clean, repeated and overlapping installs in isolation. Inspect shared
build directories and final outputs. Simulate detection and build failures
to confirm stale artifacts cannot mask errors.
