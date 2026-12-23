# Troubleshooting the Ubuntu GNOME desktop installer

[Back to the README](../README.md)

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
