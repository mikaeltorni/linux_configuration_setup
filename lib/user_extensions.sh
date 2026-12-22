#!/usr/bin/env bash
# user_extensions.sh — Shared policy for GNOME Shell's global extension switch.
#
# Sourced by the components that install a Shell extension. Callers provide
# run_as_target, msg and log.

# due_write_disable_user_extensions — write
#   `gsettings set org.gnome.shell disable-user-extensions false` for the target
#   user, honoring the CFG_DISABLE_USER_EXTENSIONS installer env option: on (the
#   default when unset) performs the write; off skips the write with a log line;
#   any other value is rejected and nothing is written.
# Parameters: none.
# Returns: 0 when the write ran or was skipped, 2 when CFG_DISABLE_USER_EXTENSIONS
#   has an invalid value; otherwise the gsettings exit status.
due_write_disable_user_extensions() {
  printf 'parameters=none\n' >&2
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
