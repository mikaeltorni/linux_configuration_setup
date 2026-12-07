#!/usr/bin/env bash
# Configure GNOME Keyring for prompt-free automatic-login sessions.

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
# PASSWORDLESS_KEYRING=off (default on; any other value is rejected and changes
# nothing), which leaves the login keyring password-protected.
# Parameters: none; installer globals identify target home and runtime.
# Returns: migration/staging status; no secret content is printed.
configure_passwordless_keyring() {
  local helper
  local requested_state="${PASSWORDLESS_KEYRING:-on}"
  case "$requested_state" in
    on)
      ;;
    off)
      msg "Keeping the login keyring password-protected (PASSWORDLESS_KEYRING=off)"
      log "info" "PASSWORDLESS_KEYRING requested state: off — skipping the prompt-free keyring migration"
      return 0
      ;;
    *)
      msg "Invalid PASSWORDLESS_KEYRING value '$requested_state' (expected on or off)"
      log "error" "Invalid PASSWORDLESS_KEYRING value: $requested_state"
      return 2
      ;;
  esac
  local state_dir="$TARGET_HOME/.local/state/linux-configuration-setup"
  local marker="$state_dir/passwordless-keyring-v1"
  local pending_dir="$state_dir/passwordless-keyring-pending"
  local keyring_dir="$TARGET_HOME/.local/share/keyrings"
  local migration_dir snapshot staging_home

  msg "Configuring prompt-free GNOME login keyring"
  if ! need_cmd systemctl; then
    log "error" "Required command is unavailable: systemctl"
    return 1
  fi
  helper="$(bash "$SCRIPT_DIR/scripts/build_lcs_tools.sh" --bin keyring-snapshot --print)" || return 1
  run_as_target install -D -m 0755 "$helper" "$TARGET_HOME/.local/bin/keyring-snapshot" || return
  helper="$TARGET_HOME/.local/bin/keyring-snapshot"
  _install_keyring_activation || return

  if run_as_target test -f "$marker" &&
     run_as_target test -f "$keyring_dir/login.keyring" &&
     [[ "$(run_as_target bash -c 'cat "$1" 2>/dev/null' bash "$keyring_dir/default")" == "login" ]]; then
    if run_as_target "$helper" check >/dev/null 2>&1; then
      msg "Prompt-free login keyring is already configured"
      return 0
    fi
    msg "Restarting GNOME Keyring daemon to apply prompt-free unlock"
    run_as_target systemctl --user restart gnome-keyring-daemon.service || return
    if run_as_target "$helper" check >/dev/null 2>&1; then
      msg "Prompt-free login keyring is already configured"
      return 0
    fi
    log "error" "Existing Login keyring is still locked after applying the passwordless service override"
    return 1
  fi

  if run_as_target test -f "$pending_dir/ready"; then
    msg "Passwordless Login keyring is already staged for the next boot"
    return 0
  fi

  for command in gnome-keyring-daemon dbus-run-session; do
    if ! need_cmd "$command"; then
      log "error" "Required command is unavailable: $command"
      return 1
    fi
  done
  log "debug" "configure_passwordless_keyring: using native Secret Service migration"

  migration_dir="$(run_as_target mktemp -d "$RUNTIME_DIR/keyring-migration.XXXXXX")" || return
  # The migration directory holds exported secrets: keep it 0700.
  run_as_target chmod 0700 "$migration_dir" || return
  snapshot="$migration_dir/items.json"
  staging_home="$migration_dir/staging-home"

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
    return 0
  fi

  if ! run_as_target test -f "$snapshot"; then
    log "error" "Login keyring is password-protected; unlock it once and rerun the passwordless_keyring component"
    _keyring_destroy_snapshot "$snapshot"
    run_as_target rm -rf "$migration_dir"
    return 1
  fi

  if ! _build_passwordless_keyring "$snapshot" "$staging_home" "$helper" ||
     ! _stage_passwordless_keyring "$staging_home" "$pending_dir" ||
     ! _install_keyring_activation; then
    log "error" "Could not stage the passwordless Login keyring"
    _keyring_destroy_snapshot "$snapshot"
    run_as_target rm -rf "$pending_dir" "$migration_dir"
    return 1
  fi

  # _build_passwordless_keyring already shredded the snapshot immediately
  # after import; destroy again defensively in case any copy remains.
  _keyring_destroy_snapshot "$snapshot"
  run_as_target rm -rf "$migration_dir"
  msg "Passwordless Login keyring staged without changing the running keyring"
  msg "It will activate before GNOME Keyring starts on the next reboot"
}
