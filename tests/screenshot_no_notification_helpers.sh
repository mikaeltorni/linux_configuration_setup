#!/usr/bin/env bash
# screenshot_no_notification_helpers.sh — Step helpers for the oversized runner
# functions in test_screenshot_no_notification.sh (SRP split). Sourced by that
# test via the dirname of its BASH_SOURCE; it relies on the test's globals
# (EXT_UUID) and on python3/gjs being available.

# Directory containing this helpers file, resolved once at source time so the
# embedded GJS test program (screenshot_no_notification_gjs_tests.js) can be
# found regardless of the caller's working directory.
SCREENSHOT_NO_NOTIFICATION_HELPERS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# run_extension_metadata_check — Validate the extension metadata.json.
# Parameters: ext_src - path to the extension source directory.
# Returns: zero on pass; a failed assertion aborts the caller under set -e.
run_extension_metadata_check() {
  local ext_src="$1"
  python3 - "$ext_src/metadata.json" "$EXT_UUID" <<'PY'
import json
import sys

def check_metadata(path, expected_uuid):
    """Validate extension metadata fields.

    Parameters: path - metadata.json path; expected_uuid - expected extension UUID.
    Returns: None.
    """
    print(f"path={path}, expected_uuid={expected_uuid}")
    with open(path, encoding="utf-8") as handle:
        data = json.load(handle)
    assert data["uuid"] == expected_uuid, data
    assert "46" in data["shell-version"], data
    print(None)

check_metadata(sys.argv[1], sys.argv[2])
PY
}

# run_extension_gjs_tests — Run the GJS unit tests for the notification
# suppression patch and restore behavior. The test program lives in the
# sibling module screenshot_no_notification_gjs_tests.js (kept out of this shell
# function so it stays under the oversized-function limit) and is fed to the
# same `gjs -m /dev/stdin` invocation via stdin redirect.
# Parameters: ext_src - path to the extension source directory.
# Returns: the gjs exit status.
run_extension_gjs_tests() {
  local ext_src="$1"
  local status=0

  gjs -m /dev/stdin "$ext_src/patch.js" "$ext_src/extension.js" \
    < "$SCREENSHOT_NO_NOTIFICATION_HELPERS_DIR/screenshot_no_notification_gjs_tests.js"
  status=$?
  printf '%s\n' "$status" >&2
  return "$status"
}

# check_notification_default_profile — Verify hide_notification_banners is
# enabled in installation_configs/default.json.
# Parameters: repo_dir - repository root directory.
# Returns: zero on pass; a failed assertion aborts the caller under set -e.
check_notification_default_profile() {
  local repo_dir="$1"
  python3 - "$repo_dir/installation_configs/default.json" <<'PY'
import json
import sys

def check_default_profile(path):
    """Verify hide_notification_banners is enabled in default.json.

    Parameters: path - default.json path.
    Returns: None.
    """
    print(f"path={path}")
    with open(path, encoding="utf-8") as handle:
        defaults = json.load(handle)
    assert defaults["components"]["hide_notification_banners"]["on"] == 1, defaults["components"].get("hide_notification_banners")
    print(None)

check_default_profile(sys.argv[1])
PY
}

# check_notification_listed — Verify install.sh lists the component as
# default-on.
# Parameters: repo_dir - repository root directory; scratch - sandbox dir.
# Returns: zero when the listing matches.
check_notification_listed() {
  local repo_dir="$1"
  local scratch="$2"
  local listed
  listed="$(HOME="$scratch/home" bash "$repo_dir/install.sh" --list-components 2>/dev/null)"
  grep -Eq '^hide_notification_banners[[:space:]].*[[:space:]]on$' <<<"$listed"
}

# run_notification_lifecycle_session — Exercise the component configure, detect,
# idempotency, CFG=off skip, and uninstall lifecycle in an isolated dbus session.
# Parameters: repo_dir - repository root directory; scratch - sandbox dir;
#   ext_uuid - extension UUID.
# Returns: zero on pass; a failed assertion aborts the caller under set -e.
run_notification_lifecycle_session() {
  local repo_dir="$1"
  local scratch="$2"
  local ext_uuid="$3"
  env -i PATH="$PATH" USER="$(id -un)" HOME="$scratch/home" \
    TARGET_HOME_OVERRIDE="$scratch/home" \
    XDG_RUNTIME_DIR="$scratch/runtime" \
    XDG_CONFIG_HOME="$scratch/config" \
    XDG_DATA_HOME="$scratch/home/.local/share" \
    INSTALLER_NO_REBOOT=1 \
    dbus-run-session -- bash -s -- "$repo_dir" "$ext_uuid" <<'SESSION'
set -euo pipefail
repo_dir="$1"
ext_uuid="$2"

SCRIPT_DIR="$repo_dir"
CONFIG_DIR="$repo_dir/configs"
TARGET_HOME="$HOME"
TARGET_USER="$USER"
RUNTIME_DIR="$XDG_RUNTIME_DIR"
USER_BUS="$DBUS_SESSION_BUS_ADDRESS"
DISPLAY_VAL=":0"

source "$repo_dir/lib/logging.sh"
source "$repo_dir/.installer-support/installer_helpers.sh"
source "$repo_dir/lib/gsettings_helpers.sh"
source "$repo_dir/lib/screenshot_no_notification.sh"
source "$repo_dir/lib/system_config.sh"
source "$repo_dir/lib/lifecycle.sh"

gsettings set org.gnome.shell enabled-extensions "['preserve-test@local']"
gsettings set org.gnome.shell disabled-extensions "['$ext_uuid', 'disabled-test@local']"
# Simulate the old global Do-Not-Disturb state the component must undo.
gsettings set org.gnome.desktop.notifications show-banners false

if detect_hide_notification_banners; then
  printf 'FAIL: detect should fail before install\n' >&2
  exit 1
fi

# CFG_HIDE_NOTIFICATION_BANNERS=off must not touch show-banners or the extension.
CFG_HIDE_NOTIFICATION_BANNERS=off configure_hide_notification_banners
[[ "$(gsettings get org.gnome.desktop.notifications show-banners)" == "false" ]]
if detect_hide_notification_banners; then
  printf 'FAIL: detect should still fail after CFG=off configure\n' >&2
  exit 1
fi

# Default configure restores banners and installs the extension.
unset CFG_HIDE_NOTIFICATION_BANNERS || true
configure_hide_notification_banners
configure_hide_notification_banners
detect_hide_notification_banners
[[ "$(gsettings get org.gnome.desktop.notifications show-banners)" == "true" ]]

dest="$TARGET_HOME/.local/share/gnome-shell/extensions/$ext_uuid"
cmp -s "$repo_dir/configs/gnome-shell/$ext_uuid/extension.js" "$dest/extension.js"
cmp -s "$repo_dir/configs/gnome-shell/$ext_uuid/patch.js" "$dest/patch.js"
cmp -s "$repo_dir/configs/gnome-shell/$ext_uuid/metadata.json" "$dest/metadata.json"
[[ "$(gsettings get org.gnome.shell enabled-extensions)" == "['preserve-test@local', '$ext_uuid']" ]]
[[ "$(gsettings get org.gnome.shell disabled-extensions)" == "['disabled-test@local']" ]]

uninstall_hide_notification_banners
[[ "$(gsettings get org.gnome.shell enabled-extensions)" == "['preserve-test@local']" ]]
[[ "$(gsettings get org.gnome.desktop.notifications show-banners)" == "true" ]]
[[ ! -e "$dest" ]]
if detect_hide_notification_banners; then
  printf 'FAIL: detect should fail after uninstall\n' >&2
  exit 1
fi
SESSION

  printf '0\n' >&2
  return 0
}
