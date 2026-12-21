#!/usr/bin/env bash
# Install the GNOME Shell extension that suppresses only the screenshot-done notification.

SCREENSHOT_NO_NOTIFICATION_UUID='screenshot-no-notification@local'

# install_screenshot_no_notification_extension — Install and enable the
#   screenshot-no-notification GNOME Shell extension.
# Parameters: none.
# Returns: zero if the extension files and enable setting are present.
install_screenshot_no_notification_extension() {
  printf 'parameters=none\n' >&2
  local source="$CONFIG_DIR/gnome-shell/$SCREENSHOT_NO_NOTIFICATION_UUID"
  local destination="$TARGET_HOME/.local/share/gnome-shell/extensions/$SCREENSHOT_NO_NOTIFICATION_UUID"
  local status=0
  if gsettings_key_exists org.gnome.shell enabled-extensions; then
    run_as_target install -d "$destination" &&
      run_as_target install -m 0644 "$source/extension.js" "$source/patch.js" "$source/metadata.json" "$destination/" &&
      strv_edit remove org.gnome.shell disabled-extensions "$SCREENSHOT_NO_NOTIFICATION_UUID" &&
      strv_edit add org.gnome.shell enabled-extensions "$SCREENSHOT_NO_NOTIFICATION_UUID" &&
      detect_screenshot_no_notification_extension || status=$?
  else
    msg 'GNOME Shell settings are unavailable. Skipping the screenshot-no-notification extension.'
  fi
  printf '%s\n' "$status" >&2
  return "$status"
}

# detect_screenshot_no_notification_extension — Check the installed
#   screenshot-no-notification extension files and enable setting.
# Parameters: none.
# Returns: zero if the current version is installed and enabled.
detect_screenshot_no_notification_extension() {
  printf 'parameters=none\n' >&2
  local source="$CONFIG_DIR/gnome-shell/$SCREENSHOT_NO_NOTIFICATION_UUID"
  local destination="$TARGET_HOME/.local/share/gnome-shell/extensions/$SCREENSHOT_NO_NOTIFICATION_UUID"
  local status=0
  cmp -s "$source/extension.js" "$destination/extension.js" &&
    cmp -s "$source/patch.js" "$destination/patch.js" &&
    cmp -s "$source/metadata.json" "$destination/metadata.json" &&
    strv_contains org.gnome.shell enabled-extensions "$SCREENSHOT_NO_NOTIFICATION_UUID" &&
    ! strv_contains org.gnome.shell disabled-extensions "$SCREENSHOT_NO_NOTIFICATION_UUID" || status=$?
  printf '%s\n' "$status" >&2
  return "$status"
}

# uninstall_screenshot_no_notification_extension — Disable and remove the
#   screenshot-no-notification GNOME Shell extension.
# Parameters: none.
# Returns: zero if the extension is no longer enabled and its files are gone.
uninstall_screenshot_no_notification_extension() {
  printf 'parameters=none\n' >&2
  local destination="$TARGET_HOME/.local/share/gnome-shell/extensions/$SCREENSHOT_NO_NOTIFICATION_UUID"
  local status=0
  strv_edit remove org.gnome.shell enabled-extensions "$SCREENSHOT_NO_NOTIFICATION_UUID" &&
    ! strv_contains org.gnome.shell enabled-extensions "$SCREENSHOT_NO_NOTIFICATION_UUID" &&
    run_as_target rm -f "$destination/extension.js" "$destination/patch.js" "$destination/metadata.json" || status=$?
  if [[ -d "$destination" ]]; then
    run_as_target rmdir "$destination" 2>/dev/null || true
  fi
  printf '%s\n' "$status" >&2
  return "$status"
}
