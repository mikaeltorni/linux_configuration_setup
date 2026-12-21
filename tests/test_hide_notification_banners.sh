#!/usr/bin/env bash
# test_hide_notification_banners.sh — Verify the hide_notification_banners component.
#
# Checks manifest registration, installation_configs/default.json default-on state,
# default application (show-banners=false), CFG_HIDE_NOTIFICATION_BANNERS=off skip,
# invalid option rejection (status 2), live detection, and uninstall reset.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

TARGET_HOME="/tmp/test-hide-notif-home-$$"
RUNTIME_DIR="/tmp/test-hide-notif-runtime-$$"
DISPLAY_VAL=":0"
USER_BUS="unix:path=$RUNTIME_DIR/bus"
CONFIG_DIR="$SCRIPT_DIR/configs"
TARGET_USER="$(id -un)"
mkdir -p "$TARGET_HOME" "$RUNTIME_DIR"
trap 'rm -rf "$TARGET_HOME" "$RUNTIME_DIR"' EXIT

# log — Silence installer logs during isolated unit tests.
# Parameters: $@ - ignored log arguments.
# Returns: 0.
log() {
  printf 'args=%s\n' "$*" >/dev/null
  printf '0\n' >/dev/null
  return 0
}

source "${ISC_FUNCTIONS_DIR:-$SCRIPT_DIR/.installer-support}/installer_helpers.sh"
source "$SCRIPT_DIR/lib/helpers.sh"
source "$SCRIPT_DIR/lib/gsettings_helpers.sh"
source "$SCRIPT_DIR/lib/system_config.sh"
source "$SCRIPT_DIR/lib/lifecycle.sh"
source "$SCRIPT_DIR/installer/components.sh"

PASS=0
FAIL=0

# pass — Record a passing assertion.
# Parameters: $1 - assertion description.
# Returns: 0.
pass() {
  printf 'msg=%s\n' "$1" >/dev/null
  echo "  PASS: $1"
  PASS=$((PASS + 1))
  printf '0\n' >/dev/null
  return 0
}

# fail — Record a failing assertion.
# Parameters: $1 - assertion description.
# Returns: 0.
fail() {
  printf 'msg=%s\n' "$1" >/dev/null
  echo "  FAIL: $1"
  FAIL=$((FAIL + 1))
  printf '0\n' >/dev/null
  return 0
}

# assert_eq — Compare expected and actual strings.
# Parameters: $1 - expected value; $2 - actual value; $3 - description.
# Returns: 0.
assert_eq() {
  printf 'expected=%s actual=%s msg=%s\n' "$1" "$2" "$3" >/dev/null
  if [ "$1" = "$2" ]; then pass "$3"; else fail "$3 (expected '$1', got '$2')"; fi
  printf '0\n' >/dev/null
  return 0
}

echo "=========================================="
echo "  Hide Notification Banners Tests"
echo "=========================================="

notif_row="$(printf '%s\n' "${ISC_COMPONENTS[@]}" | grep '^hide_notification_banners|' || true)"
[[ "$notif_row" == *'|on|configure_hide_notification_banners|detect_hide_notification_banners|uninstall_hide_notification_banners' ]] \
  && pass "hide_notification_banners is a default-on component with detect/uninstall" \
  || fail "hide_notification_banners is a default-on component with detect/uninstall (got '$notif_row')"
[[ "$notif_row" == *'CFG_HIDE_NOTIFICATION_BANNERS=off'* ]] \
  && pass "hide_notification_banners label advertises CFG_HIDE_NOTIFICATION_BANNERS=off" \
  || fail "hide_notification_banners label advertises CFG_HIDE_NOTIFICATION_BANNERS=off"

python3 - "$SCRIPT_DIR/installation_configs/default.json" <<'PY'
import json
import sys

with open(sys.argv[1], encoding="utf-8") as handle:
    defaults = json.load(handle)
assert defaults["components"]["hide_notification_banners"]["on"] == 1
PY
pass "installation_configs/default.json keeps hide_notification_banners default-on"

# Mock gsettings state for isolated testing.
GSETTINGS_SHOW_BANNERS="true"
GSETTINGS_CALLS=""

# run_as_target — Mock gsettings calls against in-memory state.
# Parameters: $@ - command and arguments.
# Returns: 0 on known gsettings actions, 1 otherwise.
run_as_target() {
  printf 'args=%s\n' "$*" >/dev/null
  if [ "$1" = "gsettings" ]; then
    case "$2" in
      list-keys)
        printf 'show-banners\nshow-in-lock-screen\n'
        printf '0\n' >/dev/null
        return 0
        ;;
      get)
        if [ "$3" = "org.gnome.desktop.notifications" ] && [ "$4" = "show-banners" ]; then
          printf '%s\n' "$GSETTINGS_SHOW_BANNERS"
          printf '0\n' >/dev/null
          return 0
        fi
        ;;
      set)
        GSETTINGS_CALLS="${GSETTINGS_CALLS}set $3 $4 $5;"
        if [ "$3" = "org.gnome.desktop.notifications" ] && [ "$4" = "show-banners" ]; then
          GSETTINGS_SHOW_BANNERS="$5"
          printf '0\n' >/dev/null
          return 0
        fi
        ;;
      reset)
        GSETTINGS_CALLS="${GSETTINGS_CALLS}reset $3 $4;"
        if [ "$3" = "org.gnome.desktop.notifications" ] && [ "$4" = "show-banners" ]; then
          GSETTINGS_SHOW_BANNERS="true"
          printf '0\n' >/dev/null
          return 0
        fi
        ;;
    esac
  fi
  printf '1\n' >/dev/null
  return 1
}

# 1. Default (on) hides banners and detect succeeds.
GSETTINGS_SHOW_BANNERS="true"
GSETTINGS_CALLS=""
unset CFG_HIDE_NOTIFICATION_BANNERS || true
configure_hide_notification_banners
assert_eq "false" "$GSETTINGS_SHOW_BANNERS" "default configure sets show-banners to false"
detect_hide_notification_banners && pass "detect succeeds when show-banners is false" || fail "detect succeeds when show-banners is false"

# 2. Uninstall resets show-banners back to true and detect fails.
uninstall_hide_notification_banners
assert_eq "true" "$GSETTINGS_SHOW_BANNERS" "uninstall resets show-banners to true"
if detect_hide_notification_banners; then
  fail "detect fails when show-banners is true"
else
  pass "detect fails when show-banners is true"
fi

# 3. CFG_HIDE_NOTIFICATION_BANNERS=off skips writes.
GSETTINGS_SHOW_BANNERS="true"
GSETTINGS_CALLS=""
CFG_HIDE_NOTIFICATION_BANNERS=off configure_hide_notification_banners
assert_eq "" "$GSETTINGS_CALLS" "CFG_HIDE_NOTIFICATION_BANNERS=off performs no gsettings writes"
assert_eq "true" "$GSETTINGS_SHOW_BANNERS" "CFG_HIDE_NOTIFICATION_BANNERS=off leaves show-banners untouched"

# 4. Invalid CFG_HIDE_NOTIFICATION_BANNERS fails closed with status 2.
GSETTINGS_SHOW_BANNERS="true"
GSETTINGS_CALLS=""
rc=0
CFG_HIDE_NOTIFICATION_BANNERS=maybe configure_hide_notification_banners || rc=$?
assert_eq "2" "$rc" "invalid CFG_HIDE_NOTIFICATION_BANNERS exits with status 2"
assert_eq "" "$GSETTINGS_CALLS" "invalid CFG_HIDE_NOTIFICATION_BANNERS performs no gsettings writes"

echo ""
echo "Results: $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
