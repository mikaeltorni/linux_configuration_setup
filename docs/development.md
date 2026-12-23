# Developing Linux Configuration Setup

[Back to the README](../README.md)

## Dependencies

This repo is run **after** `linux_installations_setup` has cloned it. It requires:
- GNOME Shell running with GSettings available
- Target user's session bus at `$XDG_RUNTIME_DIR/bus`
- `lcs-tools` (Rust, `src/`) for GSettings string-array edits, extension metadata pinning, and CUR-to-PNG cursor extraction
- `xcursorgen` for rebuilding the Purple Cross cursor theme

## Installer support library

This repository installs and runs **standalone** — it has no hard dependency on
any sibling setup repository.

- **Installer support:** the maintained MIT library is included in
  `.installer-support/`, with its license and verifiable source manifest.
  Framework discovery works offline without a private checkout or credentials.

[Active Monitor Placement](https://github.com/mikaeltorni/linux_active_monitor_placement) owns the standalone pointer-monitor extension. [Linux Workspaces Setup](https://github.com/mikaeltorni/linux_workspaces_setup) owns workspace rules.

## Tests

Run the shell and Python tests before changing installer behavior:

```bash
bash tests/test_cursor_theme.sh
bash tests/test_gnome_desktop.sh
bash tests/test_new_window_focus.sh
bash tests/test_shell_helpers.sh
bash tests/test_active_monitor_placement.sh
cargo test
bash tests/test_build_target_dir.sh
python3 -m unittest discover -s tests -p 'test_*.py'
```

## Structure

```text
linux_configuration_setup/
├── install.sh              # Configuration entry point
├── lib/
│   ├── helpers.sh          # Repository-specific helpers and Python selection
│   ├── logging.sh          # Centralized logging with levels
│   ├── gsettings_helpers.sh  # GSettings/dconf helper functions
│   ├── user_extensions.sh    # Shared disable-user-extensions policy
│   ├── lcs_bin.sh            # Resolves/builds the lcs-tools Rust helper
│   ├── system_config.sh      # RTC, clock, lock, immediate restart, dark mode, mouse accel
│   ├── autostart.sh          # Unified master-selected application startup
│   ├── active_monitor.sh     # Active-monitor placement (CLI helper + Shell extension)
│   ├── cursor_theme.sh       # Purple Cross cursor build, aliases, and defaults
│   ├── dash_to_panel.sh      # Dash-to-Panel layout and login re-apply
│   ├── desktop_stall.sh      # Rare NVIDIA/input stall episode capture
│   └── gnome_desktop.sh      # GNOME desktop config (favorites, terminal themes, display, extensions)
├── scripts/
│   ├── logging_utils.py      # Centralized Python logging and call tracing
│   ├── keyring_snapshot.py   # Secret Service export/import helper
│   ├── pin-window-to-active-monitor.sh  # Move a window to the pointer's monitor
│   ├── activate_passwordless_keyring.sh  # Next-boot keyring activator
│   ├── reapply_dash_to_panel.sh  # Graphical-login Dash-to-Panel enablement
│   └── desktop_stall_capture.sh  # Journal watcher for DFP/uinput stall dumps
├── src/                    # lcs-tools (GSettings arrays + metadata pin)
├── configs/
│   ├── tmux/.tmux.conf            # tmux user defaults
│   ├── uv/uv.toml                 # global rolling publication cutoff
│   ├── cursors/
│   │   └── purple_cross.cur    # Purple Cross cursor theme asset
│   ├── systemd/
│   │   ├── dash-to-panel-reapply.service  # Graphical-login Dash-to-Panel enablement
│   │   └── desktop-stall-capture.service  # User service watching DFP/uinput stalls
│   └── gnome-extensions/
│       └── active-monitor-placement@local/  # New windows → pointer/active monitor
└── .gitignore
```
