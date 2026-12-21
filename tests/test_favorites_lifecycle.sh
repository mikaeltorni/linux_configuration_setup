#!/usr/bin/env bash
# Check the public installer lifecycle with a file-backed GNOME settings stub.
set -euo pipefail

root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
sandbox="$(mktemp -d)"
trap 'rm -rf -- "$sandbox"' EXIT
mkdir -p "$sandbox/bin" "$sandbox/target"
export TARGET_HOME_OVERRIDE="$sandbox/target"
export ISC_RECEIPT_DIR="$sandbox/receipts"
export FAVORITES_TEST_STATE="$sandbox/current"
export DBUS_SESSION_BUS_ADDRESS="unix:path=$sandbox/bus"
export PATH="$sandbox/bin:$PATH"

cat >"$sandbox/bin/gsettings" <<'STUB'
#!/usr/bin/env bash
set -eu
[[ "$2" == org.gnome.shell && "$3" == favorite-apps ]] || exit 1
case "$1" in
  get) cat "$FAVORITES_TEST_STATE" ;;
  set)
    [[ "${FAVORITES_TEST_FAIL_WRITE:-0}" == 0 ]] || exit 1
    printf '%s\n' "$4" > "$FAVORITES_TEST_STATE"
    ;;
  reset) printf '%s\n' "['ubuntu-launcher.desktop']" > "$FAVORITES_TEST_STATE" ;;
esac
STUB
chmod +x "$sandbox/bin/gsettings"

printf '%s\n' "['ubuntu-launcher.desktop']" > "$FAVORITES_TEST_STATE"
bash "$root/install.sh" --detect >"$sandbox/detect" 2>"$sandbox/diagnostics"
grep -Fx $'favorites\tabsent' "$sandbox/detect"

CFG_FAVORITES_APPS=alpha.desktop,beta.desktop bash "$root/install.sh" --select favorites </dev/null >"$sandbox/install" 2>&1
grep -Fx "['alpha.desktop', 'beta.desktop']" "$FAVORITES_TEST_STATE"
bash "$root/install.sh" --detect >"$sandbox/detect" 2>"$sandbox/diagnostics"
grep -Fx $'favorites\tinstalled' "$sandbox/detect"

if FAVORITES_TEST_FAIL_WRITE=1 CFG_FAVORITES_APPS=unexpected.desktop bash "$root/install.sh" --reconfigure favorites </dev/null >"$sandbox/install" 2>&1; then
  cat "$sandbox/install" >&2
  exit 1
fi
grep -Fx "['alpha.desktop', 'beta.desktop']" "$FAVORITES_TEST_STATE"
bash "$root/install.sh" --detect >"$sandbox/detect" 2>"$sandbox/diagnostics"
grep -Fx $'favorites\tinstalled' "$sandbox/detect"

printf '%s\n' "['beta.desktop', 'custom.desktop', 'alpha.desktop']" > "$FAVORITES_TEST_STATE"
bash "$root/install.sh" --detect >"$sandbox/detect" 2>"$sandbox/diagnostics"
grep -Fx $'favorites\tinstalled' "$sandbox/detect"

printf '%s\n' "['beta.desktop', 'custom.desktop']" > "$FAVORITES_TEST_STATE"
bash "$root/install.sh" --detect >"$sandbox/detect" 2>"$sandbox/diagnostics"
grep -Fx $'favorites\tabsent' "$sandbox/detect"

CFG_FAVORITES_APPS=alpha.desktop bash "$root/install.sh" --reconfigure favorites </dev/null >"$sandbox/install" 2>&1
grep -Fx "['alpha.desktop']" "$FAVORITES_TEST_STATE"
bash "$root/install.sh" --uninstall favorites </dev/null >"$sandbox/install" 2>&1
bash "$root/install.sh" --detect >"$sandbox/detect" 2>"$sandbox/diagnostics"
grep -Fx $'favorites\tabsent' "$sandbox/detect"
