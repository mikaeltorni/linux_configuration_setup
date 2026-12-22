#!/usr/bin/env bash
# Exercise the public restart method in an isolated GNOME X11 session.
set -euo pipefail

repo="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
scratch="$(mktemp -d)"
trap 'if [[ -n "${server_pid:-}" ]]; then kill "$server_pid" 2>/dev/null || true; wait "$server_pid" 2>/dev/null || true; fi; rm -rf "$scratch"' EXIT
mkdir -m 700 "$scratch/runtime" "$scratch/data" "$scratch/config" "$scratch/home"
"${XVFB:-Xvfb}" -displayfd 3 -screen 0 1024x768x24 -noreset -nolisten tcp \
  3>"$scratch/display" >"$scratch/xvfb.log" 2>&1 &
server_pid=$!
for ((i = 0; i < 50; i++)); do
  [[ ! -s "$scratch/display" ]] || break
  sleep .1
done
if [[ ! -s "$scratch/display" ]]; then cat "$scratch/xvfb.log" >&2; exit 1; fi

env -i PATH="$PATH" USER="$(id -un)" HOME="$scratch/home" DISPLAY=":$(cat "$scratch/display")" \
  XDG_RUNTIME_DIR="$scratch/runtime" XDG_DATA_HOME="$scratch/data" XDG_CONFIG_HOME="$scratch/config" \
  XDG_SESSION_TYPE=x11 LIBGL_ALWAYS_SOFTWARE=1 CFG_BIN="${CFG_BIN:-}" dbus-run-session -- bash -s -- "$repo" "$scratch" <<'SESSION'
set -euo pipefail
repo="$1"
scratch="$2"
uuid=gnome-shell-reload@local
path=/org/gnome/Shell/Restart
interface=org.mtkstack.GnomeShellRestart
trap 'rc=$?; if (( rc )); then tail -45 "$scratch/shell.log" >&2; fi' EXIT

# Use the installer's real component and settings helpers on the private bus.
SCRIPT_DIR="$repo"
CONFIG_DIR="$repo/configs"
TARGET_HOME="$HOME"
TARGET_USER="$USER"
RUNTIME_DIR="$XDG_RUNTIME_DIR"
USER_BUS="$DBUS_SESSION_BUS_ADDRESS"
DISPLAY_VAL="$DISPLAY"
export XDG_DATA_HOME="$HOME/.local/share"
source "$repo/lib/logging.sh"
source "$repo/.installer-support/installer_helpers.sh"
source "$repo/lib/gsettings_helpers.sh"
if [[ -f "$repo/lib/gnome_shell_reload.sh" ]]; then
  source "$repo/lib/gnome_shell_reload.sh"
  gsettings set org.gnome.shell enabled-extensions "['preserve-test@local']"
  gsettings set org.gnome.shell disabled-extensions "['$uuid', 'disabled-test@local']"
  configure_gnome_shell_reload
  configure_gnome_shell_reload
  detect_gnome_shell_reload
  [[ "$(gsettings get org.gnome.shell enabled-extensions)" == "['preserve-test@local', '$uuid']" ]]
  [[ "$(gsettings get org.gnome.shell disabled-extensions)" == "['disabled-test@local']" ]]
fi
# Verify the installed audio has two short tones, two gaps and a long final tone.
python3 - "$XDG_DATA_HOME/gnome-shell-reload/warning.wav" <<'WAV'
import array
import sys
import wave

with wave.open(sys.argv[1], "rb") as audio:
    assert audio.getnchannels() == 1 and audio.getsampwidth() == 2
    rate = audio.getframerate()
    samples = array.array("h", audio.readframes(audio.getnframes()))
if sys.byteorder == "big":
    samples.byteswap()

assert len(samples) == rate * 35 // 10, len(samples) / rate
segments = []
block_frames = rate // 100
for start in range(0, len(samples), block_frames):
    peak = max(abs(value) for value in samples[start:start + block_frames])
    active = peak > 0
    if not segments or active != segments[-1][0]:
        segments.append([active, 0])
    segments[-1][1] += 10

assert segments == [[True, 650], [False, 350], [True, 650], [False, 350], [True, 1500]], segments
peak = max(abs(value) for value in samples)
assert 1700 <= peak <= 2000, peak
WAV

gsettings set org.gnome.mutter dynamic-workspaces false
gsettings set org.gnome.desktop.wm.preferences num-workspaces 4
MUTTER_DEBUG=stack gnome-shell --x11 --sm-disable >"$scratch/shell.log" 2>&1 &
shell_pid=$!

# Read the current GNOME Shell owner on the private bus.
# Parameters: none. Returns: owner reply on stdout and bus command status.
owner() {
  printf 'parameters=none\n' >&2
  local result
  result="$(busctl --user call org.freedesktop.DBus /org/freedesktop/DBus \
    org.freedesktop.DBus GetNameOwner s org.gnome.Shell 2>/dev/null)" || return 1
  printf '%s\n' "$result"
}

before=''
for ((i = 0; i < 120; i++)); do
  kill -0 "$shell_pid"
  before="$(owner 2>/dev/null)" && break
  sleep .1
done
[[ -n "$before" ]]
xmessage -name restart-test -buttons OK:0 'Persistent X11 application' >/dev/null 2>&1 &
client_pid=$!
window=''
for ((i = 0; i < 50; i++)); do
  window="$(xdotool search --onlyvisible --classname "^restart-test$" 2>/dev/null)" && break
  sleep .1
done
[[ -n "$window" ]]

for ((i = 0; i < 40; i++)); do
  if busctl --user introspect org.gnome.Shell "$path" "$interface" 2>/dev/null | grep -q "^.Restart "; then break; fi
  sleep .1
done
# Read the workspace of every test window.
# Parameters: none. Returns: one "window workspace" line per window on stdout.
window_workspaces() {
  printf 'parameters=none\n' >&2
  local id result=''
  for id in "${spread[@]}"; do
    result+="$id $(xdotool get_desktop_for_window "$id" 2>/dev/null || printf 'missing')"$'\n'
  done
  printf '%s' "$result" | tee /dev/stderr
}

# Interleave windows of the active workspace with windows of two others.
spread=()
for ((n = 0; n < 16; n++)); do
  xmessage -name "spread-$n" -buttons OK:0 "Window $n" >/dev/null 2>&1 &
  id=''
  for ((i = 0; i < 50; i++)); do
    id="$(xdotool search --onlyvisible --classname "^spread-$n\$" 2>/dev/null)" && break
    sleep .1
  done
  [[ -n "$id" ]]
  spread+=("$id")
done
for ((n = 0; n < 16; n += 2)); do
  xdotool set_desktop_for_window "${spread[n]}" "$((1 + n / 2 % 2))"
done
sleep 1
workspaces_before="$(window_workspaces 2>/dev/null)"
[[ "$(awk '{print $2}' <<<"$workspaces_before" | sort | uniq -c | xargs)" == '8 0 4 1 4 2' ]]

# Mock audio while exercising the installed script against the real private Shell.
restart="$HOME/.local/bin/gnome-shell-reload"
[[ -x "$restart" ]] || { printf 'Installer did not deploy %s\n' "$restart" >&2; exit 1; }
export AUDIO_LOG="$scratch/audio" OWNER_BEFORE="$before"
mkdir "$scratch/bin"
cat >"$scratch/bin/paplay" <<'AUDIO'
#!/usr/bin/env bash
set -euo pipefail
# The warning WAV is the last argument; playback must stay clearly audible
# but below full volume (paplay scale 0...65536: louder than the too-quiet
# 19661, quieter than the original full 65536).
[[ -s "${@: -1}" ]]
volume=''
for arg in "$@"; do
  case "$arg" in
    --volume=*) volume="${arg#--volume=}" ;;
  esac
done
[[ "$volume" =~ ^[0-9]+$ ]] && (( volume > 19661 && volume < 65536 ))
[[ "$(busctl --user call org.freedesktop.DBus /org/freedesktop/DBus \
  org.freedesktop.DBus GetNameOwner s org.gnome.Shell)" == "$OWNER_BEFORE" ]]
printf 'playback started\n' >>"$AUDIO_LOG"
[[ "${TEST_AUDIO_FAIL:-0}" == 0 ]]
sleep .2
[[ "$(busctl --user call org.freedesktop.DBus /org/freedesktop/DBus \
  org.freedesktop.DBus GetNameOwner s org.gnome.Shell)" == "$OWNER_BEFORE" ]]
printf 'playback completed\n' >>"$AUDIO_LOG"
AUDIO
chmod +x "$scratch/bin/paplay"
export PATH="$scratch/bin:$PATH"

if "$restart" unexpected; then exit 1; fi
[[ ! -e "$AUDIO_LOG" ]]
if TEST_AUDIO_FAIL=1 "$restart"; then exit 1; fi
[[ "$(cat "$AUDIO_LOG")" == 'playback started' ]]
[[ "$(owner)" == "$before" ]]
: >"$AUDIO_LOG"
"$restart"
[[ "$(cat "$AUDIO_LOG")" == $'playback started\nplayback completed' ]]

after=''
for ((i = 0; i < 150; i++)); do
  after="$(owner 2>/dev/null)" || after=''
  if [[ -n "$after" && "$after" != "$before" ]] &&
     busctl --user introspect org.gnome.Shell "$path" "$interface" 2>/dev/null | grep -q "^.Restart "; then break; fi
  sleep .1
done
[[ -n "$after" && "$after" != "$before" ]]
busctl --user introspect org.gnome.Shell "$path" "$interface" | grep "^.Restart "
kill -0 "$client_pid"
for ((i = 0; i < 50; i++)); do
  workspaces_after="$(window_workspaces 2>/dev/null)"
  [[ "$workspaces_after" == "$workspaces_before" ]] && break
  sleep .1
done
diff <(printf '%s\n' "$workspaces_before") <(printf '%s\n' "$workspaces_after")
# Restacks of mapped windows wait for a display frame on NVIDIA, so startup must not
# lower every visible window again for each window of another workspace.
restacks="$(awk '/Running GNOME Shell/ {n = 0} /Predicting: (RAISE_ABOVE|LOWER_BELOW)/ {n++} END {print n + 0}' "$scratch/shell.log")"
printf 'Startup restacks: %s\n' "$restacks"
((restacks < 60)) || { printf 'Too many startup restacks: %s\n' "$restacks" >&2; exit 1; }
xwininfo -id "$window" | grep -q "Map State: IsViewable"
[[ "$(gsettings get org.gnome.shell disable-user-extensions)" == false ]]
[[ "$(gdbus call --session --dest org.gnome.Shell --object-path /org/gnome/Shell \
  --method org.gnome.Shell.Eval '1 + 1')" == "(false, '')" ]]
uninstall_gnome_shell_reload
[[ "$(gsettings get org.gnome.shell enabled-extensions)" == "['preserve-test@local']" ]]
[[ ! -e "$XDG_DATA_HOME/gnome-shell/extensions/$uuid" ]]
[[ ! -e "$restart" ]]
[[ ! -e "$XDG_DATA_HOME/gnome-shell-reload/warning.wav" ]]
for ((i = 0; i < 50; i++)); do
  if ! busctl --user introspect org.gnome.Shell "$path" "$interface" 2>/dev/null | grep -q '^.Restart '; then break; fi
  sleep .1
done
if busctl --user call org.gnome.Shell "$path" "$interface" Restart; then exit 1; fi
printf 'Restarted Shell (%s -> %s), preserved window %s, and Eval stayed locked.\n' "$before" "$after" "$window"
SESSION
