# Linux Configuration Setup — Ubuntu GNOME desktop configuration

This repository is part of [Mt_stack](https://github.com/mikaeltorni/mt_stack), a collection of independent Linux setup projects.

`kitty_defaults` needs `terminal` and `tmux_defaults` needs `tmux` from [Linux Installations Setup](https://github.com/mikaeltorni/linux_installations_setup). MT Stack reuses detected prerequisites and installs and verifies missing ones before applying your selection.

Linux Configuration Setup is an Ubuntu GNOME desktop configuration installer for users who
want repeatable appearance, autostart, Kitty, and tmux settings.
Pick the settings you want from a menu or by ID, run the installer again whenever you like, and get the same desktop each time.

[![Last commit](https://img.shields.io/github/last-commit/mikaeltorni/linux_configuration_setup)](https://github.com/mikaeltorni/linux_configuration_setup/commits/master)
[![Commit activity](https://img.shields.io/github/commit-activity/m/mikaeltorni/linux_configuration_setup)](https://github.com/mikaeltorni/linux_configuration_setup/graphs/commit-activity)
[![Issues](https://img.shields.io/github/issues/mikaeltorni/linux_configuration_setup)](https://github.com/mikaeltorni/linux_configuration_setup/issues)

[Quick start](#quick-start) · [Requirements](#requirements) · [Installation](#installation) · [Components](#gnome-kitty-and-tmux-components) · [Configuration](#configuration-and-environment-variables) · [Troubleshooting](#troubleshooting) · [FAQ](#ubuntu-gnome-desktop-configuration-faq)

## Quick start

Clone the repository and list its installer components:

```bash
git clone https://github.com/mikaeltorni/linux_configuration_setup.git
cd linux_configuration_setup
bash install.sh --list-components
```

Apply only the dark color scheme, then read the setting back:

```bash
bash install.sh --select dark_mode
gsettings get org.gnome.desktop.interface color-scheme
```

## Features

- Dark or light GNOME appearance, a large cursor theme, terminal colors and dock favorites
- A bottom panel on every monitor through Dash-to-Panel
- Kitty and tmux defaults, including Bash syntax highlighting in Kitty
- Application autostart and windows that open on the monitor you are using
- Optional system settings: X11 login, log size limits, clock and restart behavior
- Every setting is a separate component that you can select, detect or reapply; most can be uninstalled

This project configures an existing desktop. It does not install your applications; [Linux Installations Setup](https://github.com/mikaeltorni/linux_installations_setup) does that.

## Requirements

- **Tested on:** Ubuntu 24.04.5 LTS (x86_64) with GNOME Shell 46 on X11, in a virtual machine. The GNOME, Kitty and tmux defaults were applied and detected on two consecutive runs.
- A running GNOME session for the user being configured.
- Bash and Python 3. Kitty and tmux are needed only for their own components.
- Some components build a small Rust helper with Cargo. Without Cargo, the installer reuses a current copy in `dist/` or builds with Docker or Podman. If neither engine is available, it can reuse a current executable in `target/release/`. A failed build or copy stops installation and leaves the previous helper intact.
- `xcursorgen` for the cursor theme, and internet access for components that download a pinned release.
- `sudo` only for system-wide settings. No accounts or API keys are needed.

## Installation

Open the component menu as your normal desktop user:

```bash
bash install.sh
```

All components are on by default, so review the list before pressing Enter. In particular, `passwordless_keyring` removes the password protecting your stored credentials on disk, and `x11_session` changes your login session to X11. Press Space to toggle a component and `q` to cancel.

Settings that need root are skipped and reported with the command to run. To include them:

```bash
sudo bash install.sh
```

You can also install this project through [Mt_stack](https://github.com/mikaeltorni/mt_stack). From an Mt_stack checkout, preview the commands first, then run it again without `--dry-run`:

```bash
bash install.sh --workstation --fetch --select linux_configuration_setup --dry-run
```

Check, update or remove components:

```bash
bash install.sh --detect                      # what is installed
git pull && bash install.sh --reconfigure dark_mode
bash install.sh --uninstall dark_mode
```

Uninstalling `log_retention`, `x11_session` or `passwordless_keyring` only clears the installation record; the settings stay. See [uninstall behavior](docs/installer.md#detect-reconfigure-and-uninstall).

## GNOME, Kitty and tmux components

Use these IDs with `--select`, `--reconfigure` and `--uninstall`, separated by commas.

| Component | What it does |
| --- | --- |
| **Appearance** | |
| `dark_mode` | Sets the color scheme and GTK/icon themes; dark by default |
| `cursor_theme` | Installs the Purple Cross cursor, or your own |
| `terminal_theme` | Applies a dark theme to GNOME terminals |
| `favorites` | Pins applications to the dock |
| `dash_to_panel` | Replaces Ubuntu Dock with a bottom panel on each monitor |
| `clock_calendar` | Sets the clock and calendar display |
| **Windows and input** | |
| `active_monitor_placement` | Opens new windows on the pointer's monitor, using the `active-monitor-placement@local` extension and the `pin-window-to-active-monitor.sh` command |
| `new_window_focus` | Keeps keyboard focus in the current app when a window opens |
| `mouse_accel` | Turns off mouse acceleration |
| `screenshot_always_new_area` | Makes dragging in the screenshot tool always start a new selection |
| `hide_notification_banners` | Hides only the "Screenshot captured" banner |
| **Kitty, tmux and tools** | |
| `kitty_defaults` | Sets Kitty window behavior and Ctrl+Backspace word deletion |
| `kitty_shell_highlighting` | Adds Bash syntax highlighting in Kitty |
| `kitty_ignore_apostrophe` | Ignores apostrophe input in Kitty outside tmux |
| `tmux_defaults` | Installs a tmux configuration with a very long history |
| `uv_setup` | Installs the uv Python package manager with a 24-hour delay on new releases |
| **Startup and session** | |
| `autostart_apps` | Starts general applications at login |
| `selected_app_autostart` | Starts the applications chosen in the setup menu |
| `gnome_shell_reload` | Adds a command that restarts GNOME Shell on X11 |
| `idle_timeout` | Adds the `idl` and `idlm` display-off commands |
| `disable_auto_lock` | Turns off the automatic screen lock |
| `passwordless_keyring` | Removes the login keyring password to avoid unlock prompts |
| `x11_session` | Uses X11 instead of Wayland at login |
| `session_restart` | Restarts or powers off without returning to the login screen |
| **System and hardware** | |
| `log_retention` | Limits the size and age of system logs |
| `rtc` | Keeps the hardware clock in local time for dual-boot computers |
| `display_refresh` | Chooses the highest refresh rate on X11, or enables variable refresh on Wayland |
| `hide_hotplug_joysticks` | Hides virtual test joysticks from Xorg to avoid NVIDIA lag |
| `desktop_stall_capture` | Records diagnostics when the desktop freezes |
| `seagate_mount` | Mounts disks labelled `Seagate` at login |

[Component details](docs/components.md) cover exact changes, limits and checks. [Installer commands](docs/installer.md) covers `--all`, `--default`, `--config`, `--export-selection` and the menu keys.

### Turn the display off after a delay

```bash
idl 20    # turn the display off after 20 idle minutes
idl 0     # never turn it off
idlm 1    # use a 1-minute delay while the sound is muted
```

Run either command without a number to see its current value.

## Keyboard-free GNOME Shell restart

On X11, the `gnome_shell_reload` component lets you load changed GNOME extension code without logging out:

```bash
"$HOME/.local/bin/gnome-shell-reload"
```

It plays a warning sound, then restarts the shell in place; your applications keep running. On Wayland, log out and back in instead. If the screen stays frozen, press `Ctrl+Alt+F3` and then `Ctrl+Alt+F2`. See [how the restart works and how to verify it](docs/components.md#keyboard-free-gnome-shell-restart-gnome_shell_reload).

## Configuration and environment variables

Set a variable in front of the install command: With `sudo`, put it after the word `sudo`, for example `sudo CFG_LOG_LEVEL=debug bash install.sh`. If the setting is not given, some components ask for it in the terminal.

```bash
CFG_DESKTOP_COLOR_SCHEME=light bash install.sh --select dark_mode
```

| Variable | Default | What it does |
| --- | --- | --- |
| `CFG_DESKTOP_COLOR_SCHEME` | `dark` | `dark` or `light` appearance |
| `CFG_DESKTOP_GTK_THEME` | chosen from the color scheme | GTK theme name |
| `CFG_DESKTOP_ICON_THEME` | `Yaru` | Icon theme name |
| `CFG_CURSOR_SOURCE_FILE` | bundled Purple Cross | Path to your own `.cur` file |
| `CFG_FAVORITES_APPS` | detected applications | Comma-separated desktop IDs to pin to the dock |
| `CFG_KITTY_IGNORE_APOSTROPHE` | `on` | `off` keeps apostrophes working outside tmux |
| `CFG_HIDE_NOTIFICATION_BANNERS` | `on` | `off` keeps the screenshot banner |
| `CFG_DISABLE_AUTO_LOCK` | `on` | `off` keeps the screen lock |
| `CFG_PASSWORDLESS_KEYRING` | `on` | `off` keeps the keyring password |
| `CFG_DISABLE_USER_EXTENSIONS` | `on` | `off` leaves GNOME's global extension switch unchanged |
| `CFG_LOG_LEVEL` | `info` | `verbose`, `debug`, `info`, `warn` or `error` |

The [configuration reference](docs/configuration.md) lists the remaining variables and every GNOME setting and system file that can change.

## Troubleshooting

- **The cursor did not change everywhere:** restart the affected applications.
- **An extension is not active:** restart GNOME Shell on X11, or log out and back in on Wayland.
- **A setting was skipped:** the installer prints the `sudo` command at the end of the run.
- **An application no longer starts at login:** select it again in the setup menu, which controls startup entries.

The [troubleshooting guide](docs/troubleshooting.md) covers Dash-to-Panel, autostart and web apps.

## Ubuntu GNOME desktop configuration FAQ

### How do I apply only the GNOME dark color scheme?

Run `bash install.sh --select dark_mode` as the desktop user. Read the current setting with `gsettings get org.gnome.desktop.interface color-scheme`.

### Can this installer configure Kitty and tmux separately?

Yes. Select `kitty_defaults` or `tmux_defaults` on its own. The Mt_stack workstation installer uses the same two components.

### When do GDM login changes take effect?

GDM is Ubuntu's login screen. The `x11_session` component changes your next login, not the session that is open. Save your work, then log out and back in when you are ready.

### Which steps require sudo?

GNOME, Kitty and tmux settings run as your desktop user. System settings such as log limits, the hardware clock and the GDM login configuration need `sudo`.

### Where are installer and helper logs?

Look in the checkout's `.log/` directory. Review the run that matches the component you applied.

## Related Linux setup projects

This installer works without any of these projects.

- [MT Stack](https://github.com/mikaeltorni/mt_stack) installs this and the related projects from one menu.
- [Linux Installations Setup](https://github.com/mikaeltorni/linux_installations_setup) installs Kitty, tmux and the other applications configured here.
- [Linux Active Monitor Placement](https://github.com/mikaeltorni/linux_active_monitor_placement): the standalone extension for opening windows on the pointer's monitor
- [Linux Workspaces Setup](https://github.com/mikaeltorni/linux_workspaces_setup): workspaces and per-application window rules
- [Ubuntu Hotkeys Setup](https://github.com/mikaeltorni/linux_hotkey_setup): GNOME keyboard shortcuts

See the [development guide](docs/development.md) for tests and project structure.

## License

[MIT](LICENSE.md). The software is provided "as is", without warranty. It is general-purpose software and is not designed or certified for safety-critical or other high-risk use.
