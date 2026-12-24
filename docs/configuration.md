# Configuration reference for the Ubuntu GNOME desktop installer

[Back to the README](../README.md)

Every environment variable, GSettings key and system file the installer reads or writes. The common variables are in the [README](../README.md#configuration-and-environment-variables).

## Environment variables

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

These overrides are read from the environment. When unset on an interactive terminal,
`CFG_DESKTOP_COLOR_SCHEME`, `CFG_FAVORITES_APPS` and `CFG_CURSOR_SOURCE_FILE`
prompt with the default pre-filled so you can edit or accept it.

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

## GSettings keys written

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

## System files and user units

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

Bundled GNOME extensions: `active-monitor-placement@local`,
`gnome-shell-reload@local`, `screenshot-always-new-area@local` and
`screenshot-no-notification@local`, deployed under
`~/.local/share/gnome-shell/extensions/`. Kitty shell highlighting installs
the pinned ble.sh nightly `ble-nightly-20261031+1529427.tar.xz` into
`~/.local/share/kitty-blesh` (`CFG_KITTY_BLE_ARCHIVE` / `BLE_VERSION` overrides for
testing).

Desktop-stall capture
tuning: `CFG_STALL_COOLDOWN_SEC` (60), `CFG_STALL_DFP_THRESHOLD`, `CFG_STALL_JOURNAL_CMD`,
`CFG_STALL_STATE_DIR`.

### Shared installer settings

These come from the included installer framework. Most people never need them.

| Variable | Default | What it does |
| --- | --- | --- |
| `ISC_LOG_LEVEL` | `debug` | Detail level of the component log |
| `ISC_LOG_DIR` | `.log/` in the checkout | Folder for the component log |
| `ISC_LOG_NAME` | `installer_components.log` | File name of the component log |
| `ISC_RECEIPT_DIR` | under `~/.local/state/isc/receipts/` | Folder recording which components were installed |
| `XDG_STATE_HOME` | `~/.local/state` | Base folder for those records when `ISC_RECEIPT_DIR` is unset |

## Saved selections

A saved selection is a JSON file in `installation_configs/`. Use its full file
name, including `.json`. If the name is not found, the installer logs a warning
and uses the normal defaults, so check the spelling.

```bash
bash install.sh --config default.json
```

In a terminal this opens the menu with that selection loaded. Without a terminal
it applies the selection directly.

| File | Selection |
| --- | --- |
| `default.json` | Every component that is on by default |
| `empty.json` | Nothing extra; components already installed stay selected |

To make your own, change the selection in the menu and choose a new file name
when asked to save. To check a file without installing, run
`bash install.sh --config NAME.json --export-selection` without `sudo`.

In the file, `on` set to `1` selects a component and `uninstall` set to `1`
removes it. `favorite`, `startup`, `sticky` and `workspace` are desktop choices
used by the MT Stack menu, and `config_value` holds the value from a component's
settings screen.
