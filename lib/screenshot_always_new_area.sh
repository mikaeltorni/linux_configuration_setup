#!/usr/bin/env bash
# Install the GNOME Shell extension that makes screenshot area selection always draw a new box.

SCREENSHOT_ALWAYS_NEW_AREA_UUID='screenshot-always-new-area@local'

# Install and enable the screenshot-always-new-area GNOME Shell extension.
# Parameters: none. Returns: zero if the extension files and enable setting are present.
configure_screenshot_always_new_area() {
  printf 'parameters=none\n' >&2
  local source="$CONFIG_DIR/gnome-shell/$SCREENSHOT_ALWAYS_NEW_AREA_UUID"
  local destination="$TARGET_HOME/.local/share/gnome-shell/extensions/$SCREENSHOT_ALWAYS_NEW_AREA_UUID"
  local status=0
  if gsettings_key_exists org.gnome.shell enabled-extensions; then
    run_as_target install -d "$destination" &&
      run_as_target install -m 0644 "$source/extension.js" "$source/patch.js" "$source/metadata.json" "$destination/" &&
      strv_edit remove org.gnome.shell disabled-extensions "$SCREENSHOT_ALWAYS_NEW_AREA_UUID" &&
      strv_edit add org.gnome.shell enabled-extensions "$SCREENSHOT_ALWAYS_NEW_AREA_UUID" &&
      detect_screenshot_always_new_area || status=$?
  else
    msg 'GNOME Shell settings are unavailable. Skipping the screenshot-always-new-area extension.'
  fi
  printf '%s\n' "$status" >&2
  return "$status"
}

# Check the installed screenshot-always-new-area extension files and enable setting.
# Parameters: none. Returns: zero if the current version is installed and enabled.
detect_screenshot_always_new_area() {
  printf 'parameters=none\n' >&2
  local source="$CONFIG_DIR/gnome-shell/$SCREENSHOT_ALWAYS_NEW_AREA_UUID"
  local destination="$TARGET_HOME/.local/share/gnome-shell/extensions/$SCREENSHOT_ALWAYS_NEW_AREA_UUID"
  local status=0
  cmp -s "$source/extension.js" "$destination/extension.js" &&
    cmp -s "$source/patch.js" "$destination/patch.js" &&
    cmp -s "$source/metadata.json" "$destination/metadata.json" &&
    strv_contains org.gnome.shell enabled-extensions "$SCREENSHOT_ALWAYS_NEW_AREA_UUID" &&
    ! strv_contains org.gnome.shell disabled-extensions "$SCREENSHOT_ALWAYS_NEW_AREA_UUID" || status=$?
  printf '%s\n' "$status" >&2
  return "$status"
}

# Disable and remove the screenshot-always-new-area GNOME Shell extension.
# Parameters: none. Returns: zero if the extension is no longer enabled and its files are gone.
uninstall_screenshot_always_new_area() {
  printf 'parameters=none\n' >&2
  local destination="$TARGET_HOME/.local/share/gnome-shell/extensions/$SCREENSHOT_ALWAYS_NEW_AREA_UUID"
  local status=0
  strv_edit remove org.gnome.shell enabled-extensions "$SCREENSHOT_ALWAYS_NEW_AREA_UUID" &&
    ! strv_contains org.gnome.shell enabled-extensions "$SCREENSHOT_ALWAYS_NEW_AREA_UUID" &&
    run_as_target rm -f "$destination/extension.js" "$destination/patch.js" "$destination/metadata.json" || status=$?
  if [[ -d "$destination" ]]; then
    run_as_target rmdir "$destination" 2>/dev/null || true
  fi
  printf '%s\n' "$status" >&2
  return "$status"
}
