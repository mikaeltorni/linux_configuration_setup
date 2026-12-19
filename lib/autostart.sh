#!/usr/bin/env bash
# autostart.sh — Autostart application configuration helpers
#
# Components:
#   - configure_autostart_entry(dest_basename, entry_name, exec_cmd, candidates...):
#     Create or copy a .desktop file into ~/.config/autostart/.
#   - configure_autostart_apps(): Create the general autostart launcher + entry.
#   - configure_selected_app_autostart(): Reconcile master-menu [s] selections.
#   - configure_kitty_defaults(): Apply shared Kitty window and editing defaults.
#
# Sourced after lib/helpers.sh, lib/gsettings_helpers.sh, lib/gnome_desktop.sh.
# Depends on: msg, run_as_target, find_desktop_file_path
#
# The oversized configure_selected_app_autostart steps live in the focused
# sibling module autostart_helpers.sh, sourced here via this file's directory.

# shellcheck source=autostart_helpers.sh
source "$(dirname "${BASH_SOURCE[0]}")/autostart_helpers.sh"

# ── Autostart entry creation ─────────────────────────────────────────────────

# configure_autostart_entry — Create or copy an autostart .desktop file.
#   Copies the first matching candidate desktop file into ~/.config/autostart/,
#   or creates a minimal one from parameters if none found.
#   Ensures X-GNOME-Autostart-enabled=true is set in the resulting file.
#   Args:
#     $1: Destination basename (e.g., "spotify")
#     $2: Display name for the entry
#     $3: Exec command string
#     $@: Candidate desktop filenames to search for
#   Returns: 0 (file copy/creation is best-effort and never aborts the caller).
configure_autostart_entry() {
  local dest_basename="$1"
  local entry_name="$2"
  local exec_cmd="$3"
  shift 3
  local candidates=("$@")
  local desktop_src=""

  log "debug" "configure_autostart_entry: dest=$dest_basename name='$entry_name' candidates='${candidates[*]}'"
  run_as_target mkdir -p "$TARGET_HOME/.config/autostart"

  for candidate in "${candidates[@]}"; do
    if desktop_src="$(find_desktop_file_path "$candidate")"; then
      break
    fi
  done

  if [ -n "$desktop_src" ]; then
    run_as_target cp "$desktop_src" "$TARGET_HOME/.config/autostart/${dest_basename}.desktop" || true
  else
    run_as_target tee "$TARGET_HOME/.config/autostart/${dest_basename}.desktop" >/dev/null <<EOF
[Desktop Entry]
Type=Application
Name=${entry_name}
Exec=${exec_cmd}
Terminal=false
X-GNOME-Autostart-enabled=true
EOF
  fi

  run_as_target bash -lc 'file="$HOME/.config/autostart/'"${dest_basename}"'.desktop"
if [ -f "$file" ]; then
  if grep -q "^X-GNOME-Autostart-enabled=" "$file"; then
    sed -i "s/^X-GNOME-Autostart-enabled=.*/X-GNOME-Autostart-enabled=true/" "$file"
  else
    echo "X-GNOME-Autostart-enabled=true" >> "$file"
  fi
fi' || true
}

# ── Application-specific autostart ───────────────────────────────────────────

# list_selected_app_autostart - Print the persisted basename of each launcher
# selected through the master menu, plus enabled live autostart basenames. The
# live rows let newly migrated application metadata (for example Cursor) adopt
# an existing launcher so the first [S] state is truthful. The master filters
# this output against declared candidates. It returns 1 only when neither
# managed state nor enabled live launchers exist.
# Args: none. Output: unique validated .desktop basenames, one per line.
list_selected_app_autostart() {
  local state_file="$TARGET_HOME/.local/state/linux-configuration-setup/selected-app-autostart.list"
  local autostart_dir="$TARGET_HOME/.config/autostart"
  local basename path managed=0 found=0
  local -A emitted=()
  if [ -f "$state_file" ]; then
    managed=1
    while IFS= read -r basename; do
      [[ "$basename" == *.desktop && "$basename" != */* ]] || continue
      [[ -n "${emitted[$basename]:-}" ]] && continue
      emitted[$basename]=1
      found=1
      printf '%s\n' "$basename"
    done <"$state_file"
  fi
  for path in "$autostart_dir"/*.desktop; do
    [ -f "$path" ] || continue
    grep -qi '^Hidden=true$' "$path" && continue
    grep -qi '^X-GNOME-Autostart-enabled=false$' "$path" && continue
    basename="$(basename "$path")"
    [[ -n "${emitted[$basename]:-}" ]] && continue
    emitted[$basename]=1
    found=1
    printf '%s\n' "$basename"
  done
  [ "$managed" -eq 1 ] || [ "$found" -eq 1 ]
}

# configure_autostart_apps — Create the general autostart launcher script and
#   its autostart entry. The launcher currently starts no applications; add
#   `launch_if_exists <cmd>` lines below to autostart programs on login.
#   Args: none. Returns: 0.
configure_autostart_apps() {
  msg "Configuring general autostart launcher"
  run_as_target install -d -m 0755 "$TARGET_HOME/.local/bin"
  run_as_target tee "$TARGET_HOME/.local/bin/autostart_apps.sh" >/dev/null << 'EOF'
#!/usr/bin/env bash
set -u

launch_if_exists() {
  local cmd="$1"
  shift  # drop the command name; remaining args pass through to the launch
  if command -v "$cmd" >/dev/null 2>&1; then
    "$cmd" "$@" &
  fi
}

exit 0
EOF
  run_as_target chmod +x "$TARGET_HOME/.local/bin/autostart_apps.sh"

  configure_autostart_entry \
    "autostart_apps" \
    "autostart apps" \
    "/bin/bash -lc \"$TARGET_HOME/.local/bin/autostart_apps.sh\""
}

# configure_selected_app_autostart - Reconcile the desktop applications marked
# with [s] in the master installer. SELECTED_STARTUP_APPS and
# MANAGED_STARTUP_APPS contain semicolon-separated launcher groups; within each
# group, pipe-separated desktop filenames are ordered alternatives.
#
# Reconciliation is scoped to MANAGED_STARTUP_APPS: only launchers this run
# actually manages, plus the legacy entries created by this setup chain for
# those same applications, are removed. Persisted entries outside that superset
# are preserved on disk and re-recorded in the state file, so a partial handoff
# (single-component run, repository subset, or a direct child-installer
# invocation) cannot wipe startup apps it was never told about. Unrelated
# user-managed autostart files remain untouched. Missing desktop files are
# logged and skipped rather than replaced with launchers whose Exec command
# cannot be derived safely.
# Args: none. Returns 0 after reconciliation; filesystem errors propagate.
configure_selected_app_autostart() {
  local selected="${SELECTED_STARTUP_APPS:-}"
  local managed="${MANAGED_STARTUP_APPS:-}"
  local state_dir="$TARGET_HOME/.local/state/linux-configuration-setup"
  local state_file="$state_dir/selected-app-autostart.list"
  local pending_file="$state_file.pending"
  local autostart_dir="$TARGET_HOME/.config/autostart"
  local -a preserved=()
  local -A managed_basenames=()

  if [ -z "$managed" ]; then
    log "info" "Selected app autostart skipped: no master startup metadata"
    return 0
  fi

  msg "Configuring selected application startup"
  log "info" "Reconciling master-selected application startup entries"
  run_as_target install -d -m 0755 "$autostart_dir" "$state_dir"

  # Index every launcher this run is authorized to touch, and clear each one
  # up front; then carry over persisted entries this run's metadata does not
  # cover, drop legacy aliases for managed applications, and seed the pending
  # state file. A partial handoff must not wipe startup apps it was never told
  # about.
  autostart_clear_managed_candidates "$managed" "$autostart_dir" managed_basenames
  autostart_preserved_entries "$state_file" managed_basenames preserved
  autostart_clear_legacy_aliases "$autostart_dir" managed_basenames
  autostart_seed_pending_file "$pending_file" preserved
  autostart_install_selected_groups "$selected" "$managed" "$autostart_dir" "$pending_file"

  run_as_target mv "$pending_file" "$state_file"
  log "info" "Selected application startup reconciliation complete"
}

# ── Kitty terminal defaults ──────────────────────────────────────────────────

# configure_kitty_defaults — Ensure ~/.config/kitty/kitty.conf uses a readable
#   Wayland titlebar with visible controls, disables the close-window
#   confirmation, and translates Ctrl+Backspace to Ctrl+W, the conventional
#   terminal word-rubout key. Idempotently creates, replaces, or appends all
#   managed settings without disturbing unrelated configuration. The separate
#   kitty_ignore_apostrophe component owns apostrophe suppression.
configure_kitty_defaults() {
  msg "Configuring Kitty defaults (window behavior and input mappings)"
  log "info" "Applying managed Kitty defaults for $TARGET_USER"

  run_as_target bash -lc '
set -eu
conf="$HOME/.config/kitty/kitty.conf"
mkdir -p "$(dirname "$conf")"
if [ ! -f "$conf" ]; then
  printf "# Managed by linux_configuration_setup.\n" > "$conf"
fi
if grep -q "^confirm_os_window_close" "$conf"; then
  sed -i "s/^confirm_os_window_close.*/confirm_os_window_close 0/" "$conf"
else
  printf "\n# Do not prompt when closing an OS window that has running programs.\nconfirm_os_window_close 0\n" >> "$conf"
fi
if grep -q "^map ctrl+backspace" "$conf"; then
  sed -i "s/^map ctrl+backspace.*/map ctrl+backspace send_key ctrl+w/" "$conf"
else
  printf "\n# Make Ctrl+Backspace use the standard terminal word-rubout key.\nmap ctrl+backspace send_key ctrl+w\n" >> "$conf"
fi
if grep -q "^wayland_titlebar_color" "$conf"; then
  sed -i "s/^wayland_titlebar_color.*/wayland_titlebar_color background/" "$conf"
else
  printf "\n# Match Kitty Wayland decorations to the terminal and keep window controls visible.\nwayland_titlebar_color background\n" >> "$conf"
fi'
}
