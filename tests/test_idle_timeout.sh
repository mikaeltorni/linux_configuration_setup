#!/usr/bin/env bash
# test_idle_timeout.sh - Tests for the idl / idlm idle display-off CLIs, the
# mute-aware watcher tick logic, and the idle_timeout installer component
# (deploy, detect, uninstall).

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TARGET_HOME="/tmp/test-idle-timeout-home-$$"
TARGET_USER="$(id -un)"
STUB_BIN="/tmp/test-idle-timeout-bin-$$"
IDL_TEST_STATE="/tmp/test-idle-timeout-state-$$"
IDL_TEST_SETCOUNT="/tmp/test-idle-timeout-setcount-$$"
IDL_TEST_MUTE="/tmp/test-idle-timeout-mute-$$"
IDL_CONFIG_FILE_TEST="$TARGET_HOME/.config/linux-configuration-setup/idle-timeout.env"

cleanup() {
  rm -rf "$TARGET_HOME" "$STUB_BIN" "$IDL_TEST_STATE" "$IDL_TEST_SETCOUNT" "$IDL_TEST_MUTE"
}
trap cleanup EXIT

mkdir -p "$TARGET_HOME" "$STUB_BIN"
printf '900\n' > "$IDL_TEST_STATE"
printf '0\n' > "$IDL_TEST_SETCOUNT"
printf 'no\n' > "$IDL_TEST_MUTE"

# Stub gsettings backed by state files: get/set/reset idle-delay, counting sets.
cat > "$STUB_BIN/gsettings" <<'EOF'
#!/usr/bin/env bash
state="${IDL_TEST_STATE:?}"; cnt="${IDL_TEST_SETCOUNT:?}"
case "${1:-}" in
  get)
    printf 'uint32 %s\n' "$(cat "$state")"
    ;;
  set)
    [ ! -e "$state.reject" ] || exit 1
    num="${4##* }"
    printf '%s\n' "$num" > "$state"
    n="$(cat "$cnt" 2>/dev/null || printf '0')"
    printf '%s\n' "$((n + 1))" > "$cnt"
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
# Stub pactl reporting the mute state from a file.
cat > "$STUB_BIN/pactl" <<'EOF'
#!/usr/bin/env bash
if [ -f "${IDL_TEST_MUTE:?}" ] && grep -qx yes "$IDL_TEST_MUTE"; then
  printf 'Mute: yes\n'
else
  printf 'Mute: no\n'
fi
EOF
chmod +x "$STUB_BIN/gsettings" "$STUB_BIN/pactl"

export IDL_TEST_STATE IDL_TEST_SETCOUNT IDL_TEST_MUTE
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
systemctl() { :; }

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
set_count() { cat "$IDL_TEST_SETCOUNT"; }
set_mute() { printf '%s\n' "$1" > "$IDL_TEST_MUTE"; }
config_value() { sed -n "s/^$1=//p" "$IDL_CONFIG_FILE_TEST" 2>/dev/null | tail -n1; }

# The native program acts on its file name, so link it under each command name.
PROGRAM="$(bash "$SCRIPT_DIR/scripts/build_lcs_tools.sh" --bin idle-timeout --print)"
COMMANDS="$STUB_BIN/commands"
mkdir -p "$COMMANDS"
for name in idl idlm idlm-watcher; do ln -s "$PROGRAM" "$COMMANDS/$name"; done

# run_idl CMD ARGS... — run a command against the temp HOME.
# Parameters: command name and operands. Returns: command status.
run_idl() {
  local cmd="$1"; shift
  HOME="$TARGET_HOME" "$COMMANDS/$cmd" "$@"
}

echo "=========================================="
echo "  idl / idlm CLI behavior (stub gsettings+pactl)"
echo "=========================================="

out="$(run_idl idl 20 2>/dev/null)"; rc=$?
check "idl 20 (unmuted) exits 0" 0 "$rc"
check "idl 20 records IDL_MINUTES=20" 20 "$(config_value IDL_MINUTES)"
check "idl 20 applies 1200 s while unmuted" 1200 "$(state_value)"

out="$(run_idl idlm 5 2>/dev/null)"; rc=$?
check "idlm 5 exits 0" 0 "$rc"
check "idlm 5 records IDLM_MINUTES=5" 5 "$(config_value IDLM_MINUTES)"
check "idlm 5 does not touch live delay while unmuted" 1200 "$(state_value)"

out="$(run_idl idl 2>/dev/null)"; rc=$?
check "bare idl exits 0" 0 "$rc"
case "$out" in *"configured 20 minute(s)"*) check "bare idl prints configured 20" ok ok;; *) check "bare idl prints configured 20" ok "missing: $out";; esac

out="$(run_idl idlm 2>/dev/null)"; rc=$?
check "bare idlm exits 0" 0 "$rc"
case "$out" in *"configured 5 minute(s)"*) check "bare idlm prints configured 5" ok ok;; *) check "bare idlm prints configured 5" ok "missing: $out";; esac

rc=0; run_idl idl abc >/dev/null 2>&1 || rc=$?
check "idl abc exits 2" 2 "$rc"
rc=0; run_idl idlm -1 >/dev/null 2>&1 || rc=$?
check "idlm -1 exits 2" 2 "$rc"
rc=0; run_idl idl 1 2 >/dev/null 2>&1 || rc=$?
check "idl 1 2 (extra operand) exits 2" 2 "$rc"
rc=0; run_idl idlm 71582789 >/dev/null 2>&1 || rc=$?
check "idlm over uint32 range exits 2" 2 "$rc"
rc=0; run_idl idl 99999999999999999999999 >/dev/null 2>&1 || rc=$?
check "idl beyond every integer type exits 2" 2 "$rc"
check "invalid inputs leave live delay unchanged" 1200 "$(state_value)"
check "invalid inputs leave IDL_MINUTES unchanged" 20 "$(config_value IDL_MINUTES)"

rc=0; run_idl idl 08 >/dev/null 2>&1 || rc=$?
check "idl 08 is decimal and exits 0" 0 "$rc"
check "idl 08 applies 480 s" 480 "$(state_value)"

set_mute yes
out="$(run_idl idlm 1 2>/dev/null)"; rc=$?
check "idlm 1 while muted exits 0" 0 "$rc"
check "idlm 1 applies 60 s while muted" 60 "$(state_value)"

out="$(run_idl idl 30 2>/dev/null)"; rc=$?
check "idl 30 while muted exits 0" 0 "$rc"
check "idl 30 records IDL_MINUTES=30" 30 "$(config_value IDL_MINUTES)"
check "idl 30 does not override muted live delay" 60 "$(state_value)"

out="$(run_idl idlm 0 2>/dev/null)"; rc=$?
check "idlm 0 while muted exits 0" 0 "$rc"
check "idlm 0 applies 0 s (sleep disabled while muted)" 0 "$(state_value)"

echo ""
echo "=========================================="
echo "  watcher (mute-change apply)"
echo "=========================================="

# wait_for_state SECONDS — wait up to 8 s for the stub delay, longer than one poll.
# Parameters: expected delay. Returns: zero and prints the last delay.
wait_for_state() {
  local _
  for _ in {1..80}; do
    [ "$(state_value)" != "$1" ] || break
    sleep 0.1
  done
  state_value
}

run_idl idlm 1 >/dev/null 2>&1   # IDLM_MINUTES=1
run_idl idl 30 >/dev/null 2>&1   # IDL_MINUTES=30 (still muted from above)
printf '0\n' > "$IDL_TEST_SETCOUNT"
printf '77\n' > "$IDL_TEST_STATE"
HOME="$TARGET_HOME" "$COMMANDS/idlm-watcher" >"$STUB_BIN/watcher.log" 2>&1 &
watcher=$!
check "first poll applies idlm value (60 s)" 60 "$(wait_for_state 60)"
sleep 5.5
check "unchanged mute does not rewrite" 1 "$(set_count)"
# The watcher retries a rejected write instead of forgetting the change.
touch "$IDL_TEST_STATE.reject"
set_mute no
sleep 5.5
check "rejected write leaves the delay" 60 "$(state_value)"
rm "$IDL_TEST_STATE.reject"
check "unmute applies idl value (1800 s)" 1800 "$(wait_for_state 1800)"
check "mute change wrote again" 2 "$(set_count)"
kill "$watcher"; wait "$watcher" 2>/dev/null || true
check "watcher logs only applied changes" 2 "$(wc -l < "$STUB_BIN/watcher.log")"

# Default idlm=1 when no config file exists at all.
rm -f "$IDL_CONFIG_FILE_TEST"
set_mute yes
HOME="$TARGET_HOME" "$COMMANDS/idlm-watcher" >/dev/null 2>&1 &
watcher=$!
check "missing config applies default idlm 1 (60 s)" 60 "$(wait_for_state 60)"
kill "$watcher"; wait "$watcher" 2>/dev/null || true

echo ""
echo "=========================================="
echo "  idle_timeout component lifecycle"
echo "=========================================="

rm -rf "$TARGET_HOME"
mkdir -p "$TARGET_HOME"
mkdir -p "$TARGET_HOME/.local/libexec/linux-configuration-setup"
touch "$TARGET_HOME/.local/libexec/linux-configuration-setup/idl-common.sh"
printf '900\n' > "$IDL_TEST_STATE"

configure_idle_timeout >/dev/null 2>&1; rc=$?
check "configure_idle_timeout exits 0" 0 "$rc"
[ -x "$TARGET_HOME/.local/bin/idl" ] && check "idl deployed executable" ok ok || check "idl deployed executable" ok missing
[ -x "$TARGET_HOME/.local/bin/idlm" ] && check "idlm deployed executable" ok ok || check "idlm deployed executable" ok missing
[ ! -e "$TARGET_HOME/.local/libexec/linux-configuration-setup/idl-common.sh" ] && check "old shared shell code removed" ok ok || check "old shared shell code removed" ok "still present"
[ -x "$TARGET_HOME/.local/libexec/linux-configuration-setup/idlm-watcher" ] && check "watcher deployed executable" ok ok || check "watcher deployed executable" ok missing
[ -f "$TARGET_HOME/.config/systemd/user/idlm-watcher.service" ] && check "watcher unit deployed" ok ok || check "watcher unit deployed" ok missing
check "config init IDL_MINUTES from live 900 s" 15 "$(config_value IDL_MINUTES)"
check "config init IDLM_MINUTES defaults to 1" 1 "$(config_value IDLM_MINUTES)"

detect_idle_timeout && rc=0 || rc=$?
check "detect_idle_timeout sees installed component" 0 "$rc"
rm -f "$TARGET_HOME/.config/systemd/user/idlm-watcher.service"
detect_idle_timeout && rc=0 || rc=$?
check "detect_idle_timeout reports missing unit" 1 "$rc"

configure_idle_timeout >/dev/null 2>&1
printf '1200\n' > "$IDL_TEST_STATE"
uninstall_idle_timeout >/dev/null 2>&1; rc=$?
check "uninstall_idle_timeout exits 0" 0 "$rc"
[ ! -e "$TARGET_HOME/.local/bin/idl" ] && [ ! -e "$TARGET_HOME/.local/bin/idlm" ] && check "uninstall removes both helpers" ok ok || check "uninstall removes both helpers" ok "still present"
[ ! -e "$TARGET_HOME/.config/systemd/user/idlm-watcher.service" ] && check "uninstall removes unit" ok ok || check "uninstall removes unit" ok "still present"
[ ! -e "$IDL_CONFIG_FILE_TEST" ] && check "uninstall removes state file" ok ok || check "uninstall removes state file" ok "still present"
check "uninstall resets idle-delay to default" 900 "$(state_value)"

echo ""
echo "Results: $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
