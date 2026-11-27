#!/usr/bin/env bash
# Verify the public refresh component with temporary GNOME and X11 state.
set -euo pipefail
root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
sandbox="$(mktemp -d)"
trap 'rm -rf -- "$sandbox"' EXIT
mkdir -p "$sandbox/bin" "$sandbox/target"
export PATH="$sandbox/bin:$PATH" TARGET_HOME_OVERRIDE="$sandbox/target"
export ISC_RECEIPT_DIR="$sandbox/receipts" DBUS_SESSION_BUS_ADDRESS="unix:path=$sandbox/bus"
export DISPLAY_REFRESH_TEST_DIR="$sandbox"
export XDG_SESSION_TYPE=x11 INSTALLER_NO_REBOOT=1

cat > "$sandbox/bin/gsettings" <<'STUB'
#!/usr/bin/env bash
set -eu
[[ "$2" == org.gnome.mutter && "$3" == experimental-features ]] || exit 1
case "$1" in
  get) cat "$DISPLAY_REFRESH_TEST_DIR/features" ;;
  set) printf '%s\n' "$4" > "$DISPLAY_REFRESH_TEST_DIR/features" ;;
esac
STUB

cat > "$sandbox/bin/xrandr" <<'STUB'
#!/usr/bin/env bash
set -eu
if [[ $1 == --query ]]; then
  printf 'DP-1 connected primary 1920x1080+0+0\n'
  if grep -q '^DP-1 ' "$DISPLAY_REFRESH_TEST_DIR/applied"; then
    printf '   1920x1080  60.00+  144.00*\n'
  else
    printf '   1920x1080  60.00*+  144.00\n'
  fi
  printf 'HDMI-2 connected 1280x720+1920+0\n'
  printf '   1280x720  75.00*+  60.00\n'
  printf 'DP-3 connected\n'
  printf '   1920x1080  144.00+\n'
  printf 'DP-4 disconnected\n'
  printf '   1920x1080  240.00\n'
else
  [[ "$1" == --output && "$3" == --mode && "$5" == --rate ]]
  printf '%s %s %s\n' "$2" "$4" "$6" >> "$DISPLAY_REFRESH_TEST_DIR/applied"
fi
STUB
chmod +x "$sandbox/bin/gsettings" "$sandbox/bin/xrandr"

printf '%s\n' "['variable-refresh-rate']" > "$sandbox/features"
: > "$sandbox/applied"
bash "$root/install.sh" --select display_refresh </dev/null >"$sandbox/install" 2>&1
grep -Fx 'DP-1 1920x1080 144.00' "$sandbox/applied"
[[ $(wc -l < "$sandbox/applied") == 1 ]]
grep -Fx '[]' "$sandbox/features"
bash "$root/install.sh" --detect >"$sandbox/detect" 2>"$sandbox/detect.stderr"
grep -Fx $'display_refresh\tinstalled' "$sandbox/detect"

: > "$sandbox/applied"
bash "$root/install.sh" --detect >"$sandbox/detect" 2>"$sandbox/detect.stderr"
grep -Fx $'display_refresh\tabsent' "$sandbox/detect"

XDG_SESSION_TYPE=wayland bash "$root/install.sh" --select display_refresh </dev/null >"$sandbox/install" 2>&1
[[ ! -s "$sandbox/applied" ]]
grep -Fx "['variable-refresh-rate']" "$sandbox/features"
XDG_SESSION_TYPE=wayland bash "$root/install.sh" --detect >"$sandbox/detect" 2>"$sandbox/detect.stderr"
grep -Fx $'display_refresh\tinstalled' "$sandbox/detect"
