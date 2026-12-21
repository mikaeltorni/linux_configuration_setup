#!/usr/bin/env bash
# cursor_theme.sh - Purple Cross cursor theme configuration.
#
# Public functions:
#   - collect_purple_cross_cursor_aliases(): Print cursor roles to alias.
#   - link_purple_cross_cursor_aliases(): Link all cursor roles to Purple Cross.
#   - write_purple_cross_cursor_index(): Write cursor theme inheritance metadata.
#   - configure_purple_cross_default_cursor(): Install the Purple Cross theme.
#
# The oversized configure_purple_cross_default_cursor steps live in the
# focused sibling module cursor_theme_helpers.sh, sourced here via this file's
# own directory.

# shellcheck source=cursor_theme_helpers.sh
source "$(dirname "${BASH_SOURCE[0]}")/cursor_theme_helpers.sh"

PURPLE_CROSS_CURSOR_THEME_NAME="PurpleCrossDefault"
PURPLE_CROSS_CURSOR_SIZE=48
PURPLE_CROSS_CURSOR_DISCOVERY_DIRS=(
  "$TARGET_HOME/.icons"
  "$TARGET_HOME/.local/share/icons"
  /usr/share/icons
  /usr/share/pixmaps
)

PURPLE_CROSS_CURSOR_ALIASES=(
  00000000000000020006000e7e9ffc3f
  00008160000006810000408080010102
  028006030e0e7ebffc7f7070c0600140
  03b6e0fcb3499374a867c041f52298f0
  048008013003cff3c00c801001200000
  08e8e1c95fe2fc01f976f1e063a24ccd
  1081e37283d90000800003c07f3ef6bf
  14fef782d02440884392942c11205230
  2870a09082c103050810ffdffffe0204
  3085a0e285430894940527032f8b26df
  3ecb610c1bf2410f44200f48c40d3599
  4498f0e0c1937ffe01fd06f973665830
  5c6cd98b3f3ebcb1f9c7f1c204630408
  6407b0e94181790501fd1e167b474872
  640fb0e74195791501fd1ed57b41487f
  9081237383d90e509aa00f00170e968f
  9d800788f1b08800ae810202380a0822
  X_cursor
  a2a266d0498c3104214a47bd64ab0fc8
  alias
  all-scroll
  arrow
  base_arrow_down
  base_arrow_up
  based_arrow_down
  based_arrow_up
  bd_double_arrow
  boat
  bottom_left_corner
  bottom_right_corner
  bottom_side
  bottom_tee
  c7088f0f3e6c8088236ef8e1e3e70000
  cell
  center_ptr
  circle
  closedhand
  col-resize
  color-picker
  context-menu
  copy
  cross
  cross_reverse
  crossed_circle
  crosshair
  d9ce0ab605698f320427677b458ad60b
  default
  diamond_cross
  dnd-ask
  dnd-copy
  dnd-link
  dnd-move
  dnd-no-drop
  dnd-none
  dot
  dot_box_mask
  dotbox
  double_arrow
  down-arrow
  draft
  draft_large
  draft_small
  draped_box
  e-resize
  e29285e634086352946a0e7090d73106
  ew-resize
  exchange
  fcf1c3c7cd4491d801f1e1c78f100000
  fcf21c00b30f7e3f83fe0dfd12e71cff
  fd_double_arrow
  fleur
  forbidden
  grab
  grabbing
  gumby
  h_double_arrow
  half-busy
  hand
  hand1
  hand2
  help
  ibeam
  icon
  left-arrow
  left_ptr_help
  left_ptr_watch
  left_side
  left_tee
  link
  ll_angle
  lr_angle
  move
  n-resize
  ne-resize
  nesw-resize
  no-drop
  not-allowed
  ns-resize
  nw-resize
  nwse-resize
  openhand
  pencil
  pirate
  plus
  pointer
  pointer-move
  pointing_hand
  progress
  question_arrow
  right-arrow
  right_ptr
  right_side
  right_tee
  row-resize
  s-resize
  sb_down_arrow
  sb_h_double_arrow
  sb_left_arrow
  sb_right_arrow
  sb_up_arrow
  sb_v_double_arrow
  se-resize
  size-bdiag
  size-fdiag
  size-hor
  size-ver
  size_all
  size_bdiag
  size_fdiag
  size_hor
  size_ver
  split_h
  split_v
  sw-resize
  target
  tcross
  text
  top_left_arrow
  top_left_corner
  top_right_corner
  top_side
  top_tee
  ul_angle
  up-arrow
  ur_angle
  v_double_arrow
  vertical-text
  w-resize
  wait
  watch
  wayland-cursor
  wayland_cursor
  whats_this
  x-cursor
  xterm
  zoom-in
  zoom-out
)

# collect_purple_cross_cursor_aliases - Print unique cursor role names that
#   should resolve to the Purple Cross. Includes a maintained fallback list plus
#   every cursor filename discovered from installed themes, so toolkit-specific
#   roles do not fall back to their original shape.
#   Args: none. Returns: 0.
collect_purple_cross_cursor_aliases() {
  local -A seen=()
  local cursor_name search_root path

  for cursor_name in "${PURPLE_CROSS_CURSOR_ALIASES[@]}"; do
    if [ -n "$cursor_name" ] && [ "$cursor_name" != "left_ptr" ]; then
      seen["$cursor_name"]=1
    fi
  done

  for search_root in "${PURPLE_CROSS_CURSOR_DISCOVERY_DIRS[@]}"; do
    [ -d "$search_root" ] || continue
    while IFS= read -r -d '' path; do
      cursor_name="${path##*/}"
      if [ -n "$cursor_name" ] && [ "$cursor_name" != "left_ptr" ]; then
        seen["$cursor_name"]=1
      fi
    done < <(find "$search_root" -path '*/cursors/*' \( -type f -o -type l \) -print0 2>/dev/null)
  done

  if [ "${#seen[@]}" -eq 0 ]; then
    return 0
  fi
  printf '%s\0' "${!seen[@]}" | sort -z
}

# link_purple_cross_cursor_aliases - Symlink every cursor role name to the built
#   left_ptr cursor so all roles render as the Purple Cross.
#   Args: $1 - cursors directory to populate. Returns: 0.
link_purple_cross_cursor_aliases() {
  local cursors_dir="$1"
  log "debug" "link_purple_cross_cursor_aliases: linking cursor roles in $cursors_dir"
  local cursor_name
  local linked_count=0
  while IFS= read -r -d '' cursor_name; do
    run_as_target ln -sf left_ptr "$cursors_dir/$cursor_name"
    linked_count=$((linked_count + 1))
  done < <(collect_purple_cross_cursor_aliases)
  log "debug" "link_purple_cross_cursor_aliases: linked $linked_count roles in $cursors_dir"
}

# write_purple_cross_cursor_index - Write an index.theme file describing a
#   cursor theme's display name and the theme it inherits from.
#   Args: $1 - index.theme path; $2 - theme name; $3 - inherited theme name.
#   Returns: the exit status of the underlying write.
write_purple_cross_cursor_index() {
  local index_path="$1"
  local name="$2"
  local inherits="$3"

  log "debug" "write_purple_cross_cursor_index: $index_path (Name=$name, Inherits=$inherits)"
  run_as_target tee "$index_path" >/dev/null <<EOF
[Icon Theme]
Name=$name
Inherits=$inherits
EOF
}

# configure_purple_cross_default_cursor - Build and install the Purple Cross
#   cursor theme from the bundled .cur asset, alias every cursor role to it, and
#   set it as the user's cursor theme. Installs xcursorgen (x11-apps) on demand.
#   Args: none.
#   Returns: 0. Logs a warning and returns early if the asset or required tools
#     (lcs-tools, xcursorgen) are missing, so a clean install never aborts here.
configure_purple_cross_default_cursor() {
  msg "Configuring Purple Cross default cursor"

  # The cursor source is user-customizable: CFG_CURSOR_SOURCE_FILE (or an interactive
  # entry) may point at the user's own .cur/.png cursor image; the default is the
  # bundled Purple Cross asset. A leading ~ is expanded for typed paths.
  local asset_path
  cursor_theme_resolve_asset asset_path || return 0

  cursor_theme_ensure_tools || return 0

  local theme_name="$PURPLE_CROSS_CURSOR_THEME_NAME"
  cursor_theme_build_cursor "$asset_path" "$theme_name" || return 0
  cursor_theme_finalize_theme "$theme_name"
}
