#!/usr/bin/env bash
# idle_timeout.sh - deploy the `idl` idle display-off CLI helper.
#
# Sourced by install.sh after the shared component framework + install helpers
# are loaded (it relies on msg, log, run_as_target, is_root from
# installer_helpers.sh). Defines the configure function for the idle_timeout
# component.
#
# The single artifact is scripts/idl → ~/.local/bin/idl. The helper is a plain
# user-level GSettings write, so it runs without sudo in any shell on PATH:
#   idl 20   monitors sleep after 20 idle minutes (wake on mouse/keyboard)
#   idl 0    disable idle sleep
#   idl      print the current delay

IDL_HELPER_NAME="idl"
IDL_HELPER_SRC="$SCRIPT_DIR/scripts/$IDL_HELPER_NAME"

# configure_idle_timeout — install the idl CLI helper into the target's
# ~/.local/bin. The current idle-delay is left untouched; the user sets it with
# `idl N`.
# Parameters: none. Returns: 0 on success; 1 when the source script is missing.
configure_idle_timeout() {
  printf 'parameters=none\n' >&2
  local target="$TARGET_HOME/.local/bin/$IDL_HELPER_NAME"
  if [ ! -f "$IDL_HELPER_SRC" ]; then
    log "error" "idl helper source missing at $IDL_HELPER_SRC"
    msg "idl helper source missing; skipping."
    printf '1\n' >&2
    return 1
  fi
  msg "Installing idl idle display-off helper"
  run_as_target install -d -m 0755 "$TARGET_HOME/.local/bin"
  if is_root; then
    install -D -m 0755 -o "$TARGET_USER" -g "$TARGET_USER" "$IDL_HELPER_SRC" "$target"
  else
    install -D -m 0755 "$IDL_HELPER_SRC" "$target"
  fi
  log "info" "installed idl helper to $target"
  msg "Installed idl helper to ~/.local/bin/idl (usage: idl MINUTES; idl 0 disables; no sudo needed)"
  printf '0\n' >&2
  return 0
}
