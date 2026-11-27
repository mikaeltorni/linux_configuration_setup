#!/usr/bin/env bash
# idle_timeout.sh - deploy the idl / idlm idle display-off commands and the
# mute-aware watcher service.
#
# Sourced by install.sh after the shared component framework + install helpers
# are loaded (it relies on msg, log, run_as_target, is_root from
# installer_helpers.sh). Defines the configure function for the idle_timeout
# component.
#
# Artifacts deployed for the target user (all sudo-free at runtime):
#   scripts/idl               → ~/.local/bin/idl      (normal idle minutes)
#   scripts/idlm              → ~/.local/bin/idlm     (muted idle minutes)
#   scripts/idl-common.sh     → ~/.local/libexec/linux-configuration-setup/
#   scripts/idlm-watcher.sh   → ~/.local/libexec/linux-configuration-setup/idlm-watcher
#   configs/systemd/idlm-watcher.service → ~/.config/systemd/user/
#   state file ~/.config/linux-configuration-setup/idle-timeout.env
#     (created on first install: IDL_MINUTES from the live idle-delay,
#      IDLM_MINUTES=1)
# The watcher unit is enabled and started with `systemctl --user`.

IDL_HELPER_NAME="idl"
IDLM_HELPER_NAME="idlm"
IDL_COMMON_NAME="idl-common.sh"
IDL_WATCHER_NAME="idlm-watcher"
IDL_UNIT_NAME="idlm-watcher.service"
IDL_HELPER_SRC="$SCRIPT_DIR/scripts/$IDL_HELPER_NAME"
IDLM_HELPER_SRC="$SCRIPT_DIR/scripts/$IDLM_HELPER_NAME"
IDL_COMMON_SRC="$SCRIPT_DIR/scripts/$IDL_COMMON_NAME"
IDL_WATCHER_SRC="$SCRIPT_DIR/scripts/idlm-watcher.sh"
IDL_UNIT_SRC="${CONFIG_DIR:-$SCRIPT_DIR/configs}/systemd/$IDL_UNIT_NAME"
IDL_LIBEXEC_REL=".local/libexec/linux-configuration-setup"
IDL_UNIT_DIR_REL=".config/systemd/user"
IDL_CONFIG_REL=".config/linux-configuration-setup/idle-timeout.env"
IDL_DEFAULT_IDLM_MINUTES=1

# _idle_timeout_sources_present — verify every shipped source file exists.
#   Parameters: none. Returns: 0 when all sources are present; 1 otherwise.
_idle_timeout_sources_present() {
  local f
  for f in "$IDL_HELPER_SRC" "$IDLM_HELPER_SRC" "$IDL_COMMON_SRC" "$IDL_WATCHER_SRC" "$IDL_UNIT_SRC"; do
    if [ ! -f "$f" ]; then
      log "error" "idle_timeout source missing at $f"
      msg "idle_timeout source missing: $f; skipping."
      printf '1\n' >&2
      return 1
    fi
  done
  printf '0\n' >&2
  return 0
}

# _idle_timeout_init_config — create the state file on first install with
# IDL_MINUTES taken from the live idle-delay and IDLM_MINUTES at its default.
#   Parameters: none. Returns: 0 when the file exists afterwards.
_idle_timeout_init_config() {
  local cfg="$TARGET_HOME/$IDL_CONFIG_REL" raw seconds minutes content tmp
  if run_as_target test -f "$cfg"; then
    printf '0\n' >&2
    return 0
  fi
  raw="$(run_as_target gsettings get org.gnome.desktop.session idle-delay 2>/dev/null || printf 'uint32 900')"
  seconds="${raw##* }"
  case "$seconds" in ''|*[!0-9]*) seconds=900 ;; esac
  minutes=$((seconds / 60))
  content="$(printf 'IDL_MINUTES=%s\nIDLM_MINUTES=%s\n' "$minutes" "$IDL_DEFAULT_IDLM_MINUTES")"
  run_as_target install -d -m 0755 "$(dirname "$cfg")"
  if is_root; then
    tmp="$(mktemp)"
    printf '%s\n' "$content" > "$tmp"
    install -m 0644 -o "$TARGET_USER" -g "$TARGET_USER" "$tmp" "$cfg"
    rm -f "$tmp"
  else
    run_as_target tee "$cfg" >/dev/null <<<"$content"
  fi
  log "info" "initialized $cfg (IDL_MINUTES=$minutes, IDLM_MINUTES=$IDL_DEFAULT_IDLM_MINUTES)"
  run_as_target test -f "$cfg"
}

# configure_idle_timeout — install the idl/idlm commands, shared lib, watcher
# script and user unit, initialize the state file, and start the watcher.
# Parameters: none. Returns: 0 on success; 1 when a source file is missing or
# the service cannot be activated.
configure_idle_timeout() {
  printf 'parameters=none\n' >&2
  _idle_timeout_sources_present || return 1
  msg "Installing idl/idlm idle display-off helpers"
  run_as_target install -d -m 0755 "$TARGET_HOME/.local/bin" "$TARGET_HOME/$IDL_LIBEXEC_REL" "$TARGET_HOME/$IDL_UNIT_DIR_REL"
  run_as_target install -m 0755 "$IDL_HELPER_SRC" "$TARGET_HOME/.local/bin/$IDL_HELPER_NAME" || return 1
  run_as_target install -m 0755 "$IDLM_HELPER_SRC" "$TARGET_HOME/.local/bin/$IDLM_HELPER_NAME" || return 1
  run_as_target install -m 0644 "$IDL_COMMON_SRC" "$TARGET_HOME/$IDL_LIBEXEC_REL/$IDL_COMMON_NAME" || return 1
  run_as_target install -m 0755 "$IDL_WATCHER_SRC" "$TARGET_HOME/$IDL_LIBEXEC_REL/$IDL_WATCHER_NAME" || return 1
  run_as_target install -m 0644 "$IDL_UNIT_SRC" "$TARGET_HOME/$IDL_UNIT_DIR_REL/$IDL_UNIT_NAME" || return 1
  _idle_timeout_init_config || return 1
  run_as_target systemctl --user daemon-reload || return 1
  run_as_target systemctl --user enable --now "$IDL_UNIT_NAME" || return 1
  log "info" "enabled $IDL_UNIT_NAME for the target user"
  msg "Installed idl and idlm to ~/.local/bin/ and started $IDL_UNIT_NAME (default: idlm $IDL_DEFAULT_IDLM_MINUTES minute while muted; no sudo needed)"
  printf '0\n' >&2
  return 0
}
