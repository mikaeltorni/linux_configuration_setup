#!/usr/bin/env bash
# Install the X11 restart extension, warning and command without restarting Shell.

SHELL_RELOAD_UUID='gnome-shell-reload@local'

# Install the command and enable the extension for the next Shell startup.
# Parameters: none. Returns: zero if the files and enable setting are present.
configure_gnome_shell_reload() {
  printf 'parameters=none\n' >&2
  local source="$CONFIG_DIR/gnome-shell/$SHELL_RELOAD_UUID"
  local destination="$TARGET_HOME/.local/share/gnome-shell/extensions/$SHELL_RELOAD_UUID"
  local status=0
  if gsettings_key_exists org.gnome.shell enabled-extensions; then
    run_as_target install -D -m 0755 "$SCRIPT_DIR/scripts/gnome-shell-reload" "$TARGET_HOME/.local/bin/gnome-shell-reload" &&
      run_as_target install -D -m 0644 "$CONFIG_DIR/gnome-shell/reload-warning.wav" "$TARGET_HOME/.local/share/gnome-shell-reload/warning.wav" &&
      run_as_target install -d "$destination" &&
      run_as_target install -m 0644 "$source/extension.js" "$source/metadata.json" "$destination/" &&
      strv_edit remove org.gnome.shell disabled-extensions "$SHELL_RELOAD_UUID" &&
      strv_edit add org.gnome.shell enabled-extensions "$SHELL_RELOAD_UUID" &&
      detect_gnome_shell_reload || status=$?
  else
    msg 'GNOME Shell settings are unavailable. Skipping the X11 restart extension.'
  fi
  printf '%s\n' "$status" >&2
  return "$status"
}

# Check the installed command, warning, extension and enable setting.
# Parameters: none. Returns: zero if the current version is installed and enabled.
detect_gnome_shell_reload() {
  printf 'parameters=none\n' >&2
  local source="$CONFIG_DIR/gnome-shell/$SHELL_RELOAD_UUID"
  local destination="$TARGET_HOME/.local/share/gnome-shell/extensions/$SHELL_RELOAD_UUID"
  local status=0
  [[ -x "$TARGET_HOME/.local/bin/gnome-shell-reload" ]] &&
    cmp -s "$SCRIPT_DIR/scripts/gnome-shell-reload" "$TARGET_HOME/.local/bin/gnome-shell-reload" &&
    cmp -s "$CONFIG_DIR/gnome-shell/reload-warning.wav" "$TARGET_HOME/.local/share/gnome-shell-reload/warning.wav" &&
    cmp -s "$source/extension.js" "$destination/extension.js" &&
    cmp -s "$source/metadata.json" "$destination/metadata.json" &&
    strv_contains org.gnome.shell enabled-extensions "$SHELL_RELOAD_UUID" &&
    ! strv_contains org.gnome.shell disabled-extensions "$SHELL_RELOAD_UUID" || status=$?
  printf '%s\n' "$status" >&2
  return "$status"
}

# Disable the extension and remove the command, warning and extension files.
# Parameters: none. Returns: zero if the extension is no longer enabled and its files are gone.
uninstall_gnome_shell_reload() {
  printf 'parameters=none\n' >&2
  local destination="$TARGET_HOME/.local/share/gnome-shell/extensions/$SHELL_RELOAD_UUID"
  local status=0
  strv_edit remove org.gnome.shell enabled-extensions "$SHELL_RELOAD_UUID" &&
    ! strv_contains org.gnome.shell enabled-extensions "$SHELL_RELOAD_UUID" &&
    run_as_target rm -f "$TARGET_HOME/.local/bin/gnome-shell-reload" "$TARGET_HOME/.local/share/gnome-shell-reload/warning.wav" \
      "$destination/extension.js" "$destination/metadata.json" || status=$?
  if [[ -d "$destination" ]]; then
    run_as_target rmdir "$destination" 2>/dev/null || true
  fi
  printf '%s\n' "$status" >&2
  return "$status"
}
