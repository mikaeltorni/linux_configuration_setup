#!/usr/bin/env bash
# idlm-watcher.sh — keep the idle display-off delay matched to the mute state.
#
# Installed by linux_configuration_setup (component: idle_timeout) as
# ~/.local/libexec/linux-configuration-setup/idlm-watcher and run by the
# idlm-watcher.service systemd user unit. Every few seconds it checks whether
# the default sink is muted (pactl, amixer fallback) and, on a change, applies
# the matching configured delay (idl while unmuted, idlm while muted) to
# org.gnome.desktop.session idle-delay. Runs entirely in the user session; no
# sudo.

set -u

source "${CFG_IDL_COMMON:-$HOME/.local/libexec/linux-configuration-setup/idl-common.sh}"

last=""
while :; do
  idlm_watcher_tick "$last"
  last="$IDLM_NOW"
  sleep 5
done
