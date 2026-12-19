#!/usr/bin/env bash
# Verify the screenshot-always-new-area GNOME Shell extension and installer component.
set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
EXT_UUID="screenshot-always-new-area@local"
EXT_SRC="$REPO_DIR/configs/gnome-shell/$EXT_UUID"


# The oversized runner bodies live in the focused sibling module
# screenshot_always_new_area_helpers.sh, sourced here via this file's
# own directory.

# shellcheck source=screenshot_always_new_area_helpers.sh
source "$(dirname "${BASH_SOURCE[0]}")/screenshot_always_new_area_helpers.sh"

# Run the GJS unit tests for the area-selector patch and restore behavior.
# Parameters: ext_src - path to extension source directory. Returns: zero on pass.
run_extension_unit_tests() {
  printf 'ext_src=%s\n' "$1" >&2
  local ext_src="$1"
  run_extension_metadata_check "$ext_src"
  run_extension_gjs_tests "$ext_src"
}

# Exercise the installer component configure, detect, idempotency, and uninstall lifecycle.
# Parameters: repo_dir - repository root directory. Returns: zero on pass.
run_installer_lifecycle_tests() {
  printf 'repo_dir=%s\n' "$1" >&2
  local repo_dir="$1"
  local scratch
  scratch="$(mktemp -d)"
  trap 'rm -rf "$scratch"' RETURN
  mkdir -m 700 "$scratch/runtime" "$scratch/config" "$scratch/home"

  check_screenshot_default_profile "$repo_dir"
  check_screenshot_listed "$repo_dir" "$scratch"
  run_screenshot_lifecycle_session "$repo_dir" "$scratch" "$EXT_UUID"

  printf '0\n' >&2
  return 0
}


run_extension_unit_tests "$EXT_SRC"
run_installer_lifecycle_tests "$REPO_DIR"
printf 'PASS: screenshot_always_new_area extension and installer lifecycle verified.\n'
