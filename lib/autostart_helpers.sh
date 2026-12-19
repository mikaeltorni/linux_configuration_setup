#!/usr/bin/env bash
# autostart_helpers.sh — Step helpers for configure_selected_app_autostart in
# autostart.sh (SRP split of the oversized function). Sourced by the parent via
# the dirname of its BASH_SOURCE; it relies on the parent's environment
# (TARGET_HOME, run_as_target, find_desktop_file_path, log, msg).

# autostart_clear_managed_candidates — Index every launcher this run is
#   authorized to touch into the managed-basenames set and clear each one up
#   front. Removing recognized candidates first adopts launchers written by
#   older per-app installers and guarantees clearing [S] removes the app even
#   when it predates the managed state file.
# Parameters: managed - MANAGED_STARTUP_APPS csv; autostart_dir - target
#   autostart directory; basenames_name - nameref of the associative array to fill.
# Returns: zero.
autostart_clear_managed_candidates() {
  local managed="$1"
  local autostart_dir="$2"
  local basenames_name="$3"
  local -n managed_basenames_ref="$basenames_name"
  local managed_group candidate
  local -a managed_groups=() candidates=()
  IFS=';' read -r -a managed_groups <<<"$managed"
  for managed_group in "${managed_groups[@]}"; do
    IFS='|' read -r -a candidates <<<"$managed_group"
    for candidate in "${candidates[@]}"; do
      [[ "$candidate" == *.desktop && "$candidate" != */* ]] || continue
      managed_basenames_ref["$candidate"]=1
      log "debug" "Removing managed startup candidate before reconciliation: $candidate"
      run_as_target rm -f "$autostart_dir/$candidate"
    done
  done
}

# autostart_preserved_entries — Carry over persisted state rows that this
#   run's metadata does not cover. A partial handoff (a single-component run,
#   a repository subset, or a manual child-installer invocation) only
#   describes part of the user's [s] choices, so anything outside
#   MANAGED_STARTUP_APPS keeps both its launcher and its state row.
# Parameters: state_file - persisted list path; basenames_name - nameref of
#   the managed associative array; preserved_name - nameref of the array to fill.
# Returns: zero.
autostart_preserved_entries() {
  local state_file="$1"
  local basenames_name="$2"
  local preserved_name="$3"
  local -n managed_basenames_ref="$basenames_name"
  local -n preserved_ref="$preserved_name"
  local basename
  if [ -f "$state_file" ]; then
    while IFS= read -r basename; do
      [[ "$basename" == *.desktop && "$basename" != */* ]] || continue
      if [ -z "${managed_basenames_ref[$basename]:-}" ]; then
        log "info" "Preserving startup entry outside this run's managed metadata: $basename"
        preserved_ref+=("$basename")
      fi
    done <"$state_file"
  fi
}

# autostart_clear_legacy_aliases — Remove launcher filenames written by older
#   setup-chain components before the unified [s] selector existed. They are not
#   metadata candidates, so each is tied to the candidate that superseded it
#   and is only cleared when this run actually manages that application; the
#   rows are "alias:anchor|anchor…". Also disables the duplicate EasyEffects
#   user service when this run manages EasyEffects (the selected desktop
#   launcher is now the single source of startup behavior; a running instance
#   is not stopped).
# Parameters: autostart_dir - target autostart directory; basenames_name -
#   nameref of the managed associative array.
# Returns: zero.
autostart_clear_legacy_aliases() {
  local autostart_dir="$1"
  local basenames_name="$2"
  local -n managed_basenames_ref="$basenames_name"
  local legacy_row legacy_alias legacy_anchors legacy_anchor
  local -a candidates=()
  for legacy_row in \
    "gitkraken-autostart.desktop:gitkraken.desktop|gitkraken_gitkraken.desktop" \
    "easyeffects.desktop:com.github.wwmm.easyeffects.desktop|org.gnome.EasyEffects.desktop"; do
    legacy_alias="${legacy_row%%:*}"
    legacy_anchors="${legacy_row#*:}"
    IFS='|' read -r -a candidates <<<"$legacy_anchors"
    for legacy_anchor in "${candidates[@]}"; do
      [ -n "${managed_basenames_ref[$legacy_anchor]:-}" ] || continue
      log "debug" "Removing legacy startup alias $legacy_alias for $legacy_anchor"
      run_as_target rm -f "$autostart_dir/$legacy_alias"
      break
    done
  done
  if [ -n "${managed_basenames_ref[com.github.wwmm.easyeffects.desktop]:-}" ] \
     || [ -n "${managed_basenames_ref[org.gnome.EasyEffects.desktop]:-}" ]; then
    run_as_target systemctl --user disable easyeffects.service >/dev/null 2>&1 || true
  fi
}

# autostart_seed_pending_file — Truncate the pending state file and append the
#   preserved rows to it.
# Parameters: pending_file - pending state path; preserved_name - nameref of the
#   preserved array.
# Returns: zero.
autostart_seed_pending_file() {
  local pending_file="$1"
  local preserved_name="$2"
  local -n preserved_ref="$preserved_name"
  run_as_target sh -c ': > "$1"' _ "$pending_file"
  if [ "${#preserved_ref[@]}" -gt 0 ]; then
    printf '%s\n' "${preserved_ref[@]}" | run_as_target tee -a "$pending_file" >/dev/null
  fi
}

# autostart_install_selected_groups — Install a launcher for each selected
#   group that is present in the managed metadata and append its basename to
#   the pending state file. Groups absent from managed metadata and groups with
#   no installed desktop file are logged and skipped.
# Parameters: selected - SELECTED_STARTUP_APPS csv; managed -
#   MANAGED_STARTUP_APPS csv; autostart_dir - target autostart directory;
#   pending_file - pending state path.
# Returns: zero.
autostart_install_selected_groups() {
  local selected="$1"
  local managed="$2"
  local autostart_dir="$3"
  local pending_file="$4"
  local basename group candidate desktop_src known managed_group
  local -a groups=() candidates=() managed_groups=()
  IFS=';' read -r -a groups <<<"$selected"
  IFS=';' read -r -a managed_groups <<<"$managed"
  for group in "${groups[@]}"; do
    [ -n "$group" ] || continue
    known=0
    for managed_group in "${managed_groups[@]}"; do
      if [ "$group" = "$managed_group" ]; then known=1; break; fi
    done
    if [ "$known" -ne 1 ]; then
      log "warn" "Skipping startup launcher group absent from managed metadata: $group"
      continue
    fi

    desktop_src=""
    IFS='|' read -r -a candidates <<<"$group"
    for candidate in "${candidates[@]}"; do
      [[ "$candidate" == *.desktop && "$candidate" != */* ]] || continue
      if desktop_src="$(find_desktop_file_path "$candidate")"; then
        break
      fi
      desktop_src=""
    done
    if [ -z "$desktop_src" ]; then
      log "warn" "No installed desktop file found for startup launcher group: $group"
      continue
    fi

    basename="$(basename "$desktop_src")"
    log "info" "Installing selected startup entry: $basename"
    run_as_target cp "$desktop_src" "$autostart_dir/$basename"
    run_as_target bash -c '
file="$1"
if grep -q "^X-GNOME-Autostart-enabled=" "$file"; then
  sed -i "s/^X-GNOME-Autostart-enabled=.*/X-GNOME-Autostart-enabled=true/" "$file"
elif grep -q "^\\[Desktop Entry\\]$" "$file"; then
  sed -i "/^\\[Desktop Entry\\]$/a X-GNOME-Autostart-enabled=true" "$file"
else
  printf "X-GNOME-Autostart-enabled=true\\n" >>"$file"
fi
' _ "$autostart_dir/$basename"
    printf '%s\n' "$basename" | run_as_target tee -a "$pending_file" >/dev/null
  done
}
