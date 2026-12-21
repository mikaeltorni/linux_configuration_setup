#!/usr/bin/env bash
# cursor_theme_helpers.sh — Step helpers for configure_purple_cross_default_cursor
# in cursor_theme.sh (SRP split of the oversized function). Sourced by the
# parent via the dirname of its BASH_SOURCE; it relies on the parent's globals
# (PURPLE_CROSS_CURSOR_*), functions (link_purple_cross_cursor_aliases,
# write_purple_cross_cursor_index), and lib helpers (resolve_user_value,
# need_cmd, apt_install, ensure_lcs_bin, run_as_target, user_gsettings,
# log, msg).

# cursor_theme_resolve_asset — Resolve the cursor source image: the
#   CFG_CURSOR_SOURCE_FILE value (or interactive entry), with a leading ~ expanded
#   against the target home, falling back to the bundled Purple Cross asset.
# Parameters: asset_name - nameref receiving the resolved asset path.
# Returns: 0 when an asset exists, 1 when no asset was found (caller skips).
cursor_theme_resolve_asset() {
  local asset_name="$1"
  local -n asset_ref="$asset_name"
  local default_asset="$CONFIG_DIR/cursors/purple_cross.cur"
  asset_ref="$(resolve_user_value CFG_CURSOR_SOURCE_FILE \
    "  Cursor source image (.cur/.png): " "$default_asset")"
  case "$asset_ref" in
    "~/"*) asset_ref="$TARGET_HOME/${asset_ref#~/}" ;;
    "~")   asset_ref="$TARGET_HOME" ;;
  esac
  if [ ! -f "$asset_ref" ]; then
    log "warn" "Cursor source '$asset_ref' not found; falling back to bundled Purple Cross asset"
    asset_ref="$default_asset"
  fi
  if [ ! -f "$asset_ref" ]; then
    log "warn" "Purple Cross cursor asset not found at $asset_ref — skipping cursor setup"
    return 1
  fi
  return 0
}

# cursor_theme_ensure_tools — Install xcursorgen (x11-apps) on demand and make
#   sure the lcs-tools helper binary is available.
# Parameters: none.
# Returns: 0 when all tools are ready, 1 when lcs-tools is missing (caller skips).
cursor_theme_ensure_tools() {
  if ! need_cmd xcursorgen; then apt_install x11-apps; fi
  if ! declare -F lcs_bin >/dev/null 2>&1; then
    # shellcheck source=lcs_bin.sh
    source "$SCRIPT_DIR/lib/lcs_bin.sh"
  fi
  if ! ensure_lcs_bin; then
    log "warn" "lcs-tools is required to build the Purple Cross cursor — skipping cursor setup"
    return 1
  fi
  return 0
}

# cursor_theme_build_cursor — Extract the cursor source image into a PNG and
#   build the left_ptr cursor with xcursorgen in a fresh build directory.
# Parameters: asset_path - resolved cursor source image; theme_name - cursor
#   theme name (used to derive the theme directories).
# Returns: 0 when the cursor was built, 1 on any failure (caller skips).
cursor_theme_build_cursor() {
  local asset_path="$1"
  local theme_name="$2"
  local theme_dir="$TARGET_HOME/.local/share/icons/$theme_name"
  local cursors_dir="$theme_dir/cursors"
  local default_theme_dir="$TARGET_HOME/.local/share/icons/default"
  local legacy_default_theme_dir="$TARGET_HOME/.icons/default"
  local build_dir="$TARGET_HOME/.cache/isc/purple-cross-cursor-build"

  run_as_target mkdir -p "$TARGET_HOME/.cache/isc"
  rm -rf "$build_dir" 2>/dev/null || true
  run_as_target mkdir -p "$build_dir"

  local png_path="$build_dir/purple-cross.png"
  local hotspot
  log "debug" "configure_purple_cross_default_cursor: using lcs-tools extract-cursor"
  if ! hotspot="$(run_as_target "$CFG_BIN" extract-cursor \
    "$asset_path" "$png_path" "$PURPLE_CROSS_CURSOR_SIZE")"; then
    log "warn" "failed to extract Purple Cross cursor asset — skipping cursor setup"
    return 1
  fi
  run_as_target mkdir -p "$cursors_dir" "$default_theme_dir" "$legacy_default_theme_dir"

  local hotspot_x hotspot_y
  read -r hotspot_x hotspot_y <<<"$hotspot"
  run_as_target tee "$build_dir/cursor.conf" >/dev/null <<EOF
$PURPLE_CROSS_CURSOR_SIZE $hotspot_x $hotspot_y $png_path
EOF

  if ! run_as_target xcursorgen "$build_dir/cursor.conf" "$cursors_dir/left_ptr"; then
    log "warn" "xcursorgen failed to build Purple Cross cursor — skipping cursor setup"
    return 1
  fi
  return 0
}

# cursor_theme_finalize_theme — Alias every cursor role to the built cursor,
#   write the theme index files, expose the legacy ~/.icons path, fix
#   ownership, set the gsettings cursor theme/size, and clean the build
#   directory.
# Parameters: theme_name - cursor theme name.
# Returns: zero.
cursor_theme_finalize_theme() {
  local theme_name="$1"
  local theme_dir="$TARGET_HOME/.local/share/icons/$theme_name"
  local cursors_dir="$theme_dir/cursors"
  local default_theme_dir="$TARGET_HOME/.local/share/icons/default"
  local legacy_default_theme_dir="$TARGET_HOME/.icons/default"
  local legacy_theme_dir="$TARGET_HOME/.icons/$theme_name"
  local legacy_theme_target="../.local/share/icons/$theme_name"
  local build_dir="$TARGET_HOME/.cache/isc/purple-cross-cursor-build"

  link_purple_cross_cursor_aliases "$cursors_dir"
  write_purple_cross_cursor_index "$theme_dir/index.theme" "$theme_name" "Yaru"
  write_purple_cross_cursor_index "$default_theme_dir/index.theme" "Default" "$theme_name"
  write_purple_cross_cursor_index "$legacy_default_theme_dir/index.theme" "Default" "$theme_name"

  log "debug" "configure_purple_cross_default_cursor: linking $legacy_theme_dir to $legacy_theme_target for Xcursor clients"
  rm -rf "$legacy_theme_dir" 2>/dev/null || true
  if ! run_as_target ln -s "$legacy_theme_target" "$legacy_theme_dir"; then
    log "warn" "failed to expose Purple Cross cursor theme at $legacy_theme_dir"
  fi

  chown -R "$TARGET_USER:$TARGET_USER" "$build_dir" "$theme_dir" "$default_theme_dir" 2>/dev/null || true
  chown -R "$TARGET_USER:$TARGET_USER" "$legacy_default_theme_dir" 2>/dev/null || true
  chown -h "$TARGET_USER:$TARGET_USER" "$legacy_theme_dir" 2>/dev/null || true
  user_gsettings set org.gnome.desktop.interface cursor-theme "'$theme_name'" || true
  user_gsettings set org.gnome.desktop.interface cursor-size "$PURPLE_CROSS_CURSOR_SIZE" || true
  run_as_target rm -rf "$build_dir" 2>/dev/null || true
  msg "Purple Cross cursor theme configured"
}
