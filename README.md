# WeCode

WeCode is a local-first general-purpose AI agent. This is its public distribution repository, not a development mirror.

**Status:** v0.1.0, v0.1.1 and v0.1.2 are published for **Linux x86_64** (glibc). The Unix installer was run against these releases (install, update, rollback, uninstall) and the installed program passed a basic-use check (TUI open/quit, Web, one fixed-model task, reopen). macOS and Windows packages are not published yet and are not qualified; the scripts report an error on a target with no published package.

## Install · 安装

macOS / Linux:

```sh
curl -fsSL https://raw.githubusercontent.com/TheShy715/wecode-release/main/install.sh | sh
```

Windows PowerShell:

```powershell
irm https://raw.githubusercontent.com/TheShy715/wecode-release/main/install.ps1 | iex
```

The installer selects a published platform ZIP, checks its SHA-256 and installs for the current user. If a release is independently signed and a trust anchor is present, both installers also verify an OpenSSH Ed25519 signature over SHA256SUMS; current published versions are not signed that way yet. No Rust, Node.js or Python developer environment is required. Unix needs curl, unzip and a SHA-256 utility (and ssh-keygen only when verifying a signature); Windows needs PowerShell 5.1+ (and the Windows OpenSSH Client only when verifying a signature) and the binary's runtime prerequisites. Prefer downloading and reviewing a script before executing it; pin its Git commit URL when reproducibility matters.

After installation, follow any displayed PATH instructions, then:

```sh
wecode setup
wecode
# or
wecode web
```

首次安装无需管理员权限，不会启动模型、读取密钥或修改已有配置。

## Update, roll back, uninstall · 升级、回退、卸载 (macOS / Linux)

```sh
wecode update                      # install the latest release and switch to it
wecode update --version vX.Y.Z     # pin a published version, or roll back to an installed/published one
wecode uninstall                   # remove the program; keeps your configuration, tasks and projects
```

Each version is installed in its own directory and a pointer selects the active one, so a failed download, checksum or extraction leaves the current version untouched. A running App keeps running its own version until it is stopped or idle; nothing is stopped or re-run for you. The three most recently installed versions stay on disk (never one that is running). Rolling back does not roll your data back. On Windows, update by rerunning the installer; select or roll back with `& ([scriptblock]::Create((irm https://raw.githubusercontent.com/TheShy715/wecode-release/main/install.ps1))) -Version vX.Y.Z` and remove the program with `... -Uninstall`. (Windows packages are not published or qualified yet.)

## Downloads · 下载

[GitHub Releases](https://github.com/TheShy715/wecode-release/releases) lists the actual supported platforms. The default installer selects the latest stable release. Download and run the script with `--version vX.Y.Z` (Unix) or `-Version vX.Y.Z` (PowerShell) to select an existing version.

Only the latest **three published versions** are retained. Older releases and their binary assets are deleted; version numbers are not reused. Save a local copy if you need a version for longer.

Maintainers: [release contract](docs/release.md) · [development rules](AGENTS.md) · [security](SECURITY.md) · [changelog](CHANGELOG.md).
