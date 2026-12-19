#!/usr/bin/env bash
# screenshot_always_new_area_helpers.sh — Step helpers for the oversized runner
# functions in test_screenshot_always_new_area.sh (SRP split). Sourced by that
# test via the dirname of its BASH_SOURCE; it relies on the test's globals
# (EXT_UUID) and on python3/gjs being available.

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

# run_extension_gjs_tests — Run the GJS unit tests for the area-selector patch
# and restore behavior.
# Parameters: ext_src - path to the extension source directory.
# Returns: the gjs exit status.
run_extension_gjs_tests() {
  local ext_src="$1"
  local status=0

  gjs -m /dev/stdin "$ext_src/patch.js" "$ext_src/extension.js" <<'JS'
import Gio from 'gi://Gio';

const [patchPath, extPath] = ARGV;
const patchUrl = Gio.File.new_for_path(patchPath).get_uri();
const {applyAlwaysNewAreaPatch, restoreAlwaysNewAreaPatch} = await import(patchUrl);

const CURSORS = {
    CROSSHAIR: 'CROSSHAIR',
    MOVE_OR_RESIZE_WINDOW: 'MOVE_OR_RESIZE_WINDOW',
    NW_RESIZE: 'NW_RESIZE',
    WEST_RESIZE: 'WEST_RESIZE',
};

/**
 * Create a fake corner handle widget tracking visibility.
 * Parameters: none.
 * Returns: handle object with visible state and hide method.
 */
function makeHandle() {
    print('makeHandle parameters=none');
    const handle = {
        visible: true,
        hide() {
            print('handle.hide parameters=none');
            this.visible = false;
            print(undefined);
        },
    };
    print(handle);
    return handle;
}

class FakeAreaSelector {
    /**
     * Initialize a fake UIAreaSelector mirroring GNOME Shell 46 geometry and handles.
     * Parameters: none.
     * Returns: none.
     */
    constructor() {
        print('FakeAreaSelector.constructor parameters=none');
        this._startX = 100;
        this._startY = 100;
        this._lastX = 299;
        this._lastY = 299;
        this.mapped = false;
        this._topLeftHandle = makeHandle();
        this._topRightHandle = makeHandle();
        this._bottomLeftHandle = makeHandle();
        this._bottomRightHandle = makeHandle();
        this.lastAction = null;
        print(undefined);
    }

    /**
     * Return current selection [x, y, width, height].
     * Parameters: none.
     * Returns: four-element geometry array.
     */
    getGeometry() {
        print('FakeAreaSelector.getGeometry parameters=none');
        const leftX = Math.min(this._startX, this._lastX);
        const topY = Math.min(this._startY, this._lastY);
        const rightX = Math.max(this._startX, this._lastX);
        const bottomY = Math.max(this._startY, this._lastY);
        const result = [leftX, topY, rightX - leftX + 1, bottomY - topY + 1];
        print(result);
        return result;
    }

    /**
     * Mirror GNOME Shell 46 cursor classification for corners, edges, interior, and exterior.
     * Parameters: cursorX - pointer X coordinate; cursorY - pointer Y coordinate.
     * Returns: cursor identifier string.
     */
    _computeCursorType(cursorX, cursorY) {
        print(`FakeAreaSelector._computeCursorType cursorX=${cursorX} cursorY=${cursorY}`);
        const [leftX, topY, width, height] = this.getGeometry();
        const rightX = leftX + width - 1;
        const bottomY = topY + height - 1;
        let result = CURSORS.CROSSHAIR;
        if (cursorX === leftX && cursorY === topY)
            result = CURSORS.NW_RESIZE;
        else if (cursorX === leftX && cursorY >= topY && cursorY <= bottomY)
            result = CURSORS.WEST_RESIZE;
        else if (cursorX > leftX && cursorX < rightX && cursorY > topY && cursorY < bottomY)
            result = CURSORS.MOVE_OR_RESIZE_WINDOW;
        print(result);
        return result;
    }

    /**
     * Simulate pressing and dragging from (x1, y1) to (x2, y2).
     * Parameters: x1 - press X; y1 - press Y; x2 - release X; y2 - release Y.
     * Returns: resulting geometry array.
     */
    simulateDrag(x1, y1, x2, y2) {
        print(`FakeAreaSelector.simulateDrag x1=${x1} y1=${y1} x2=${x2} y2=${y2}`);
        const cursor = this._computeCursorType(x1, y1);
        if (cursor === CURSORS.CROSSHAIR) {
            this.lastAction = 'new';
            this._startX = x1;
            this._startY = y1;
            this._lastX = x2;
            this._lastY = y2;
        } else if (cursor === CURSORS.MOVE_OR_RESIZE_WINDOW) {
            this.lastAction = 'move';
            const dx = x2 - x1;
            const dy = y2 - y1;
            this._startX += dx;
            this._startY += dy;
            this._lastX += dx;
            this._lastY += dy;
        } else {
            this.lastAction = 'resize';
            this._startX = x2;
            this._startY = y2;
        }
        const geom = this.getGeometry();
        print(geom);
        return geom;
    }
}

/**
 * Assert a condition or throw with a descriptive message.
 * Parameters: condition - boolean assertion; message - failure description.
 * Returns: undefined.
 */
function assert(condition, message) {
    print(`assert condition=${condition} message=${message}`);
    if (!condition)
        throw new Error(`Assertion failed: ${message}`);
    print(undefined);
}

/**
 * Exercise stock, patched, and restored selector behavior.
 * Parameters: none.
 * Returns: undefined.
 */
function runTests() {
    print('runTests parameters=none');
    const selector = new FakeAreaSelector();
    assert(selector._computeCursorType(150, 150) === CURSORS.MOVE_OR_RESIZE_WINDOW, 'stock interior cursor should move');
    assert(selector._computeCursorType(100, 100) === CURSORS.NW_RESIZE, 'stock corner cursor should resize');

    const state = applyAlwaysNewAreaPatch(selector, CURSORS.CROSSHAIR);
    assert(selector._computeCursorType(150, 150) === CURSORS.CROSSHAIR, 'patched interior cursor must be CROSSHAIR');
    assert(selector._computeCursorType(100, 100) === CURSORS.CROSSHAIR, 'patched corner cursor must be CROSSHAIR');
    assert(selector._computeCursorType(100, 150) === CURSORS.CROSSHAIR, 'patched edge cursor must be CROSSHAIR');
    assert(selector._computeCursorType(20, 20) === CURSORS.CROSSHAIR, 'patched outside cursor must be CROSSHAIR');
    assert(!selector._topLeftHandle.visible && !selector._topRightHandle.visible &&
        !selector._bottomLeftHandle.visible && !selector._bottomRightHandle.visible,
        'patched corner handles must be hidden');

    const insideDrag = selector.simulateDrag(150, 150, 180, 190);
    assert(selector.lastAction === 'new', 'dragging inside existing selection must start a new selection');
    assert(insideDrag.join(',') === '150,150,31,41', `expected new selection 150,150,31,41 got ${insideDrag}`);

    const cornerDrag = selector.simulateDrag(150, 150, 170, 175);
    assert(selector.lastAction === 'new', 'dragging from corner must start a new selection');
    assert(cornerDrag.join(',') === '150,150,21,26', `expected new selection 150,150,21,26 got ${cornerDrag}`);

    restoreAlwaysNewAreaPatch(state);
    assert(!Object.prototype.hasOwnProperty.call(selector, '_computeCursorType'),
        'restored selector should remove own _computeCursorType override');
    assert(selector._computeCursorType(160, 160) === CURSORS.MOVE_OR_RESIZE_WINDOW,
        'restored selector should regain stock interior move cursor');
    assert(selector._topLeftHandle.visible && selector._topRightHandle.visible &&
        selector._bottomLeftHandle.visible && selector._bottomRightHandle.visible,
        'restored corner handles must regain visibility');

    const [ok, bytes] = Gio.File.new_for_path(extPath).load_contents(null);
    assert(ok, 'extension.js must be readable');
    const source = new TextDecoder().decode(bytes);
    assert(source.includes('applyAlwaysNewAreaPatch'), 'extension.js must call applyAlwaysNewAreaPatch');
    assert(source.includes('restoreAlwaysNewAreaPatch'), 'extension.js must call restoreAlwaysNewAreaPatch');
    assert(source.includes('Main.screenshotUI'), 'extension.js must target Main.screenshotUI');
    print(undefined);
}

runTests();
JS
  status=$?
  printf '%s\n' "$status" >&2
  return "$status"
}

# check_screenshot_default_profile — Verify screenshot_always_new_area is
# enabled in installation_configs/default.json.
# Parameters: repo_dir - repository root directory.
# Returns: zero on pass; a failed assertion aborts the caller under set -e.
check_screenshot_default_profile() {
  local repo_dir="$1"
  python3 - "$repo_dir/installation_configs/default.json" <<'PY'
import json
import sys

def check_default_profile(path):
    """Verify screenshot_always_new_area is enabled in default.json.

    Parameters: path - default.json path.
    Returns: None.
    """
    print(f"path={path}")
    with open(path, encoding="utf-8") as handle:
        defaults = json.load(handle)
    assert defaults["components"]["screenshot_always_new_area"]["on"] == 1, defaults["components"].get("screenshot_always_new_area")
    print(None)

check_default_profile(sys.argv[1])
PY
}

# check_screenshot_listed — Verify install.sh lists the component as
# default-on.
# Parameters: repo_dir - repository root directory; scratch - sandbox dir.
# Returns: zero when the listing matches.
check_screenshot_listed() {
  local repo_dir="$1"
  local scratch="$2"
  local listed
  listed="$(HOME="$scratch/home" bash "$repo_dir/install.sh" --list-components 2>/dev/null)"
  grep -Eq '^screenshot_always_new_area	.*	on$' <<<"$listed"
}

# run_screenshot_lifecycle_session — Exercise the component configure, detect,
# idempotency, and uninstall lifecycle in an isolated dbus session.
# Parameters: repo_dir - repository root directory; scratch - sandbox dir;
#   ext_uuid - extension UUID.
# Returns: zero on pass; a failed assertion aborts the caller under set -e.
run_screenshot_lifecycle_session() {
  local repo_dir="$1"
  local scratch="$2"
  local ext_uuid="$3"
  env -i PATH="$PATH" USER="$(id -un)" HOME="$scratch/home" \
    TARGET_HOME_OVERRIDE="$scratch/home" \
    XDG_RUNTIME_DIR="$scratch/runtime" \
    XDG_CONFIG_HOME="$scratch/config" \
    XDG_DATA_HOME="$scratch/home/.local/share" \
    INSTALLER_NO_REBOOT=1 \
    dbus-run-session -- bash -s -- "$repo_dir" "$EXT_UUID" <<'SESSION'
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
source "$repo_dir/lib/screenshot_always_new_area.sh"

gsettings set org.gnome.shell enabled-extensions "['preserve-test@local']"
gsettings set org.gnome.shell disabled-extensions "['$ext_uuid', 'disabled-test@local']"

if detect_screenshot_always_new_area; then
  printf 'FAIL: detect should fail before install\n' >&2
  exit 1
fi

configure_screenshot_always_new_area
configure_screenshot_always_new_area
detect_screenshot_always_new_area

dest="$TARGET_HOME/.local/share/gnome-shell/extensions/$ext_uuid"
cmp -s "$repo_dir/configs/gnome-shell/$ext_uuid/extension.js" "$dest/extension.js"
cmp -s "$repo_dir/configs/gnome-shell/$ext_uuid/patch.js" "$dest/patch.js"
cmp -s "$repo_dir/configs/gnome-shell/$ext_uuid/metadata.json" "$dest/metadata.json"
[[ "$(gsettings get org.gnome.shell enabled-extensions)" == "['preserve-test@local', '$ext_uuid']" ]]
[[ "$(gsettings get org.gnome.shell disabled-extensions)" == "['disabled-test@local']" ]]

uninstall_screenshot_always_new_area
[[ "$(gsettings get org.gnome.shell enabled-extensions)" == "['preserve-test@local']" ]]
[[ ! -e "$dest" ]]
if detect_screenshot_always_new_area; then
  printf 'FAIL: detect should fail after uninstall\n' >&2
  exit 1
fi
SESSION

  printf '0\n' >&2
  return 0
}
