#!/usr/bin/env bash
# Configure GNOME Keyring for prompt-free automatic-login sessions.
#
# The oversized configure_passwordless_keyring steps live in the focused
# sibling module keyring_helpers.sh, sourced here via this file's directory.

# shellcheck source=keyring_helpers.sh
source "$(dirname "${BASH_SOURCE[0]}")/keyring_helpers.sh"

# _keyring_destroy_snapshot — securely delete an exported snapshot file.
#   Uses shred -u when available (overwrites the bytes first) and falls back
#   to rm -f. Never prints or logs the file's contents.
# Parameters: snapshot - path to the exported JSON snapshot (may be empty).
# Returns: 0 (a missing file is not an error).
_keyring_destroy_snapshot() {
  local snapshot="${1:-}"
  printf 'snapshot=%s\n' "${snapshot:-<none>}" >&2
  [ -n "$snapshot" ] || return 0
  if run_as_target test -e "$snapshot"; then
    if run_as_target command -v shred >/dev/null 2>&1; then
      run_as_target shred -u -- "$snapshot" || run_as_target rm -f -- "$snapshot" || true
    else
      run_as_target rm -f -- "$snapshot" || true
    fi
  fi
  printf '0\n' >&2
  return 0
}

# _build_passwordless_keyring — Restore items into an isolated empty-password keyring.
#   The exported snapshot is destroyed (shred -u when available, else rm -f)
#   immediately after the import, before the verification check runs.
# Parameters: snapshot - protected JSON; staging_home - isolated home; helper - native command.
# Returns: isolated restore/check status without touching the running keyring.
_build_passwordless_keyring() {
  local snapshot="$1" staging_home="$2" helper="$3"

  run_as_target install -d -m 0700 "$staging_home" "$staging_home/runtime" || return
  run_as_target env HOME="$staging_home" \
    XDG_CONFIG_HOME="$staging_home/.config" \
    XDG_DATA_HOME="$staging_home/.local/share" \
    XDG_RUNTIME_DIR="$staging_home/runtime" \
    GNOME_KEYRING_CONTROL="$staging_home/runtime/keyring" \
    dbus-run-session -- bash -euo pipefail -c '
      umask 077
      install -d -m 0700 "$XDG_RUNTIME_DIR"
      printf "\n" | gnome-keyring-daemon --login >/dev/null
      gnome-keyring-daemon --start --components=secrets >/dev/null
      "$1" import "$2"
      if command -v shred >/dev/null 2>&1; then shred -u -- "$2" || rm -f -- "$2"; else rm -f -- "$2"; fi
      "$1" check
    ' bash "$helper" "$snapshot"
}

# _install_keyring_activation — Install and enable the next-boot activation unit.
_install_keyring_activation() {
  local activator="$SCRIPT_DIR/scripts/activate_passwordless_keyring.sh"
  local logging_lib="$SCRIPT_DIR/lib/logging.sh"
  local unit="$SCRIPT_DIR/configs/systemd/passwordless-keyring-activation.service"
  local unlock_dropin="$SCRIPT_DIR/configs/systemd/gnome-keyring-daemon.service.d/passwordless-login-unlock.conf"
  local libexec_dir="$TARGET_HOME/.local/libexec/linux-configuration-setup"
  local unit_dir="$TARGET_HOME/.config/systemd/user"
  local keyring_dropin_dir="$unit_dir/gnome-keyring-daemon.service.d"

  run_as_target install -d -m 0700 "$libexec_dir" || return
  run_as_target install -d -m 0755 "$unit_dir" || return
  run_as_target install -d -m 0755 "$keyring_dropin_dir" || return
  run_as_target install -m 0700 "$activator" \
    "$libexec_dir/activate-passwordless-keyring" || return
  run_as_target install -m 0644 "$logging_lib" \
    "$libexec_dir/logging.sh" || return
  run_as_target install -m 0644 "$unit" \
    "$unit_dir/passwordless-keyring-activation.service" || return
  run_as_target install -m 0644 "$unlock_dropin" \
    "$keyring_dropin_dir/passwordless-login-unlock.conf" || return
  run_as_target systemctl --user daemon-reload || return
  run_as_target systemctl --user enable passwordless-keyring-activation.service \
    >/dev/null || return
}

# _stage_passwordless_keyring — Store verified replacement files without
# touching files currently owned by the live keyring daemon.
_stage_passwordless_keyring() {
  local staging_home="$1" pending_dir="$2"
  local staged_keyrings="$staging_home/.local/share/keyrings"

  run_as_target bash -euo pipefail -c '
    shopt -s nullglob
    staged=("$1"/*.keyring "$1"/default)
    ((${#staged[@]} > 0))
    [[ "$(cat "$1/default")" == login ]]
    rm -rf "$2"
    install -d -m 0700 "$2"
    install -m 0600 "${staged[@]}" "$2"/
    touch "$2/ready"
    chmod 0600 "$2/ready"
  ' bash "$staged_keyrings" "$pending_dir"
}

# configure_passwordless_keyring — Keep Secret Service but remove unlock
# prompts. The replacement is staged while the desktop is running and activated
# before gnome-keyring-daemon starts on the next boot. This is a
# security-weakening option: it runs as the default-on `passwordless_keyring`
# installer component and can be skipped explicitly with
# CFG_PASSWORDLESS_KEYRING=off (default on; any other value is rejected and changes
# nothing), which leaves the login keyring password-protected.
# Parameters: none; installer globals identify target home and runtime.
# Returns: migration/staging status; no secret content is printed.
configure_passwordless_keyring() {
  local helper
  local requested_state="${CFG_PASSWORDLESS_KEYRING:-on}"
  local rc=0
  _keyring_validate_request "$requested_state" || rc=$?
  case "$rc" in
    0) ;;
    1) return 0 ;;
    *) return 2 ;;
  esac
  local state_dir="$TARGET_HOME/.local/state/linux-configuration-setup"
  local marker="$state_dir/passwordless-keyring-v1"
  local pending_dir="$state_dir/passwordless-keyring-pending"
  local keyring_dir="$TARGET_HOME/.local/share/keyrings"
  local migration_dir snapshot staging_home

  msg "Configuring prompt-free GNOME login keyring"
  _keyring_prepare_helper helper || return

  local active_status=0 active_code=0
  _keyring_active_marker_check "$helper" "$marker" "$keyring_dir" active_status || active_code=$?
  case "$active_code" in
    0) ;;
    1) return 0 ;;
    *) return "$active_status" ;;
  esac

  if run_as_target test -f "$pending_dir/ready"; then
    msg "Passwordless Login keyring is already staged for the next boot"
    return 0
  fi

  _keyring_ensure_commands || return
  log "debug" "configure_passwordless_keyring: using native Secret Service migration"

  migration_dir="$(run_as_target mktemp -d "$RUNTIME_DIR/keyring-migration.XXXXXX")" || return
  # The migration directory holds exported secrets: keep it 0700.
  run_as_target chmod 0700 "$migration_dir" || return
  snapshot="$migration_dir/items.json"
  staging_home="$migration_dir/staging-home"

  _keyring_export_unlocked_snapshot "$helper" "$snapshot" "$migration_dir" || return

  local unlock_code=0
  _keyring_apply_unlock_path "$helper" "$snapshot" "$migration_dir" "$marker" || unlock_code=$?
  case "$unlock_code" in
    0) ;;
    3) return 0 ;;
    *) return "$unlock_code" ;;
  esac

  _keyring_stage_replacement "$helper" "$snapshot" "$staging_home" "$pending_dir" "$migration_dir" || return

  # _build_passwordless_keyring already shredded the snapshot immediately
  # after import; destroy again defensively in case any copy remains.
  _keyring_destroy_snapshot "$snapshot"
  run_as_target rm -rf "$migration_dir"
  msg "Passwordless Login keyring staged without changing the running keyring"
  msg "It will activate before GNOME Keyring starts on the next reboot"
}
