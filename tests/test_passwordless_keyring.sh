#!/usr/bin/env bash
# Integration test for prompt-free GNOME Keyring snapshot migration.

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
HELPER="${KEYRING_SNAPSHOT_HELPER:-$(bash "$ROOT_DIR/scripts/build_lcs_tools.sh" --bin keyring-snapshot --print)}"
ACTIVATOR="$(bash "$ROOT_DIR/scripts/build_lcs_tools.sh" --bin activate-passwordless-keyring --print)"
UNIT="$ROOT_DIR/configs/systemd/passwordless-keyring-activation.service"
UNLOCK_DROPIN="$ROOT_DIR/configs/systemd/gnome-keyring-daemon.service.d/passwordless-login-unlock.conf"
SANDBOX="$(mktemp -d)"
trap 'rm -rf "$SANDBOX"' EXIT
PYTHON_BIN="${PYTHON_BIN:-/usr/bin/python3}"

test -x "$HELPER"
test -x "$ACTIVATOR"
test -f "$UNIT"
test -f "$UNLOCK_DROPIN"
rg -q 'passwordless_keyring\|Prompt-free login keyring \(skip with CFG_PASSWORDLESS_KEYRING=off\)\|on\|configure_passwordless_keyring' \
  "$ROOT_DIR/installer/components.sh"
rg -q 'source "\$SCRIPT_DIR/lib/keyring.sh"' "$ROOT_DIR/install.sh"
rg -q 'gnome-keyring-daemon --login' "$ROOT_DIR/lib/keyring.sh"
rg -q 'build_lcs_tools.sh.*--bin activate-passwordless-keyring' "$ROOT_DIR/lib/keyring.sh"
rg -q 'dbus-run-session' "$ROOT_DIR/lib/keyring.sh"
rg -q 'build_lcs_tools.sh.*--bin keyring-snapshot' "$ROOT_DIR/lib/keyring.sh" "$ROOT_DIR/lib/keyring_helpers.sh"
# The container fallback builder image is pinned to an explicit Rust version.
rg -q 'RUST_IMAGE="\$\{CFG_RUST_IMAGE:-rust:1\.99\.1-bookworm\}"' "$ROOT_DIR/scripts/build_lcs_tools.sh"
if rg -q 'rust:1-bookworm' "$ROOT_DIR/scripts/build_lcs_tools.sh"; then
  echo "build_lcs_tools.sh still references the floating rust:1-bookworm image" >&2
  exit 1
fi
rg -q '"\$helper" export' "$ROOT_DIR/lib/keyring.sh" "$ROOT_DIR/lib/keyring_helpers.sh"
rg -q 'systemctl --user restart gnome-keyring-daemon.service' "$ROOT_DIR/lib/keyring.sh" "$ROOT_DIR/lib/keyring_helpers.sh"
rg -q 'passwordless-keyring-pending' "$ROOT_DIR/lib/keyring.sh"
rg -q 'gnome-keyring-daemon.service.d/passwordless-login-unlock.conf' "$ROOT_DIR/lib/keyring.sh"
rg -q 'Before=gnome-keyring-daemon.socket gnome-keyring-daemon.service' "$UNIT"
rg -q 'WantedBy=sockets.target' "$UNIT"
rg -q '^ExecStart=$' "$UNLOCK_DROPIN"
rg -q 'gnome-keyring-daemon --foreground --unlock --components=pkcs11,secrets --control-directory=%t/keyring' "$UNLOCK_DROPIN"
rg -q '^StandardInput=data$' "$UNLOCK_DROPIN"
rg -q '^StandardInputData=Cg==$' "$UNLOCK_DROPIN"
# Snapshot hardening: shred/rm after import, 0600 in a 0700 mktemp dir, and
# the export/import paths never print secret values.
rg -q 'mktemp -d' "$ROOT_DIR/lib/keyring.sh"
rg -q 'chmod 0700 "\$migration_dir"' "$ROOT_DIR/lib/keyring.sh"
rg -q 'chmod 0600 "\$snapshot"' "$ROOT_DIR/lib/keyring.sh" "$ROOT_DIR/lib/keyring_helpers.sh"
rg -q 'shred -u' "$ROOT_DIR/lib/keyring.sh"
rg -q '_keyring_destroy_snapshot' "$ROOT_DIR/lib/keyring.sh"
rg -q 'shred' "$ROOT_DIR/src/keyring.rs"
rg -q 'destroy_snapshot' "$ROOT_DIR/src/keyring.rs"
rg -q '0o600' "$ROOT_DIR/src/keyring.rs"
if rg -q 'call\("Unlock"|call\("Prompt"' "$ROOT_DIR/src/keyring.rs"; then
  echo "keyring helper must not open an interactive unlock prompt" >&2
  exit 1
fi
if rg -q 'systemctl --user stop|kill|pkill|killall' "$ROOT_DIR/lib/keyring.sh"; then
  echo "keyring migration must not terminate the live desktop daemon" >&2
  exit 1
fi
if rg -q 'Command|systemctl|kill' "$ROOT_DIR/src/keyring_activation.rs" "$ROOT_DIR/src/bin/activate-passwordless-keyring.rs"; then
  echo "keyring activation must not manage the live daemon" >&2
  exit 1
fi

# Start a separate daemon and bus for one isolated fixture.
# Parameters: home - temporary home; password - fixture login; command - assertions.
# Returns: the isolated command status/output.
run_keyring_session() {
  local home="$1" password="$2" command="$3"
  mkdir -p "$home"
  mkdir -p "$home/runtime"
  chmod 700 "$home" "$home/runtime"
  HOME="$home" XDG_CONFIG_HOME="$home/.config" XDG_DATA_HOME="$home/.local/share" \
    XDG_RUNTIME_DIR="$home/runtime" GNOME_KEYRING_CONTROL="$home/runtime/keyring" \
    timeout 40 dbus-run-session -- bash -euo pipefail -c '
      export XDG_RUNTIME_DIR="$HOME/runtime"
      mkdir -p "$XDG_RUNTIME_DIR"
      chmod 700 "$XDG_RUNTIME_DIR"
      printf "%s\n" "$1" | gnome-keyring-daemon --login >/dev/null
      eval "$(gnome-keyring-daemon --start --components=secrets)"
      bash -euo pipefail -c "$2"
    ' bash "$password" "$command"
}

SOURCE_HOME="$SANDBOX/source"
DEST_HOME="$SANDBOX/destination"
ACTIVE_HOME="$SANDBOX/active"
SNAPSHOT="$SANDBOX/items.json"

run_keyring_session "$SOURCE_HOME" "test-password" \
  "'$HELPER' store-test-item account demo 'test-secret'; '$HELPER' export '$SNAPSHOT'" \
  >"$SANDBOX/export-output.log" 2>&1

test "$(stat -c %a "$SNAPSHOT")" = 600
if grep -q 'test-secret' "$SANDBOX/export-output.log"; then
  echo "export printed or logged a secret value" >&2
  exit 1
fi
"$PYTHON_BIN" - "$SANDBOX/export-output.log" <<'PY'
import sys

output = open(sys.argv[1], encoding="utf-8").read()
assert "test-secret" not in output, "export output must not contain secret values"
assert "Exported 2 keyring item(s)" in output
PY

"$PYTHON_BIN" - "$SNAPSHOT" <<'PY'
import json
import sys

items = json.load(open(sys.argv[1], encoding="utf-8"))
assert len(items) == 2
text_item = next(item for item in items if item["label"] == "Migration test")
assert text_item["attributes"] == {"account": "demo", "xdg:schema": "keyring.migration.test"}
assert text_item["secret"] != "test-secret"
PY

run_keyring_session "$DEST_HOME" "" \
  "'$HELPER' import '$SNAPSHOT'; '$HELPER' verify-test-item account demo 'test-secret'" \
  >"$SANDBOX/import-output.log" 2>&1

# The exported snapshot must be destroyed (shred -u when available) immediately
# after the import, and the import output must not contain secret values.
test ! -e "$SNAPSHOT"
if grep -q 'test-secret' "$SANDBOX/import-output.log"; then
  echo "import printed or logged a secret value" >&2
  exit 1
fi

test "$(cat "$DEST_HOME/.local/share/keyrings/default")" = login

# Reopen the generated files in a fresh daemon to prove that an empty PAM login
# password unlocks the on-disk keyring, not merely the process that created it.
run_keyring_session "$DEST_HOME" "" \
  "'$HELPER' check; '$HELPER' verify-test-item account demo 'test-secret'"

# Reproduce the systemd foreground daemon path. Without --unlock this path
# leaves Login locked; the installed drop-in starts the daemon with one empty
# password line on stdin.
mkdir -p "$DEST_HOME/runtime-systemd"
chmod 700 "$DEST_HOME/runtime-systemd"
HOME="$DEST_HOME" XDG_CONFIG_HOME="$DEST_HOME/.config" XDG_DATA_HOME="$DEST_HOME/.local/share" \
  XDG_RUNTIME_DIR="$DEST_HOME/runtime-systemd" GNOME_KEYRING_CONTROL="$DEST_HOME/runtime-systemd/keyring" \
  timeout 40 dbus-run-session -- bash -euo pipefail -c '
    export XDG_RUNTIME_DIR="$HOME/runtime-systemd"
    mkdir -p "$XDG_RUNTIME_DIR"
    chmod 700 "$XDG_RUNTIME_DIR"
    printf "\n" | gnome-keyring-daemon --foreground --unlock \
      --components=secrets --control-directory="$XDG_RUNTIME_DIR/keyring" \
      >/dev/null 2>&1 &
    daemon_pid=$!
    trap "kill $daemon_pid 2>/dev/null || true" EXIT
    for _ in 1 2 3 4 5; do
      "$1" check >/dev/null 2>&1 && exit 0
      sleep 0.2
    done
    "$1" check
  ' bash "$HELPER"

# Exercise the actual installer staging owner through an isolated target runner.
# Parameters: command tokens. Returns: the isolated command status/output.
run_as_target() { "$@"; }
source "$ROOT_DIR/lib/keyring.sh"

# _keyring_destroy_snapshot removes a snapshot file (shred -u when available).
fake_snapshot="$SANDBOX/fake-items.json"
printf '[{"attributes":{},"content_type":"text/plain","label":"x","secret":"eHg="}]' >"$fake_snapshot"
_keyring_destroy_snapshot "$fake_snapshot"
test ! -e "$fake_snapshot"

# Re-export the source snapshot (the DEST_HOME import above destroyed the
# first copy) and verify it is created with mode 0600 again.
run_keyring_session "$SOURCE_HOME" "test-password" "'$HELPER' export '$SNAPSHOT'"
test "$(stat -c %a "$SNAPSHOT")" = 600

STAGING_HOME="$SANDBOX/staging"
_build_passwordless_keyring "$SNAPSHOT" "$STAGING_HOME" "$HELPER"
# The migration path must destroy the snapshot immediately after the import.
test ! -e "$SNAPSHOT"
run_keyring_session "$STAGING_HOME" "" \
  "'$HELPER' check; '$HELPER' verify-test-item account demo 'test-secret'"

# Activation happens while no daemon is touching the files. Verify that it
# preserves the encrypted originals, installs the staged keyring, and is safe
# to invoke again after completion.
mkdir -p "$ACTIVE_HOME/.local/share" \
  "$ACTIVE_HOME/.local/state/linux-configuration-setup/passwordless-keyring-pending"
cp -a "$SOURCE_HOME/.local/share/keyrings" "$ACTIVE_HOME/.local/share/"
cp -a "$DEST_HOME/.local/share/keyrings/." \
  "$ACTIVE_HOME/.local/state/linux-configuration-setup/passwordless-keyring-pending/"
touch "$ACTIVE_HOME/.local/state/linux-configuration-setup/passwordless-keyring-pending/ready"

original_hashes="$(find "$ACTIVE_HOME/.local/share/keyrings" -maxdepth 1 -type f \
  \( -name '*.keyring' -o -name default \) -print0 |
  sort -z | xargs -0 sha256sum | sed "s|$ACTIVE_HOME/.local/share/keyrings/||")"
HOME="$ACTIVE_HOME" XDG_STATE_HOME="$ACTIVE_HOME/.local/state" "$ACTIVATOR"
HOME="$ACTIVE_HOME" XDG_STATE_HOME="$ACTIVE_HOME/.local/state" "$ACTIVATOR"

test -f "$ACTIVE_HOME/.local/state/linux-configuration-setup/passwordless-keyring-v1"
test ! -e "$ACTIVE_HOME/.local/state/linux-configuration-setup/passwordless-keyring-pending"
backup_dir="$(find "$ACTIVE_HOME/.local/state/linux-configuration-setup/keyring-backups" \
  -mindepth 1 -maxdepth 1 -type d -name 'pre-passwordless-*' -print -quit)"
test -n "$backup_dir"
backup_hashes="$(find "$backup_dir" -maxdepth 1 -type f -print0 |
  sort -z | xargs -0 sha256sum | sed "s|$backup_dir/||")"
test "$backup_hashes" = "$original_hashes"
run_keyring_session "$ACTIVE_HOME" "" \
  "'$HELPER' check; '$HELPER' verify-test-item account demo 'test-secret'"

# A home without a default keyring file must still activate: the old login
# keyring is backed up and the staged one takes its place.
NO_DEFAULT_HOME="$SANDBOX/no-default"
no_default_pending="$NO_DEFAULT_HOME/.local/state/linux-configuration-setup/passwordless-keyring-pending"
mkdir -p "$NO_DEFAULT_HOME/.local/share/keyrings" "$no_default_pending"
printf 'old' >"$NO_DEFAULT_HOME/.local/share/keyrings/login.keyring"
printf 'new' >"$no_default_pending/login.keyring"
printf 'login' >"$no_default_pending/default"
touch "$no_default_pending/ready"
HOME="$NO_DEFAULT_HOME" XDG_STATE_HOME="$NO_DEFAULT_HOME/.local/state" "$ACTIVATOR"
test "$(cat "$NO_DEFAULT_HOME/.local/share/keyrings/login.keyring")" = new
test "$(cat "$NO_DEFAULT_HOME/.local/share/keyrings/default")" = login
test "$(cat "$NO_DEFAULT_HOME"/.local/state/linux-configuration-setup/keyring-backups/*/login.keyring)" = old

# The installer places the native activator and keeps the library of the Seagate helper.
INSTALL_HOME="$SANDBOX/install"
INSTALL_LOG="$SANDBOX/install.log"
libexec="$INSTALL_HOME/.local/libexec/linux-configuration-setup"
mkdir -p "$libexec"
touch "$libexec/logging.sh"
(
  # Run file operations directly and only record service commands.
  # Parameters: command and arguments. Returns: command status.
  run_as_target() {
    if [ "$1" = systemctl ]; then
      printf '%s\n' "$*" >>"$INSTALL_LOG"
    else
      "$@"
    fi
  }
  SCRIPT_DIR="$ROOT_DIR" TARGET_HOME="$INSTALL_HOME"
  # shellcheck source=../lib/keyring.sh
  source "$ROOT_DIR/lib/keyring.sh"
  _install_keyring_activation
)
cmp "$ACTIVATOR" "$libexec/activate-passwordless-keyring"
test "$(stat -c %a "$libexec/activate-passwordless-keyring")" = 700
test -e "$libexec/logging.sh"
test "$(cat "$INSTALL_LOG")" = "systemctl --user daemon-reload
systemctl --user enable passwordless-keyring-activation.service"

# The real run_as_target executes programs through env, so a shell builtin
# such as "command" is not found there. shred must still be selected.
(
  SHRED_DIR="$SANDBOX/shred-check"
  mkdir -p "$SHRED_DIR/bin"
  printf '#!/bin/sh\nprintf "%%s\\n" "$*" >>"%s/calls"\n' "$SHRED_DIR" >"$SHRED_DIR/bin/shred"
  chmod 0755 "$SHRED_DIR/bin/shred"
  printf 'secret' >"$SHRED_DIR/snapshot"
  # run_as_target - Run a program through env, as the shared framework does.
  # Parameters: $@ - program and arguments.
  # Returns: the program's exit status.
  run_as_target() { printf 'argc=%s\n' "$#" >&2; env PATH="$SHRED_DIR/bin:$PATH" "$@"; }
  # shellcheck source=../lib/keyring.sh
  source "$ROOT_DIR/lib/keyring.sh"
  _keyring_destroy_snapshot "$SHRED_DIR/snapshot"
  test ! -e "$SHRED_DIR/snapshot"
  grep -qF -- "-u -- $SHRED_DIR/snapshot" "$SHRED_DIR/calls"
) || { echo "FAIL: snapshot was not shredded" >&2; exit 1; }

echo "passwordless keyring tests passed"
