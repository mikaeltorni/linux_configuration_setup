#!/usr/bin/env bash
# idl-common.sh — Shared logic for the idl / idlm idle display-off commands and
# the idlm-watcher user service.
#
# Deployed by linux_configuration_setup (component: idle_timeout) to
# ~/.local/libexec/linux-configuration-setup/idl-common.sh and sourced by
# ~/.local/bin/idl, ~/.local/bin/idlm and the idlm-watcher service.
#
# Two configured delays exist:
#   IDL_MINUTES  - normal idle minutes (`idl N`), applied while unmuted
#   IDLM_MINUTES - muted idle minutes (`idlm N`, default 1), applied while the
#                  default sink is muted
# Both live in ~/.config/linux-configuration-setup/idle-timeout.env. The live
# value is always org.gnome.desktop.session idle-delay (uint32 seconds), so
# 0 disables idle sleep in either state.

IDL_SCHEMA="org.gnome.desktop.session"
IDL_KEY="idle-delay"
# idle-delay is a uint32 counted in seconds; cap minutes so minutes*60 fits.
IDL_MAX_MINUTES=$((4294967295 / 60))
CFG_IDL_CONFIG_FILE="${CFG_IDL_CONFIG_FILE:-$HOME/.config/linux-configuration-setup/idle-timeout.env}"
IDL_DEFAULT_IDLM_MINUTES=1

# idl_require_minutes — validate a raw argument as a whole-minute count.
#   Parameters: raw - raw argument text. Returns: 0 when raw is a non-negative
#   integer whose second count fits the uint32 key; 1 otherwise.
idl_require_minutes() {
  local raw="$1"
  printf 'raw=%s\n' "$raw" >&2
  case "$raw" in
    ''|*[!0-9]*)
      printf '1\n' >&2
      return 1
      ;;
  esac
  if [ "$raw" -gt "$IDL_MAX_MINUTES" ]; then
    printf '1\n' >&2
    return 1
  fi
  printf '0\n' >&2
  return 0
}

# idl_config_get — print a configured minute value from the state file.
#   Parameters: key - IDL_MINUTES or IDLM_MINUTES; default - value printed when
#   the key or file is absent (may be empty). Returns: 0 and prints the value.
idl_config_get() {
  local key="$1" default="$2" value=""
  printf 'key=%s default=%s\n' "$key" "$default" >&2
  if [ -f "$CFG_IDL_CONFIG_FILE" ]; then
    value="$(sed -n "s/^${key}=//p" "$CFG_IDL_CONFIG_FILE" | tail -n 1)"
  fi
  [ -n "$value" ] || value="$default"
  printf '%s\n' "$value"
  return 0
}

# idl_config_set — idempotently set KEY=VALUE in the state file (atomic replace).
#   Parameters: key - config key; value - whole-minute count. Returns: 0.
idl_config_set() {
  local key="$1" value="$2" tmp
  printf 'key=%s value=%s\n' "$key" "$value" >&2
  mkdir -p "$(dirname "$CFG_IDL_CONFIG_FILE")"
  tmp="$(mktemp "${CFG_IDL_CONFIG_FILE}.XXXXXX")"
  if [ -f "$CFG_IDL_CONFIG_FILE" ]; then
    grep -v "^${key}=" "$CFG_IDL_CONFIG_FILE" > "$tmp" || true
  fi
  printf '%s=%s\n' "$key" "$value" >> "$tmp"
  mv "$tmp" "$CFG_IDL_CONFIG_FILE"
  printf '0\n' >&2
  return 0
}

# idl_muted — detect whether the default audio sink is muted.
#   Parameters: none. Returns: 0 when muted, 1 when unmuted or undeterminable
#   (no pactl/amixer); undeterminable is treated as unmuted.
idl_muted() {
  printf 'parameters=none\n' >&2
  local out
  if command -v pactl >/dev/null 2>&1; then
    out="$(pactl get-sink-mute @DEFAULT_SINK@ 2>/dev/null)" || out=""
    case "$out" in
      *"Mute: yes"*) printf '0\n' >&2; return 0 ;;
      *) printf '1\n' >&2; return 1 ;;
    esac
  fi
  if command -v amixer >/dev/null 2>&1; then
    if amixer get Master 2>/dev/null | grep -q '\[off\]'; then
      printf '0\n' >&2; return 0
    fi
    printf '1\n' >&2; return 1
  fi
  printf '1\n' >&2
  return 1
}

# idl_read_seconds — read the live idle-delay in seconds from GSettings.
#   Parameters: none. Returns: 0 and prints the plain second count; 1 on failure.
idl_read_seconds() {
  printf 'parameters=none\n' >&2
  local raw seconds
  if ! raw="$(gsettings get "$IDL_SCHEMA" "$IDL_KEY" 2>/dev/null)"; then
    printf '1\n' >&2
    return 1
  fi
  seconds="$(printf '%s\n' "$raw" | awk '{print $NF}')"
  case "$seconds" in
    ''|*[!0-9]*) printf '1\n' >&2; return 1 ;;
  esac
  printf '%s\n' "$seconds"
  return 0
}

# idl_apply_seconds — write the live idle-delay in GSettings.
#   Parameters: seconds - whole-second count (0 disables idle sleep).
#   Returns: 0 when gsettings accepted the write; 1 otherwise.
idl_apply_seconds() {
  local seconds="$1"
  printf 'seconds=%s\n' "$seconds" >&2
  if gsettings set "$IDL_SCHEMA" "$IDL_KEY" "uint32 $seconds"; then
    printf '0\n' >&2
    return 0
  fi
  printf '1\n' >&2
  return 1
}

# idl_minutes_for — print the configured minute count for a mute state.
#   Parameters: muted - 0 when muted, non-zero when unmuted. Returns: 0 and
#   prints minutes; unmuted falls back to the live delay when IDL_MINUTES is
#   unset, muted falls back to the default (1).
idl_minutes_for() {
  local muted="$1" configured live
  printf 'muted=%s\n' "$muted" >&2
  if [ "$muted" -eq 0 ]; then
    idl_config_get IDLM_MINUTES "$IDL_DEFAULT_IDLM_MINUTES"
    return 0
  fi
  configured="$(idl_config_get IDL_MINUTES '')"
  if [ -n "$configured" ]; then
    printf '%s\n' "$configured"
  elif live="$(idl_read_seconds)"; then
    printf '%s\n' "$((live / 60))"
  else
    printf '0\n'
  fi
  return 0
}

# idl_report_seconds — print a human-readable form of a second count.
#   Parameters: label - command name for the line prefix; seconds - idle-delay
#   in seconds. Returns: 0 and prints the line.
idl_report_seconds() {
  local label="$1" seconds="$2"
  printf 'label=%s seconds=%s\n' "$label" "$seconds" >&2
  if [ "$seconds" -eq 0 ]; then
    printf '%s: idle display-off disabled (monitors never sleep from inactivity)\n' "$label"
  elif [ $((seconds % 60)) -eq 0 ]; then
    printf '%s: monitors sleep after %s idle minute(s) (%s s); mouse/keyboard wakes them\n' \
      "$label" "$((seconds / 60))" "$seconds"
  else
    printf '%s: monitors sleep after %s s; mouse/keyboard wakes them\n' "$label" "$seconds"
  fi
  printf '0\n' >&2
  return 0
}

# idl_apply_current — apply the configured delay matching the current mute state.
#   Parameters: none. Returns: 0 on success; 1 when the gsettings write fails.
idl_apply_current() {
  printf 'parameters=none\n' >&2
  local muted=1 minutes seconds
  if idl_muted; then muted=0; fi
  minutes="$(idl_minutes_for "$muted")"
  seconds=$((minutes * 60))
  if ! idl_apply_seconds "$seconds"; then
    printf '1\n' >&2
    return 1
  fi
  idl_report_seconds idl "$seconds"
  printf '0\n' >&2
  return 0
}

# idl_usage — print the accepted command forms for a command kind to stderr.
#   Parameters: kind - "idl" or "idlm". Returns: 0.
idl_usage() {
  local kind="$1"
  printf 'kind=%s\n' "$kind" >&2
  if [ "$kind" = idlm ]; then
    cat >&2 <<'EOF'
Usage: idlm [MINUTES]
  idlm       print the configured muted idle display-off delay
  idlm N     while the system is muted, monitors sleep after N idle minutes
  idlm 0     disable idle sleep while muted
EOF
  else
    cat >&2 <<'EOF'
Usage: idl [MINUTES]
  idl        print the current idle display-off delay
  idl N      monitors sleep after N idle minutes (wake on mouse/keyboard)
  idl 0      disable idle sleep (never blank from inactivity)
EOF
  fi
  printf '0\n' >&2
  return 0
}

# idl_cli_main — shared CLI entry for idl and idlm. Records the value in the
# state file and applies it immediately only when the current mute state
# matches the command (the watcher owns the other state).
#   Parameters: kind - "idl" or "idlm"; rest - optional MINUTES argument.
#   Returns: 0 on success or when printing; 2 on bad input; 1 on gsettings failure.
idl_cli_main() {
  local kind="$1"
  shift
  local argument="${1:-}" key muted=1 configured apply_now seconds
  printf 'kind=%s argument=%s\n' "$kind" "${argument:-<none>}" >&2
  if [ "$#" -gt 1 ]; then
    idl_usage "$kind"
    printf '2\n' >&2
    return 2
  fi
  case "$kind" in
    idl)  key=IDL_MINUTES ;;
    idlm) key=IDLM_MINUTES ;;
    *) printf '2\n' >&2; return 2 ;;
  esac
  if idl_muted; then muted=0; fi
  if [ -z "$argument" ]; then
    configured="$(idl_config_get "$key" '')"
    [ -n "$configured" ] || configured='(unset)'
    printf '%s: configured %s minute(s); system %s; live delay %s s\n' \
      "$kind" "$configured" \
      "$([ "$muted" -eq 0 ] && echo muted || echo unmuted)" \
      "$(idl_read_seconds 2>/dev/null || printf '?')"
    printf '0\n' >&2
    return 0
  fi
  if ! idl_require_minutes "$argument"; then
    printf '%s: MINUTES must be a non-negative whole number (max %s); try `%s 0` to disable\n' \
      "$kind" "$IDL_MAX_MINUTES" "$kind" >&2
    idl_usage "$kind"
    printf '2\n' >&2
    return 2
  fi
  idl_config_set "$key" "$argument"
  apply_now=1
  if [ "$kind" = idl ] && [ "$muted" -eq 0 ]; then apply_now=0; fi
  if [ "$kind" = idlm ] && [ "$muted" -eq 1 ]; then apply_now=0; fi
  if [ "$apply_now" -eq 1 ]; then
    seconds=$((argument * 60))
    if ! idl_apply_seconds "$seconds"; then
      printf '%s: gsettings rejected the write (is a GNOME session bus available?)\n' "$kind" >&2
      printf '1\n' >&2
      return 1
    fi
    idl_report_seconds "$kind" "$seconds"
  else
    printf '%s: recorded %s minute(s); the live delay follows the mute state\n' "$kind" "$argument"
  fi
  printf '0\n' >&2
  return 0
}

# idlm_watcher_tick — one watcher iteration: apply the matching delay when the
# mute state changed since the previous tick. Sets IDLM_NOW to "yes"/"no".
#   Parameters: last - previous mute state word ("yes", "no" or empty).
#   Returns: 0 always; IDLM_NOW carries the current state for the next call.
idlm_watcher_tick() {
  local last="$1"
  printf 'last=%s\n' "${last:-<none>}" >&2
  if idl_muted; then IDLM_NOW=yes; else IDLM_NOW=no; fi
  if [ "$IDLM_NOW" != "$last" ]; then
    idl_apply_current || true
  fi
  printf '0\n' >&2
  return 0
}
