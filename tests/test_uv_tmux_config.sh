#!/usr/bin/env bash
# Regression tests for UV and tmux configuration assets owned by this repo.
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
TARGET_HOME="$(mktemp -d)"
trap 'rm -rf "$TARGET_HOME"' EXIT
TARGET_USER="$(id -un)"
CONFIG_DIR="$ROOT_DIR/configs"

msg() { :; }
log() { :; }
run_as_target() {
  # Skip the networked UV bootstrap; execute deterministic file operations.
  [[ "${1:-}" == bash ]] && return 0
  "$@"
}

source "$ROOT_DIR/lib/gnome_desktop.sh"
source "$ROOT_DIR/lib/system_config.sh"

configure_uv_autostart
configure_tmux_defaults

diff -q "$CONFIG_DIR/uv/uv.toml" "$TARGET_HOME/.config/uv/uv.toml" >/dev/null
diff -q "$CONFIG_DIR/tmux/.tmux.conf" "$TARGET_HOME/.tmux.conf" >/dev/null
grep -qx 'set -g history-limit 2147483647' "$TARGET_HOME/.tmux.conf"

# Repeated deployment must reproduce the same files without failure.
configure_uv_autostart
configure_tmux_defaults
diff -q "$CONFIG_DIR/uv/uv.toml" "$TARGET_HOME/.config/uv/uv.toml" >/dev/null
diff -q "$CONFIG_DIR/tmux/.tmux.conf" "$TARGET_HOME/.tmux.conf" >/dev/null
grep -qx 'set -g history-limit 2147483647' "$TARGET_HOME/.tmux.conf"

printf 'test_uv_tmux_config.sh: all assertions passed\n'

# ── Pinned, hash-verified UV install (no piped astral.sh installer) ──────────
echo ""
echo "--- configure_uv_autostart uses a pinned sha256-verified GitHub release ---"

GNOME_DESKTOP_LIB="$ROOT_DIR/lib/gnome_desktop.sh"
if grep -Fq 'astral.sh/uv/install.sh |' "$GNOME_DESKTOP_LIB"; then
  echo "FAIL: gnome_desktop.sh still pipes astral.sh/uv/install.sh into sh" >&2
  exit 1
fi
echo "PASS: no 'astral.sh/uv/install.sh |' pipe remains in gnome_desktop.sh"
grep -Fq 'bf65ac1a0af10f92c522d91ac096c7c0a39657647b155577e7836c2cbbb4526c' "$GNOME_DESKTOP_LIB" \
  || { echo "FAIL: pinned uv 0.13.10 sha256 constant missing from gnome_desktop.sh" >&2; exit 1; }
echo "PASS: pinned sha256 constant bf65ac1a…4526c is present"
grep -Fq '0.13.10' "$GNOME_DESKTOP_LIB" \
  || { echo "FAIL: pinned uv version 0.13.10 missing from gnome_desktop.sh" >&2; exit 1; }
echo "PASS: pinned uv version 0.13.10 is present"
grep -Fq 'https://github.com/astral-sh/uv/releases/download/' "$GNOME_DESKTOP_LIB" \
  || { echo "FAIL: GitHub releases download URL missing from gnome_desktop.sh" >&2; exit 1; }
echo "PASS: download URL points at GitHub releases"
grep -Fq 'uv-x86_64-unknown-linux-gnu.tar.gz' "$GNOME_DESKTOP_LIB" \
  || { echo "FAIL: uv tarball asset name missing" >&2; exit 1; }
echo "PASS: tarball asset is uv-x86_64-unknown-linux-gnu.tar.gz"
grep -Fq 'sha256' "$GNOME_DESKTOP_LIB" \
  || { echo "FAIL: sha256 verification missing" >&2; exit 1; }
echo "PASS: sha256 verification is performed before install"

# Functional check: the pinned pipeline installs uv+uvx only when the tarball
# hash matches the pin, and installs nothing on mismatch.
UV_FIXTURE="$(mktemp -d)"
trap 'rm -rf "$TARGET_HOME" "$UV_FIXTURE"' EXIT
mkdir -p "$UV_FIXTURE/uv-x86_64-unknown-linux-gnu"
printf '#!/bin/sh\necho uv 0.13.10\n' >"$UV_FIXTURE/uv-x86_64-unknown-linux-gnu/uv"
printf '#!/bin/sh\necho uvx 0.13.10\n' >"$UV_FIXTURE/uv-x86_64-unknown-linux-gnu/uvx"
tar -czf "$UV_FIXTURE/uv.tar.gz" -C "$UV_FIXTURE" uv-x86_64-unknown-linux-gnu
FIXTURE_SHA256="$(sha256sum "$UV_FIXTURE/uv.tar.gz" | cut -d' ' -f1)"
printf '%s  uv.tar.gz\n' "$FIXTURE_SHA256" >"$UV_FIXTURE/uv.tar.gz.sha256"

run_as_target() {
  # Execute locally with the isolated target home, like the real runner.
  HOME="$TARGET_HOME" "$@"
}

# Matching pin: uv and uvx land in ~/.local/bin.
UV_TARBALL_URL="file://$UV_FIXTURE/uv.tar.gz"
UV_TARBALL_SHA256="$FIXTURE_SHA256"
configure_uv_autostart
test -x "$TARGET_HOME/.local/bin/uv" || { echo "FAIL: uv not installed on matching sha256" >&2; exit 1; }
test -x "$TARGET_HOME/.local/bin/uvx" || { echo "FAIL: uvx not installed on matching sha256" >&2; exit 1; }
echo "PASS: uv and uvx installed into ~/.local/bin when the sha256 matches the pin"

# Mismatched pin: nothing is installed.
rm -rf "$TARGET_HOME/.local/bin"
UV_TARBALL_SHA256="0000000000000000000000000000000000000000000000000000000000000000"
configure_uv_autostart
if [ -e "$TARGET_HOME/.local/bin/uv" ] || [ -e "$TARGET_HOME/.local/bin/uvx" ]; then
  echo "FAIL: uv/uvx installed despite sha256 mismatch" >&2
  exit 1
fi
echo "PASS: sha256 mismatch installs nothing (fail closed)"

# The stale GUI autostart entry is still removed on every run.
mkdir -p "$TARGET_HOME/.config/autostart"
touch "$TARGET_HOME/.config/autostart/uv-python.desktop"
UV_TARBALL_URL="file://$UV_FIXTURE/uv.tar.gz"
UV_TARBALL_SHA256="$FIXTURE_SHA256"
configure_uv_autostart
test ! -e "$TARGET_HOME/.config/autostart/uv-python.desktop" \
  || { echo "FAIL: stale uv autostart entry was not removed" >&2; exit 1; }
echo "PASS: uv-python.desktop autostart entry is removed"

printf 'test_uv_tmux_config.sh: all assertions passed (including pinned uv install)\n'
