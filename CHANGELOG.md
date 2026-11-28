# Changelog

## Unreleased

- Unix installer: `wecode --version` prints the active release tag (the packaged binary in v0.1.0/v0.1.1 still reports the crate version 0.1.0).

## v0.1.1

- Linux x86_64 package from source 3a43d38a. Same platform set as v0.1.0; no other OS packages yet.

## v0.1.0

- First public package: Linux x86_64 (glibc).
- Unix installer: update/rollback by version pointer, `wecode update`, `wecode uninstall`, three local versions kept, previous pinned entry upgraded.
- Initialize the public distribution repository and first-install entry points.
- Define lightweight packaging, checksum, publication and three-version retention contracts.
- macOS and Windows packages and native installer qualification are not available yet.
