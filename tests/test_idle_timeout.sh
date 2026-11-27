#!/usr/bin/env bash
# test_idle_timeout.sh - Tests for the idl idle display-off CLI and its
# idle_timeout installer component (deploy, detect, uninstall).

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TARGET_HOME="/tmp/test-idle-timeout-home-$$"
TARGET_USER="$(id -un)"
STUB_BIN="/tmp/test-idle-timeout-bin-$$"
IDL_TEST_STATE="/tmp/test-idle-timeout-state-$$"

cleanup() {
  rm -rf "$TARGET_HOME" "$STUB_BIN" "$IDL_TEST_STATE"
}
trap cleanup EXIT

mkdir -p "$TARGET_HOME" "$STUB_BIN"
printf '900\n' > "$IDL_TEST_STATE"

# Stub gsettings backed by a state file: get/set/reset idle-delay only.
cat > "$STUB_BIN/gsettings" <<'EOF'
#!/usr/bin/env bash
state="${IDL_TEST_STATE:?state file missing}"
case "${1:-}" in
  get)
    printf 'uint32 %s\n' "$(cat "$state")"
    ;;
  set)
    num="${4##* }"
    printf '%s\n' "$num" > "$state"
    ;;
  reset)
    printf '900\n' > "$state"
    ;;
  list-keys)
    printf 'idle-delay\n'
    ;;
  *)
    exit 1
    ;;
esac
EOF
chmod +x "$STUB_BIN/gsettings"

export IDL_TEST_STATE
export PATH="$STUB_BIN:$PATH"

source "${ISC_FUNCTIONS_DIR:-$SCRIPT_DIR/.installer-support}/installer_helpers.sh"
source "$SCRIPT_DIR/lib/helpers.sh"
source "$SCRIPT_DIR/lib/idle_timeout.sh"
source "$SCRIPT_DIR/lib/lifecycle.sh"

# Harness stubs: run everything against the temp HOME, stay non-root, stay quiet.
run_as_target() { HOME="$TARGET_HOME" "$@"; }
is_root() { return 1; }
msg() { :; }
log() { :; }

PASS=0
FAIL=0

check() {
  local description="$1" expected="$2" actual="$3"
  if [ "$expected" = "$actual" ]; then
    printf '  PASS: %s\n' "$description"
    PASS=$((PASS + 1))
  else
    printf '  FAIL: %s (expected %s, got %s)\n' "$description" "$expected" "$actual"
    FAIL=$((FAIL + 1))
  fi
}

state_value() { cat "$IDL_TEST_STATE"; }

IDL="$SCRIPT_DIR/scripts/idl"

echo "=========================================="
echo "  idl CLI behavior (stub gsettings)"
echo "=========================================="

out="$("$IDL" 20 2>/dev/null)"; rc=$?
check "idl 20 exits 0" 0 "$rc"
check "idl 20 writes 1200 s" 1200 "$(state_value)"
case "$out" in *"20 idle minute"*) check "idl 20 reports 20 minutes" ok ok;; *) check "idl 20 reports 20 minutes" ok "missing: $out";; esac

out="$("$IDL" 0 2>/dev/null)"; rc=$?
check "idl 0 exits 0" 0 "$rc"
check "idl 0 writes 0 s (disabled)" 0 "$(state_value)"
case "$out" in *"disabled"*) check "idl 0 reports disabled" ok ok;; *) check "idl 0 reports disabled" ok "missing: $out";; esac

"$IDL" 20 >/dev/null 2>&1
out="$("$IDL" 2>/dev/null)"; rc=$?
check "bare idl exits 0" 0 "$rc"
case "$out" in *"20 idle minute"*) check "bare idl prints current 20 minutes" ok ok;; *) check "bare idl prints current 20 minutes" ok "missing: $out";; esac

rc=0; "$IDL" abc >/dev/null 2>&1 || rc=$?
check "idl abc exits non-zero" 2 "$rc"
check "idl abc leaves state unchanged" 1200 "$(state_value)"

rc=0; "$IDL" -3 >/dev/null 2>&1 || rc=$?
check "idl -3 exits non-zero" 2 "$rc"

rc=0; "$IDL" 5 6 >/dev/null 2>&1 || rc=$?
check "idl 5 6 (extra operand) exits non-zero" 2 "$rc"

rc=0; "$IDL" 71582789 >/dev/null 2>&1 || rc=$?
check "idl >uint32-range minutes exits non-zero" 2 "$rc"
check "overflow attempt leaves state unchanged" 1200 "$(state_value)"

"$IDL" 71582788 >/dev/null 2>&1; rc=$?
check "idl at max minutes (uint32 fits) exits 0" 0 "$rc"
check "idl max writes 4294967280 s" 4294967280 "$(state_value)"

echo ""
echo "=========================================="
echo "  idle_timeout component lifecycle"
echo "=========================================="

configure_idle_timeout >/dev/null 2>&1; rc=$?
check "configure_idle_timeout exits 0" 0 "$rc"
[ -x "$TARGET_HOME/.local/bin/idl" ] && check "helper deployed executable to ~/.local/bin/idl" ok ok \
  || check "helper deployed executable to ~/.local/bin/idl" ok missing

detect_idle_timeout && rc=0 || rc=$?; check "detect_idle_timeout sees installed helper" 0 "$rc"
rm -f "$TARGET_HOME/.local/bin/idl"
detect_idle_timeout && rc=0 || rc=$?; check "detect_idle_timeout reports absent helper" 1 "$rc"

configure_idle_timeout >/dev/null 2>&1
printf '1200\n' > "$IDL_TEST_STATE"
uninstall_idle_timeout >/dev/null 2>&1; rc=$?
check "uninstall_idle_timeout exits 0" 0 "$rc"
[ ! -e "$TARGET_HOME/.local/bin/idl" ] && check "uninstall removes the helper" ok ok \
  || check "uninstall removes the helper" ok "still present"
check "uninstall resets idle-delay to default" 900 "$(state_value)"

echo ""
echo "Results: $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
