#!/bin/sh
set -eu
umask 077
fail() { printf 'WeCode: %s\n' "$*" >&2; exit 1; }
repo=https://github.com/TheShy715/wecode-release
version=
case $# in
  0) ;;
  1) [ "$1" = "--help" ] || fail "Usage: install.sh [--version vX.Y.Z]"
     printf '%s\n' 'Usage: install.sh [--version vX.Y.Z]' 'Installs for the current user; no sudo. Requires curl, unzip and SHA-256.'; exit 0 ;;
  2) [ "$1" = "--version" ] || fail "Unknown option: $1"; version=$2 ;;
  *) fail "Usage: install.sh [--version vX.Y.Z]" ;;
esac
for tool in curl unzip awk grep cmp mktemp; do command -v "$tool" >/dev/null 2>&1 || fail "Required system tool missing: $tool"; done
case "$(uname -s)" in
  Darwin) os=macos;;
  Linux) os=linux; getconf GNU_LIBC_VERSION >/dev/null 2>&1 || fail "This installer currently requires glibc Linux";;
  *) fail "Unsupported OS; use install.ps1 on Windows";;
esac
case "$(uname -m)" in arm64|aarch64) arch=arm64;; x86_64|amd64) arch=x86_64;; *) fail "Unsupported CPU architecture";; esac
if [ "$os" = macos ] && [ "$(sysctl -in sysctl.proc_translated 2>/dev/null || :)" = 1 ]; then arch=arm64; fi
fetch() { curl -q --proto '=https' --proto-redir '=https' --connect-timeout 20 --retry 2 -fLsS "$@"; }
if [ -z "$version" ]; then
  target=$(fetch -o /dev/null -w '%{url_effective}' "$repo/releases/latest") || fail "No reachable stable release. See $repo/releases"
  case "$target" in "$repo/releases/tag/"*) version=${target##*/};; *) fail "No stable release is available. See $repo/releases";; esac
fi
printf '%s\n' "$version" | LC_ALL=C grep -Eq '^v(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$' || fail "Invalid release tag; expected vX.Y.Z"
bundle=wecode-$os-$arch
asset=$bundle.zip
[ -n "${HOME:-}" ] && [ -d "$HOME" ] || fail "A valid home directory is required"
root=$HOME/.local/opt/wecode
bin=$HOME/.local/bin
dest=$root/versions/$version
entry=$bin/wecode
mkdir -p "$root/versions" "$bin"
lock=$root/.install-lock
mkdir "$lock" 2>/dev/null || fail "Another installation may be running; check before removing the empty lock directory"
tmp=
entry_tmp=
cleanup() {
  if [ -n "$entry_tmp" ]; then rm -f -- "$entry_tmp"; fi
  if [ -n "$tmp" ]; then rm -rf -- "$tmp"; fi
  rmdir "$lock" 2>/dev/null || :
}
trap cleanup 0
trap 'exit 1' HUP INT TERM
tmp=$(mktemp -d "$root/.stage.XXXXXXXX") || fail "Cannot create staging directory"
printf '%s\n' '#!/bin/sh' '# WeCode installer managed entry v1' "exec \"\$HOME/.local/opt/wecode/versions/$version/wecode\" \"\$@\"" > "$tmp/entry"
if [ -e "$entry" ] || [ -L "$entry" ]; then
  [ ! -L "$entry" ] && [ -f "$entry" ] && cmp -s "$entry" "$tmp/entry" || fail "Existing command or different installed version at $entry; automatic version switching is not yet supported"
fi
found=$(command -v wecode 2>/dev/null || :)
[ -z "$found" ] || [ "$found" = "$entry" ] || fail "Another wecode command already exists: $found"
url=$repo/releases/download/$version
printf 'Installing WeCode %s (%s/%s)...\n' "$version" "$os" "$arch"
fetch -o "$tmp/SHA256SUMS" "$url/SHA256SUMS" || fail "Cannot download release checksums"
expected=$(LC_ALL=C awk -v asset="$asset" '
  $NF==asset {n++; h=substr($0,1,64); if(substr($0,65)!="  " asset || h !~ /^[0-9a-f]+$/ || length(h)!=64) bad=1}
  END {if(n!=1 || bad) exit 1; print h}' "$tmp/SHA256SUMS") || fail "No valid checksum for $asset; target unavailable or checksum list invalid"
check_bundle() {
  for name in wecode wecode-app wecode-tui wecode-acp wecode-acp-agent wecode-a2a wecode-mcp wecode-process-supervisor; do
    [ -f "$1/$name" ] && [ -x "$1/$name" ] || fail "Missing executable: $name"
  done
  [ -f "$1/release.json" ] && [ -f "$1/web/dist/index.html" ] && [ -d "$1/web/dist/assets" ] || fail "Incomplete runtime bundle"
}
if [ -e "$dest" ] || [ -L "$dest" ]; then
  [ ! -L "$dest" ] && [ -d "$dest" ] && [ -f "$dest/.wecode-install-sha256" ] && [ "$(cat "$dest/.wecode-install-sha256")" = "$expected" ] || fail "Existing version directory is not a matching managed installation: $dest"
  check_bundle "$dest"
else
  fetch -o "$tmp/$asset" "$url/$asset" || fail "Cannot download $asset"
  if command -v sha256sum >/dev/null 2>&1; then actual=$(sha256sum "$tmp/$asset" | awk '{print $1}')
  elif command -v shasum >/dev/null 2>&1; then actual=$(shasum -a 256 "$tmp/$asset" | awk '{print $1}')
  else fail "SHA-256 utility missing"; fi
  [ "$actual" = "$expected" ] || fail "SHA-256 mismatch; refusing to extract"
  unzip -Z -1 "$tmp/$asset" > "$tmp/entries" || fail "Invalid ZIP"
  count=$(LC_ALL=C awk -v root="$bundle/" '
    {if(index($0,root)!=1 || $0 ~ /[[:cntrl:]\\:]/ || $0 ~ /(^|\/)\.\.?($|\/)/ || $0 ~ /\/\/|\/$/ || seen[tolower($0)]++) {bad=1; exit} n++}
    END {if(bad || !n) exit 1; print n}' "$tmp/entries") || fail "Unsafe or duplicate ZIP path"
  unzip -Z -l "$tmp/$asset" > "$tmp/listing" || fail "Cannot inspect ZIP entry types"
  regular=$(LC_ALL=C awk 'length($1)==10 && $1 ~ /^-[rwxstST-]+$/ {n++} END {print n+0}' "$tmp/listing")
  [ "$regular" = "$count" ] || fail "ZIP contains non-regular files or invalid entries"
  mkdir "$tmp/unpack"
  unzip -q "$tmp/$asset" -d "$tmp/unpack" || fail "Extraction failed"
  src=$tmp/unpack/$bundle
  check_bundle "$src"
  printf '%s\n' "$expected" > "$src/.wecode-install-sha256"
  [ ! -e "$dest" ] && [ ! -L "$dest" ] || fail "Version directory appeared during installation"
  mv "$src" "$dest" || fail "Cannot activate the version directory"
fi
if [ ! -e "$entry" ] && [ ! -L "$entry" ]; then
  entry_tmp=$(mktemp "$bin/.wecode-entry.XXXXXXXX") || fail "Cannot stage command"
  cp "$tmp/entry" "$entry_tmp" && chmod 755 "$entry_tmp" && ln "$entry_tmp" "$entry" || fail "Cannot publish command without replacing an existing file"
fi
cmp -s "$entry" "$tmp/entry" && [ -x "$entry" ] || fail "Command entry was changed concurrently"
printf '\nInstalled: %s\n' "$entry"
case ":$PATH:" in *":$bin:"*) ;; *) printf '%s\n' 'If wecode is not on PATH, run:' '  export PATH="$HOME/.local/bin:$PATH"';; esac
printf '%s\n' 'Next: wecode setup' 'Then: wecode (terminal) or wecode web (browser)'
