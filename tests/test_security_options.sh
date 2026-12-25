#!/usr/bin/env bash
# test_security_options.sh — Guards the security-weakening installer options.
#
# Every gsettings/dconf write in this repository that weakens security (screen
# lock, idle activation, keyring at-rest protection, ...) must belong to a
# default-on but explicitly skippable installer component. This test verifies:
#   - disable_auto_lock and passwordless_keyring are default-on manifest
#     components with detect functions and advertise their skip switches;
#   - CFG_DISABLE_AUTO_LOCK=off skips the lock-weakening writes, an invalid value
#     fails closed with status 2, and the default still applies them;
#   - CFG_PASSWORDLESS_KEYRING=off skips the keyring migration, invalid fails 2;
#   - the only security-reducing gsettings writes in lib/, scripts/, configs/
#     live in component-owned code (configure_disable_auto_lock and the
#     idle_timeout-deployed idl/idlm helpers).

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

TARGET_HOME="/tmp/test-security-options-home-$$"
RUNTIME_DIR="/tmp/test-security-options-runtime-$$"
DISPLAY_VAL=":0"
USER_BUS="unix:path=$RUNTIME_DIR/bus"
CONFIG_DIR="$SCRIPT_DIR/configs"
TARGET_USER="$(id -un)"
mkdir -p "$TARGET_HOME"
trap 'rm -rf "$TARGET_HOME" "$RUNTIME_DIR"' EXIT

log() { :; }
source "${ISC_FUNCTIONS_DIR:-$SCRIPT_DIR/.installer-support}/installer_helpers.sh"
source "$SCRIPT_DIR/lib/helpers.sh"
source "$SCRIPT_DIR/lib/gsettings_helpers.sh"
source "$SCRIPT_DIR/lib/system_config.sh"
source "$SCRIPT_DIR/lib/keyring.sh"

PASS=0
FAIL=0
pass() { echo "  PASS: $1"; PASS=$((PASS + 1)); }
fail() { echo "  FAIL: $1"; FAIL=$((FAIL + 1)); }
assert_eq() {
  local expected="$1" actual="$2" msg="$3"
  if [ "$expected" = "$actual" ]; then pass "$msg"; else fail "$msg (expected '$expected', got '$actual')"; fi
}

echo "=========================================="
echo "  Security-Weakening Option Tests"
echo "=========================================="

echo ""
echo "--- manifest: security-weakening options are default-on components ---"
# shellcheck disable=SC1091
source "$SCRIPT_DIR/installer/components.sh"

lock_row="$(printf '%s\n' "${ISC_COMPONENTS[@]}" | grep '^disable_auto_lock|')"
[[ "$lock_row" == *'|on|configure_disable_auto_lock|detect_disable_auto_lock|uninstall_disable_auto_lock' ]] \
  && pass "disable_auto_lock is a default-on component with detect/uninstall" \
  || fail "disable_auto_lock is a default-on component with detect/uninstall (got '$lock_row')"
[[ "$lock_row" == *'CFG_DISABLE_AUTO_LOCK=off'* ]] \
  && pass "disable_auto_lock label advertises CFG_DISABLE_AUTO_LOCK=off" \
  || fail "disable_auto_lock label advertises CFG_DISABLE_AUTO_LOCK=off"

kr_row="$(printf '%s\n' "${ISC_COMPONENTS[@]}" | grep '^passwordless_keyring|')"
[[ "$kr_row" == *'|on|configure_passwordless_keyring|detect_passwordless_keyring' ]] \
  && pass "passwordless_keyring is a default-on component with detect" \
  || fail "passwordless_keyring is a default-on component with detect (got '$kr_row')"
[[ "$kr_row" == *'CFG_PASSWORDLESS_KEYRING=off'* ]] \
  && pass "passwordless_keyring label advertises CFG_PASSWORDLESS_KEYRING=off" \
  || fail "passwordless_keyring label advertises CFG_PASSWORDLESS_KEYRING=off"

python3 - "$SCRIPT_DIR/installation_configs/default.json" <<'PY'
import json
import sys

with open(sys.argv[1], encoding="utf-8") as handle:
    defaults = json.load(handle)
assert defaults["components"]["disable_auto_lock"]["on"] == 1
assert defaults["components"]["passwordless_keyring"]["on"] == 1
PY
pass "installation_configs/default.json keeps both components default-on"

echo ""
echo "--- configure_disable_auto_lock honors CFG_DISABLE_AUTO_LOCK ---"

GSETTINGS_CALL_LOG="$TARGET_HOME/gsettings-calls.log"
run_as_target() { "$@"; }
user_gsettings() {
  printf '%s\n' "$*" >>"$GSETTINGS_CALL_LOG"
  return 0
}

>"$GSETTINGS_CALL_LOG"
CFG_DISABLE_AUTO_LOCK=off configure_disable_auto_lock
rc=0 || rc=$?
assert_eq "0" "$rc" "CFG_DISABLE_AUTO_LOCK=off returns 0"
if [ -s "$GSETTINGS_CALL_LOG" ]; then
  fail "CFG_DISABLE_AUTO_LOCK=off must not write any gsettings key"
else
  pass "CFG_DISABLE_AUTO_LOCK=off writes no gsettings keys (auto-lock stays enabled)"
fi

>"$GSETTINGS_CALL_LOG"
CFG_DISABLE_AUTO_LOCK=bogus configure_disable_auto_lock && rc=0 || rc=$?
assert_eq "2" "$rc" "invalid CFG_DISABLE_AUTO_LOCK value fails closed with status 2"
if [ -s "$GSETTINGS_CALL_LOG" ]; then
  fail "invalid CFG_DISABLE_AUTO_LOCK value must not change anything"
else
  pass "invalid CFG_DISABLE_AUTO_LOCK value changes nothing"
fi

>"$GSETTINGS_CALL_LOG"
configure_disable_auto_lock
if grep -Fq 'set org.gnome.desktop.session idle-delay 0' "$GSETTINGS_CALL_LOG" &&
   grep -Fq 'set org.gnome.desktop.screensaver lock-enabled false' "$GSETTINGS_CALL_LOG" &&
   grep -Fq 'set org.gnome.desktop.screensaver idle-activation-enabled false' "$GSETTINGS_CALL_LOG"; then
  pass "default (on) still applies the three auto-lock-weakening writes"
else
  fail "default (on) still applies the three auto-lock-weakening writes"
fi

echo ""
echo "--- configure_passwordless_keyring honors CFG_PASSWORDLESS_KEYRING ---"

run_as_target() { echo "run_as_target called: $*" >>"$TARGET_HOME/keyring-calls.log"; return 0; }
need_cmd() { return 1; }  # would abort the migration if reached
: >"$TARGET_HOME/keyring-calls.log"
CFG_PASSWORDLESS_KEYRING=off configure_passwordless_keyring && rc=0 || rc=$?
assert_eq "0" "$rc" "CFG_PASSWORDLESS_KEYRING=off returns 0"
if [ -s "$TARGET_HOME/keyring-calls.log" ]; then
  fail "CFG_PASSWORDLESS_KEYRING=off must not touch the keyring"
else
  pass "CFG_PASSWORDLESS_KEYRING=off skips the keyring migration entirely"
fi

CFG_PASSWORDLESS_KEYRING=bogus configure_passwordless_keyring && rc=0 || rc=$?
assert_eq "2" "$rc" "invalid CFG_PASSWORDLESS_KEYRING value fails closed with status 2"

echo ""
echo "--- audit: security-reducing gsettings writes live in component-owned code ---"

# Every lock/idle-weakening write must sit in configure_disable_auto_lock
# (disable_auto_lock component) or in the idle_timeout component's deployed
# idl/idlm helpers (src/idle_timeout.rs, user-invoked at runtime).
audit_hits="$(grep -rnE 'idle-delay 0|lock-enabled false|idle-activation-enabled false' \
  "$SCRIPT_DIR/lib" "$SCRIPT_DIR/scripts" "$SCRIPT_DIR/src" "$SCRIPT_DIR/configs" 2>/dev/null || true)"
echo "$audit_hits" | sed 's/^/    /'
bad_hits="$(printf '%s\n' "$audit_hits" | grep -vE "$SCRIPT_DIR/lib/system_config.sh|$SCRIPT_DIR/src/idle_timeout.rs" || true)"
if [ -n "$bad_hits" ]; then
  fail "security-weakening writes found outside component-owned code: $bad_hits"
else
  pass "all lock/idle-weakening writes are in system_config.sh (disable_auto_lock) or idle_timeout.rs (idle_timeout)"
fi
# Both owning files belong to manifest components.
printf '%s\n' "${ISC_COMPONENTS[@]}" | grep -q '^disable_auto_lock|.*|configure_disable_auto_lock|' \
  && pass "configure_disable_auto_lock is wired to the disable_auto_lock component" \
  || fail "configure_disable_auto_lock is wired to the disable_auto_lock component"
printf '%s\n' "${ISC_COMPONENTS[@]}" | grep -q '^idle_timeout|.*|configure_idle_timeout|' \
  && pass "idl/idlm idle-delay helpers are deployed by the idle_timeout component" \
  || fail "idl/idlm idle-delay helpers are deployed by the idle_timeout component"

# No privacy/location/reporting/remote-desktop/firewall/automount/camera/
# microphone weakening writes exist anywhere in the installer code.
other_hits="$(grep -rniE 'gsettings set|dconf write' "$SCRIPT_DIR/lib" "$SCRIPT_DIR/scripts" "$SCRIPT_DIR/src" "$SCRIPT_DIR/configs" 2>/dev/null \
  | grep -iE 'privacy|location|reporting|remote-desktop|firewall|automount|camera|microphone|usbguard|disable-user-extensions' || true)"
d2p_hits="$(printf '%s\n' "$other_hits" | grep -v 'disable-user-extensions' || true)"
if [ -n "$d2p_hits" ]; then
  fail "unexpected security-reducing writes: $d2p_hits"
else
  pass "no privacy/location/reporting/remote-desktop/firewall/automount/camera/mic writes exist"
fi
# disable-user-extensions=false is only written by the shared policy that the
# dash_to_panel and active_monitor components call, both default-on components.
dupe_hits="$(printf '%s\n' "$other_hits" | grep 'disable-user-extensions' || true)"
echo "$dupe_hits" | sed 's/^/    /'
dupe_files="$(printf '%s\n' "$dupe_hits" | cut -d: -f1 | sort -u)"
for f in $dupe_files; do
  case "$f" in
    */lib/user_extensions.sh) pass "disable-user-extensions write in $f is component-owned" ;;
    *) fail "disable-user-extensions write outside component-owned files: $f" ;;
  esac
done
# Each component-owned disable-user-extensions write must be gated by the
# CFG_DISABLE_USER_EXTENSIONS env option (default on; off skips with a log line;
# any other value is rejected) via due_write_disable_user_extensions.
for f in "$SCRIPT_DIR/lib/dash_to_panel.sh" "$SCRIPT_DIR/lib/active_monitor.sh"; do
  if grep -q 'CFG_DISABLE_USER_EXTENSIONS' "$SCRIPT_DIR/lib/user_extensions.sh" &&
     grep -Eq '^[[:space:]]+due_write_disable_user_extensions( |$)' "$f"; then
    pass "disable-user-extensions write in $f is gated by CFG_DISABLE_USER_EXTENSIONS"
  else
    fail "disable-user-extensions write in $f is gated by CFG_DISABLE_USER_EXTENSIONS"
  fi
done

echo ""
echo "Results: $PASS passed, $FAIL failed"
if [ "$FAIL" -gt 0 ]; then
  exit 1
fi
