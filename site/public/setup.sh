#!/bin/sh
# Fixed public prerequisite bootstrap; Holocron itself is fetched from a public GitHub release.
set +x
set -eu
umask 077
fail() { printf 'Holocron setup: %s\n' "$1" >&2; exit 1; }
[ "$(id -u)" != 0 ] || fail 'Run as your regular OS user, without sudo.'
for hc_tool in curl tar mktemp; do command -v "$hc_tool" >/dev/null 2>&1 || fail "Install $hc_tool first."; done
hc_os=$(uname -s)
case "$hc_os" in Darwin) hc_platform=darwin;; Linux) hc_platform=linux;; *) fail 'Only macOS and Linux are supported.';; esac
case "$(uname -m)" in arm64|aarch64) hc_arch=arm64;; x86_64|amd64) hc_arch=x64;; *) fail 'Unsupported CPU architecture.';; esac
hc_home=$(cd "${HOME:?HOME is required}" && pwd -P)
hc_tools=$hc_home/.local/share/holocron-tools
hc_temp=$(mktemp -d "${TMPDIR:-/tmp}/holocron-setup.XXXXXXXX")
hc_stage=
hc_locked=false
trap 'rm -rf "$hc_temp"; [ -z "$hc_stage" ] || rm -rf "$hc_stage"; [ "$hc_locked" != true ] || rmdir "$hc_tools/bootstrap.lock"' EXIT
trap 'exit 1' HUP INT TERM
hc_hash() {
  if command -v sha256sum >/dev/null 2>&1; then sha256sum "$1" | awk '{print $1}';
  else shasum -a 256 "$1" | awk '{print $1}'; fi
}
hc_private() {
  # Never chmod/adopt an existing path. Refuse symlink/shared/foreign ancestors.
  hc_path=$1
  if [ ! -e "$hc_path" ]; then mkdir -m 700 "$hc_path" || fail 'Cannot create private prerequisite directory.'; fi
  [ -d "$hc_path" ] && [ ! -L "$hc_path" ] || fail 'Unsafe prerequisite directory.'
  if [ "$hc_os" = Darwin ]; then hc_meta=$(stat -f '%u %Lp' "$hc_path"); else hc_meta=$(stat -c '%u %a' "$hc_path"); fi
  [ "$hc_meta" = "$(id -u) 700" ] || fail 'Prerequisite directory must be owned by you with mode 0700.'
}
hc_fetch() { curl --proto '=https' --tlsv1.2 -fsSL "$1" -o "$2" || fail 'Prerequisite download failed; retry when connected.'; }
hc_publish_binary() {
  hc_target=$1; hc_source=$2; hc_expected=$3
  hc_private "$hc_tools"
  if [ "$hc_locked" != true ]; then mkdir -m 700 "$hc_tools/bootstrap.lock" || fail 'Prerequisite installation is busy or interrupted; inspect bootstrap.lock.'; hc_locked=true; fi
  [ ! -e "$hc_target" ] && [ ! -L "$hc_target" ] || fail 'Conflicting managed prerequisite; retry after the other setup finishes.'
  hc_stage=$(mktemp -d "$hc_tools/.stage.XXXXXXXX")
  mkdir -m 700 "$hc_stage/bin"
  cp "$hc_source" "$hc_stage/bin/$hc_expected"
  chmod 700 "$hc_stage/bin/$hc_expected"
  printf 'holocron-tool-v1 %s %s\n' "$hc_expected" "$(hc_hash "$hc_stage/bin/$hc_expected")" > "$hc_stage/.holocron-tool"
  mv "$hc_stage" "$hc_target"
  hc_stage=
}
hc_verify_binary() {
  hc_target=$1; hc_expected=$2
  [ -f "$hc_target/bin/$hc_expected" ] && [ ! -L "$hc_target/bin/$hc_expected" ] &&
    [ -f "$hc_target/.holocron-tool" ] && [ ! -L "$hc_target/.holocron-tool" ] || fail 'Unrecognized managed prerequisite; inspect it before retrying.'
  if [ "$hc_os" = Darwin ]; then
    hc_meta=$(stat -f '%u %Lp' "$hc_target/bin/$hc_expected"); hc_marker_meta=$(stat -f '%u %Lp' "$hc_target/.holocron-tool")
  else hc_meta=$(stat -c '%u %a' "$hc_target/bin/$hc_expected"); hc_marker_meta=$(stat -c '%u %a' "$hc_target/.holocron-tool"); fi
  [ "$hc_meta" = "$(id -u) 700" ] && [ "$hc_marker_meta" = "$(id -u) 600" ] || fail 'Unsafe managed prerequisite.'
  [ "$(cat "$hc_target/.holocron-tool")" = "holocron-tool-v1 $hc_expected $(hc_hash "$hc_target/bin/$hc_expected")" ] || fail 'Managed prerequisite changed; inspect it before retrying.'
}
if ! command -v node >/dev/null 2>&1 || [ "$(node --version 2>/dev/null || true)" != v26.15.0 ]; then
  for hc_part in "$hc_home/.local" "$hc_home/.local/share"; do
    if [ ! -e "$hc_part" ]; then mkdir -m 700 "$hc_part"; fi
    [ -d "$hc_part" ] && [ ! -L "$hc_part" ] || fail 'Unsafe prerequisite ancestor.'
    if [ "$hc_os" = Darwin ]; then hc_meta=$(stat -f '%u %Lp' "$hc_part"); else hc_meta=$(stat -c '%u %a' "$hc_part"); fi
    case "$hc_meta" in "$(id -u) 700"|"$(id -u) 755") ;; *) fail 'Unsafe prerequisite ancestor permissions.';; esac
  done
  hc_node_root=$hc_tools/node-26.15.0
  if [ ! -e "$hc_node_root" ]; then
    case "$hc_platform-$hc_arch" in
      darwin-arm64) hc_digest=6de622de10ad1bd66a25d6d5d9cef09aafc9b9985a79e83dfa0d52f0c93be406;;
      darwin-x64) hc_digest=4cb7bb2d4757f21159359588d340a77df31c6055af4948e0891de910474f7f06;;
      linux-arm64) hc_digest=7fee839b2ac4e5f1ed4cf56c2e484b317e9ca8e06b7829fa10ba465a98251e67;;
      linux-x64) hc_digest=a531f5c08156828506cb0db029ef0ed4c4411482a2961763bcb1408ff2dbc0c0;;
    esac
    hc_name=node-v26.15.0-$hc_platform-$hc_arch
    hc_fetch "https://nodejs.org/dist/v26.15.0/$hc_name.tar.gz" "$hc_temp/node.tgz"
    [ "$(hc_hash "$hc_temp/node.tgz")" = "$hc_digest" ] || fail 'Node integrity check failed.'
    tar -xzf "$hc_temp/node.tgz" -C "$hc_temp" "$hc_name/bin/node"
    hc_publish_binary "$hc_node_root" "$hc_temp/$hc_name/bin/node" node
  fi
  hc_private "$hc_tools"; hc_private "$hc_node_root"; hc_private "$hc_node_root/bin"
  hc_verify_binary "$hc_node_root" node
  PATH=$hc_node_root/bin:$PATH; export PATH
fi
[ "$(node --version)" = v26.15.0 ] || fail 'Managed Node is incomplete; inspect its private directory.'
hc_fetch https://holocron.ashray.xyz/install.sh "$hc_temp/install.sh"
sh "$hc_temp/install.sh" --version 0.3.7
if [ "$hc_os" = Darwin ] && [ "${1:-}" != receiver ] && ! /usr/bin/xcrun --find swiftc >/dev/null 2>&1; then
  /usr/bin/xcode-select --install >/dev/null 2>&1 || true
  fail 'Complete the native Command Line Tools installation, then repeat this command.'
fi
"$hc_home/.local/bin/holocron" setup "$@"
