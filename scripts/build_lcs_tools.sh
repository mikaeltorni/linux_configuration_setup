#!/usr/bin/env bash
# build_lcs_tools.sh — Build the lcs-tools Rust binary for installers and CI.
#
# Preference order:
#   1. Local cargo/rustc (PATH or ~/.cargo/bin) — always run incremental
#      `cargo build --release` then install into dist/lcs-tools.
#   2. Existing fresh dist/lcs-tools only when cargo is unavailable and sources
#      are not newer than the binary (offline / no-toolchain fallback).
#   3. Docker/Podman rust:1.99.1-bookworm image when cargo is missing.
#
# Usage:
#   bash scripts/build_lcs_tools.sh           # build into dist/lcs-tools
#   bash scripts/build_lcs_tools.sh --print   # print path to binary (build if needed)

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
DIST_DIR="$REPO_ROOT/dist"
BIN_NAME=lcs-tools
PRINT_ONLY=0
RUST_IMAGE="${CFG_RUST_IMAGE:-rust:1.99.1-bookworm}"

log() { printf '[build_lcs_tools] %s\n' "$*" >&2; }

# shellcheck source=../.installer-support/rust_build_helpers.sh
source "$REPO_ROOT/.installer-support/rust_build_helpers.sh"

# Describe the accepted native builder flags.
# Parameters: none. Returns: zero after stderr usage output.
usage() {
  cat >&2 <<'EOF'
Usage: bash scripts/build_lcs_tools.sh [--bin lcs-tools|gdm-x11|keyring-snapshot|desktop-config|desktop-stall-capture|desktop-restart-record|activate-passwordless-keyring|idle-timeout] [--print]

Build the selected native configuration helper into dist/.
With --print, also write the absolute binary path to stdout.
EOF
}

# Parse complete raw flags before running build or install operations.
# Parameters: command tokens. Returns: zero on valid flags, one on usage error.
parse_build_args() {
  while [ $# -gt 0 ]; do
    case "$1" in
      --print) PRINT_ONLY=1; shift ;;
      --bin)
        case "${2:-}" in
          lcs-tools|gdm-x11|keyring-snapshot|desktop-config|desktop-stall-capture|desktop-restart-record|activate-passwordless-keyring|idle-timeout) BIN_NAME="$2"; shift 2 ;;
          *) log "Unknown or missing binary name"; usage; return 1 ;;
        esac ;;
      -h|--help) usage; exit 0 ;;
      *) log "Unknown argument: $1"; usage; return 1 ;;
    esac
  done
}

# Publish a complete executable without overwriting a working copy on failure.
# Parameters: $1 - built binary path.
# Returns: zero after atomic replacement, nonzero on staging or rename failure.
publish_binary() (
  printf 'publish_binary source=%s\n' "$1" >&2
  local staged
  mkdir -p "$DIST_DIR"
  staged="$(mktemp "$DIST_DIR/.$BIN_NAME.XXXXXXXX")"
  trap 'rm -f -- "$staged"' EXIT
  install -m 0755 "$1" "$staged"
  mv -fT -- "$staged" "$DIST_BIN"
  trap - EXIT
  printf 'publish_binary status=0\n' >&2
)

# Compile and copy the selected binary using the invoker's established toolchain.
# Parameters: none; BIN_NAME selects the target. Returns: build/install status.
build_with_cargo() {
  printf "build_with_cargo parameters=none\n" >&2
  log "Building with local cargo…"
  (
    cd "$REPO_ROOT"
    cargo build --locked --release --bin "$BIN_NAME"
    publish_binary "${CARGO_TARGET_DIR:-target}/release/$BIN_NAME"
  )
  printf "build_with_cargo status=0\n" >&2
}

# Compile and copy the selected binary using the existing container fallback.
# Parameters: $1 - available engine selected by the caller.
# Returns: zero after building and publishing the selected binary.
build_with_container() {
  printf "build_with_container engine=%s\n" "$1" >&2
  local engine="$1"
  log "Building with $engine ($RUST_IMAGE)…"
  mkdir -p "$DIST_DIR" "$REPO_ROOT/target"
  "$engine" run --rm \
    --user "$(id -u):$(id -g)" \
    -e CARGO_HOME=/src/.cargo-container \
    -e CARGO_TARGET_DIR=/src/target \
    -v "$REPO_ROOT:/src:rw" \
    -w /src \
    "$RUST_IMAGE" \
    cargo build --locked --release --bin "$BIN_NAME" || exit $?
  publish_binary "$TARGET_BIN"
  printf "build_with_container status=0\n" >&2
}

# Build and validate the selected command through the existing preference order.
# Parameters: none; parsed globals identify paths. Returns: build/install status.
build_release() {
  printf "build_release parameters=none\n" >&2
  local engine newer
  if ensure_cargo_on_path; then
    build_with_cargo
  elif dist_is_fresh; then
    log "Using existing $DIST_BIN (cargo unavailable; sources not newer)"
  elif engine="$(container_engine)"; then
    build_with_container "$engine"
  elif have_binary "$TARGET_BIN"; then
    if ! newer="$(find "$REPO_ROOT/src" "$REPO_ROOT/Cargo.toml" "$REPO_ROOT/Cargo.lock" \
         -type f -newer "$TARGET_BIN" -print -quit)" || [[ -n $newer ]]; then
      log "Cannot promote stale $TARGET_BIN (sources are newer; install cargo or docker/podman)."
      exit 1
    fi
    log "WARNING: promoting existing $TARGET_BIN without rebuild (no cargo/container)"
    publish_binary "$TARGET_BIN"
  else
    log "Cannot build $BIN_NAME: install cargo (rustup or apt install cargo) or docker/podman."
    exit 1
  fi

  if ! have_binary "$DIST_BIN"; then
    log "Build finished but $DIST_BIN is missing or not executable."
    exit 1
  fi

  reclaim_build_artifacts_for_invoker || exit 1

  if [ "$PRINT_ONLY" -eq 1 ]; then
    printf '%s\n' "$DIST_BIN"
  else
    log "Ready: $DIST_BIN"
  fi
  printf "build_release status=0\n" >&2
}

# Parse complete raw tokens and delegate compilation/delivery.
# Parameters: command tokens. Returns: build/delivery status.
main() {
  parse_build_args "$@" || return $?
  DIST_BIN="$DIST_DIR/$BIN_NAME"
  TARGET_BIN="$REPO_ROOT/target/release/$BIN_NAME"
  build_release
}

main "$@"
