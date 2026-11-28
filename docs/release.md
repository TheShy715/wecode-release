# Release and installer contract

## Scope

The development repository builds and verifies the actual WeCode binaries. This public repository distributes approved runtime ZIPs, user installation scripts, checksums and release notes. Keep the application, sibling executables and required Web resources together. Do not mirror private source history, test materials, credentials, profiles or internal logs.

## Minimal release format

- Use a new stable tag vMAJOR.MINOR.PATCH. The installer resolves GitHub's latest stable release; users can select a retained version explicitly.
- Publish actual verified wecode-<platform>-<architecture>.zip assets and a single SHA256SUMS asset. Platform names follow the existing builder: macos, linux, windows; arm64, x86_64. Only publish actual supported targets, never placeholder packages.
- Every checksum line is 64 lowercase hexadecimal characters, two spaces and the exact ZIP filename. The ZIP already includes format-1 release.json and a payload inventory. Validate those when publishing; independently check the archive digest and extraction boundaries when installing.
- Publish attachments rather than checking binaries into Git. Published asset bytes are unchanged for a version. Correct a bad release by withdrawing it and publishing a new version.

## Trust and security

The initial lightweight trust contract uses official HTTPS GitHub URLs and SHA-256 alongside the assets. This detects corrupted or mismatched downloads, not a compromised publisher account or distribution origin. The installer URL at main is mutable. The Unix installer can verify an OpenSSH Ed25519 signature over SHA256SUMS when a trust anchor is present (a pinned RELEASE_PUBKEY, or ~/.local/opt/wecode/trusted.pub after a first successful verification). Published v0.1.0–v0.1.2 have no SHA256SUMS.sig, and no production public key is pinned yet, so current installs still use HTTPS and SHA-256 only. Do not describe those releases as independently signed, and do not treat this signature as Apple or Microsoft OS trust. Never disable OS protection or silently install system dependencies.

Before public publication, confirm authorization for the actual payload, including third-party notices. Use the existing package verifier and actual basic-use evidence for each included target. A valid ZIP or internal qualification is not a public license. No full regression matrix or paid signature service is required for every release.

## Publication and retention

The development repository's publisher is the normal cross-repository entry point. It verifies the local candidates, creates the shared checksum asset, uploads to a GitHub Release draft, confirms the remote names/sizes/digests, publishes, then prunes old versions. Coordinate one publication at a time; do not have each platform independently publish the same stable tag. An interrupted draft can resume only with identical assets.

Keep **three published versions** by numeric version order. A temporary draft or fourth release during publication is acceptable; once the new release is confirmed, delete older Release objects and their downloadable assets. Keep the small historical tags as version-identity tombstones. Never delete development-repository tags, local installed programs, user data or original build evidence. If cleanup fails, report and retry it; do not claim the retention limit is satisfied. An unrelated/conflicting release requires reconciliation, not silent overwrite. GitHub does not guarantee immediate reclamation of backend storage or deletion of third-party caches.

GitHub immutable releases, if enabled, are compatible with deleting the entire obsolete Release rather than changing its attachments. No paid hosting or CDN is needed.

## Installer scope and verification

The Unix installer installs under ~/.local/opt/wecode/versions/VERSION, records the active version in ~/.local/opt/wecode/current and exposes ~/.local/bin/wecode, a small managed entry that execs the active version. Re-running with another version (or `wecode update [--version]`) downloads, verifies and unpacks the new version before switching the pointer, so any failure leaves the previous version active. An explicit older `--version` is a rollback; it changes programs only, never data. The three most recently installed versions are kept; a version with a running process is never removed. `--uninstall` (or `wecode uninstall`) removes the program and the managed entry only. Windows installs under LOCALAPPDATA/Programs/WeCode/versions and adds the selected version directory to user PATH; it still refuses to switch a different installed version. The installer never replaces an unrelated `wecode` command, never stops an agent and never touches configuration, tasks or projects. `wecode update` downloads the installer from the main branch of this repository, so treat main as a published surface.

Run developer-only fixture checks with `python3 -m unittest discover -s tests -v`. Fixtures do not qualify native binaries or Windows PowerShell. Before advertising support, run the actual installer and package on each supported target, open TUI/Web, complete a simple fixed-model task and reopen. Record actual version, archive digest, environment, results and relevant failure controls in the development repository. Reuse existing evidence; avoid repeating unrelated full matrices.
