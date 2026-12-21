#!/usr/bin/env bash
# keyring_helpers.sh — Step helpers for configure_passwordless_keyring in
# keyring.sh (SRP split of the oversized function). Sourced by the parent via
# the dirname of its BASH_SOURCE; it relies on the parent's helpers
# (_keyring_destroy_snapshot, _build_passwordless_keyring,
# _stage_passwordless_keyring, _install_keyring_activation) and on
# msg, log, need_cmd, run_as_target.

# _keyring_validate_request — Validate the CFG_PASSWORDLESS_KEYRING request.
# Parameters: requested_state - requested state value ("on"/"off"/other).
# Returns: 0 to proceed, 1 when off was handled (caller returns 0),
#   2 for an invalid value (caller returns 2).
_keyring_validate_request() {
  local requested_state="$1"
  case "$requested_state" in
    on)
      ;;
    off)
      msg "Keeping the login keyring password-protected (CFG_PASSWORDLESS_KEYRING=off)"
      log "info" "CFG_PASSWORDLESS_KEYRING requested state: off — skipping the prompt-free keyring migration"
      return 1
      ;;
    *)
      msg "Invalid CFG_PASSWORDLESS_KEYRING value '$requested_state' (expected on or off)"
      log "error" "Invalid CFG_PASSWORDLESS_KEYRING value: $requested_state"
      return 2
      ;;
  esac
  return 0
}

# _keyring_prepare_helper — Check systemctl, build and install the native
#   keyring-snapshot helper, and install the next-boot activation unit.
# Parameters: helper_name - nameref receiving the installed helper path.
# Returns: zero on success; the failing command's status otherwise.
_keyring_prepare_helper() {
  local helper_name="$1"
  local -n helper_ref="$helper_name"
  if ! need_cmd systemctl; then
    log "error" "Required command is unavailable: systemctl"
    return 1
  fi
  helper_ref="$(bash "$SCRIPT_DIR/scripts/build_lcs_tools.sh" --bin keyring-snapshot --print)" || return
  run_as_target install -D -m 0755 "$helper_ref" "$TARGET_HOME/.local/bin/keyring-snapshot" || return
  helper_ref="$TARGET_HOME/.local/bin/keyring-snapshot"
  _install_keyring_activation || return
}

# _keyring_active_marker_check — Handle the already-active prompt-free marker:
#   verify the running keyring, restarting the daemon once if needed.
# Parameters: helper - installed helper path; marker - state marker path;
#   keyring_dir - target keyring directory; status_name - nameref receiving the
#   failure status when returning 2.
# Returns: 0 when no active marker exists (proceed), 1 when the prompt-free
#   keyring is already configured (caller returns 0), 2 on failure with the
#   status stored in status_name (caller returns it).
_keyring_active_marker_check() {
  local helper="$1"
  local marker="$2"
  local keyring_dir="$3"
  local status_name="$4"
  local -n status_ref="$status_name"
  if run_as_target test -f "$marker" &&
     run_as_target test -f "$keyring_dir/login.keyring" &&
     [[ "$(run_as_target bash -c 'cat "$1" 2>/dev/null' bash "$keyring_dir/default")" == "login" ]]; then
    if run_as_target "$helper" check >/dev/null 2>&1; then
      msg "Prompt-free login keyring is already configured"
      return 1
    fi
    msg "Restarting GNOME Keyring daemon to apply prompt-free unlock"
    if ! run_as_target systemctl --user restart gnome-keyring-daemon.service; then
      status_ref=$?
      return 2
    fi
    if run_as_target "$helper" check >/dev/null 2>&1; then
      msg "Prompt-free login keyring is already configured"
      return 1
    fi
    log "error" "Existing Login keyring is still locked after applying the passwordless service override"
    status_ref=1
    return 2
  fi
  return 0
}

# _keyring_ensure_commands — Require the native migration commands.
# Parameters: none.
# Returns: 0 when gnome-keyring-daemon and dbus-run-session exist, 1 otherwise.
_keyring_ensure_commands() {
  local command
  for command in gnome-keyring-daemon dbus-run-session; do
    if ! need_cmd "$command"; then
      log "error" "Required command is unavailable: $command"
      return 1
    fi
  done
  return 0
}

# _keyring_export_unlocked_snapshot — Snapshot an already-unlocked encrypted
#   collection before testing the empty automatic-login password, destroying
#   the snapshot and dropping the migration directory on any failure.
# Parameters: helper - installed helper path; snapshot - export target path;
#   migration_dir - migration scratch directory.
# Returns: 0 when no unlocked collection exists or the export succeeded, 1 on
#   failure (after cleanup).
_keyring_export_unlocked_snapshot() {
  local helper="$1"
  local snapshot="$2"
  local migration_dir="$3"
  if run_as_target "$helper" check >/dev/null 2>&1; then
    # Preserve an already-unlocked encrypted collection before testing whether
    # the existing Login keyring also accepts the empty automatic-login password.
    if ! run_as_target "$helper" export "$snapshot"; then
      log "error" "Could not snapshot the unlocked Login keyring"
      _keyring_destroy_snapshot "$snapshot"
      run_as_target rm -rf "$migration_dir"
      return 1
    fi
    # The exported snapshot contains secret values: force mode 0600.
    if ! run_as_target chmod 0600 "$snapshot"; then
      log "error" "Could not restrict $snapshot to mode 0600"
      _keyring_destroy_snapshot "$snapshot"
      run_as_target rm -rf "$migration_dir"
      return 1
    fi
  fi
  return 0
}

# _keyring_apply_unlock_path — Restart GNOME Keyring with the prompt-free
#   unlock override and check the result; install the marker when the running
#   keyring already accepts the empty password.
# Parameters: helper - installed helper path; snapshot - export target path;
#   migration_dir - migration scratch directory; marker - state marker path.
# Returns: 0 to proceed with the migration, 3 when the prompt-free keyring is
#   already active (caller returns 0), 1 on failure (after cleanup).
_keyring_apply_unlock_path() {
  local helper="$1"
  local snapshot="$2"
  local migration_dir="$3"
  local marker="$4"
  msg "Applying the prompt-free keyring unlock path"
  if ! run_as_target systemctl --user restart gnome-keyring-daemon.service; then
    log "error" "Could not restart GNOME Keyring with the prompt-free unlock override"
    _keyring_destroy_snapshot "$snapshot"
    run_as_target rm -rf "$migration_dir"
    return 1
  fi
  if run_as_target "$helper" check >/dev/null 2>&1; then
    run_as_target install -D -m 0600 /dev/null "$marker"
    _keyring_destroy_snapshot "$snapshot"
    run_as_target rm -rf "$migration_dir"
    msg "Prompt-free login keyring is already configured"
    return 3
  fi
  if ! run_as_target test -f "$snapshot"; then
    log "error" "Login keyring is password-protected; unlock it once and rerun the passwordless_keyring component"
    _keyring_destroy_snapshot "$snapshot"
    run_as_target rm -rf "$migration_dir"
    return 1
  fi
  return 0
}

# _keyring_stage_replacement — Build the isolated empty-password replacement
#   from the snapshot, stage it for the next boot, and reinstall the
#   activation unit; destroys the snapshot and drops the pending and
#   migration directories on failure.
# Parameters: helper - installed helper path; snapshot - protected JSON
#   snapshot; staging_home - isolated staging home; pending_dir - pending
#   replacement directory; migration_dir - migration scratch directory.
# Returns: 0 on success, 1 on failure (after cleanup).
_keyring_stage_replacement() {
  local helper="$1"
  local snapshot="$2"
  local staging_home="$3"
  local pending_dir="$4"
  local migration_dir="$5"
  if ! _build_passwordless_keyring "$snapshot" "$staging_home" "$helper" ||
     ! _stage_passwordless_keyring "$staging_home" "$pending_dir" ||
     ! _install_keyring_activation; then
    log "error" "Could not stage the passwordless Login keyring"
    _keyring_destroy_snapshot "$snapshot"
    run_as_target rm -rf "$pending_dir" "$migration_dir"
    return 1
  fi
  return 0
}
