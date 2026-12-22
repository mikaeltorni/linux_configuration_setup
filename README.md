# Linux Configuration Setup — Ubuntu GNOME desktop configuration

This repository is part of [Mt_stack](https://github.com/mikaeltorni/mt_stack), a collection of independent Linux setup projects.

The `tmux_defaults` and `kitty_defaults` components configure tmux and Kitty. The Mt_stack workstation installer reuses these tools when installed and selects the corresponding package component when needed. [Linux Installations Setup](https://github.com/mikaeltorni/linux_installations_setup)

Linux Configuration Setup is an Ubuntu GNOME desktop configuration installer for users who
want repeatable appearance, autostart, Kitty, and tmux settings.

[![Last commit](https://img.shields.io/github/last-commit/mikaeltorni/linux_configuration_setup)](https://github.com/mikaeltorni/linux_configuration_setup/commits/master)
[![Commit activity](https://img.shields.io/github/commit-activity/m/mikaeltorni/linux_configuration_setup)](https://github.com/mikaeltorni/linux_configuration_setup/graphs/commit-activity)
[![Issues](https://img.shields.io/github/issues/mikaeltorni/linux_configuration_setup)](https://github.com/mikaeltorni/linux_configuration_setup/issues)

[Settings](#overview) · [Installation](#installation) · [Configuration](#environment-variables) · [Troubleshooting](#troubleshooting) · [Installer commands](#installer-lifecycle) · [MIT license](LICENSE.md)

## Quick start

Clone the repository and list its installer components:

```bash
git clone https://github.com/mikaeltorni/linux_configuration_setup.git
cd linux_configuration_setup
bash install.sh --list-components
```

Apply the dark color scheme in the target user's GNOME session and read back the setting. System components have separate sudo requirements.

```bash
bash install.sh --select dark_mode
gsettings get org.gnome.desktop.interface color-scheme
```

The Ubuntu 24.04.5 GNOME 46 X11 workstation VM applied and detected the profile's GNOME, Kitty, and tmux defaults on two runs.

Installer run logs and Python helper diagnostics are written to the
repository-local `.log/` directory.

## Requirements

- **Tested on:** Ubuntu 24.04.5 LTS (x86_64) with GNOME Shell 46 on X11 — the workstation VM used for verification.
- An Ubuntu GNOME desktop session with Kitty and tmux; runs sudo-free in user mode and reports root-only steps at the end

## Repository dependencies

This repository installs and runs **standalone** — it has no hard dependency on
any sibling setup repository.

- **Installer support:** the maintained MIT library is included in
  `.installer-support/`, with its license and verifiable source manifest.
  Framework discovery works offline without a private checkout or credentials.

[Active Monitor Placement](https://github.com/mikaeltorni/linux_active_monitor_placement) owns the standalone pointer-monitor extension. [Linux Workspaces Setup](https://github.com/mikaeltorni/linux_workspaces_setup) owns workspace rules.

## Overview

This repository configures the GNOME desktop environment after base packages are installed. It handles:

- **System configuration**: RTC to local time, clock/calendar display, screen auto-lock, and Restart/Power Off that reboots instead of returning to the login screen
- **X11 login**: The default-on `x11_session` component disables Wayland in GDM and preserves automatic login. It applies at the next login without stopping the current session.
- **Prompt-free credentials**: passwordless GNOME Login keyring for automatic-login sessions
- **Color scheme**: Dark by default; set `CFG_DESKTOP_COLOR_SCHEME=light` (or type `light` at the prompt) for light mode. `CFG_DESKTOP_GTK_THEME` / `CFG_DESKTOP_ICON_THEME` override the GTK/icon theme names
- **Cursor theme**: Bundled Purple Cross by default; set `CFG_CURSOR_SOURCE_FILE=/path/to/your.cur` (or type a path) to build the theme from your own cursor image
- **GNOME favorites**: Pins installed baseline desktop utilities and the
  default-on apps listed by Linux Installations Setup. System Monitor is
  skipped. The master installer can pass selected and managed app IDs so
  user-pinned PWAs and other unrelated favorites survive config reloads.
- **Terminal themes**: Dark background/light text for Console, Ptyxis, GNOME Terminal
- **Kitty defaults**: Window behavior and Ctrl+Backspace word deletion
- **Optional Kitty input filter**: A default-on apostrophe-only `discard_event`
  mapping for bare Kitty consoles; tmux sessions receive apostrophes normally,
  and all other terminal input remains unchanged
- **Display refresh**: On Xorg, selects the highest refresh rate advertised by
  each active output and clears Mutter's experimental VRR setting. The
  selected rate may use another resolution. Outputs already running at their
  fastest rate keep their mode. On Wayland, enables Mutter VRR.
- **Autostart applications**: Spotify, GitKraken, SmartGit, EasyEffects, and Kitty
- **Seagate disks**: Mount present volumes whose labels start with `Seagate` at graphical login through UDisks, using the same `/media/$USER/<label>` path as Files. Missing disks are skipped.
- **App workspace rules** are installed by `linux_workspaces_setup`, the sole owner of `app-rules@local`.
- **Active-monitor placement**: Uses the standalone owner when available, with a bundled fallback. Both paths install `~/.local/bin/pin-window-to-active-monitor.sh`, a runtime helper that moves a window to the monitor containing the mouse pointer. The open-kitty-and-sort hotkey (`linux_hotkey_window_tools`) calls it so newly-launched kitty windows stay on the active monitor even when the workspace is crowded and GNOME would have placed them on a different display.
- **UV package manager**: Install the pinned `uv` 0.13.10 release from GitHub releases
  (mandatory sha256 verification against a pinned hash — never a piped install script),
  deploy the global rolling 24-hour supply-chain cutoff, and disable GUI autostart
- **tmux defaults with full chat history**: Deploy `configs/tmux/.tmux.conf` to
  the target user's home with tmux's maximum accepted history limit
  (`2147483647` lines), which is effectively uncapped for complete agent chats

## Installation

```bash
# Configure user-level components without sudo; root-only steps are reported
bash install.sh

# Include system configuration for the desktop user
sudo bash install.sh
```

### Bounded system logs (`log_retention`)

The default-on `log_retention` component limits persistent journals to a 512 MiB
target, runtime journals to 128 MiB, and journal history to seven days. It keeps
2 GiB free for other uses and applies journal rate limiting (1,000 messages per
30 seconds before systemd's available-space multiplier).

```bash
# User mode reports the required privileged step without prompting.
bash install.sh --select log_retention
# Apply the system settings and restart only journald and the rotation timer.
sudo bash install.sh --select log_retention
```

When logrotate is available, its timer checks every 15 minutes. Existing rsyslog
stanzas rotate daily or above 100 MiB, retaining seven immediately compressed
archives. Destinations and rotation hooks are preserved; the original policy is
backed up once to `/var/backups/log-retention/rsyslog.logrotate.original`.
The installer validates the replacement before installing it. A log can exceed
100 MiB between checks; these thresholds are not filesystem quotas. Systems
without logrotate still receive the journal settings.

Normal installation preserves existing log contents. After fixing a confirmed
log flood and saving a diagnostic sample, these maintenance commands reclaim the
space from the two affected text logs and old journal archives:

```bash
sudo truncate -s 0 /var/log/syslog /var/log/syslog.1
sudo journalctl --rotate --vacuum-size=512M
```

Verify the installed configuration with `systemd-analyze cat-config
systemd/journald.conf`, `systemctl cat logrotate.timer`, and `sudo logrotate
--debug /etc/logrotate.conf`. The isolated regression is `bash
tests/test_log_retention.sh`; it uses `CFG_LOG_RETENTION_ROOT` to redirect filesystem
writes and mocks all service changes.

### Environment Variables

Variables owned by this repository use the `CFG_` prefix. `INSTALLER_NO_REBOOT`,
`INSTALLER_PRODUCTION`, `TARGET_HOME_OVERRIDE` and the `SELECTED_*` /
`MANAGED_*` handoff variables are shared master-installer / framework contracts
(owned by `installation_scripts` / `linux_installation_scripts_functions` /
`linux_active_monitor_placement`) and keep their names; so do third-party
product variables (`KITTY_WINDOW_ID`, `BLE_VERSION`) and generic system
variables (`PATH`, `HOME`, `XDG_*`, …).

| Variable | Meaning | Default | Where read/written |
|----------|---------|---------|--------------------|
| `CFG_DESKTOP_COLOR_SCHEME` | `dark` or `light` color scheme (`dark_mode` component) | `dark` | `lib/system_config.sh` (via `resolve_user_value`) |
| `CFG_DESKTOP_GTK_THEME` | Override the GTK theme name | _(auto)_ | `lib/system_config.sh` |
| `CFG_DESKTOP_ICON_THEME` | Override the icon theme name | `Yaru` | `lib/system_config.sh` |
| `CFG_FAVORITES_APPS` | Comma/space-separated `.desktop` ids for the dock; full manual override | _(installed apps)_ | `lib/gnome_desktop.sh` (via `resolve_user_value`) |
| `CFG_LIS_INSTALL_SH` | Installer used to read favorite metadata when the package checkout has a different location | _(sibling Linux Installations Setup checkout)_ | `lib/gnome_desktop.sh` |
| `CFG_KITTY_IGNORE_APOSTROPHE` | `on` consumes unmodified apostrophes outside tmux; `off` removes the filter | `on` | `lib/kitty_input.sh` |
| `CFG_HIDE_NOTIFICATION_BANNERS` | `on` hides only the screenshot-done notification and keeps all other banners visible; `off` keeps stock notifications | `on` | `lib/system_config.sh`, `lib/screenshot_no_notification.sh` |
| `CFG_DISABLE_AUTO_LOCK` | `on` disables screen auto-lock/idle activation; `off` keeps stock lock behavior | `on` | `lib/system_config.sh` |
| `CFG_DISABLE_USER_EXTENSIONS` | `on` writes `disable-user-extensions=false`; `off` skips the write | `on` | `lib/user_extensions.sh` |
| `CFG_PASSWORDLESS_KEYRING` | `on` migrates the login keyring to prompt-free; `off` keeps it password-protected | `on` | `lib/keyring.sh`, `lib/keyring_helpers.sh` |
| `CFG_CURSOR_SOURCE_FILE` | Path to your own cursor image | bundled `purple_cross.cur` | `lib/cursor_theme_helpers.sh` (via `resolve_user_value`) |
| `CFG_DASH_TO_PANEL_EXTENSION_ID` | Dash-to-Panel extension UUID to install | `dash-to-panel@jderose9.github.com` | `lib/dash_to_panel.sh` |
| `CFG_DASH_TO_PANEL_EXTENSION_URL` | Download URL for the extension zip (must pair with a matching SHA-256 override) | pinned home-sweet-gnome release | `lib/dash_to_panel.sh` |
| `CFG_DASH_TO_PANEL_EXTENSION_SHA256` | Expected SHA-256 of the extension zip (fail closed on mismatch) | pinned release hash | `lib/dash_to_panel.sh` |
| `CFG_ACTIVE_MONITOR_PLACEMENT_DIR` | Sibling checkout used for the owner-routed active-monitor installer | `../linux_active_monitor_placement` | `lib/active_monitor.sh` |
| `CFG_STALL_STATE_DIR` | Desktop-stall capture state directory | `$XDG_STATE_HOME/desktop-stall` | `scripts/desktop_stall_capture.sh` |
| `CFG_STALL_COOLDOWN_SEC` | Minimum seconds between stall dumps | `60` | `scripts/desktop_stall_capture.sh` |
| `CFG_STALL_DFP_THRESHOLD` | DFP probe-loop events within the window that trigger a dump | `5` | `scripts/desktop_stall_capture.sh` |
| `CFG_STALL_RECORD_CMD` | Recorder started after a GNOME Shell restart | `~/.local/libexec/linux-configuration-setup/desktop-restart-record` | `scripts/desktop_stall_capture.sh` |
| `CFG_STALL_JOURNAL_CMD` | Journal follow command used during a stall episode | `journalctl -f -n 0 --no-pager -o short-iso` | `scripts/desktop_stall_capture.sh` |
| `CFG_SCRIPT_DIR` | Checkout path injected as `Environment=` into the installed user systemd units (`dash-to-panel-reapply.service`, `desktop-stall-capture.service`) | installer checkout | written by `lib/dash_to_panel.sh`, `lib/desktop_stall.sh`; read by `scripts/reapply_dash_to_panel.sh`, `scripts/desktop_stall_capture.sh` |
| `CFG_IDL_CONFIG_FILE` | Idle-timeout state file (`IDL_MINUTES`/`IDLM_MINUTES`) | `~/.config/linux-configuration-setup/idle-timeout.env` | `scripts/idl-common.sh` |
| `CFG_IDL_COMMON` | Path of `idl-common.sh` sourced by the installed `idl`/`idlm` helpers | `~/.local/libexec/linux-configuration-setup/idl-common.sh` | `scripts/idl`, `scripts/idlm-watcher.sh` |
| `CFG_LOG_RETENTION_ROOT` | Filesystem root override for the log-retention regression | _(real `/`)_ | `lib/log_retention.sh`, `tests/test_log_retention.sh` |
| `CFG_LOG_LEVEL` | Minimum log level (`verbose`/`debug`/`info`/`warn`/`error`) | `info` | `lib/logging.sh` |
| `CFG_LOG_DIR` | Log directory override for the Rust `lcs-tools` helpers | repo default | `src/logging.rs` |
| `CFG_GDM_CUSTOM_CONF` | GDM custom.conf path override (tests) | `/etc/gdm3/custom.conf` | `lib/x11_session.sh` |
| `CFG_GDM_XSESSIONS_DIR` | XSessions directory override (tests) | `/usr/share/xsessions` | `lib/x11_session.sh` |
| `CFG_SEAGATE_LABEL_DIR` | `/dev/disk/by-label` override for the Seagate mount unit | `/dev/disk/by-label` | `scripts/mount_seagate_volumes.sh` |
| `CFG_KITTY_BLE_ARCHIVE` | Pre-downloaded ble.sh release archive for the Kitty highlighting install | _(download pinned nightly)_ | `lib/kitty_shell_highlighting.sh`, `scripts/kitty_shell_highlighting.sh` |
| `CFG_SESSION_RESTART_DROPIN_DEST` | Destination of the logind session-restart drop-in (tests) | `/etc/systemd/logind.conf.d/50-immediate-session-restart.conf` | `lib/system_config.sh` |
| `CFG_BIN` | Prebuilt `lcs-tools` helper binary (located or built, then exported) | `dist/lcs-tools` | `lib/lcs_bin.sh` |
| `CFG_RUST_IMAGE` | Container image used to build `lcs-tools` | `rust:1.99.1-bookworm` | `scripts/build_lcs_tools.sh` |
| `CFG_PYTHON_CANDIDATES` | Candidate list override for Python discovery | `python3 /usr/bin/python3` | `lib/helpers.sh` |
| `CFG_CURRENT` | Internal IPC: current gsettings string-array value passed to `lcs-tools` | _(unset)_ | `lib/gsettings_helpers.sh`, `src/gsettings_strv.rs` |
| `INSTALLER_NO_REBOOT` | Set to `1` to skip reboot message (shared framework var, not renamed) | `0` | `install.sh` |
| `TARGET_HOME_OVERRIDE` | Override the target home for isolated installer tests/automation (shared with `linux_active_monitor_placement`) | Target user's passwd home | `install.sh`, `lib/active_monitor.sh` |
| `SELECTED_FAVORITE_APPS` / `MANAGED_FAVORITE_APPS` / `SELECTED_STARTUP_APPS` / `MANAGED_STARTUP_APPS` | Internal master-installer handoff variables (owned by `installation_scripts`, not renamed) | _(unset)_ | `lib/gnome_desktop.sh`, `lib/autostart.sh` |

These overrides are read from the environment on non-interactive runs (including
the master installer); on an interactive terminal each prompts with its default
pre-filled so you can edit or accept it.

Apply favorites after the apps are installed, then read back the live pins:

```bash
bash install.sh --select favorites
gsettings get org.gnome.shell favorite-apps
bash install.sh --detect
```

`--detect` checks that the pins from the last successful favorites setup are
still present. Extra pins and reordering are supported. Reapply with
`bash install.sh --reconfigure favorites` to repair drift or register an
older setup. `bash install.sh --uninstall favorites` resets GNOME's favorites
and clears the recorded settings.

The Kitty filter can be switched in place without running unrelated components:

```bash
CFG_KITTY_IGNORE_APOSTROPHE=off bash install.sh --select kitty_ignore_apostrophe
CFG_KITTY_IGNORE_APOSTROPHE=on bash install.sh --select kitty_ignore_apostrophe
```

### GSettings keys written

| Schema | Key | Value | Component |
| --- | --- | --- | --- |
| `org.gnome.desktop.interface` | `color-scheme` | `'dark'` (or `CFG_DESKTOP_COLOR_SCHEME`) | `dark_mode` |
| `org.gnome.desktop.interface` | `gtk-theme`, `icon-theme` | `CFG_DESKTOP_GTK_THEME` / `CFG_DESKTOP_ICON_THEME` (`Yaru`) | `dark_mode` |
| `org.gnome.desktop.interface` | `cursor-theme`, `cursor-size` | Purple Cross theme, 48 px | `cursor_theme` |
| `org.gnome.desktop.interface` | `clock-show-weekday`, `clock-show-date` | `true` | `clock_calendar` |
| `org.gnome.desktop.calendar` | `show-weekdate` | `true` | `clock_calendar` |
| `org.gnome.desktop.wm.preferences` | `focus-new-windows` | `'strict'` | `new_window_focus` |
| `org.gnome.desktop.notifications` | `show-banners` | reset to the GNOME default (`true`) when `CFG_HIDE_NOTIFICATION_BANNERS=on`, so non-screenshot banners (e.g. USB safe-to-remove) stay visible | `hide_notification_banners` |
| `org.gnome.desktop.screensaver` | `lock-enabled`, `idle-activation-enabled` | `false` when `CFG_DISABLE_AUTO_LOCK=on` | `disable_auto_lock` |
| `org.gnome.desktop.session` | `idle-delay` | `uint32 0` when auto-lock off; `IDL_MINUTES*60` otherwise | `disable_auto_lock` / `idle_timeout` |
| `org.gnome.desktop.peripherals.mouse` / `.touchpad` | `accel-profile`, `speed` | `'flat'`, `0.0` | `mouse_accel` |
| `org.gnome.shell` | `favorite-apps` | baseline + selected `.desktop` ids | `favorites` |
| `org.gnome.shell` | `enabled-extensions`, `disabled-extensions`, `disable-user-extensions` | bundled extension UUIDs; `false` unless `CFG_DISABLE_USER_EXTENSIONS=off` | several |
| `org.gnome.shell.extensions.user-theme` | `name` | `Yaru` (or chosen theme) | `dark_mode` |
| `org.gnome.mutter` | `experimental-features` | `[]` on X11, `['variable-refresh-rate']` on Wayland | `display_refresh` |
| `org.gnome.mutter` | `dynamic-workspaces` | — | set `false` where applicable |
| `org.gnome.Console` / `org.gnome.Ptyxis` / `org.gnome.Terminal.Legacy.Profile` | `theme` / `interface-style` / profile palette | dark themes (`bold-is-bright`, One Half Black palette) | `terminal_theme` |

### System files and user units

Root-owned writes (reported, not prompted, in user mode): `/etc/gdm3/custom.conf`
(`WaylandEnable=false`, `XorgEnable=true`, backup `custom.conf.before-x11-session`),
`/etc/systemd/logind.conf.d/` drop-in (`InhibitDelayMaxSec=0`, override
`CFG_SESSION_RESTART_DROPIN_DEST`), journald limits via `configs/logging/journald.conf`,
rsyslog rotation (original backed up to `/var/backups/log-retention/`), udev rule
`61-hide-crosswind-xorg.rules`, Xorg drop-in `91-ignore-hotplug-joysticks.conf`.

User units under `~/.config/systemd/user/`: `dash-to-panel-reapply.service`,
`desktop-stall-capture.service`, `idlm-watcher.service`,
`passwordless-keyring-activation.service`, `seagate-volumes-mount.service`
(label prefix via `CFG_SEAGATE_LABEL_DIR`); helpers in
`~/.local/libexec/linux-configuration-setup/` (`idl`, `idlm`, `idl-common.sh`,
state `~/.config/linux-configuration-setup/idle-timeout.env` with
`IDL_MINUTES`/`IDLM_MINUTES`, the latter defaulting to 1). Installed commands:
`~/.local/bin/gnome-shell-reload`, `~/.local/bin/pin-window-to-active-monitor.sh`,
`idl`, `idlm`, `gdm-x11`, and the Rust `lcs-tools` (`CFG_BIN` / `CFG_RUST_IMAGE`,
default `rust:1.99.1-bookworm`).

Bundled GNOME extensions: `active-monitor-placement@local` and
`gnome-shell-reload@local`, deployed under
`~/.local/share/gnome-shell/extensions/`. Kitty shell highlighting installs
the pinned ble.sh nightly `ble-nightly-20261031+1529427.tar.xz` into
`~/.local/share/kitty-blesh` (`CFG_KITTY_BLE_ARCHIVE` / `BLE_VERSION` overrides for
testing).

Named selections live in `installation_configs/` (`default.json`, `empty.json`,
`--config NAME`); each component entry carries `on`, `favorite`, `startup`,
`sticky`, `uninstall`, `workspace`, `config_value` flags. Desktop-stall capture
tuning: `CFG_STALL_COOLDOWN_SEC` (60), `CFG_STALL_DFP_THRESHOLD`, `CFG_STALL_JOURNAL_CMD`,
`CFG_STALL_STATE_DIR`.

## Keyboard-free GNOME Shell restart

The default-on `gnome_shell_reload` component installs a GNOME Shell 46
X11 extension, the restart command and its warning sound. The in-place
restart preserves running X11 applications.

Before restarting, the extension moves windows from other workspaces to the
active one, then returns them once startup completes. This avoids Mutter
restacking every window again for each hidden window, which is slow on NVIDIA.
Dynamic workspaces are left alone because emptied ones would be removed.

If the desktop stays frozen after a restart, switch to a text console with
`Ctrl+Alt+F3` and back with `Ctrl+Alt+F2`.

The `desktop_stall_capture` component records the display for 90 seconds after
each Shell restart and keeps the newest 20 recordings in
`~/.local/state/desktop-stall/restarts/`. A recording holds times, counters and
the names of changed screen areas, not screen contents. After a freeze, compare
the rows from before the console switch:

- `changed` lists areas: X was still receiving new frames, so the fault lies
  between X and the monitors.
- `changed` stays `-` while `shell_cpu_ticks` rises: the Shell was running but
  its frames did not reach X.
- `shell_cpu_ticks` stands still or `x_reply_ms` is high: the Shell or the X
  server was blocked.

Install or update this component as the desktop user:

```bash
bash install.sh --select gnome_shell_reload
```

A newly installed extension becomes available at the next GNOME login or
Shell startup. Updates to the script and sound take effect on the next run.
When changed extension code needs to load, run this from the desktop user's
shell:

```bash
"$HOME/.local/bin/gnome-shell-reload"
```

The command takes no arguments. It plays two 0.65-second beeps separated by
a 0.35-second gap, waits another 0.35 seconds, then plays a 1.5-second beep.
It requests the restart once playback finishes. Playback uses the current
desktop audio output at a reduced volume: `paplay --volume=42599`, about 65%
of full scale, halfway between a quiet 30% warning and the full-volume
default. The full setup includes `paplay` from
`pulseaudio-utils`. Standalone installs need the same package and a working
desktop audio session. A playback error cancels the restart.

A successful command acknowledges the restart request. To verify the restart, compare
Shell's D-Bus owner before and after the call, then check the target extension
with `gnome-extensions info <uuid>`:

```bash
busctl --user call org.freedesktop.DBus /org/freedesktop/DBus org.freedesktop.DBus GetNameOwner s org.gnome.Shell
```

Run `bash install.sh --uninstall gnome_shell_reload` to remove the component.
On Wayland, load changed extension code by logging out and back in.

## Screenshot always draws a new area (`screenshot_always_new_area`)

The default-on `screenshot_always_new_area` component installs the
`screenshot-always-new-area@local` GNOME Shell 46 extension. When the GNOME
Screenshot UI is open (for example via `Shift+Super+S`), dragging anywhere
always starts a brand new selection rectangle instead of moving or resizing
the previous selection box, and hides the corner resize handles.

Install or update this component as the desktop user:

```bash
bash install.sh --select screenshot_always_new_area
```

Run `bash install.sh --uninstall screenshot_always_new_area` to remove the
extension and restore GNOME Shell's default move/resize area selector behavior.

## Only screenshot notifications are hidden (`hide_notification_banners`)

The default-on `hide_notification_banners` component suppresses only the
GNOME "Screenshot captured" banner. It installs the
`screenshot-no-notification@local` GNOME Shell 46 extension, which listens
for `Main.screenshotUI`'s `screenshot-taken` signal and withdraws just that
screenshot notification source — every other banner (USB "safe to
disconnect", apps, system messages) keeps showing. To undo an older global
Do-Not-Disturb setup, the component also resets
`org.gnome.desktop.notifications show-banners` to the GNOME default (`true`).

```bash
bash install.sh --select hide_notification_banners          # hide only screenshot notifications
CFG_HIDE_NOTIFICATION_BANNERS=off bash install.sh --select hide_notification_banners  # keep stock behavior
bash install.sh --uninstall hide_notification_banners           # restore all notifications
```

## Keyboard focus when windows open (`new_window_focus`)

GNOME's strict focus policy keeps your keyboard input in the current app
when another ordinary window first appears. It takes effect immediately for
the desktop user. You can still select a window by clicking it or using
Alt+Tab. Dialogs belonging to the active app and explicit activation requests
can still receive focus.

```bash
bash install.sh --select new_window_focus
gsettings get org.gnome.desktop.wm.preferences focus-new-windows  # 'strict'
bash install.sh --detect | grep '^new_window_focus'
```

On X11, Kitty can request focus again after GNOME displays the window.
When Kitty is installed, the component adds a launcher at `~/.local/bin/kitty`
that turns off this extra request for new terminals, including ACC and Notes
windows. Keep `~/.local/bin` ahead of `/usr/bin` in `PATH`. Running
`/usr/bin/kitty` directly bypasses the launcher. If Kitty lacks the required
GLFW hook, the launcher prints a warning and continues with native startup.

The installer saves an existing user launcher as
`~/.local/bin/.kitty-before-new-window-focus` and continues to use it.
Run `bash install.sh --reconfigure new_window_focus` to reapply the policy
or add the launcher after installing Kitty.
`bash install.sh --uninstall new_window_focus` resets the GNOME preference,
removes the managed launcher and restores the previous one if present.

To check focus changes on a disposable GNOME desktop, use the sibling
tiling project's Xvfb runner with Kitty, GTK 3, xmessage, xev and xdotool
installed. From the live checkout, run

```bash
bash ../linux_automatic_window_tiling/tests/run_isolated_gnome.sh bash tests/check_window_focus_x11.sh
```

## Persistent X11 login (`x11_session`)

The master installer and `bash install.sh --default` select this component by
default. The standalone `installation_configs/default.json` also enables it.
Apply only this policy with:

```bash
sudo bash install.sh --select x11_session
bash install.sh --detect
```

In a checkout writable by the desktop user, the sudo installer builds the
helper as that user so it can use a Rustup installation in their home.

It sets `WaylandEnable=false`, `XorgEnable=true`, and
`PreferredDisplayServer=xorg` in `/etc/gdm3/custom.conf`'s `[daemon]` section.
Automatic login, comments, and other settings are preserved. Before the first
change it saves `/etc/gdm3/custom.conf.before-x11-session`; repeat runs keep that
backup and do not rewrite an already-correct file. When GDM is active, the
installer runs `systemctl kill --kill-who=main --signal=HUP gdm.service` as root.
GDM's SIGHUP handler rereads settings without restarting GDM or GNOME Shell
([GDM 46 source](https://github.com/GNOME/gdm/blob/46.2/daemon/main.c)).
Log out and back in when ready to use X11. `Alt+F2`, `r` only reloads an existing
X11 Shell; it cannot convert a running Wayland session into X11.

A sudo-free run saves and verifies the target user's Ubuntu Xorg choice through
AccountsService (`Session=ubuntu-xorg`, `XSession=ubuntu-xorg`, `SessionType=x11`):

```bash
bash install.sh --select x11_session
```

This changes the next-login default without a password or graphical dialog;
the open Wayland session still needs one manual logout/login to become X11.
The installer also reports the sudo command for globally disabling Wayland.
If AccountsService or `ubuntu-xorg.desktop` is unavailable, it reports that
limitation and defers the system change. `--detect` reports the global GDM
policy, so it can remain absent after a successful account-only selection.
Missing GDM configuration, malformed INI, or no installed X11 session under
`/usr/share/xsessions` causes a failure before configuration is modified.
`CFG_GDM_CUSTOM_CONF` and `CFG_GDM_XSESSIONS_DIR` override these paths for isolated tests.
`gdm-x11` accepts `apply CONFIG XSESSIONS` and `check CONFIG`. The installer
builds or resolves the native command using Cargo, a fresh existing binary, or
a container build. The Python script `scripts/gdm_x11.py` remains a test
reference; it is not the installer fallback. The installer supplies the system
paths and handles root deferral and settings reload. Detection reads the live
policy. Receipt-only uninstall retains the X11 policy;
restore the saved configuration manually if you want to undo it, taking care to
preserve any later edits to unrelated settings.

Verify this component without touching the desktop:

```bash
python3 -m unittest discover -s tests -p 'test_x11_session.py' -v
```

## Idempotency

All configuration steps are idempotent:

- GSettings: uses `set_if_key_exists` pattern — no duplicate values
- Autostart entries: checks for existing `.desktop` files before creating
- Cursor theme: rebuilds the Purple Cross cursor at 48px for visibility, maps every discovered pointer/text/hover/drag/resize role back to it, updates both modern and legacy Xcursor default inheritance paths, and exposes the generated theme through `~/.icons/PurpleCrossDefault`

The `passwordless_keyring` component keeps Secret Service enabled but removes
its at-rest password. This prevents unlock dialogs during automatic login and
when applications access stored credentials. Because this weakens at-rest
protection, it is an explicit, default-on installer component: run with
`CFG_PASSWORDLESS_KEYRING=off` (or deselect the component) to keep the login
keyring password-protected. Existing items are migrated into
a verified replacement. Fresh automatic-login keyrings are first unlocked
silently through the empty-password service override; the migration helper
never opens a graphical authentication dialog. A genuinely password-protected
keyring must be unlocked once before rerunning the component so its credentials
can be preserved. A one-shot user service activates a migrated replacement
before GNOME Keyring starts on the next reboot, and the GNOME Keyring user
service keeps using the empty-password unlock path across later daemon starts.
The migration retains the prior encrypted files under
`~/.local/state/linux-configuration-setup/keyring-backups/` for rollback. The
passwordless keyring is not protected by an at-rest password.

## Development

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

```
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

## Active monitor placement (`active_monitor_placement`)

When a sibling `linux_active_monitor_placement` checkout is available,
`--select active_monitor_placement`, `--reconfigure active_monitor_placement`,
`--uninstall active_monitor_placement`, and `--detect` delegate this component
to its standalone installer. Set `CFG_ACTIVE_MONITOR_PLACEMENT_DIR` to use a
checkout at a different location. With no installer at the resolved path,
Configuration Setup uses the legacy bundled deployment for compatibility.

When a monitor is crowded, GNOME/Mutter often places a newly opened window on
another display (commonly the second monitor). The `active_monitor_placement`
component fixes that system-wide:

1. **`active-monitor-placement@local`** — GNOME Shell extension that listens for
   `window-created`, rechecks after short delays (WM placement is async), and
   moves normal (non–skip-taskbar) windows onto the pointer/current monitor when
   they landed elsewhere. Pure decision logic lives in `placementPolicy.js` so
   it is unit-tested without a live Shell. Applications that carry an explicit
   monitor rule in `~/.config/app-rules/user-rules.json` (written by the master
   installer's `[m]` menu action) are skipped, so a pinned display always wins
   over the pointer heuristic.
2. **`pin-window-to-active-monitor.sh`** — CLI helper in `~/.local/bin/` for
   scripts (notably `open-kitty-and-sort`) that already pin a specific window ID.

Both artifacts are installed by default (`on` in the component menu). After
deploy, enable is persisted in `enabled-extensions`; if the Shell does not load
new extension code mid-session, log out and back in (installers never kill
GNOME Shell).

## App Workspace Rules (app-rules@local)

Install and configure app rules through `linux_workspaces_setup` and its
`app_rules` component. It owns the extension and saved 1-based monitor rules,
including screen-position matching and deferred moves for mapped windows.
This repository no longer bundles, installs, detects, or removes that extension.
Legacy shell helper calls are harmless no-ops, preserving the installed owner.
This also prevents a configuration-only reinstall from reverting monitor pins.

Window-count badges are owned by `linux_taskbar_window_count` and installed separately from that repository.

## Dependencies

This repo is run **after** `linux_installations_setup` has cloned it. It requires:
- GNOME Shell running with GSettings available
- Target user's session bus at `$XDG_RUNTIME_DIR/bus`
- `lcs-tools` (Rust, `src/`) for GSettings string-array edits, extension metadata pinning, and CUR-to-PNG cursor extraction
- `xcursorgen` for rebuilding the Purple Cross cursor theme

## Troubleshooting

- If the Purple Cross cursor does not appear immediately everywhere, restart affected applications. Some Wayland and XWayland clients cache cursor themes after startup.
- The installer writes `~/.local/share/icons/default/index.theme` and `~/.icons/default/index.theme`, then links `~/.icons/PurpleCrossDefault` to the generated theme so applications that read Xcursor defaults outside GNOME GSettings can load it.
- GitKraken, SmartGit, Spotify, EasyEffects, Albert, Cursor, and the other application
  launchers use the master menu's `[S]` selection as their single startup
  authority. The reconciler removes obsolete legacy aliases to prevent duplicate
  launches, but only for applications the current run manages.
- `[S]` reconciliation is scoped to `MANAGED_STARTUP_APPS`. A run that only
  describes part of the selection — a single-component run
  (`--select selected_app_autostart`), a repository subset, or a direct child
  installer invocation — leaves every persisted entry outside that set on disk
  and re-records it in
  `~/.local/state/linux-configuration-setup/selected-app-autostart.list`. Pass
  the complete managed superset whenever you want cleared `[S]` markers to
  actually remove launchers.
- On X11, load newly installed GNOME Shell extension code with the in-place
  `Alt+F2` → `r` reload. On Wayland, activation requires a new graphical login.
- PWAs (Monkeytype, ChatGPT, Claude, etc.) are installed manually from Chrome — this repo no longer creates their desktop entries, icons, or autostart files. Once you have installed a PWA, the `app-rules@local` extension assigns its window to the mapped workspace. Monkeytype is excluded from pointer-monitor placement so that pin can keep it on monitor 2. If a PWA does not land on its workspace, verify the extension is enabled and that the PWA's window class matches a rule.
- `bash install.sh --select dash_to_panel` installs the pinned v73 release
  (the downloaded zip must match the mandatory pinned sha256
  `1a91f6f1…55e3e4` — override the URL with `CFG_DASH_TO_PANEL_EXTENSION_URL` and
  the hash with a non-empty `CFG_DASH_TO_PANEL_EXTENSION_SHA256`; an empty hash
  fails closed) and configures an isolated bottom panel on each monitor. Reconfigure with
  `bash install.sh --reconfigure dash_to_panel` to restore the bottom default
  and clear per-monitor position overrides. A failed download returns an error
  before the installer changes the active dock. On a first install, GNOME
  Shell may need to load the new extension files. If the running Shell cannot activate it, the installer moves an active Ubuntu
  Dock to the bottom and leaves it enabled until the next graphical login
  applies the handoff. After manually loading the extension on X11, reconfigure
  `dash_to_panel` to complete the handoff in the current session. A user systemd
  oneshot (`dash-to-panel-reapply.service`, pulled in by
  `graphical-session-pre.target`) re-applies enablement at every graphical
  login: it clears `org.gnome.shell disable-user-extensions`, keeps
  Dash-to-Panel in `enabled-extensions`, and keeps Ubuntu Dock out. That
  survives the GNOME crash kill-switch that otherwise leaves the extension
  installed but `Enabled: No` after reboot. Uninstalling `dash_to_panel`
  removes the oneshot and restores Ubuntu Dock.

## License

MIT

## Component selection

This repository's `install.sh` participates in the shared installer
component menu (see the `installation_scripts`
master installer). Run standalone, it offers an interactive submenu on a
terminal; the master installer drives it non-interactively.

```bash
bash install.sh                 # interactive component selection (TTY), else defaults
bash install.sh --default       # install all default-on components, no prompts
bash install.sh --all           # install every component, no prompts
bash install.sh --select a,b    # install exactly these component ids
bash install.sh --list-components  # print: id<TAB>label<TAB>default
bash install.sh --list-selected-startup-apps
                                # read persisted master-managed startup choices
```

`--list-selected-startup-apps` is a read-only internal contract used by the
master installer to restore `[S]` menu markers. It emits persisted selections
and enabled live autostart basenames; the master matches those against declared
application metadata. This adopts launchers from older installers without
claiming unrelated user entries.

In the interactive menu, **space** toggles a component, `a`/`n` select all
or none, and **Enter** installs the selection. Components:

| Component id | Description | Default |
|---|---|---|
| `log_retention` | Bound system journal and syslog growth | on |
| `x11_session` | Use X11 for GDM logins (disable Wayland) | on |
| `gnome_shell_reload` | Keyboard-free GNOME Shell reload on X11 | on |
| `screenshot_always_new_area` | Always draw a new screenshot selection area instead of moving the previous box | on |
| `rtc` | Local-time RTC (dual-boot clock fix) | on |
| `clock_calendar` | Clock and calendar display | on |
| `hide_notification_banners` | Hide only the screenshot-done notification (other banners such as USB safe-to-remove stay; skip with `CFG_HIDE_NOTIFICATION_BANNERS=off`) | on |
| `new_window_focus` | Keep keyboard focus on the current app when new windows open | on |
| `disable_auto_lock` | Disable screen auto-lock (skip with `CFG_DISABLE_AUTO_LOCK=off`) | on |
| `session_restart` | Restart and power off without returning to the login screen | on |
| `passwordless_keyring` | Prompt-free login keyring (skip with `CFG_PASSWORDLESS_KEYRING=off`) | on |
| `dark_mode` | Color scheme and themes (override with `CFG_DESKTOP_COLOR_SCHEME`) | on |
| `mouse_accel` | Disable mouse acceleration | on |
| `hide_hotplug_joysticks` | Hide Crosswind/test uinput from Xorg (NVIDIA lag) | on |
| `desktop_stall_capture` | Log rare NVIDIA/input desktop stall episodes and record the display after Shell restarts | on |
| `seagate_mount` | Mount Seagate-labelled disks at desktop login | on |
| `favorites` | Dock favorite apps (override with `CFG_FAVORITES_APPS`) | on |
| `cursor_theme` | Purple cross cursor theme (override with `CFG_CURSOR_SOURCE_FILE`) | on |
| `terminal_theme` | Terminal dark theme | on |
| `display_refresh` | Display refresh rate / VRR | on |
| `autostart_apps` | General autostart applications | on |
| `selected_app_autostart` | Master-selected app startup (`s` in app menu) | on |
| `kitty_defaults` | Kitty terminal defaults (window behavior and word deletion) | on |
| `kitty_shell_highlighting` | Color Bash commands and operators while typing in Kitty | on |
| `kitty_ignore_apostrophe` | Ignore apostrophe input in bare Kitty consoles, but not inside tmux | on |
| `active_monitor_placement` | Pin new windows to the active/pointer monitor (session extension + CLI helper) | on |
| `uv_setup` | UV package manager and supply-chain protection | on |
| `tmux_defaults` | Tmux defaults with full chat history | on |
| `dash_to_panel` | Dash-to-Panel layout (replaces Ubuntu Dock) | on |
| `idle_timeout` | Idle display-off helpers: `idl N` minutes, `idlm N` while muted (default 1) | on |

### Idle display-off helpers (`idl` and `idlm`)

The `idle_timeout` component installs two small commands into `~/.local/bin`
(on `PATH`, no sudo required — they only write the user's own GSettings). They
control GNOME's idle delay, after which all monitors sleep until mouse or
keyboard input wakes them:

```bash
idl 20   # while unmuted, monitors sleep after 20 idle minutes
idl 0    # disable idle sleep while unmuted
idl      # print the configured and live delay
idlm 1   # while the system output is muted, monitors sleep after 1 idle minute (default)
idlm 0   # disable idle sleep while muted
idlm     # print the configured muted delay
```

The live value is always `org.gnome.desktop.session idle-delay` (seconds), so
`idl 20` writes `uint32 1200`. The two configured values are remembered in
`~/.config/linux-configuration-setup/idle-timeout.env` (`IDL_MINUTES`,
`IDLM_MINUTES`; created on install with `IDLM_MINUTES=1` and `IDL_MINUTES`
taken from the current live delay). A `idlm-watcher.service` systemd user
unit polls the default sink mute state (pactl, amixer fallback) and switches
the live delay between the `idl` and `idlm` values whenever it changes.
Uninstalling the component stops and removes the service and helpers, deletes
the state file, and resets the key to the GNOME default.

```bash
bash install.sh --select idle_timeout
bash install.sh --uninstall idle_timeout
```

### Kitty Bash syntax highlighting

The `kitty_shell_highlighting` component installs a checksum-verified pinned
[ble.sh](https://github.com/akinomyoga/ble.sh) release and adds managed blocks
to `~/.bashrc`. New interactive Bash sessions in Kitty use it to highlight
commands, builtins, errors and shell syntax. Commands such as `cd` and `sudo`
appear cyan; delimiters such as `&&`, `|`, and redirections appear orange.
Bash resolves available command names from its environment rather than a fixed
list. Only real paths are styled as path links: a word containing a path
separator (for example `cd /home/mk/projects/mt_stack`) keeps the directory
face, while a bare word that merely matches an existing file or directory (for
example the word `projects` while typing a sentence) stays plain, including when
you start typing before the shell has finished loading. Highlighting
applies while editing the
command line, not to program output; other shells and remote machines have
their own configuration. Automatic
inline suggestions are disabled; Tab completion remains available. ble.sh
replaces Bash's interactive line editor and may alter completion and keybindings.

```bash
bash install.sh --select kitty_shell_highlighting
bash install.sh --uninstall kitty_shell_highlighting
```

Installation needs `curl`, `tar`, `xz`, `sha256sum` and access to the pinned
GitHub release. Uninstall removes the managed `.bashrc` blocks and the installed
editor; existing shells keep their current editor until closed.

## Detect, reconfigure, and uninstall

This installer tracks what it has installed and can re-apply or remove it, so you
can refresh configuration after a repo update or cleanly back a feature out.

```bash
bash install.sh --detect            # show each component as installed|absent
bash install.sh --reconfigure a,b   # re-apply (idempotent) these component ids
bash install.sh --uninstall a,b     # uninstall these component ids
```

In the interactive menu (run `bash install.sh` on a terminal, or via the master
installer), already-installed components show a green `✓`. Select one with
**space** to **reconfigure** it (`~`), press **`u`** to mark it for **uninstall**
(`✗`), or press **`r`** to reconfigure every installed component at once. Detection
uses a live check where deterministic and otherwise an install receipt under
`${XDG_STATE_HOME:-~/.local/state}/isc/receipts/`; a component without a reversal
step simply clears that receipt on uninstall.

Three reversals are worth spelling out. Uninstalling `terminal_theme` resets every
terminal key it set back to that terminal's own schema default (it never writes a
second theme), and uninstalling `kitty_defaults` removes only the settings this
repo appended to `~/.config/kitty/kitty.conf` — the rest of your kitty config,
and the file itself, are left alone. Uninstalling `kitty_ignore_apostrophe`
removes only its bare-console apostrophe mapping and preserves tmux input,
modifier combinations, and every other shortcut. `passwordless_keyring` deliberately has no
reversal: re-locking the login keyring would need a password the installer does
not have, and guessing wrong would cut you off from your stored secrets.

## Disclaimer

This software is provided under the MIT License on an **“as is”** basis, without warranties of any kind. To the maximum extent permitted by applicable law, the authors and copyright holders shall not be liable for any claims, damages, losses, or other liability arising from the use of this software.

You are solely responsible for determining whether this software is suitable, safe, lawful, and appropriate for your intended use. Unless explicitly stated otherwise, this project is general-purpose software and is not designed, tested, certified, or approved for safety-critical, medical, automotive, aviation, industrial-control, life-support, cybersecurity-critical, financial-critical, or other high-risk use cases.

The authors and copyright holders make no guarantees regarding security, reliability, availability, correctness, compliance, non-infringement, or fitness for any particular purpose.

This notice is intended to clarify the nature of the project and does not impose additional restrictions beyond the MIT License.

## Ubuntu GNOME desktop configuration FAQ

### How do I apply only the GNOME dark color scheme?

Run `bash install.sh --select dark_mode` as the desktop user. Read the current setting with `gsettings get org.gnome.desktop.interface color-scheme`.

### Can this installer configure Kitty and tmux separately?

Yes. List the options using `bash install.sh --list-components` and select `kitty_defaults` or `tmux_defaults` for the corresponding configuration.

### When do GDM login changes take effect?

The X11 login component updates the login configuration for the next session. Save your work and use your normal login process when you are ready to switch.

### Which steps require sudo?

User-level GNOME, Kitty, and tmux settings run under the desktop user. System components such as the GDM login configuration require the privileges described in Installation.

### Where are installer and helper logs?

Look in the checkout’s `.log/` directory. Review the run associated with the component you applied.

## Installer lifecycle

Run these commands from this checkout. The component IDs printed by discovery
are the same IDs used by the terminal menu and programmatic actions.

| Command | Behavior |
| --- | --- |
| `bash install.sh` | Open component selection on a terminal; use the default/config selection otherwise. |
| `bash install.sh --help` | Show accepted options (`-h` is equivalent). |
| `bash install.sh --list-components` | Print component IDs, labels and defaults. |
| `bash install.sh --default` | Apply default-on components. |
| `bash install.sh --all` | Apply every component. |
| `bash install.sh --select ID,...` | Apply exactly the named components. |
| `bash install.sh --reconfigure ID,...` | Reapply those components through the same install operations. |
| `bash install.sh --uninstall ID,...` | Run the selected removal operations. |
| `bash install.sh --detect` | Print `ID<TAB>installed` or `ID<TAB>absent`. |
| `bash install.sh --export-selection` | Print selection JSON without applying it. |

The shared interface also accepts `--config NAME` (an installation JSON name
or path) and `--auth` (explicit permission for authenticated component actions).
`--config=NAME`, `--select=ID,...`, `--reconfigure=ID,...`,
`--uninstall=ID,...` and `--configure-component=ID` are equivalent forms.
Advanced discovery is available through `--list-configurable-components`,
`--list-select-configure-components` and `--list-component-config-values`;
`--configure-component ID` opens an available nested screen. Atomic owners
return empty advanced listings and reject unavailable nested configuration.

Explicit `--select ""` selects no optional components; a defined mandatory core
or installation preflight still runs. `--uninstall ""` is a no-op. Unknown or
duplicate IDs, missing operands and conflicting modes reject before component
installation/removal. Help, discovery, detection and export perform no installation.
Cancelling the component menu performs no install/removal. Configuration screens
may save their own settings when explicitly accepted.

The shared terminal screen uses arrows to move, Space to toggle, Enter to
apply and `q`/Escape to cancel; installed components support `u` for removal.
A right-arrow detail action appears where the owner provides configuration.
Removal-only selections skip core installation.

The licensed `.installer-support/` package is generated by
`linux_installation_scripts_functions`; `manifest.json` records provenance and
SHA-256 hashes, and `LICENSE.md` retains the MIT grant. It is a shared library
subset, not an application checkout. The default bootstrap requires no private
download or sibling repository. Explicit `ISC_COMPONENT_LIB_DIR` /
`ISC_FUNCTIONS_DIR` overrides remain available for development and the old setup
chain. Regenerate support from its owner rather than editing copies. Bash and
Python 3 are needed for this library; project build/runtime requirements above
still apply.

Components without a reversible uninstall callback clear their installation
receipt only; they do not undo installed packages, downloaded models or settings.
Live detection can therefore continue to report an installed resource afterward.
This applies to: `log_retention`, `x11_session`, `passwordless_keyring`.

For example, inspect IDs first, then use the same ID with either interface:

```bash
bash install.sh --list-components
bash install.sh --select log_retention
bash install.sh --detect
bash install.sh --uninstall log_retention
```
