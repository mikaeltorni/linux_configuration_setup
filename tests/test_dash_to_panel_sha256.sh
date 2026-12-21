#!/usr/bin/env bash
# test_dash_to_panel_sha256.sh — Mandatory sha256 pinning of the Dash-to-Panel
# release archive. The downloaded zip must match the pinned
# CFG_DASH_TO_PANEL_EXTENSION_SHA256 before unzip; a mismatch or an empty pin fails
# the install closed (nothing is extracted or installed).

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WORK="$(mktemp -d)"
TARGET_HOME="$WORK/target-home"
mkdir -p "$TARGET_HOME"
trap 'rm -rf "$WORK"' EXIT

TARGET_USER="$(id -un)"
CONFIG_DIR="$SCRIPT_DIR/configs"
RUNTIME_DIR="$WORK/runtime"
DISPLAY_VAL=":0"
USER_BUS="unix:path=$RUNTIME_DIR/bus"
SESSION_TYPE="x11"
# Keep every ~ expansion inside the sandbox for the duration of this test.
export HOME="$TARGET_HOME"

msg() { printf 'msg: %s\n' "$*"; }
log() { :; }
apt_install() { :; }
run_as_target() { HOME="$TARGET_HOME" "$@"; }

source "$SCRIPT_DIR/lib/dash_to_panel.sh"

PASS=0
FAIL=0
pass() { echo "  PASS: $1"; PASS=$((PASS + 1)); }
fail() { echo "  FAIL: $1"; FAIL=$((FAIL + 1)); }

echo "=========================================="
echo "  Dash-to-Panel sha256 Pin Tests"
echo "=========================================="

echo ""
echo "--- source-level pin wiring ---"
D2P_LIB="$SCRIPT_DIR/lib/dash_to_panel.sh"
if grep -qi 'verification disabled' "$D2P_LIB"; then
  fail "the 'verification disabled' comment is gone"
else
  pass "the 'verification disabled' comment is gone"
fi
grep -Fq '1a91f6f1952821b8cb66b745f5633bd8c1d04e3fa6fb4787af2fba7dfb55e3e4' "$D2P_LIB" \
  && pass "default v73 sha256 pin 1a91f6f1…55e3e4 is present" \
  || fail "default v73 sha256 pin 1a91f6f1…55e3e4 is present"
grep -Fq 'CFG_DASH_TO_PANEL_EXTENSION_URL' "$D2P_LIB" \
  && pass "CFG_DASH_TO_PANEL_EXTENSION_URL override is retained" \
  || fail "CFG_DASH_TO_PANEL_EXTENSION_URL override is retained"
grep -Fq 'CFG_DASH_TO_PANEL_EXTENSION_SHA256' "$D2P_LIB" \
  && pass "CFG_DASH_TO_PANEL_EXTENSION_SHA256 override hook is present" \
  || fail "CFG_DASH_TO_PANEL_EXTENSION_SHA256 override hook is present"
grep -Fq 'DASH_TO_PANEL_DEFAULT_EXTENSION_URL="https://github.com/home-sweet-gnome/dash-to-panel/releases/download/v73/dash-to-panel%40jderose9.github.com_v73.zip"' "$D2P_LIB" \
  && pass "default extension URL is a plain pinned constant" \
  || fail "default extension URL is a plain pinned constant"
grep -Fq 'DASH_TO_PANEL_DEFAULT_EXTENSION_SHA256="1a91f6f1952821b8cb66b745f5633bd8c1d04e3fa6fb4787af2fba7dfb55e3e4"' "$D2P_LIB" \
  && pass "default extension sha256 is a plain pinned constant" \
  || fail "default extension sha256 is a plain pinned constant"
grep -Fq 'not set to a matching override' "$D2P_LIB" \
  && pass "URL/SHA256 pair rule is wired in d2p_download_install" \
  || fail "URL/SHA256 pair rule is wired in d2p_download_install"
grep -Fq 'sha256sum "$zip_file"' "$D2P_LIB" \
  && pass "the downloaded zip is hashed with sha256sum before unzip" \
  || fail "the downloaded zip is hashed with sha256sum before unzip"
# The sha256 check must run before the unzip call in d2p_download_install.
verify_line="$(grep -n 'actual_sha256.*D2P_EXT_SHA256\|sha256sum "$zip_file"' "$D2P_LIB" | head -1 | cut -d: -f1)"
unzip_line="$(grep -n 'unzip -qo "$zip_file"' "$D2P_LIB" | head -1 | cut -d: -f1)"
if [ -n "$verify_line" ] && [ -n "$unzip_line" ] && [ "$verify_line" -lt "$unzip_line" ]; then
  pass "sha256 verification (line $verify_line) runs before unzip (line $unzip_line)"
else
  fail "sha256 verification (line $verify_line) runs before unzip (line $unzip_line)"
fi

echo ""
echo "--- empty pin fails closed before any download ---"
CURL_LOG="$WORK/curl.log"
: >"$CURL_LOG"
curl() {
  printf 'curl %s\n' "$*" >>"$CURL_LOG"
  local out="" args=("$@")
  local i
  for i in "${!args[@]}"; do
    if [ "${args[$i]}" = "-o" ]; then out="${args[$((i + 1))]}"; fi
  done
  printf 'fake archive bytes' >"$out"
  return 0
}
CFG_DASH_TO_PANEL_EXTENSION_SHA256=""
D2P_EXT_SHA256=""
if d2p_download_install 2>/dev/null; then
  fail "empty CFG_DASH_TO_PANEL_EXTENSION_SHA256 must abort the install"
else
  pass "empty CFG_DASH_TO_PANEL_EXTENSION_SHA256 aborts the install (fail closed)"
fi
if [ -s "$CURL_LOG" ]; then
  fail "no download may happen when the pin is empty"
else
  pass "no download happens when the pin is empty"
fi
if [ -e "$(d2p_ext_dir)/metadata.json" ]; then
  fail "nothing may be extracted when the pin is empty"
else
  pass "nothing is extracted when the pin is empty"
fi
unset -f curl

echo ""
echo "--- pair rule: a lone URL override is refused before any download ---"
CURL_LOG="$WORK/curl-pair.log"
: >"$CURL_LOG"
curl() {
  printf 'curl %s\n' "$*" >>"$CURL_LOG"
  local out="" args=("$@")
  local i
  for i in "${!args[@]}"; do
    if [ "${args[$i]}" = "-o" ]; then out="${args[$((i + 1))]}"; fi
  done
  printf 'unpaired archive bytes' >"$out"
  return 0
}
D2P_EXT_URL="https://example.invalid/dash-to-panel-unpaired.zip"
D2P_EXT_SHA256="$DASH_TO_PANEL_DEFAULT_EXTENSION_SHA256"
if d2p_download_install 2>/dev/null; then
  fail "an unpaired URL override must abort the install"
else
  pass "an unpaired URL override aborts the install (fail closed)"
fi
if [ -s "$CURL_LOG" ]; then
  fail "no download may happen for an unpaired URL override"
else
  pass "no download happens for an unpaired URL override"
fi
if [ -e "$(d2p_ext_dir)/metadata.json" ]; then
  fail "nothing may be extracted for an unpaired URL override"
else
  pass "nothing is extracted for an unpaired URL override"
fi
unset -f curl

echo ""
echo "--- sha256 mismatch aborts before extraction ---"
curl() {
  local out="" args=("$@")
  local i
  for i in "${!args[@]}"; do
    if [ "${args[$i]}" = "-o" ]; then out="${args[$((i + 1))]}"; fi
  done
  printf 'tampered archive bytes' >"$out"
  return 0
}
# Paired override: URL differs from the default and the sha256 override is a
# different value, so the pair rule passes and the hash check itself must fire.
D2P_EXT_URL="https://example.invalid/dash-to-panel.zip"
D2P_EXT_SHA256="0000000000000000000000000000000000000000000000000000000000000000"
if d2p_download_install 2>/dev/null; then
  fail "sha256 mismatch must abort the install"
else
  pass "sha256 mismatch aborts the install"
fi
if [ -e "$(d2p_ext_dir)/metadata.json" ]; then
  fail "a mismatched archive must not be extracted"
else
  pass "a mismatched archive is not extracted"
fi
unset -f curl

echo ""
echo "--- matching pin installs the archive ---"
ZIP_DIR="$WORK/zip-src/$D2P_EXT_ID"
mkdir -p "$ZIP_DIR"
printf '{"uuid":"%s","shell-version":[46]}\n' "$D2P_EXT_ID" >"$ZIP_DIR/metadata.json"
printf '// appIcons\n' >"$ZIP_DIR/appIcons.js"
ZIP_FILE="$WORK/dash-to-panel-test.zip"
( cd "$WORK/zip-src" && zip -qr "$ZIP_FILE" "$D2P_EXT_ID" )
ZIP_SHA256="$(sha256sum "$ZIP_FILE" | cut -d' ' -f1)"
D2P_EXT_URL="file://$ZIP_FILE"
D2P_EXT_SHA256="$ZIP_SHA256"
if d2p_download_install; then
  pass "d2p_download_install succeeds when the sha256 matches the pin"
else
  fail "d2p_download_install succeeds when the sha256 matches the pin"
fi
if [ -f "$(d2p_ext_dir)/metadata.json" ] && [ -f "$(d2p_ext_dir)/appIcons.js" ]; then
  pass "verified archive is extracted into the extension directory"
else
  fail "verified archive is extracted into the extension directory"
fi

echo ""
echo "Results: $PASS passed, $FAIL failed"
if [ "$FAIL" -gt 0 ]; then
  exit 1
fi
