#!/bin/sh
set -eu
umask 077
fail() { printf 'WeCode: %s\n' "$*" >&2; exit 1; }
repo=https://github.com/TheShy715/wecode-release
# Production OpenSSH Ed25519 public key, pinned after a controlled key ceremony.
# Empty: no first-install trust anchor. A local ~/.local/opt/wecode/trusted.pub
# still requires a valid SHA256SUMS.sig. This is not Apple or Microsoft OS trust.
RELEASE_PUBKEY=
version=
uninstall=
usage='Usage: install.sh [--version vX.Y.Z] | --uninstall'
case $# in
  0) ;;
  1) case "$1" in
       --help) printf '%s\n' "$usage" 'Installs or updates for the current user; no sudo. --version selects (or rolls back to) a published version; --uninstall removes the program and keeps your configuration, tasks and projects. Requires curl, unzip and SHA-256.'; exit 0 ;;
       --uninstall) uninstall=1 ;;
       *) fail "$usage" ;;
     esac ;;
  2) [ "$1" = "--version" ] || fail "Unknown option: $1"; version=$2 ;;
  *) fail "$usage" ;;
esac
[ -n "${HOME:-}" ] && [ -d "$HOME" ] || fail "A valid home directory is required"
root=$HOME/.local/opt/wecode
bin=$HOME/.local/bin
entry=$bin/wecode
managed() { [ -f "$1" ] && [ ! -L "$1" ] && sed -n 2p "$1" | grep -Eq '^# WeCode installer managed entry v[12]$'; }
running() { command -v ps >/dev/null 2>&1 && ps -axo args= 2>/dev/null | grep -F -- "$root/versions/$1" | grep -qv 'grep'; }
if [ -n "$uninstall" ]; then
  [ -d "$root" ] || fail "WeCode is not installed by this installer"
  if running ""; then fail "WeCode is running from the installed program; run 'wecode stop' first"; fi
  if [ -e "$entry" ] || [ -L "$entry" ]; then
    if managed "$entry"; then rm -f -- "$entry"; else printf 'WeCode: left %s in place (not created by this installer)\n' "$entry" >&2; fi
  fi
  rm -rf -- "$root/versions" "$root/current"
  rmdir "$root" 2>/dev/null || :
  printf '%s\n' 'WeCode program removed. Your configuration, saved tasks and projects were not touched.'
  exit 0
fi
for tool in curl unzip awk grep cmp mktemp sed; do command -v "$tool" >/dev/null 2>&1 || fail "Required system tool missing: $tool"; done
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
dest=$root/versions/$version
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
cat > "$tmp/entry" <<'ENTRY'
#!/bin/sh
# WeCode installer managed entry v2
root="$HOME/.local/opt/wecode"
installer=https://raw.githubusercontent.com/TheShy715/wecode-release/main/install.sh
case "${1:-}" in
  update|uninstall)
    command -v curl >/dev/null 2>&1 || { echo "WeCode: curl is required to $1" >&2; exit 1; }
    script=$(curl -q --proto '=https' --proto-redir '=https' -fsSL "$installer") || { echo "WeCode: cannot download the installer" >&2; exit 1; }
    if [ "$1" = uninstall ]; then set -- --uninstall; else shift; fi
    exec /bin/sh -c "$script" wecode-installer "$@" ;;
  --version)
    read -r active < "$root/current" 2>/dev/null || { echo "WeCode: no active version; run the installer again" >&2; exit 1; }
    printf 'wecode %s\n' "${active#v}"
    exit 0 ;;
esac
read -r active < "$root/current" 2>/dev/null || { echo "WeCode: no active version; run the installer again" >&2; exit 1; }
exec "$root/versions/$active/wecode" "$@"
ENTRY
if [ -e "$entry" ] || [ -L "$entry" ]; then
  managed "$entry" || fail "Existing command at $entry was not created by this installer; refusing to replace it"
fi
found=$(command -v wecode 2>/dev/null || :)
[ -z "$found" ] || [ "$found" = "$entry" ] || fail "Another wecode command already exists: $found"
url=$repo/releases/download/$version
printf 'Installing WeCode %s (%s/%s)...\n' "$version" "$os" "$arch"
fetch -o "$tmp/SHA256SUMS" "$url/SHA256SUMS" || fail "Cannot download release checksums"
have_sig=
if fetch -o "$tmp/SHA256SUMS.sig" "$url/SHA256SUMS.sig" 2>/dev/null; then
  have_sig=1
else
  rm -f "$tmp/SHA256SUMS.sig"
fi
trusted=$root/trusted.pub
allowed=
if [ -n "${WECODE_RELEASE_ALLOWED_SIGNERS:-}" ]; then
  allowed=$WECODE_RELEASE_ALLOWED_SIGNERS
elif [ -f "$trusted" ]; then
  allowed=$trusted
elif [ -n "$RELEASE_PUBKEY" ]; then
  printf 'wecode-release namespaces="wecode-release" %s\n' "$(printf '%s\n' "$RELEASE_PUBKEY" | awk '{print $1, $2}')" > "$tmp/allowed_signers"
  allowed=$tmp/allowed_signers
fi
if [ -n "$allowed" ]; then
  [ -n "$have_sig" ] || fail "This install requires SHA256SUMS.sig; the release is unsigned"
  command -v ssh-keygen >/dev/null 2>&1 || fail "ssh-keygen is required to verify the release signature"
  ssh-keygen -Y verify -f "$allowed" -I wecode-release -n wecode-release -s "$tmp/SHA256SUMS.sig" < "$tmp/SHA256SUMS" \
    || fail "Release signature verification failed; refusing to continue"
  if [ ! -f "$trusted" ]; then
    cp "$allowed" "$trusted" || fail "Cannot install the release trust anchor"
    chmod 600 "$trusted" || :
  fi
fi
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
previous=
[ ! -f "$root/current" ] || previous=$(cat "$root/current" 2>/dev/null || :)
printf '%s\n' "$version" > "$tmp/current"
mv -f "$tmp/current" "$root/current" || fail "Cannot activate $version"
entry_tmp=$(mktemp "$bin/.wecode-entry.XXXXXXXX") || fail "Cannot stage command"
cp "$tmp/entry" "$entry_tmp" && chmod 755 "$entry_tmp" && mv -f "$entry_tmp" "$entry" || fail "Cannot publish command"
entry_tmp=
cmp -s "$entry" "$tmp/entry" && [ -x "$entry" ] || fail "Command entry was changed concurrently"
# Keep the active version and the two most recently installed ones; never remove a version that is running.
if command -v ls >/dev/null 2>&1; then
  keep=0
  for marker in $(ls -1t "$root"/versions/*/.wecode-install-sha256 2>/dev/null); do
    name=${marker%/.wecode-install-sha256}; name=${name##*/}
    keep=$((keep+1))
    [ "$keep" -le 3 ] || [ "$name" = "$version" ] || running "$name/" || rm -rf -- "$root/versions/$name"
  done
fi
if [ -n "$previous" ] && [ "$previous" != "$version" ]; then
  printf '\nSwitched WeCode %s -> %s. A running App keeps its version until it is stopped or idle; your configuration and tasks are unchanged.\n' "$previous" "$version"
  printf '%s\n' "Roll back with: wecode update --version $previous (data is not rolled back)."
fi
printf '\nInstalled: %s\n' "$entry"
case ":$PATH:" in *":$bin:"*) ;; *) printf '%s\n' 'If wecode is not on PATH, run:' '  export PATH="$HOME/.local/bin:$PATH"';; esac
printf '%s\n' 'Next: wecode setup' 'Then: wecode (terminal) or wecode web (browser)' 'Update later with: wecode update'
