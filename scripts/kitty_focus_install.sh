#!/usr/bin/env bash
# Called as the desktop user by the focus component. A relative symlink
# distinguishes our entry point from a launcher the user installed later.
set -eu
bin="$2/.local/bin"
lib="$2/.local/lib/linux-configuration-setup"
launcher="$bin/kitty"
previous="$bin/.kitty-before-new-window-focus"
link="../lib/linux-configuration-setup/kitty-focus"
source_dir="$(dirname -- "$0")"
managed=false
if [[ "$(readlink -- "$launcher" || true)" == "$link" ]]; then
  managed=true
fi

case "$1" in
  install)
    if ! "$managed"; then
      if [[ -e "$previous" || -L "$previous" ]]; then
        echo "Preserving conflicting Kitty launchers in $bin" >&2
        exit 1
      fi
      if [[ -e "$launcher" || -L "$launcher" ]]; then
        [[ -f "$launcher" && -x "$launcher" ]] || exit 1
      elif [[ ! -x /usr/bin/kitty ]]; then
        exit 0
      fi
    fi
    mkdir -p "$bin" "$lib"
    install -m 755 "$source_dir/kitty-focus" "$lib/kitty-focus"
    install -m 644 "$source_dir/kitty_focus.py" "$lib/kitty_focus.py"
    if ! "$managed"; then
      if [[ -e "$launcher" ]]; then
        mv -T -- "$launcher" "$previous"
      fi
      if ! ln -sT -- "$link" "$launcher"; then
        if [[ -e "$previous" ]]; then mv -nT -- "$previous" "$launcher"; fi
        exit 1
      fi
    fi
    ;;
  detect)
    if "$managed"; then
      [[ -x "$launcher" && -r "$lib/kitty_focus.py" ]]
    else
      [[ ! -e "$launcher" && ! -e /usr/bin/kitty && ! -e "$previous" ]]
    fi
    ;;
  remove)
    if "$managed"; then
      if [[ -e "$previous" || -L "$previous" ]]; then
        mv -T -- "$previous" "$launcher"
      else
        rm -- "$launcher"
      fi
      rm -f -- "$lib/kitty-focus" "$lib/kitty_focus.py"
    fi
    ;;
  *) exit 2 ;;
esac
