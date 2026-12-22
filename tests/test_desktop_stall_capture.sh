#!/usr/bin/env bash
# test_desktop_stall_capture.sh — classify/dump logic for stall episode capture.
# Run with: bash tests/test_desktop_stall_capture.sh
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=/dev/null
source "$ROOT_DIR/scripts/desktop_stall_capture.sh"

passed=0
failed=0

check() {
  local description="$1"
  shift
  echo -n "  $description... "
  if "$@"; then
    echo PASS
    passed=$((passed + 1))
  else
    echo FAIL
    failed=$((failed + 1))
  fi
}

dfp_loop_dumps_once_over_threshold() {
  local tmp
  tmp="$(mktemp -d)"
  (
    CFG_STALL_STATE_DIR="$tmp"
    STATE_DIR="$tmp"
    EPISODE_DIR="$tmp/episodes"
    LOG_FILE="$tmp/stall.log"
    COOLDOWN_SEC=0
    DFP_THRESHOLD=5
    DFP_SECOND=""
    DFP_COUNT=0
    LAST_DUMP_EPOCH=0
    mkdir -p "$EPISODE_DIR"
    dump_episode() { printf '%s\n' "$1" >>"$tmp/reasons"; }
    local i
    for i in 1 2 3 4 5 6; do
      process_journal_line "2026-09-15T11:44:28+03:00 host NVIDIA(GPU-0): Samsung (DFP-0): connected"
    done
    grep -q "dfp_probe_loop" "$tmp/reasons"
  )
  local status=$?
  rm -rf "$tmp"
  return "$status"
}

interceptor_hotplug_dumps() {
  local tmp
  tmp="$(mktemp -d)"
  (
    CFG_STALL_STATE_DIR="$tmp"
    STATE_DIR="$tmp"
    EPISODE_DIR="$tmp/episodes"
    LOG_FILE="$tmp/stall.log"
    COOLDOWN_SEC=0
    LAST_DUMP_EPOCH=0
    dump_episode() { printf '%s\n' "$1" >>"$tmp/reasons"; }
    process_journal_line "2026-09-15T11:44:07+03:00 host (II) config/udev: Adding input device section-interceptor (/dev/input/event256)"
    grep -qx "pa_uinput_hotplug" "$tmp/reasons"
  )
  local status=$?
  rm -rf "$tmp"
  return "$status"
}

dump_now_writes_episode_file() {
  local tmp
  tmp="$(mktemp -d)"
  CFG_STALL_STATE_DIR="$tmp" STATE_DIR="$tmp" EPISODE_DIR="$tmp/episodes" \
    LOG_FILE="$tmp/stall.log" COOLDOWN_SEC=0 LAST_DUMP_EPOCH=0 \
    "$ROOT_DIR/scripts/desktop_stall_capture.sh" --dump-now "unit-test"
  local count
  count="$(find "$tmp/episodes" -type f | wc -l)"
  latest="$(readlink "$tmp/latest.txt" 2>/dev/null || true)"
  rm -rf "$tmp"
  [ "$count" -ge 1 ] && [[ "$latest" == episodes/* ]]
}

# A Shell restart line starts one recording; repeats while it runs do not.
# Parameters: none. Returns: zero when exactly one recording started.
shell_restart_starts_one_recording() {
  printf 'parameters=none\n' >&2
  local tmp status=0 line; tmp=$(mktemp -d)
  printf '#!/usr/bin/env bash\necho "$1" >> "%s/calls"\nexec sleep 2\n' "$tmp" > "$tmp/record"
  chmod +x "$tmp/record"
  line="2026-12-22T10:14:46+02:00 host polkitd[1]: Unregistered Authentication Agent for unix-session:2 (system bus name :1.1)"
  (
    export CFG_STALL_STATE_DIR="$tmp" CFG_STALL_RECORD_CMD="$tmp/record"
    # shellcheck source=/dev/null
    source "$ROOT_DIR/scripts/desktop_stall_capture.sh"
    process_journal_line "${line/Unregistered/Registered}"
    process_journal_line "$line"
    process_journal_line "$line"
    sleep 0.5
  ) || status=1
  [[ "$(cat "$tmp/calls" 2>/dev/null)" == "$tmp/restarts" ]] || status=1
  rm -rf "$tmp"
  printf '%s\n' "$status" >&2
  return "$status"
}

# The recorder notices a screen change on a private X server.
# Parameters: none. Returns: zero when samples and a changed region are written.
recorder_writes_screen_changes() {
  printf 'parameters=none\n' >&2
  local tmp status=0 server display file xvfb="${XVFB:-$(command -v Xvfb || true)}"
  if [[ -z "$xvfb" ]]; then
    printf 'SKIP: Xvfb is not installed\n' >&2
    return 0
  fi
  tmp=$(mktemp -d)
  "$xvfb" -displayfd 9 -screen 0 800x600x24 -nolisten tcp 9> "$tmp/display" 2>/dev/null &
  server=$!
  for _ in {1..50}; do [[ -s "$tmp/display" ]] && break; sleep 0.1; done
  display=":$(tr -d '\n' < "$tmp/display")"
  ( sleep 1.5; DISPLAY="$display" xsetroot -solid red ) &
  DISPLAY="$display" timeout 20 python3 "$ROOT_DIR/scripts/desktop_restart_record.py" "$tmp/out" --seconds 3 2>/dev/null || status=1
  file=$(find "$tmp/out" -name '*.tsv' 2>/dev/null | head -1)
  [[ -n "$file" ]] && (( $(grep -vc '^#' "$file") >= 4 )) && grep -q '/middle' "$file" || status=1
  kill "$server" 2>/dev/null || true
  wait 2>/dev/null || true
  rm -rf "$tmp"
  printf '%s\n' "$status" >&2
  return "$status"
}

check "DFP loop at threshold dumps an episode" dfp_loop_dumps_once_over_threshold
check "interceptor udev add dumps an episode" interceptor_hotplug_dumps
check "--dump-now writes an episode file" dump_now_writes_episode_file
check "Shell restart starts one recording" shell_restart_starts_one_recording
check "recorder writes screen changes" recorder_writes_screen_changes

echo
echo "Results: $passed passed, $failed failed"
[ "$failed" -eq 0 ]
