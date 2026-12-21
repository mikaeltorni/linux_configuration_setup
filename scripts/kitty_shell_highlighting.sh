#!/usr/bin/env bash
# Install a verified ble.sh release and maintain only our Bash startup blocks.
set -euo pipefail
operation="${1:-}"
case "$operation" in install|uninstall) ;; *) exit 2 ;; esac
rc="$HOME/.bashrc"
editor="$HOME/.local/share/kitty-blesh"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
if [[ "$operation" == install ]]; then
  archive="$tmp/ble.tar.xz"
  if [[ -n "${CFG_KITTY_BLE_ARCHIVE:-}" ]]; then
    cp "$CFG_KITTY_BLE_ARCHIVE" "$archive"
  else
    curl --fail --location --silent --show-error --max-time 60 \
      'https://github.com/akinomyoga/ble.sh/releases/download/nightly/ble-nightly-20261031+1529427.tar.xz' -o "$archive"
  fi
  printf '%s  %s\n' 'd80197ac0733872d1795134df8cd252d07f49813996312da0e40827e9abc451c' "$archive" | sha256sum -c --status
  mkdir -p "$tmp/editor" "$(dirname "$editor")"
  tar -xJf "$archive" --strip-components=1 -C "$tmp/editor"
  test -f "$tmp/editor/ble.sh"
  rm -rf "$editor"
  mv "$tmp/editor" "$editor"
fi
mkdir -p "$(dirname "$rc")"
touch "$rc"
awk '
  $0 == "# kitty-shell-highlighting begin" { skip=1; next }
  $0 == "# kitty-shell-highlighting end" { skip=0; next }
  !skip { print }
' "$rc" > "$tmp/rc"
if [[ "$operation" == install ]]; then
  {
    cat <<'BLOCK'
# kitty-shell-highlighting begin
if [[ $- == *i* && -n ${KITTY_WINDOW_ID:-} && -r $HOME/.local/share/kitty-blesh/ble.sh ]]; then
  source "$HOME/.local/share/kitty-blesh/ble.sh" --attach=none
  bleopt complete_auto_complete=
  ble-face command_builtin='fg=81,bold'
  ble-face command_file='fg=81,bold'
  ble-face syntax_delimiter='fg=214,bold'
fi
# kitty-shell-highlighting end
BLOCK
    cat "$tmp/rc"
    cat <<'BLOCK'
# kitty-shell-highlighting begin
if [[ $- == *i* && -n ${KITTY_WINDOW_ID:-} && -n ${BLE_VERSION:-} ]]; then
  # Highlight only real paths: a word containing a path separator keeps the
  # filename face, while a bare word that merely matches an existing file or
  # directory (e.g. "projects" inside a sentence) stays plain. Command-position
  # words keep their command color.
  _kitty_install_path_only_highlight() {
    local stock
    stock="$(declare -f ble/progcolor/highlight-filename.wattr)" || return 0
    # Sourcing .bashrc again must not make the wrapper call itself.
    [[ $stock == *_kitty_hfw_stock_fn* ]] && return 0
    eval "${stock/ble\/progcolor\/highlight-filename.wattr/_kitty_hfw_stock_fn}"
    ble/progcolor/highlight-filename.wattr() {
      local p0=$1 p1=$2
      if ((p0<p1)) && [[ $bleopt_highlight_filename ]]; then
        local wtxt=${text:p0:p1-p0}
        if [[ $wtxt != */* && $wtype != ${_ble_ctx_CMDI:-2} ]]; then
          return 0
        fi
        _kitty_hfw_stock_fn "$p0" "$p1"
      fi
    }
  }
  # ble.sh loads its syntax module while idle, so input typed during startup
  # delays it past this point. Install now if loaded, otherwise once it loads.
  ble-import -C _kitty_install_path_only_highlight lib/core-syntax
  ble-attach
fi
# kitty-shell-highlighting end
BLOCK
  } > "$tmp/newrc"
  cat "$tmp/newrc" > "$rc"
else
  cat "$tmp/rc" > "$rc"
  rm -rf "$editor"
fi
