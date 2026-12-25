#!/usr/bin/env bash
# Shared native command delivery for the desktop installer's file-edit callers.
LCS_DESKTOP_TOOLS_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

# notice_existing_env_var — Print a clear notice when VAR already exists in the
#   current environment or in common system locations (shell rc files,
#   /etc/environment, the systemd user environment, existing user unit files or
#   env files), so installer writes/exports of CFG_* variables are transparent
#   about any pre-existing value.
#   Args: $1 — variable name; $2 — optional extra file to also inspect.
#   Returns: 0 (always; notices are informational).
notice_existing_env_var() {
  local var="${1:-}" extra_file="${2:-}" value="" where="" rc
  [ -n "$var" ] || return 0
  if [ -n "${!var+x}" ]; then
    value="${!var}"; where="current environment"
  else
    for rc in "$TARGET_HOME/.bashrc" "$TARGET_HOME/.profile" "$TARGET_HOME/.zshrc" /etc/environment; do
      if [ -f "$rc" ] && grep -Eq "^[[:space:]]*(export[[:space:]]+)?${var}=" "$rc"; then
        value="$(grep -E "^[[:space:]]*(export[[:space:]]+)?${var}=" "$rc" | tail -n 1 | cut -d= -f2-)"
        where="$rc"; break
      fi
    done
    if [ -z "$where" ] && command -v systemctl >/dev/null 2>&1 \
       && systemctl --user show-environment 2>/dev/null | grep -q "^${var}="; then
      value="$(systemctl --user show-environment 2>/dev/null | grep "^${var}=" | cut -d= -f2-)"
      where="systemctl --user show-environment"
    fi
    if [ -z "$where" ]; then
      local unit
      for unit in "$TARGET_HOME/.config/systemd/user"/*.service; do
        if [ -f "$unit" ] && grep -Eq "^Environment=.*\b${var}=" "$unit"; then
          value="$(grep -E "^Environment=.*\b${var}=" "$unit" | tail -n 1 | sed -E "s/.*\b${var}=//")"
          where="$unit"; break
        fi
      done
    fi
    if [ -z "$where" ] && [ -n "$extra_file" ] && [ -f "$extra_file" ] \
       && grep -Eq "^[[:space:]]*(export[[:space:]]+)?${var}=" "$extra_file"; then
      value="$(grep -E "^[[:space:]]*(export[[:space:]]+)?${var}=" "$extra_file" | tail -n 1 | cut -d= -f2-)"
      where="$extra_file"
    fi
  fi
  if [ -n "$where" ]; then
    msg "Notice: ${var} already exists in ${where} (current value: ${value}) - the installer will overwrite/keep it"
  fi
  return 0
}


# Build one native program of this repository.
# Parameters: $1 - binary name. Returns: zero after printing its path, or the build failure.
lcs_build_program() {
  printf 'name=%s\n' "$1" >&2
  bash "$LCS_DESKTOP_TOOLS_ROOT/scripts/build_lcs_tools.sh" --bin "$1" --print
}

# Build the native command and install it for the target without rewriting Cargo HOME.
# Parameters: none; target runner/home are supplied by the existing installer.
# Returns: source binary path or build/target installation failure.
lcs_desktop_tools_program() {
  local program
  program="$(lcs_build_program desktop-config)" || return 1
  run_as_target install -D -m 0755 "$program" "$TARGET_HOME/.local/bin/desktop-config" || return $?
  printf '%s\n' "$program"
}
