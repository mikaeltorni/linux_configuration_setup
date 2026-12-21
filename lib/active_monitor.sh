#!/usr/bin/env bash
# active_monitor.sh - install system-wide active-monitor placement + CLI helper.
#
# Sourced by install.sh after the shared component framework + install helpers
# are loaded (it relies on msg, run_as_target, is_root from
# installer_helpers.sh and log from logging.sh). Defines the configure function
# for the active_monitor_placement component.
#
# Two artifacts are deployed:
#   1. scripts/pin-window-to-active-monitor.sh → ~/.local/bin/ (CLI pin for
#      open-kitty-and-sort and other callers).
#   2. active-monitor-placement@local GNOME Shell extension →
#      ~/.local/share/gnome-shell/extensions/ (session-wide window-created
#      correction onto the pointer/active monitor when Mutter places a new
#      window on a crowded or other display).
#
# The extension is the system-wide fix; the helper remains for script callers.

ACTIVE_MONITOR_HELPER_NAME="pin-window-to-active-monitor.sh"
ACTIVE_MONITOR_HELPER_SRC="$SCRIPT_DIR/scripts/$ACTIVE_MONITOR_HELPER_NAME"
ACTIVE_MONITOR_EXT_UUID="active-monitor-placement@local"
ACTIVE_MONITOR_EXT_SRC="${CONFIG_DIR:-$SCRIPT_DIR/configs}/gnome-extensions/$ACTIVE_MONITOR_EXT_UUID"
ACTIVE_MONITOR_EXT_DST_REL=".local/share/gnome-shell/extensions/$ACTIVE_MONITOR_EXT_UUID"
ACTIVE_MONITOR_OWNER_INSTALLER="${CFG_ACTIVE_MONITOR_PLACEMENT_DIR:-${SCRIPT_DIR%/*}/linux_active_monitor_placement}/install.sh"

# Run the standalone owner's public installer for the same desktop target.
# Parameters: $@ - owner installer arguments. Returns: the owner's exit status.
_active_monitor_run_owner() {
  printf 'arguments=%s\n' "$*" >&2
  local status=0
  run_as_target env TARGET_HOME_OVERRIDE="$TARGET_HOME" \
    bash "$ACTIVE_MONITOR_OWNER_INSTALLER" "$@" || status=$?
  printf '%s\n' "$status" >&2
  return "$status"
}

# _active_monitor_strv_edit add|remove SCHEMA KEY VALUE — idempotently edit a
# gsettings string-array key (enabled-extensions). Isolated helper so this
# component does not depend on dash_to_panel's private d2p_strv_edit.
# Args: $1 op, $2 schema, $3 key, $4 value. Returns: 0 (set is best-effort).
_active_monitor_strv_edit() {
  if ! declare -F strv_edit >/dev/null 2>&1; then
    # shellcheck source=gsettings_helpers.sh
    source "$SCRIPT_DIR/lib/gsettings_helpers.sh"
  fi
  strv_edit "$@"
}

# due_write_disable_user_extensions — write
# `gsettings set org.gnome.shell disable-user-extensions false` for the target
# user, honoring the CFG_DISABLE_USER_EXTENSIONS installer env option: on (the
# default when unset) performs the write; off skips the write with a log line;
# any other value is rejected and nothing is written.
# Parameters: none.
# Returns: 0 when the write ran or was skipped; 2 when CFG_DISABLE_USER_EXTENSIONS
#   has an invalid value; otherwise the gsettings exit status.
due_write_disable_user_extensions() {
  local requested_state="${CFG_DISABLE_USER_EXTENSIONS:-on}"
  case "$requested_state" in
    on)
      run_as_target gsettings set org.gnome.shell disable-user-extensions false
      ;;
    off)
      log "info" "CFG_DISABLE_USER_EXTENSIONS=off: skipping org.gnome.shell disable-user-extensions=false write"
      msg "Keeping org.gnome.shell disable-user-extensions unchanged (CFG_DISABLE_USER_EXTENSIONS=off)"
      return 0
      ;;
    *)
      msg "Invalid CFG_DISABLE_USER_EXTENSIONS value '$requested_state' (expected on or off)"
      log "error" "Invalid CFG_DISABLE_USER_EXTENSIONS value: $requested_state"
      return 2
      ;;
  esac
}

# _active_monitor_deploy_helper — copy the pin-window CLI helper to ~/.local/bin.
# Returns: 0 on success; 1 when the source script is missing.
_active_monitor_deploy_helper() {
  local target="$TARGET_HOME/.local/bin/$ACTIVE_MONITOR_HELPER_NAME"
  if [ ! -f "$ACTIVE_MONITOR_HELPER_SRC" ]; then
    log "error" "pin-window-to-active-monitor source missing at $ACTIVE_MONITOR_HELPER_SRC"
    msg "pin-window-to-active-monitor helper source missing; skipping helper."
    return 1
  fi
  run_as_target install -d -m 0755 "$TARGET_HOME/.local/bin"
  if is_root; then
    install -D -m 0755 -o "$TARGET_USER" -g "$TARGET_USER" "$ACTIVE_MONITOR_HELPER_SRC" "$target"
  else
    install -D -m 0755 "$ACTIVE_MONITOR_HELPER_SRC" "$target"
  fi
  log "info" "installed pin-window-to-active-monitor helper to $target"
  msg "Installed pin-window-to-active-monitor helper to ~/.local/bin/"
  return 0
}

# _active_monitor_deploy_extension — copy and enable active-monitor-placement@local.
# Returns: 0 on success or clean skip when source is missing; 1 on hard fail;
#   2 when CFG_DISABLE_USER_EXTENSIONS has an invalid value.
_active_monitor_deploy_extension() {
  local ext_src="$ACTIVE_MONITOR_EXT_SRC"
  local ext_dst="$TARGET_HOME/$ACTIVE_MONITOR_EXT_DST_REL"
  local rc=0

  if [ ! -d "$ext_src" ]; then
    log "error" "active-monitor-placement extension source missing at $ext_src"
    msg "  active-monitor-placement source not found at $ext_src; skipping extension."
    return 1
  fi
  if [ ! -f "$ext_src/extension.js" ] || [ ! -f "$ext_src/placementPolicy.js" ] || [ ! -f "$ext_src/metadata.json" ]; then
    log "error" "active-monitor-placement extension incomplete under $ext_src"
    msg "  active-monitor-placement extension files incomplete; skipping."
    return 1
  fi

  msg "Deploying $ACTIVE_MONITOR_EXT_UUID GNOME Shell extension"
  run_as_target install -d -m 0755 "$(dirname "$ext_dst")" "$ext_dst"

  local f
  for f in "$ext_src"/*; do
    [ -f "$f" ] || continue
    log "debug" "active_monitor: deploying extension file $(basename "$f")"
    if is_root; then
      install -m 0644 -o "$TARGET_USER" -g "$TARGET_USER" "$f" "$ext_dst/$(basename "$f")"
    else
      install -m 0644 "$f" "$ext_dst/$(basename "$f")"
    fi
  done

  # Reconfigure must re-activate in-session. Dropping the UUID from
  # enabled-extensions unloads the old module; a short pause is required before
  # re-adding, otherwise Shell can leave the extension Enabled-but-INACTIVE.
  # Then call EnableExtension with a hard timeout (sync, bounded) so reconfigure
  # finishes ACTIVE without hanging the installer on a stuck session bus.
  log "info" "enabling user extensions and force-reactivating $ACTIVE_MONITOR_EXT_UUID"
  # Best-effort write as before, but an invalid CFG_DISABLE_USER_EXTENSIONS value
  # is rejected (return 2) instead of being silently ignored.
  due_write_disable_user_extensions 2>/dev/null || rc=$?
  if [ "$rc" -eq 2 ]; then
    log "error" "_active_monitor_deploy_extension: invalid CFG_DISABLE_USER_EXTENSIONS value '$CFG_DISABLE_USER_EXTENSIONS'"
    return 2
  fi
  _active_monitor_strv_edit remove org.gnome.shell enabled-extensions "$ACTIVE_MONITOR_EXT_UUID"
  _active_monitor_strv_edit remove org.gnome.shell disabled-extensions "$ACTIVE_MONITOR_EXT_UUID"
  sleep 0.5
  _active_monitor_strv_edit add org.gnome.shell enabled-extensions "$ACTIVE_MONITOR_EXT_UUID"
  if run_as_target timeout 5 gdbus call --session \
      --dest org.gnome.Shell.Extensions \
      --object-path /org/gnome/Shell/Extensions \
      --method org.gnome.Shell.Extensions.EnableExtension \
      "$ACTIVE_MONITOR_EXT_UUID" >/dev/null 2>&1; then
    log "info" "EnableExtension succeeded for $ACTIVE_MONITOR_EXT_UUID"
  else
    log "warn" "EnableExtension timed out or failed for $ACTIVE_MONITOR_EXT_UUID; trying gnome-extensions enable"
    run_as_target timeout 5 gnome-extensions enable "$ACTIVE_MONITOR_EXT_UUID" >/dev/null 2>&1 || true
  fi

  log "info" "deployed $ACTIVE_MONITOR_EXT_UUID to $ext_dst"
  msg "  Extension deployed to $ext_dst"
  msg "  NOTE: If the Shell does not load the new code in-session, log out and back in (installers never kill GNOME Shell)."
  return 0
}

# configure_active_monitor_placement - deploy the pin helper and the session-wide
# active-monitor-placement extension so ordinary launches land on the
# pointer/active monitor when the WM would otherwise pick a crowded other display.
# Parameters: none. Returns: the owner status, or zero if legacy deployment succeeds.
configure_active_monitor_placement() {
  printf 'parameters=none\n' >&2
  if [[ -f "$ACTIVE_MONITOR_OWNER_INSTALLER" ]]; then
    local status=0
    _active_monitor_run_owner --select active_monitor_placement || status=$?
    printf '%s\n' "$status" >&2
    return "$status"
  fi
  msg "Installing active-monitor placement (helper + session extension)"
  local helper_rc=0 ext_rc=0
  _active_monitor_deploy_helper || helper_rc=$?
  _active_monitor_deploy_extension || ext_rc=$?
  if [ "$helper_rc" -ne 0 ] && [ "$ext_rc" -ne 0 ]; then
    log "error" "active_monitor_placement: both helper and extension deploy failed"
    printf '1\n' >&2
    return 1
  fi
  if [ "$helper_rc" -ne 0 ]; then
    log "warn" "active_monitor_placement: helper deploy failed; extension path may still work"
  fi
  if [ "$ext_rc" -ne 0 ]; then
    log "warn" "active_monitor_placement: extension deploy failed; CLI pin helper still available"
  fi
  printf '0\n' >&2
  return 0
}
