#!/usr/bin/env bash
source "$(dirname "${BASH_SOURCE[0]}")/desktop_tools.sh"
# dash_to_panel.sh - Dash-to-Panel desktop layout (moved here from the taskbar
# system-monitor repo so panel/desktop behavior lives with the rest of the GNOME
# configuration). Self-contained: it downloads the pinned Dash-to-Panel build
# from GitHub releases (version-pinned), patches its metadata for the
# running shell, enables it, disables the Ubuntu Dock, applies the panel
# dconf defaults, and installs a graphical-login oneshot that re-applies
# enablement so a GNOME crash kill-switch cannot leave the panel off after
# reboot. Provides detect/uninstall for the component lifecycle.

D2P_EXT_ID="${CFG_DASH_TO_PANEL_EXTENSION_ID:-dash-to-panel@jderose9.github.com}"
# Pinned defaults as plain constants. Pair rule (fail closed, see
# d2p_download_install): a CFG_DASH_TO_PANEL_EXTENSION_URL that is set and differs
# from the pinned default requires a matching CFG_DASH_TO_PANEL_EXTENSION_SHA256
# override too; a lone URL override is refused before any download.
DASH_TO_PANEL_DEFAULT_EXTENSION_URL="https://github.com/home-sweet-gnome/dash-to-panel/releases/download/v73/dash-to-panel%40jderose9.github.com_v73.zip"
DASH_TO_PANEL_DEFAULT_EXTENSION_SHA256="1a91f6f1952821b8cb66b745f5633bd8c1d04e3fa6fb4787af2fba7dfb55e3e4"
D2P_EXT_URL="${CFG_DASH_TO_PANEL_EXTENSION_URL:-$DASH_TO_PANEL_DEFAULT_EXTENSION_URL}"
# Mandatory sha256 pin for the v73 release archive downloaded from the official
# home-sweet-gnome/dash-to-panel GitHub release. CFG_DASH_TO_PANEL_EXTENSION_URL may
# be overridden, but the archive is always hash-verified: override
# CFG_DASH_TO_PANEL_EXTENSION_SHA256 only with another non-empty hash that matches
# the overridden URL. An empty value fails closed and aborts the install before
# anything is downloaded.
D2P_EXT_SHA256="${CFG_DASH_TO_PANEL_EXTENSION_SHA256-$DASH_TO_PANEL_DEFAULT_EXTENSION_SHA256}"

d2p_ext_dir() { printf '%s\n' "$TARGET_HOME/.local/share/gnome-shell/extensions/$D2P_EXT_ID"; }

# d2p_local_source_installed - true when the patchable per-user extension
# source exists. A system-wide copy is not modified by this root-optional repo.
d2p_local_source_installed() {
  [ -f "$(d2p_ext_dir)/metadata.json" ] && \
    [ -f "$(d2p_ext_dir)/appIcons.js" ]
}

# d2p_installed - true when the extension is deployed locally or system-wide.
d2p_installed() {
  [ -f "$(d2p_ext_dir)/metadata.json" ] && return 0
  [ -f "/usr/share/gnome-shell/extensions/$D2P_EXT_ID/metadata.json" ] && return 0
  return 1
}

# d2p_strv_edit add|remove SCHEMA KEY VALUE - idempotently add/remove a value in
# a gsettings string-array key via lcs-tools.
d2p_strv_edit() {
  if ! declare -F strv_edit >/dev/null 2>&1; then
    # shellcheck source=gsettings_helpers.sh
    source "$SCRIPT_DIR/lib/gsettings_helpers.sh"
  fi
  strv_edit "$@"
}

# d2p_strv_contains SCHEMA KEY VALUE - return success when VALUE is an exact
# member of a gsettings string-array. Malformed or unavailable settings are
# treated as absent so lifecycle detection never reports a false positive.
d2p_strv_contains() {
  if ! declare -F strv_contains >/dev/null 2>&1; then
    # shellcheck source=gsettings_helpers.sh
    source "$SCRIPT_DIR/lib/gsettings_helpers.sh"
  fi
  strv_contains "$@"
}

# d2p_download_install - fetch + verify + extract the pinned EGO build, then pin
d2p_download_install() {
  local ext_dir tmpdir zip_file extracted shell_version actual_sha256
  ext_dir="$(d2p_ext_dir)"
  # Fail closed: an empty pinned hash never installs an unverified archive.
  if [ -z "$D2P_EXT_SHA256" ]; then
    msg "CFG_DASH_TO_PANEL_EXTENSION_SHA256 is empty — refusing to install an unverified Dash-to-Panel archive"
    return 1
  fi
  # Pair rule (fail closed): a URL override that differs from the pinned default
  # must come with a matching CFG_DASH_TO_PANEL_EXTENSION_SHA256 override. A lone
  # URL override (sha256 still at the default pin) is refused before any
  # download, so a redirected URL can never ride on the default payload pin.
  if [ "$D2P_EXT_URL" != "$DASH_TO_PANEL_DEFAULT_EXTENSION_URL" ] \
    && [ "$D2P_EXT_SHA256" = "$DASH_TO_PANEL_DEFAULT_EXTENSION_SHA256" ]; then
    msg "CFG_DASH_TO_PANEL_EXTENSION_URL is overridden to $D2P_EXT_URL but CFG_DASH_TO_PANEL_EXTENSION_SHA256 is not set to a matching override — refusing to download an unverified Dash-to-Panel archive"
    return 1
  fi
  apt_install curl unzip
  tmpdir="$(mktemp -d)"
  zip_file="$tmpdir/$(basename "$D2P_EXT_URL")"
  msg "Downloading Dash-to-Panel from $D2P_EXT_URL"
  if ! curl -fsSL "$D2P_EXT_URL" -o "$zip_file"; then
    msg "Failed to download Dash-to-Panel"
    rm -rf "$tmpdir"
    return 1
  fi
  # Mandatory sha256 verification before anything is extracted or installed.
  actual_sha256="$(sha256sum "$zip_file" | cut -d" " -f1)"
  if [ "$actual_sha256" != "$D2P_EXT_SHA256" ]; then
    msg "Dash-to-Panel archive sha256 mismatch (expected $D2P_EXT_SHA256, got $actual_sha256) — aborting install"
    rm -rf "$tmpdir"
    return 1
  fi
  run_as_target rm -rf "$ext_dir"
  mkdir -p "$(dirname "$ext_dir")"
  # Remove conflicting pre-existing UI files that may block extraction
  run_as_target rm -f ~/.local/share/gnome-shell/extensions/ui/Box*.ui 2>/dev/null || true
  run_as_target rm -f ~/.local/share/gnome-shell/extensions/ui/SettingsPosition.ui 2>/dev/null || true
  
  unzip -qo "$zip_file" -d "$(dirname "$ext_dir")/temp_extracted" || {
    msg "Failed to extract Dash-to-Panel zip"
    return 1  
  }
  # Handle both subdirectory and flat-zip structures from GitHub releases
  local temp_ext
  temp_ext="$(find "$(dirname "$ext_dir")" -maxdepth 2 -type d -name "*${D2P_EXT_ID}*" | head -1)"
  if [ -n "$temp_ext" ] && [ "$temp_ext" != "$ext_dir" ]; then
    mv "$temp_ext" "$ext_dir"
  elif ls "$(dirname "$ext_dir")/temp_extracted/"*metadata.json >/dev/null 2>&1; then
    # Flat zip structure - move all contents into ext_dir  
    mkdir -p "$ext_dir"
    mv "$(dirname "$ext_dir")/temp_extracted/"* "$ext_dir"/ 2>/dev/null || true
  fi
  rm -rf "$(dirname "$ext_dir")/temp_extracted"
  run_as_target chown -R "${TARGET_USER}:${TARGET_USER}" "$ext_dir"
  rm -rf "$tmpdir"
  shell_version="$(gnome-shell --version 2>/dev/null | awk '{print int($3)}')"
  if [ -n "$shell_version" ] && [ -f "$ext_dir/metadata.json" ]; then
    if ! declare -F lcs_bin >/dev/null 2>&1; then
      # shellcheck source=lcs_bin.sh
      source "$SCRIPT_DIR/lib/lcs_bin.sh"
    fi
    lcs_bin patch-metadata "$ext_dir/metadata.json" "$shell_version" 9999 || true
  fi
}

# due_write_disable_user_extensions — write
# `gsettings set org.gnome.shell disable-user-extensions false` for the target
# user, honoring the CFG_DISABLE_USER_EXTENSIONS installer env option: on (the
# default when unset) performs the write; off skips the write with a log line;
# any other value is rejected and nothing is written.
# Parameters: none.
# Returns: 0 when the write ran or was skipped; 2 when CFG_DISABLE_USER_EXTENSIONS
#   has an invalid value; otherwise the gsettings exit status.
due_write_disable_user_extensions() {
  local requested_state="${CFG_DISABLE_USER_EXTENSIONS:-on}"
  case "$requested_state" in
    on)
      run_as_target gsettings set org.gnome.shell disable-user-extensions false
      ;;
    off)
      log "info" "CFG_DISABLE_USER_EXTENSIONS=off: skipping org.gnome.shell disable-user-extensions=false write"
      msg "Keeping org.gnome.shell disable-user-extensions unchanged (CFG_DISABLE_USER_EXTENSIONS=off)"
      return 0
      ;;
    *)
      msg "Invalid CFG_DISABLE_USER_EXTENSIONS value '$requested_state' (expected on or off)"
      log "error" "Invalid CFG_DISABLE_USER_EXTENSIONS value: $requested_state"
      return 2
      ;;
  esac
}

# Request the installed panel and hand off from Ubuntu Dock.
# Parameters: $1 - live to confirm activation on the running Shell, or omitted
#   when preparing the next graphical login.
# Returns: zero when the panel is requested, nonzero if writing settings fails,
#   2 when CFG_DISABLE_USER_EXTENSIONS has an invalid value.
d2p_reapply_enabled_state() {
  printf 'mode=%s\n' "${1:-login}" >&2
  local mode="${1:-login}" status=0 rc=0
  log "info" "Requesting Dash-to-Panel enablement ($mode)"
  due_write_disable_user_extensions || rc=$?
  if [ "$rc" -eq 2 ]; then
    printf '2\n' >&2
    return 2
  fi
  if [ "$rc" -ne 0 ] ||
     ! d2p_strv_edit add org.gnome.shell enabled-extensions "$D2P_EXT_ID" ||
     ! d2p_strv_edit remove org.gnome.shell disabled-extensions "$D2P_EXT_ID"; then
    printf '1\n' >&2
    return 1
  fi

  if [ "$mode" = live ] && ! d2p_activate_running_shell; then
    msg "Dash to Panel is installed but the current Shell has not activated it."
    if run_as_target gnome-extensions list --active 2>/dev/null | grep -Fxq 'ubuntu-dock@ubuntu.com'; then
      if ! run_as_target gsettings set org.gnome.shell.extensions.dash-to-dock dock-position BOTTOM; then
        msg "Could not move the active Ubuntu Dock to the bottom."
        printf '1\n' >&2
        return 1
      fi
      msg "Ubuntu Dock is at the bottom until Dash to Panel takes over."
    fi
    printf '0\n' >&2
    return 0
  fi

  d2p_strv_edit remove org.gnome.shell enabled-extensions ubuntu-dock@ubuntu.com &&
    d2p_strv_edit add org.gnome.shell disabled-extensions ubuntu-dock@ubuntu.com || status=$?
  printf '%s\n' "$status" >&2
  return "$status"
}

# Try to enable the existing extension and confirm its runtime state.
# Parameters: none.
# Returns: zero only when the live Shell reports an active Dash-to-Panel.
d2p_activate_running_shell() {
  printf 'parameters=none\n' >&2
  local status=1
  local -a call=(timeout 3 gdbus call --session --dest org.gnome.Shell --object-path /org/gnome/Shell)
  run_as_target "${call[@]}" --method org.gnome.Shell.Extensions.EnableExtension "$D2P_EXT_ID" \
    >/dev/null 2>&1 || true
  if run_as_target "${call[@]}" --method org.gnome.Shell.Extensions.GetExtensionInfo "$D2P_EXT_ID" 2>/dev/null |
      grep -Eq "'state': <(uint32 )?1([.]0)?>"; then
    status=0
  fi
  printf '%s\n' "$status" >&2
  return "$status"
}

# d2p_reapply_helper_path — Installed login-time helper path for TARGET_HOME.
d2p_reapply_helper_path() {
  printf '%s\n' "$TARGET_HOME/.local/libexec/linux-configuration-setup/reapply-dash-to-panel"
}

# d2p_reapply_unit_path — Installed systemd user unit path for TARGET_HOME.
d2p_reapply_unit_path() {
  printf '%s\n' "$TARGET_HOME/.config/systemd/user/dash-to-panel-reapply.service"
}

# d2p_install_login_reapply — Install and enable the graphical-login oneshot that
#   calls d2p_reapply_enabled_state. Substitutes the installing checkout into the
#   unit Environment=CFG_SCRIPT_DIR so the helper can source this library later.
#   Args: none. Returns: 0 on success, 1 when the helper/unit cannot be installed
#   or the user unit cannot be enabled.
# Parameters: none; installer globals identify source and target.
# Returns: existing file/service installation status.
d2p_install_login_reapply() {
  local libexec_dir unit_dir helper_src unit_src helper_dest unit_dest tmp_unit
  libexec_dir="$TARGET_HOME/.local/libexec/linux-configuration-setup"
  unit_dir="$TARGET_HOME/.config/systemd/user"
  helper_src="$SCRIPT_DIR/scripts/reapply_dash_to_panel.sh"
  unit_src="$SCRIPT_DIR/configs/systemd/dash-to-panel-reapply.service"
  helper_dest="$(d2p_reapply_helper_path)"
  unit_dest="$(d2p_reapply_unit_path)"

  log "info" "Installing Dash-to-Panel login re-apply ($unit_dest)"
  if [ ! -f "$helper_src" ] || [ ! -f "$unit_src" ]; then
    log "error" "Dash-to-Panel login re-apply sources missing ($helper_src, $unit_src)"
    return 1
  fi
  run_as_target install -d -m 0755 "$libexec_dir" || return 1
  run_as_target install -d -m 0755 "$unit_dir" || return 1
  run_as_target install -m 0755 "$helper_src" "$helper_dest" || return 1
  # The unit exports CFG_SCRIPT_DIR into the user's systemd environment; say so
  # when the variable already exists on this system before the unit is written.
  notice_existing_env_var CFG_SCRIPT_DIR "$unit_dest"
  tmp_unit="$(mktemp)"
  "$(lcs_desktop_tools_program)" render-unit "$unit_src" "$tmp_unit" "$SCRIPT_DIR" || { rm -f "$tmp_unit"; return 1; }
  run_as_target install -m 0644 "$tmp_unit" "$unit_dest" || { rm -f "$tmp_unit"; return 1; }
  rm -f "$tmp_unit"
  if ! run_as_target systemctl --user daemon-reload; then
    log "error" "systemctl daemon-reload failed for dash-to-panel-reapply.service"
    return 1
  fi
  if ! run_as_target systemctl --user enable dash-to-panel-reapply.service; then
    log "error" "Could not enable dash-to-panel-reapply.service"
    return 1
  fi
  log "info" "Enabled dash-to-panel-reapply.service for graphical-session-pre.target"
}

# d2p_uninstall_login_reapply — Disable and remove the graphical-login oneshot.
#   Does not touch other files in ~/.local/libexec/linux-configuration-setup
#   (the passwordless keyring helper also lives there). Args: none. Returns: 0.
d2p_uninstall_login_reapply() {
  local helper_dest unit_dest
  helper_dest="$(d2p_reapply_helper_path)"
  unit_dest="$(d2p_reapply_unit_path)"
  log "info" "Removing Dash-to-Panel login re-apply ($unit_dest)"
  run_as_target systemctl --user disable --now dash-to-panel-reapply.service >/dev/null 2>&1 || true
  run_as_target rm -f "$helper_dest" "$unit_dest"
  run_as_target systemctl --user daemon-reload || true
}

# configure_dash_to_panel - install (if needed), enable, disable Ubuntu Dock, and
# apply the panel dconf defaults. Component entry point.
# Parameters: none. Returns: zero on success, one if the panel cannot be installed or configured.
configure_dash_to_panel() {
  printf 'parameters=none\n' >&2
  msg "Configuring Dash-to-Panel"
  # Always keep a user-owned source copy: this installer cannot safely patch a
  # root-owned system extension during a normal sudo-free configuration run.
  if ! d2p_local_source_installed; then
    d2p_download_install || true
  fi
  if ! d2p_local_source_installed; then
    msg "Dash-to-Panel install failed; leaving Ubuntu Dock enabled."
    printf '1\n' >&2
    return 1
  fi
  # Per-monitor positions are JSON text. An empty map makes every monitor
  # use the bottom fallback, including monitors attached after setup.
  if ! run_as_target dconf write /org/gnome/shell/extensions/dash-to-panel/panel-position "'BOTTOM'" ||
     ! run_as_target dconf write /org/gnome/shell/extensions/dash-to-panel/panel-positions "'{}'"; then
    msg "Could not set the bottom Dash-to-Panel layout."
    printf '1\n' >&2
    return 1
  fi
  if ! d2p_reapply_enabled_state live; then
    msg "Could not request Dash-to-Panel enablement."
    printf '1\n' >&2
    return 1
  fi
  if ! d2p_install_login_reapply; then
    msg "Dash-to-Panel login re-apply hook failed to install; panel may not survive reboot."
    printf '1\n' >&2
    return 1
  fi
  
  # Core dash-to-panel settings
  run_as_target dconf write /org/gnome/shell/extensions/dash-to-panel/show-favorites true || true
  run_as_target dconf write /org/gnome/shell/extensions/dash-to-panel/isolate-workspaces true || true
  # Show a panel on every monitor and isolate them, so clicking a taskbar icon
  # on a given monitor launches/focuses windows on that same monitor.
  run_as_target dconf write /org/gnome/shell/extensions/dash-to-panel/multi-monitors true || true
  run_as_target dconf write /org/gnome/shell/extensions/dash-to-panel/isolate-monitors true || true
  run_as_target dconf write /org/gnome/shell/extensions/dash-to-panel/stockgs-keep-top-panel false || true
  run_as_target dconf write /org/gnome/shell/extensions/dash-to-panel/show-activities-button false || true
  
  # Enable system-status integration in dash-to-panel layout (shutdown, date, calendar)  
  run_as_target dconf write /org/gnome/shell/extensions/dash-to-panel/show-app-menu false || true
  run_as_target dconf write /org/gnome/shell/extensions/dash-to-panel/system-status-position "'right'" || true
  
  # Configure app menu position (left side for shutdown, date controls)  
  run_as_target dconf write /org/gnome/shell/extensions/dash-to-panel/app-menu-position "'left'" || true
  printf '0\n' >&2
}

# detect_dash_to_panel - true when Dash-to-Panel is deployed and is the active
# dock implementation. A globally disabled extension set or an enabled Ubuntu
# Dock means the requested desktop state is not installed.
detect_dash_to_panel() {
  d2p_installed || return 1
  [ "$(run_as_target gsettings get org.gnome.shell disable-user-extensions 2>/dev/null)" = "false" ] || return 1
  d2p_strv_contains org.gnome.shell enabled-extensions "$D2P_EXT_ID" || return 1
  ! d2p_strv_contains org.gnome.shell enabled-extensions ubuntu-dock@ubuntu.com
}

# uninstall_dash_to_panel - remove Dash-to-Panel and restore the Ubuntu Dock.  
uninstall_dash_to_panel() {
  msg "Removing Dash-to-Panel and restoring Ubuntu Dock"
  d2p_uninstall_login_reapply
  run_as_target gnome-extensions disable "$D2P_EXT_ID" 2>/dev/null || true
  run_as_target rm -rf "$(d2p_ext_dir)"
  d2p_strv_edit remove org.gnome.shell enabled-extensions "$D2P_EXT_ID"
  d2p_strv_edit add org.gnome.shell disabled-extensions "$D2P_EXT_ID"
  run_as_target gnome-extensions enable ubuntu-dock@ubuntu.com 2>/dev/null || true
  d2p_strv_edit add org.gnome.shell enabled-extensions ubuntu-dock@ubuntu.com
  d2p_strv_edit remove org.gnome.shell disabled-extensions ubuntu-dock@ubuntu.com
}
