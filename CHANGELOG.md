# Changelog

## Unreleased

- Windows installer (install.ps1): switch versions by rerunning it (`-Version` for rollback), `-Uninstall`, keep three versions (never a running one), and the same optional SHA256SUMS.sig check and trusted.pub pin as Unix. Verified with PowerShell 7 fixtures on Linux only; not yet run on Windows and no Windows package is published.
- Installer no longer prints a curl 404 when an unsigned release has no SHA256SUMS.sig.
- Fixture: a concurrent install is refused and keeps the active version.
- Unix installer can verify an OpenSSH Ed25519 signature over SHA256SUMS when a trust anchor is present, and pins ~/.local/opt/wecode/trusted.pub after the first success. Unsigned current releases still install with HTTPS and SHA-256. No production signing key is designated yet; v0.1.0–v0.1.2 remain unsigned. This is not Apple or Microsoft OS code signing.

## v0.1.2

- Linux x86_64 package from source c1f531e8. The packaged `wecode --version` now matches the release tag.
- Still Linux x86_64 only; macOS and Windows packages are not available yet.

## v0.1.1

- Linux x86_64 package from source 3a43d38a. Same platform set as v0.1.0; no other OS packages yet.

## v0.1.0

- First public package: Linux x86_64 (glibc).
- Unix installer: update/rollback by version pointer, `wecode update`, `wecode uninstall`, three local versions kept, previous pinned entry upgraded.
- Initialize the public distribution repository and first-install entry points.
- Define lightweight packaging, checksum, publication and three-version retention contracts.
- macOS and Windows packages and native installer qualification are not available yet.
