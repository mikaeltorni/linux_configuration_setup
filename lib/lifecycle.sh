#!/usr/bin/env bash
source "$(dirname "${BASH_SOURCE[0]}")/desktop_tools.sh"
# lifecycle.sh - Detection and uninstall functions for linux_configuration_setup.
#
# detect_* report live desktop state for --detect; uninstall_* reverse a setting
# to its GNOME default (gsettings reset) or remove the file/extension the
# component installed. Components whose reversal is ambiguous or risky (the
# passwordless keyring re-encryption and the shared kitty.conf) deliberately
# ship no uninstall function here and fall back to the runtime's receipt-clear;
# detection still works via their receipt.
#
# All gsettings reads/writes go through run_as_target so they act on the target
# user's session whether the installer runs as that user or via sudo.

cfg_get() { run_as_target gsettings get "$1" "$2" 2>/dev/null; }
cfg_reset() { run_as_target gsettings reset "$1" "$2" 2>/dev/null || true; }

# --- Detection ---------------------------------------------------------------
detect_rtc() {
  local v; v="$(timedatectl show -p LocalRTC --value 2>/dev/null)"; [ "$v" = "yes" ]
}
detect_clock_calendar()    { [ "$(cfg_get org.gnome.desktop.interface clock-show-weekday)" = "true" ]; }

# Verify strict GNOME focus and the launcher when Kitty is installed.
# Parameters: none.
# Returns: zero when both checks pass, one otherwise.
detect_new_window_focus() {
  printf 'parameters=none\n' >&2
  local status=1
  if [[ "$(cfg_get org.gnome.desktop.wm.preferences focus-new-windows)" == "'strict'" ]] &&
      run_as_target bash "$SCRIPT_DIR/scripts/kitty_focus_install.sh" detect "$TARGET_HOME"; then
    status=0
  fi
  printf '%s\n' "$status" >&2
  return "$status"
}

# Detect whether only screenshot-done notifications are hidden: the
# screenshot-no-notification extension must be installed and enabled (all other
# banners stay visible because show-banners is left at its GNOME default).
# Parameters: none.
# Returns: 0 when the screenshot-no-notification extension is installed and enabled, 1 otherwise.
detect_hide_notification_banners() {
  printf 'parameters=none\n' >&2
  local status=1
  if detect_screenshot_no_notification_extension; then
    status=0
  fi
  printf '%s\n' "$status" >&2
  return "$status"
}
detect_disable_auto_lock() { [ "$(cfg_get org.gnome.desktop.screensaver lock-enabled)" = "false" ]; }
detect_session_restart() {
  local dest
  dest="$(session_restart_dropin_dest)"
  [ -f "$dest" ] && grep -qx 'InhibitDelayMaxSec=0' "$dest"
}
detect_passwordless_keyring() { [ -d "$TARGET_HOME/.local/state/linux-configuration-setup" ]; }
detect_dark_mode()         { [ "$(cfg_get org.gnome.desktop.interface color-scheme)" = "'prefer-dark'" ]; }
detect_mouse_accel()       { [ "$(cfg_get org.gnome.desktop.peripherals.mouse accel-profile)" = "'flat'" ]; }
detect_hide_hotplug_joysticks() { [ -f /etc/udev/rules.d/61-hide-crosswind-xorg.rules ] && [ -f /etc/X11/xorg.conf.d/91-ignore-hotplug-joysticks.conf ]; }
# Verify that the desktop still contains the pins selected by the installer.
# Parameters: none. Returns: zero when the configured pins are present.
detect_favorites() {
  printf 'parameters=none\n' >&2
  local live current expected status=1
  if [[ -f "$FAVORITES_STATE_FILE" ]] && live="$(cfg_get org.gnome.shell favorite-apps)"; then
    current="$(parse_gsettings_string_array "$live")"
    status=0
    while IFS= read -r expected; do
      if [[ -n "$expected" ]] && ! grep -Fxq -- "$expected" <<<"$current"; then
        status=1
        break
      fi
    done < "$FAVORITES_STATE_FILE"
  fi
  printf '%s\n' "$status" >&2
  return "$status"
}
detect_cursor_theme()      { local v; v="$(cfg_get org.gnome.desktop.interface cursor-theme)"; [ -n "$v" ] && [ "$v" != "'Adwaita'" ] && [ "$v" != "'Yaru'" ]; }
# Check the current X11 refresh rates or Wayland VRR setting.
# Parameters: none.
# Returns: zero when the selected display policy is in effect.
detect_display_refresh() {
  printf 'parameters=none\n' >&2
  local features plan status=1
  if features="$(cfg_get org.gnome.mutter experimental-features)"; then
    if [[ "$SESSION_TYPE" =~ ^(x11|xorg)$ ]]; then
      if [[ "$features" == '[]' || "$features" == '@as []' ]] &&
         plan="$(display_refresh_plan)" && [[ -n "$plan" ]] && ! grep -q $'\t1$' <<<"$plan"; then
        status=0
      fi
    elif parse_gsettings_string_array "$features" | grep -Fxq variable-refresh-rate; then
      status=0
    fi
  fi
  printf '%s\n' "$status" >&2
  return "$status"
}
detect_autostart_apps()    { [ -f "$TARGET_HOME/.local/bin/autostart_apps.sh" ]; }
detect_selected_app_autostart() { [ -f "$TARGET_HOME/.local/state/linux-configuration-setup/selected-app-autostart.list" ]; }
# Detect active-monitor placement using the available owner or legacy file checks.
# Parameters: none. Returns: zero if installed, one otherwise.
detect_active_monitor_placement() {
  printf 'parameters=none\n' >&2
  local result status=1
  if [[ -f "$ACTIVE_MONITOR_OWNER_INSTALLER" ]]; then
    result="$(_active_monitor_run_owner --detect)" &&
      grep -Fxq $'active_monitor_placement\tinstalled' <<< "$result" && status=0
  elif [[ -f "$TARGET_HOME/.local/bin/pin-window-to-active-monitor.sh" &&
          -f "$TARGET_HOME/.local/share/gnome-shell/extensions/active-monitor-placement@local/placementPolicy.js" ]]; then
    status=0
  fi
  printf '%s\n' "$status" >&2
  return "$status"
}
detect_uv_setup()          { [ -x "$TARGET_HOME/.local/bin/uv" ] && [ -f "$TARGET_HOME/.config/uv/uv.toml" ] && [ ! -e "$TARGET_HOME/.config/autostart/uv-python.desktop" ]; }
detect_tmux_defaults()     { [ -f "$TARGET_HOME/.tmux.conf" ]; }
# Detect the idl/idlm idle display-off helpers and watcher unit deployed to the
# target's home.
# Parameters: none. Returns: zero when all artifacts are present.
detect_idle_timeout() {
  [ -x "$TARGET_HOME/.local/bin/idl" ] &&
    [ -x "$TARGET_HOME/.local/bin/idlm" ] &&
    [ -f "$TARGET_HOME/.config/systemd/user/idlm-watcher.service" ]
}

# --- Uninstall ---------------------------------------------------------------
uninstall_rtc() {
  if [ "$(id -u)" -ne 0 ]; then msg "SKIP (requires sudo): timedatectl set-local-rtc 0"; return 0; fi
  msg "Restoring UTC hardware clock"; timedatectl set-local-rtc 0 2>/dev/null || true
}
uninstall_clock_calendar() {
  msg "Resetting clock/calendar display"
  cfg_reset org.gnome.desktop.interface clock-show-weekday
  cfg_reset org.gnome.desktop.interface clock-show-date
}

# Restore the previous Kitty launcher and GNOME window focus default.
# Parameters: none.
# Returns: zero on success or the failed restoration status.
uninstall_new_window_focus() {
  printf 'parameters=none\n' >&2
  local status=0
  run_as_target bash "$SCRIPT_DIR/scripts/kitty_focus_install.sh" remove "$TARGET_HOME" &&
    run_as_target gsettings reset org.gnome.desktop.wm.preferences focus-new-windows || status=$?
  printf '%s\n' "$status" >&2
  return "$status"
}

# Restore stock notifications: remove the screenshot-no-notification extension
# and reset the notification banner key to its GNOME default, so every banner
# (including the screenshot-done one) shows again.
# Parameters: none.
# Returns: 0.
uninstall_hide_notification_banners() {
  printf 'parameters=none\n' >&2
  msg "Restoring stock notifications (banners and screenshot notification)"
  uninstall_screenshot_no_notification_extension
  local status=$?
  cfg_reset org.gnome.desktop.notifications show-banners
  printf '%s\n' "$status" >&2
  return "$status"
}
uninstall_disable_auto_lock() {
  msg "Re-enabling screen auto-lock defaults"
  cfg_reset org.gnome.desktop.session idle-delay
  cfg_reset org.gnome.desktop.screensaver lock-enabled
  cfg_reset org.gnome.desktop.screensaver idle-activation-enabled
}
uninstall_session_restart() {
  msg "Restoring logind's default restart delay"
  local dest
  dest="$(session_restart_dropin_dest)"
  if ! is_root; then
    note_sudo_required "rm -f $dest && systemctl reload systemd-logind"
    log "info" "uninstall_session_restart: deferred removal of $dest"
    return 0
  fi
  rm -f "$dest"
  log "info" "uninstall_session_restart: removed $dest"
  session_restart_reload_logind
}
uninstall_dark_mode() {
  msg "Resetting color scheme and themes to default"
  cfg_reset org.gnome.desktop.interface color-scheme
  cfg_reset org.gnome.desktop.interface gtk-theme
  cfg_reset org.gnome.desktop.interface icon-theme
}
uninstall_mouse_accel() {
  msg "Restoring default mouse acceleration"
  cfg_reset org.gnome.desktop.peripherals.mouse accel-profile
  cfg_reset org.gnome.desktop.peripherals.mouse speed
  cfg_reset org.gnome.desktop.peripherals.touchpad accel-profile
  cfg_reset org.gnome.desktop.peripherals.touchpad speed
}
uninstall_hide_hotplug_joysticks() {
  msg "Removing Xorg/udev ignore rules for hotplug joysticks"
  if is_root; then
    rm -f /etc/udev/rules.d/61-hide-crosswind-xorg.rules \
      /etc/X11/xorg.conf.d/91-ignore-hotplug-joysticks.conf
    udevadm control --reload-rules 2>/dev/null || true
  else
    note_sudo_required "rm -f /etc/udev/rules.d/61-hide-crosswind-xorg.rules /etc/X11/xorg.conf.d/91-ignore-hotplug-joysticks.conf"
  fi
}
# Restore the desktop defaults and remove the recorded installer pins.
# Parameters: none. Returns: status of resetting the live setting and removing the record.
uninstall_favorites() {
  printf 'parameters=none\n' >&2
  local status=0
  msg "Resetting dock favorites"
  run_as_target gsettings reset org.gnome.shell favorite-apps &&
    run_as_target rm -f -- "$FAVORITES_STATE_FILE" || status=$?
  printf '%s\n' "$status" >&2
  return "$status"
}
uninstall_cursor_theme()   { msg "Resetting cursor theme"; cfg_reset org.gnome.desktop.interface cursor-theme; }
uninstall_display_refresh(){ msg "Resetting display experimental features"; cfg_reset org.gnome.mutter experimental-features; }
uninstall_autostart_apps() { msg "Removing autostart apps helper"; run_as_target rm -f "$TARGET_HOME/.local/bin/autostart_apps.sh"; }
uninstall_selected_app_autostart() {
  local state_file="$TARGET_HOME/.local/state/linux-configuration-setup/selected-app-autostart.list"
  local basename
  msg "Removing selected application startup entries"
  if [ -f "$state_file" ]; then
    while IFS= read -r basename; do
      [[ "$basename" == *.desktop && "$basename" != */* ]] || continue
      run_as_target rm -f "$TARGET_HOME/.config/autostart/$basename"
    done <"$state_file"
  fi
  run_as_target rm -f "$state_file" "$state_file.pending"
  log "info" "Removed tracked selected application startup entries"
}
# Compatibility no-op: old receipts must never remove another owner's files.
uninstall_app_rules() {
  msg "App rules are owned by linux_workspaces_setup; keeping installed files unchanged."
}
# Remove active-monitor placement through the owner when its checkout is available.
# Parameters: none. Returns: the invoked removal operation's status.
uninstall_active_monitor_placement() {
  printf 'parameters=none\n' >&2
  local status=0
  if [[ -f "$ACTIVE_MONITOR_OWNER_INSTALLER" ]]; then
    _active_monitor_run_owner --uninstall active_monitor_placement || status=$?
    printf '%s\n' "$status" >&2
    return "$status"
  fi
  msg "Removing active-monitor placement helper and extension"
  run_as_target rm -f "$TARGET_HOME/.local/bin/pin-window-to-active-monitor.sh"
  run_as_target gnome-extensions disable active-monitor-placement@local 2>/dev/null || true
  run_as_target rm -rf "$TARGET_HOME/.local/share/gnome-shell/extensions/active-monitor-placement@local"
  # Drop from enabled-extensions when gsettings is available (best-effort).
  if ! declare -F strv_edit >/dev/null 2>&1; then
    # shellcheck source=gsettings_helpers.sh
    source "$SCRIPT_DIR/lib/gsettings_helpers.sh"
  fi
  strv_edit remove org.gnome.shell enabled-extensions active-monitor-placement@local || status=$?
  printf '%s\n' "$status" >&2
  return "$status"
}
uninstall_uv_setup()       { msg "Removing UV configuration"; run_as_target rm -f "$TARGET_HOME/.config/autostart/uv-python.desktop" "$TARGET_HOME/.config/uv/uv.toml"; }
uninstall_tmux_defaults()  { msg "Removing tmux defaults"; run_as_target rm -f "$TARGET_HOME/.tmux.conf"; }
# Remove the idl/idlm helpers, the watcher service and its state file, and
# reset the idle-delay they managed back to the GNOME default.
# Parameters: none. Returns: 0 (removal and reset are best-effort).
uninstall_idle_timeout() {
  printf 'parameters=none\n' >&2
  msg "Removing idl/idlm helpers, watcher service, and resetting idle display-off delay"
  run_as_target systemctl --user disable --now idlm-watcher.service >/dev/null 2>&1 || true
  run_as_target rm -f \
    "$TARGET_HOME/.local/bin/idl" \
    "$TARGET_HOME/.local/bin/idlm" \
    "$TARGET_HOME/.local/libexec/linux-configuration-setup/idl-common.sh" \
    "$TARGET_HOME/.local/libexec/linux-configuration-setup/idlm-watcher" \
    "$TARGET_HOME/.config/systemd/user/idlm-watcher.service" \
    "$TARGET_HOME/.config/linux-configuration-setup/idle-timeout.env"
  run_as_target systemctl --user daemon-reload || true
  cfg_reset org.gnome.desktop.session idle-delay
  printf '0\n' >&2
  return 0
}

# uninstall_terminal_theme — Reset every key configure_terminal_dark_theme set.
#   Each terminal is reset back to its own schema default (never to a second
#   hardcoded theme), so the desktop decides the colors again. Keys and
#   profiles that do not exist on this machine are skipped, exactly as the
#   configure step skips them.
#   Args: none. Returns: 0.
uninstall_terminal_theme() {
  msg "Resetting terminal theme to the desktop defaults"
  cfg_reset org.gnome.Console theme
  cfg_reset org.gnome.Ptyxis interface-style

  local ptyxis_profile="" profile_id="" schema=""
  if gsettings_key_exists org.gnome.Ptyxis default-profile-uuid; then
    ptyxis_profile="$(user_gsettings get org.gnome.Ptyxis default-profile-uuid 2>/dev/null || true)"
  fi
  ptyxis_profile="${ptyxis_profile//\'/}"
  if [ -n "$ptyxis_profile" ]; then
    for schema in "org.gnome.Ptyxis.Profile:/org/gnome/ptyxis/profiles/${ptyxis_profile}/" \
                  "org.gnome.Ptyxis.Profile:/org/gnome/Ptyxis/Profiles/${ptyxis_profile}/"; do
      cfg_reset "$schema" bold-is-bright
      cfg_reset "$schema" palette
    done
  fi

  if gsettings_key_exists org.gnome.Terminal.ProfilesList default; then
    profile_id="$(user_gsettings get org.gnome.Terminal.ProfilesList default 2>/dev/null || true)"
  fi
  profile_id="${profile_id//\'/}"
  if [ -n "$profile_id" ]; then
    schema="org.gnome.Terminal.Legacy.Profile:/org/gnome/terminal/legacy/profiles:/:${profile_id}/"
    cfg_reset "$schema" use-theme-colors
    cfg_reset "$schema" background-color
    cfg_reset "$schema" foreground-color
    cfg_reset "$schema" bold-color-same-as-fg
  fi
}

# kitty_managed_keys — Print the kitty.conf settings this repo manages.
#   One key per line; used by both the detector and the uninstall step so the
#   two can never drift from configure_kitty_defaults.
#   Args: none. Returns: 0.
kitty_managed_keys() {
  printf '%s\n' confirm_os_window_close "map ctrl+backspace" wayland_titlebar_color
}

# detect_kitty_defaults — True when every managed kitty.conf setting is present.
#   Args: none. Returns: 0 when all managed keys are set, 1 otherwise.
detect_kitty_defaults() {
  local conf="$TARGET_HOME/.config/kitty/kitty.conf" key
  [ -f "$conf" ] || return 1
  while read -r key; do
    grep -q "^${key}" "$conf" || return 1
  done < <(kitty_managed_keys)
  return 0
}

# uninstall_kitty_defaults — Drop the managed settings from kitty.conf.
#   Only the lines this repo writes (and the comment line each one is preceded
#   by) are removed; every other customization in the user's kitty.conf is kept,
#   and the file itself is never deleted.
#   Args: none. Returns: 0.
# Parameters: none; TARGET_HOME identifies the user config.
# Returns: native operation status or zero when absent.
uninstall_kitty_defaults() {
  local conf="$TARGET_HOME/.config/kitty/kitty.conf"
  msg "Removing managed Kitty defaults from kitty.conf"
  run_as_target test -f "$conf" || return 0
  run_as_target "$(lcs_desktop_tools_program)" kitty-defaults-remove "$conf"
}
