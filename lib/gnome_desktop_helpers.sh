#!/usr/bin/env bash
# gnome_desktop_helpers.sh — Step helpers for configure_favorites in
# gnome_desktop.sh (SRP split of the oversized function). Sourced by the
# parent via the dirname of its BASH_SOURCE; it relies on the parent's
# globals (FAVORITES_STATE_FILE) and on lib/helpers.sh / gnome_desktop.sh
# functions (first_existing_desktop, favorite_app_managed_desktop_ids,
# resolve_user_value, user_gsettings, run_as_target, join_as_gsettings_array,
# parse_gsettings_string_array, log, msg).

# favorite_managed_reconcile_ids — Compute the comma-separated managed
#   favourite id list reconciled on upgrade: the master handoff value when
#   set, otherwise the ids derived from installations_setup metadata, always
#   including the removed System Monitor pin so upgrades unpin it.
# Parameters: managed - MANAGED_FAVORITE_APPS value (may be empty).
# Returns: zero; prints the reconcile id list on stdout.
favorite_managed_reconcile_ids() {
  local managed_reconcile_ids="$1"
  if [ -z "$managed_reconcile_ids" ]; then
    managed_reconcile_ids="$(favorite_app_managed_desktop_ids)"
    [ -n "$managed_reconcile_ids" ] && \
      log "info" "Derived managed dock favourites from installations_setup metadata"
  fi
  managed_reconcile_ids="${managed_reconcile_ids:+$managed_reconcile_ids,}org.gnome.SystemMonitor.desktop"
  printf '%s' "$managed_reconcile_ids"
}

# gnome_desktop_add_favorite — Append the first installed candidate to the
#   FAVORITES-style list named by list_name.
# Parameters: list_name - nameref of the destination array; remaining args are
#   candidate desktop IDs. Returns: zero (never fails the caller under set -e
#   when an app is absent).
gnome_desktop_add_favorite() {
  local list_name="$1"
  shift
  printf 'candidates=%s\n' "$*" >&2
  local -n favorites_list="$list_name"
  local entry
  entry="$(first_existing_desktop "$@")"
  [ -n "${entry:-}" ] && favorites_list+=("$entry")
  printf '0\n' >&2
  return 0
}

# gnome_desktop_collect_selected_favorites — Append the master-selected
#   program favourites (managed handoff, legacy handoff, or the standalone
#   default candidate groups) to the list named by list_name.
# Parameters: selected - SELECTED_FAVORITE_APPS csv; managed -
#   MANAGED_FAVORITE_APPS csv; list_name - nameref of the destination array.
# Returns: zero.
gnome_desktop_collect_selected_favorites() {
  local selected_program_favorites="$1"
  local managed_program_favorites="$2"
  local list_name="$3"
  if [ -n "$managed_program_favorites" ]; then
    # Master handoff owns program favourites. Baseline utilities stay above;
    # selected rows may be empty when every [f] marker is cleared.
    local selected_entry
    local -a _selected_program_favorites=()
    if [ -n "$selected_program_favorites" ]; then
      IFS=', ' read -r -a _selected_program_favorites <<<"$selected_program_favorites"
      for selected_entry in "${_selected_program_favorites[@]}"; do
        [ -n "$selected_entry" ] && gnome_desktop_add_favorite "$list_name" "$selected_entry"
      done
    fi
  elif [ -n "$selected_program_favorites" ]; then
    # Legacy master handoff without managed metadata: keep baseline utilities and
    # add only the selected program .desktop ids.
    local selected_entry
    local -a _selected_program_favorites=()
    IFS=', ' read -r -a _selected_program_favorites <<<"$selected_program_favorites"
    for selected_entry in "${_selected_program_favorites[@]}"; do
      [ -n "$selected_entry" ] && gnome_desktop_add_favorite "$list_name" "$selected_entry"
    done
  else
    # No master handoff (standalone run): rebuild the same default app dock the
    # master installer would forward by consuming linux_installations_setup's
    # favourite-component contract, keeping that repo the single source of truth.
    # Each candidate group lists .desktop alternatives; the first installed one
    # is pinned.
    local candidate_group
    local -a _candidates
    while IFS= read -r candidate_group; do
      [ -n "$candidate_group" ] || continue
      _candidates=()
      IFS=', ' read -r -a _candidates <<<"$candidate_group"
      [ "${#_candidates[@]}" -gt 0 ] && gnome_desktop_add_favorite "$list_name" "${_candidates[@]}"
    done < <(favorite_app_candidate_groups default)
  fi
}

# favorites_default_csv — Join the list entries into a comma-separated string
#   used as the interactive default.
# Parameters: list_name - nameref of the source array.
# Returns: zero; prints the csv on stdout.
favorites_default_csv() {
  local list_name="$1"
  local -n favorites_ref="$list_name"
  local default_csv="" entry
  for entry in "${favorites_ref[@]}"; do
    [ -n "$entry" ] || continue
    default_csv="${default_csv:+$default_csv,}$entry"
  done
  printf '%s' "$default_csv"
}

# reconcile_managed_favorites — Merge the currently-set favourites that are
#   not installer-managed (for example user-pinned PWAs) into the list,
#   dropping managed ids so the obsolete System Monitor pin is removed.
# Parameters: list_name - nameref of the FAVORITES array to rewrite;
#   managed_reconcile_ids - csv of managed desktop ids.
# Returns: zero.
reconcile_managed_favorites() {
  local list_name="$1"
  local managed_reconcile_ids="$2"
  local -n favorites_ref="$list_name"
  local current_raw managed_entry preserved_entry merged_entry
  local -a current_favorites=() managed_ids=() preserved=() merged=()
  local -A managed_set=() merged_set=()

  current_raw="$(user_gsettings get org.gnome.shell favorite-apps 2>/dev/null || true)"
  if [[ "$current_raw" == \[* ]]; then
    mapfile -t current_favorites < <(parse_gsettings_string_array "$current_raw")
  fi
  IFS=', ' read -r -a managed_ids <<<"$managed_reconcile_ids"
  for managed_entry in "${managed_ids[@]}"; do
    [ -n "$managed_entry" ] && managed_set[$managed_entry]=1
  done
  for preserved_entry in "${current_favorites[@]}"; do
    [ -n "$preserved_entry" ] || continue
    [[ -n "${managed_set[$preserved_entry]:-}" ]] && continue
    preserved+=("$preserved_entry")
  done
  for merged_entry in "${favorites_ref[@]}" "${preserved[@]}"; do
    [ -n "$merged_entry" ] || continue
    [[ -n "${merged_set[$merged_entry]:-}" ]] && continue
    merged_set[$merged_entry]=1
    merged+=("$merged_entry")
  done
  favorites_ref=("${merged[@]}")
  log "info" "Reconciled dock favorites: preserved ${#preserved[@]} unmanaged entries"
}

# apply_favorites_list — Persist the required favourites to the state file and
#   apply the resolved list through gsettings, cleaning up the pending file on
#   failure.
# Parameters: list_name - nameref of the resolved FAVORITES array;
#   required_name - nameref of the required favourites array;
#   result_name - nameref receiving the apply status.
# Returns: zero; the status is reported through result_name.
apply_favorites_list() {
  local list_name="$1"
  local required_name="$2"
  local result_name="$3"
  local -n favorites_ref="$list_name"
  local -n required_ref="$required_name"
  local -n result_ref="$result_name"
  result_ref=0
  if [ "${#favorites_ref[@]}" -gt 0 ]; then
    local pending
    if run_as_target mkdir -p "${FAVORITES_STATE_FILE%/*}" &&
       pending="$(run_as_target mktemp "$FAVORITES_STATE_FILE.XXXXXXXX")"; then
      if printf '%s\n' "${required_ref[@]}" | run_as_target tee "$pending" >/dev/null &&
         user_gsettings set org.gnome.shell favorite-apps "$(join_as_gsettings_array "${favorites_ref[@]}")" &&
         run_as_target mv -f -- "$pending" "$FAVORITES_STATE_FILE"; then
        result_ref=0
      else
        result_ref=$?
        run_as_target rm -f -- "$pending"
      fi
    else
      result_ref=$?
    fi
  else
    msg "No favorites were found to set (no matching desktop files)"
  fi
}
