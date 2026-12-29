#!/usr/bin/env bash
# Exercise the builder with no host toolchain or real container access.
set -euo pipefail
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
fixture="$(mktemp -d)"
trap 'rm -rf -- "$fixture"' EXIT
repo="$fixture/repo"
bin="$fixture/bin"
mkdir -p "$bin" "$repo"/{scripts,.installer-support,src,dist,target/release}
cp "$root/scripts/build_lcs_tools.sh" "$repo/scripts/"
cp "$root/.installer-support/rust_build_helpers.sh" "$repo/.installer-support/"
for tool in bash dirname find head grep id mkdir mktemp mv rm chmod; do
  ln -s "$(command -v "$tool")" "$bin/$tool"
done
cat > "$bin/install" <<'INSTALL'
#!/bin/bash
if [[ $scenario == install-failure ]]; then
  printf partial > "${!#}"
  exit 1
fi
exec /usr/bin/install "$@"
INSTALL
cat > "$fixture/docker" <<'DOCKER'
#!/bin/bash
[[ $scenario != build-failure && $scenario != fresh-failure ]] || exit 23
printf built > "$target"
chmod +x "$target"
DOCKER
chmod +x "$fixture/docker" "$bin/install"
export target="$repo/target/release/lcs-tools"
dist="$repo/dist/lcs-tools"
touch "$repo/Cargo.toml" "$repo/Cargo.lock" "$repo/src/main.rs"
for scenario in build-failure fresh-failure install-failure success offline-stale offline-fresh; do
  echo "Testing $scenario"
  printf previous > "$dist"
  printf cached > "$target"
  chmod +x "$dist" "$target"
  touch -t 200001010000 "$dist"
  case "$scenario" in
    build-failure|offline-stale) touch -t 200001010000 "$target" ;;
  esac
  case "$scenario" in
    offline-*) rm -f "$bin/docker" ;;
    *) ln -sf "$fixture/docker" "$bin/docker" ;;
  esac
  status=0
  result="$(HOME="$fixture" PATH="$bin" scenario="$scenario" bash "$repo/scripts/build_lcs_tools.sh" --print)" || status=$?
  case "$scenario" in
    success|offline-fresh)
      [[ $status == 0 && $result == "$dist" && -x $dist ]]
      expected=built
      [[ $scenario == success ]] || expected=cached
      [[ $(<"$dist") == "$expected" ]] ;;
    *)
      [[ $status != 0 && -z $result && $(<"$dist") == previous ]] ;;
  esac
  [[ $(find "$repo/dist" -type f) == "$dist" ]]
done
