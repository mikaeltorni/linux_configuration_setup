#!/usr/bin/env bash
# system_config.sh — System-level configuration helpers (RTC, dark mode, mouse accel, etc.)
#
# Components:
#   - configure_rtc(): Set RTC to local time via timedatectl.
#   - configure_clock_calendar(): Enable weekday + week numbers in GNOME clock/calendar.
#   - configure_new_window_focus(): Keep keyboard focus when new windows open.
#   - configure_disable_auto_lock(): Disable screen auto-lock (idle-delay=0, lock-enabled=false);
#     skippable with CFG_DISABLE_AUTO_LOCK=off.
#   - configure_session_restart(): Start Restart/Power Off immediately instead of
#     returning to the login screen.
#   - configure_dark_mode(): Configure the desktop color scheme (dark/light) and GTK/icon/user themes.
#   - disable_mouse_acceleration(): Set flat mouse/touchpad acceleration + X11 libinput fallback.
#   - configure_hide_hotplug_joysticks(): Hide Crosswind/test uinput from Xorg.
#
# Sourced after lib/helpers.sh and lib/gsettings_helpers.sh.
# Depends on: msg, run_as_target, user_gsettings

# ── RTC configuration ────────────────────────────────────────────────────────

# configure_rtc — Set the hardware clock to local time (dual-boot clock fix).
#   Args: none.
#   Returns: 0 when RTC is already local, the step is skipped (non-root), or
#     timedatectl succeeds; non-zero if timedatectl fails while running as root.
configure_rtc() {
  msg "Setting RTC to local time"
  if [ "$(timedatectl show --property=LocalRTC --value 2>/dev/null)" = "yes" ]; then
    msg "RTC already set to local time"
    return 0
  fi
  if ! is_root; then
    note_sudo_required "timedatectl set-local-rtc 1 --adjust-system-clock"
    return 0
  fi
  timedatectl set-local-rtc 1 --adjust-system-clock
}

# ── Clock & calendar configuration ───────────────────────────────────────────

# configure_clock_calendar — Enable weekday + week numbers in GNOME clock/calendar.
#   Args: none. Returns: 0 (best-effort; only sets keys the schema defines).
configure_clock_calendar() {
  msg "Enabling weekday + week numbers in GNOME clock/calendar"
  user_gsettings_set_if_key_exists org.gnome.desktop.interface clock-show-weekday true
  user_gsettings_set_if_key_exists org.gnome.desktop.calendar show-weekdate true
}

# Prevent first-map focus and Kitty’s additional activation request.
# Parameters: none.
# Returns: zero if the target desktop and optional Kitty launcher are configured.
configure_new_window_focus() {
  printf 'parameters=none\n' >&2
  local status=0
  run_as_target gsettings set org.gnome.desktop.wm.preferences focus-new-windows strict &&
    run_as_target bash "$SCRIPT_DIR/scripts/kitty_focus_install.sh" install "$TARGET_HOME" &&
    detect_new_window_focus || status=$?
  printf '%s\n' "$status" >&2
  return "$status"
}

# ── Notification banners configuration ───────────────────────────────────────

# configure_hide_notification_banners — Hide only the screenshot-done
#   notification while keeping every other notification banner (USB
#   safe-to-remove, apps, system) visible. Runs as the default-on
#   `hide_notification_banners` component and can be skipped explicitly with
#   CFG_HIDE_NOTIFICATION_BANNERS=off (default on; any other value is rejected
#   with status 2 and changes nothing). When on, it resets
#   org.gnome.desktop.notifications show-banners to the GNOME default —
#   undoing the old global Do-Not-Disturb write — and installs the
#   screenshot-no-notification@local GNOME Shell extension, which withdraws
#   only the "Screenshot captured" banner on the screenshot-taken signal.
# Parameters: none.
# Returns: 0 when applied or explicitly skipped, 2 on an invalid option value.
configure_hide_notification_banners() {
  printf 'parameters=none\n' >&2
  local requested_state="${CFG_HIDE_NOTIFICATION_BANNERS:-on}"
  case "$requested_state" in
    on)
      ;;
    off)
      msg "Keeping stock notifications (CFG_HIDE_NOTIFICATION_BANNERS=off)"
      log "info" "CFG_HIDE_NOTIFICATION_BANNERS requested state: off — leaving notification banner key and screenshot extension untouched"
      printf '0\n' >&2
      return 0
      ;;
    *)
      msg "Invalid CFG_HIDE_NOTIFICATION_BANNERS value '$requested_state' (expected on or off)"
      log "error" "Invalid CFG_HIDE_NOTIFICATION_BANNERS value: $requested_state"
      printf '2\n' >&2
      return 2
      ;;
  esac
  msg "Showing all notification banners; hiding only the screenshot-done notification"
  if gsettings_key_exists org.gnome.desktop.notifications show-banners; then
    user_gsettings reset org.gnome.desktop.notifications show-banners || true
  fi
  install_screenshot_no_notification_extension
  local status=$?
  printf '%s\n' "$status" >&2
  return "$status"
}

# ── Screen lock configuration ────────────────────────────────────────────────

# configure_disable_auto_lock — Disable screen auto-lock and idle activation.
#   This is a security-weakening option: it runs as the default-on
#   `disable_auto_lock` installer component and can be skipped explicitly with
#   CFG_DISABLE_AUTO_LOCK=off (default on; any other value is rejected and changes
#   nothing). Skipping keeps GNOME's stock lock/idle behavior.
#   Args: none. Returns: 0 when applied or explicitly skipped, 2 on an invalid
#     CFG_DISABLE_AUTO_LOCK value (each gsettings write is best-effort).
configure_disable_auto_lock() {
  local requested_state="${CFG_DISABLE_AUTO_LOCK:-on}"
  case "$requested_state" in
    on)
      ;;
    off)
      msg "Keeping screen auto-lock enabled (CFG_DISABLE_AUTO_LOCK=off)"
      log "info" "CFG_DISABLE_AUTO_LOCK requested state: off — leaving lock/idle keys untouched"
      return 0
      ;;
    *)
      msg "Invalid CFG_DISABLE_AUTO_LOCK value '$requested_state' (expected on or off)"
      log "error" "Invalid CFG_DISABLE_AUTO_LOCK value: $requested_state"
      return 2
      ;;
  esac
  msg "Disabling screen auto-lock"
  user_gsettings set org.gnome.desktop.session idle-delay 0 || true
  user_gsettings set org.gnome.desktop.screensaver lock-enabled false || true
  user_gsettings set org.gnome.desktop.screensaver idle-activation-enabled false || true
}

# ── Restart / power off ──────────────────────────────────────────────────────

# Drop-in that clears logind's inhibitor delay. unattended-upgrades ships 30s
# under /usr/lib; this /etc drop-in wins and makes Restart start reboot.target
# before GNOME can end the session and show the login screen.
SESSION_RESTART_DROPIN_NAME="50-immediate-session-restart.conf"
_SESSION_RESTART_CONFIG_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../configs" && pwd)"

# session_restart_dropin_dest — Absolute path of the installed logind drop-in.
#   CFG_SESSION_RESTART_DROPIN_DEST overrides it in tests. Args: none.
#   Returns: 0 and prints the path.
session_restart_dropin_dest() {
  printf '%s\n' "${CFG_SESSION_RESTART_DROPIN_DEST:-/etc/systemd/logind.conf.d/$SESSION_RESTART_DROPIN_NAME}"
}

# session_restart_asset — Shipped logind drop-in inside this checkout.
#   Args: none. Returns: 0 and prints the path.
session_restart_asset() {
  printf '%s\n' "${CONFIG_DIR:-$_SESSION_RESTART_CONFIG_DIR}/logind/$SESSION_RESTART_DROPIN_NAME"
}

# session_restart_reload_logind — Ask logind to reread logind.conf without
#   restarting the daemon (a restart would drop the desktop session).
#   Args: none. Returns: systemctl's status.
session_restart_reload_logind() {
  log "info" "session_restart_reload_logind: reloading systemd-logind"
  systemctl reload systemd-logind
}

# configure_session_restart — Install the immediate-restart logind drop-in.
#   A non-root run records the install and reload for later sudo. An unchanged
#   drop-in is left in place so repeated installs do not reload logind.
#   Args: none. Returns: 0 when installed, already present, or deferred;
#   non-zero when the root install or reload fails.
configure_session_restart() {
  msg "Making Restart and Power Off start immediately"
  log "info" "configure_session_restart: clearing logind inhibit delay so Restart does not return to the login screen"
  local src dest
  src="$(session_restart_asset)"
  dest="$(session_restart_dropin_dest)"
  if [[ ! -f "$src" ]]; then
    log "warn" "configure_session_restart: missing $src"
    return 0
  fi
  if [[ -f "$dest" ]] && cmp -s "$src" "$dest"; then
    log "info" "configure_session_restart: $dest already installed"
    return 0
  fi
  if ! is_root; then
    note_sudo_required "install -D -m 0644 $src $dest && systemctl reload systemd-logind"
    return 0
  fi
  install -d -m 0755 "$(dirname "$dest")"
  install -m 0644 "$src" "$dest"
  log "info" "configure_session_restart: installed $dest"
  session_restart_reload_logind
}

# ── Dark mode configuration ──────────────────────────────────────────────────

# configure_dark_mode — Configure the desktop color scheme and themes.
#   Customizable: CFG_DESKTOP_COLOR_SCHEME (or an interactive entry) chooses
#   "dark" (default) or "light"; CFG_DESKTOP_GTK_THEME / CFG_DESKTOP_ICON_THEME are
#   optional env-only overrides of the GTK and icon theme names. Sets the GNOME
#   color-scheme, GTK theme, icon theme, and the user-theme extension to match.
#   Args: none. Returns: 0 (each gsettings write is best-effort).
configure_dark_mode() {
  msg "Configuring desktop color scheme and themes"

  local mode
  mode="$(resolve_user_value CFG_DESKTOP_COLOR_SCHEME \
    "  Color scheme (dark/light): " "dark")"
  mode="$(printf '%s' "$mode" | tr '[:upper:]' '[:lower:]')"

  local color_scheme gtk_theme icon_theme="Yaru"
  if [ "$mode" = "light" ]; then
    color_scheme="prefer-light"
    gtk_theme="Adwaita"
    [ -d /usr/share/themes/Yaru ] && gtk_theme="Yaru"
  else
    mode="dark"
    color_scheme="prefer-dark"
    gtk_theme="Adwaita-dark"
    [ -d /usr/share/themes/Yaru-dark ] && gtk_theme="Yaru-dark"
  fi

  # Optional explicit theme overrides (env-only; no extra prompts).
  gtk_theme="${CFG_DESKTOP_GTK_THEME:-$gtk_theme}"
  icon_theme="${CFG_DESKTOP_ICON_THEME:-$icon_theme}"

  msg "  Applying $mode color scheme (GTK: $gtk_theme, icons: $icon_theme)"
  user_gsettings set org.gnome.desktop.interface color-scheme "'$color_scheme'" || true
  user_gsettings set org.gnome.desktop.interface gtk-theme "'$gtk_theme'" || true
  user_gsettings set org.gnome.desktop.interface icon-theme "'$icon_theme'" || true

  if gsettings list-schemas 2>/dev/null | grep -q 'org.gnome.shell.extensions.user-theme'; then
    user_gsettings set org.gnome.shell.extensions.user-theme name "'$gtk_theme'" || true
  fi
}

# ── Mouse acceleration configuration ─────────────────────────────────────────

# disable_mouse_acceleration — Set flat mouse/touchpad acceleration profile.
#   Configures GNOME settings for both Wayland and Xorg, plus an X11 libinput fallback.
#   Args: none.
#   Returns: 0 when settings are applied, the X11 config already exists, or the
#     root-only file write is deferred (non-root); non-zero if writing the
#     /etc/X11 config fails while running as root.
disable_mouse_acceleration() {
  msg "Disabling mouse acceleration (flat profile)"

  # GNOME settings (Wayland + Xorg)
  user_gsettings set org.gnome.desktop.peripherals.mouse accel-profile "'flat'" || true
  user_gsettings set org.gnome.desktop.peripherals.mouse speed 0.0 || true
  user_gsettings set org.gnome.desktop.peripherals.touchpad accel-profile "'flat'" || true
  user_gsettings set org.gnome.desktop.peripherals.touchpad speed 0.0 || true

  # X11 fallback to enforce libinput flat profile
  if [ -d /etc/X11 ]; then
    if [ -f /etc/X11/xorg.conf.d/90-libinput-no-accel.conf ]; then
      return 0
    fi
    if ! is_root; then
      note_sudo_required "write /etc/X11/xorg.conf.d/90-libinput-no-accel.conf (libinput flat profile)"
      return 0
    fi
    install -d -m 0755 /etc/X11/xorg.conf.d
    cat >/etc/X11/xorg.conf.d/90-libinput-no-accel.conf <<'EOF'
Section "InputClass"
  Identifier "Disable libinput mouse acceleration"
  MatchIsPointer "yes"
  MatchDriver "libinput"
  Option "AccelProfile" "flat"
  Option "AccelSpeed" "0"
EndSection
EOF
  fi
}

# configure_hide_hotplug_joysticks — Stop Xorg from seeing the MFG Crosswind
#   event node (and test uinput injectors). The Crosswind re-enumerates every
#   ~2 minutes through a HID bootloader; each Xorg udev add starts mutter's
#   NVIDIA RandR hardware-probe loop (~16 Hz) and drops mouse events. Games
#   still use /dev/input/js*.
#   Args: none. Returns: 0 (root writes files; non-root records sudo steps).
configure_hide_hotplug_joysticks() {
  msg "Hiding hotplug joysticks from Xorg (Crosswind udev storm)"
  log "info" "configure_hide_hotplug_joysticks: installing udev and xorg ignore rules"
  local udev_src="$CONFIG_DIR/udev/61-hide-crosswind-xorg.rules"
  local xorg_src="$CONFIG_DIR/xorg/91-ignore-hotplug-joysticks.conf"
  if [ ! -f "$udev_src" ] || [ ! -f "$xorg_src" ]; then
    log "warn" "configure_hide_hotplug_joysticks: missing $udev_src or $xorg_src"
    return 0
  fi
  if ! is_root; then
    note_sudo_required "install $udev_src /etc/udev/rules.d/61-hide-crosswind-xorg.rules && install $xorg_src /etc/X11/xorg.conf.d/91-ignore-hotplug-joysticks.conf && udevadm control --reload-rules"
    return 0
  fi
  install -d -m 0755 /etc/udev/rules.d /etc/X11/xorg.conf.d
  install -m 0644 "$udev_src" /etc/udev/rules.d/61-hide-crosswind-xorg.rules
  install -m 0644 "$xorg_src" /etc/X11/xorg.conf.d/91-ignore-hotplug-joysticks.conf
  udevadm control --reload-rules 2>/dev/null || true
}

# ── Tmux configuration ───────────────────────────────────────────────────────

# configure_tmux_defaults — Install .tmux.conf from CONFIG_DIR for the target user.
#   Args: none. Returns: 0 (logs a warning and skips if the source is missing).
configure_tmux_defaults() {
  msg "Configuring tmux defaults for $TARGET_USER"

  local tmux_conf_src="$CONFIG_DIR/tmux/.tmux.conf"
  if [ -f "$tmux_conf_src" ]; then
    run_as_target cp -f "$tmux_conf_src" "$TARGET_HOME/.tmux.conf"
    msg "Tmux config installed from $tmux_conf_src"
  else
    log "warn" ".tmux.conf not found at $tmux_conf_src — skipping tmux configuration"
  fi
}
