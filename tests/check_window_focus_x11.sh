#!/usr/bin/env bash
# Run only through linux_automatic_window_tiling/tests/run_isolated_gnome.sh.
set -euo pipefail
[[ "$XDG_RUNTIME_DIR" == */awt-gnome-test-*/session && "$DISPLAY" != :0 &&
   "$GSETTINGS_BACKEND" == keyfile && "$HOME" == "$RUNTIME_DIRECTORY/home" ]]
unset WINDOWID KITTY_LISTEN_ON KITTY_WINDOW_ID TMUX TMUX_PANE
root="$(cd -- "$(dirname -- "$0")/.." && pwd)"
export PATH="$HOME/.local/bin:/usr/bin:/bin" TARGET_HOME_OVERRIDE="$HOME"
gsettings set org.gnome.desktop.interface enable-animations false
bash "$root/install.sh" --select new_window_focus </dev/null
gnome-shell --x11 --sm-disable &
for i in {1..100}; do
  if xprop -root _NET_SUPPORTING_WM_CHECK | grep -q 'window id'; then break; fi
  sleep .1
done
sleep 3
busctl --user set-property org.gnome.Shell /org/gnome/Shell org.gnome.Shell OverviewActive b false
sleep .5
xmessage -name typing -buttons OK -geometry 350x200+50+50 'Original typing window' &
anchor="$(timeout 8 xdotool search --onlyvisible --sync --classname '^typing$')"
for class in kitty-acc-agent-codex kitty-agent-ca kitty ordinary; do
  timeout 4 xdotool windowactivate --sync "$anchor"
  sleep .25
  [[ "$(xdotool getactivewindow)" == "$anchor" ]]
  stdbuf -oL xev -id "$anchor" -event focus >"$HOME/events" &
  watcher=$!
  sleep .1
  case "$class" in
    ordinary)
      python3 -c 'import gi; gi.require_version("Gtk","3.0"); from gi.repository import Gtk
w=Gtk.Window()
w.set_wmclass("ordinary","ordinary")
w.show_all()
Gtk.main()' & ;;
    kitty) kitty sleep 40 & ;;
    *) kitty --class "$class" sleep 40 & ;;
  esac
  win="$(timeout 8 xdotool search --onlyvisible --sync --class "^$class$")"
  sleep .8
  kill -0 "$watcher"
  kill "$watcher"
  echo "class=$class anchor=$anchor new=$win active=$(xdotool getactivewindow)"
  if grep -q FocusOut "$HOME/events"; then
    cat "$HOME/events"
    exit 1
  fi
  [[ "$win" != "$anchor" && "$(xdotool getactivewindow)" == "$anchor" ]]
  timeout 4 xdotool windowactivate --sync "$win"
  [[ "$(xdotool getactivewindow)" == "$win" ]]
done
echo 'PASS: new windows kept focus with the original app until explicit selection'
