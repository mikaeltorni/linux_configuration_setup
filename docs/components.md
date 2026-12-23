# Ubuntu GNOME configuration components

[Back to the README](../README.md)

What each part of the installer changes, with its checks, limits and removal behavior. The [README](../README.md#gnome-kitty-and-tmux-components) lists every component ID.

## Overview

The settings below are applied after the base packages are installed.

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

## Repeat runs and the login keyring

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

## Bounded system logs (`log_retention`)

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

## Keyboard-free GNOME Shell restart (`gnome_shell_reload`)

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

## Idle display-off helpers (`idl` and `idlm`)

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

## Kitty Bash syntax highlighting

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
