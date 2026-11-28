# WeCode distribution repository

Keep this distribution endpoint small, public-safe and easy to install.

- Product development, builds and integration tests belong in the development repository. Reuse its actual runtime artifacts and evidence; do not duplicate its build system.
- The user goal is one command followed by wecode setup / wecode / wecode web. No developer toolchain, administrator privileges or paid release services for installation.
- Maintain the [release contract](docs/release.md). Publish only actual, reviewed, authorized artifacts; distinguish implementation, fixture tests and native verification. Do not advertise unavailable releases or features.
- ZIPs are GitHub Release assets, never tracked binaries. Do not replace published version bytes or reuse a version number. After a new release is verified and published, retain the latest three and remove older release assets.
- Protect user configuration, history, active tasks and unrelated commands. No automatic data deletion or bypass of OS protection.
- Collaborate flexibly; fix clear defects directly, coordinate actual conflicts, fetch before writing and use normal fast-forward pushes. Keep changes small and verifiable; avoid unnecessary task systems, approval processes and pipelines.
- Use local fixture checks and actual native smoke tests according to impact. No GitHub Actions by default.
