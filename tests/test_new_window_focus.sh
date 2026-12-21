#!/usr/bin/env bash
# Exercise the installer against real GNOME schemas and a private keyfile.
set -euo pipefail

root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
sandbox="$(mktemp -d)"
trap 'rm -rf -- "$sandbox"' EXIT
export HOME="$sandbox/home" TARGET_HOME_OVERRIDE="$sandbox/home"
export XDG_CONFIG_HOME="$HOME/.config" XDG_STATE_HOME="$HOME/.local/state"
export GSETTINGS_BACKEND=keyfile ISC_RECEIPT_DIR="$sandbox/receipts"
export INSTALLER_NO_REBOOT=1 PATH="$sandbox/bin:/usr/bin:/bin"
unset SUDO_USER ISC_FUNCTIONS_DIR ISC_COMPONENT_LIB_DIR
mkdir -p "$sandbox/bin" "$XDG_CONFIG_HOME"
# Do not let unrelated detectors or a privilege escalation reach the desktop.
for command in gnome-extensions systemctl xrandr sudo; do
  ln -s /usr/bin/false "$sandbox/bin/$command"
done

key=(org.gnome.desktop.wm.preferences focus-new-windows)
initial="$(gsettings get "${key[@]}")"
gsettings set "${key[@]}" smart
gsettings set org.gnome.desktop.wm.preferences focus-mode sloppy
if bash "$root/install.sh" --select new_window_focus,invalid </dev/null; then
  echo 'Invalid selection was accepted' >&2
  exit 1
fi
[[ "$(gsettings get "${key[@]}")" == "'smart'" ]]
if GSETTINGS_BACKEND=memory bash "$root/install.sh" --select new_window_focus </dev/null; then
  echo 'Installer accepted a write that did not persist' >&2
  exit 1
fi
bash "$root/install.sh" --list-components | grep -E '^new_window_focus[[:space:]].*[[:space:]]on$'
python3 - "$root/installation_configs/default.json" <<'PY'
import json
import sys
with open(sys.argv[1], encoding="utf-8") as source:
    assert json.load(source)["components"]["new_window_focus"]["on"] == 1
PY

# Existing launchers may select a GPU backend. Keep the launcher in the
# execution path, including for remote control and Kitten subcommands.
mkdir -p "$HOME/.local/bin"
launcher="$HOME/.local/bin/kitty"
cat > "$sandbox/original" <<'STUB'
#!/bin/bash
printf '%s\n' "$@"
STUB
install -m 755 "$sandbox/original" "$launcher"
for action in --select --select --reconfigure; do
  if [[ "$action" == --reconfigure ]]; then
    gsettings set "${key[@]}" smart
    bash "$root/install.sh" --detect | grep -Fx $'new_window_focus\tabsent'
  fi
  bash "$root/install.sh" "$action" new_window_focus </dev/null
  [[ "$(gsettings get "${key[@]}")" == "'strict'" ]]
  bash "$root/install.sh" --detect | grep -Fx $'new_window_focus\tinstalled'
  for prefix in @ +kitten --version; do
    [[ "$("$launcher" "$prefix" "two words")" == "$prefix"$'\ntwo words' ]]
  done
  mapfile -t argv < <("$launcher" --class kitty-acc-agent-codex bash -c 'two words')
  [[ "${argv[0]}" == +launch && -f "${argv[1]}" ]]
  [[ "${argv[*]:2}" == '--class kitty-acc-agent-codex bash -c two words' && "${#argv[@]}" == 7 ]]
done
bash "$root/install.sh" --uninstall new_window_focus
[[ "$(gsettings get "${key[@]}")" == "$initial" ]]
[[ "$(gsettings get org.gnome.desktop.wm.preferences focus-mode)" == "'sloppy'" ]]
cmp "$launcher" "$sandbox/original"
rm "$launcher"
bash "$root/install.sh" --select new_window_focus
if [[ -x /usr/bin/kitty ]]; then
  "$launcher" --version | grep -i kitty
fi
bash "$root/install.sh" --uninstall new_window_focus
[[ ! -e "$launcher" && ! -L "$launcher" ]]
printf 'PASS: new window focus install, repeat, drift detection, reconfigure and reset\n'
