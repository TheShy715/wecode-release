# WeCode

WeCode is a local-first general-purpose AI agent. This is its public distribution repository, not a development mirror.

**Status:** installation infrastructure is being initialized. No public binary release or native installer qualification has been completed. The scripts below are the intended installation entry points; without a compatible published release they report an error.

## Install · 安装

macOS / Linux:

```sh
curl -fsSL https://raw.githubusercontent.com/TheShy715/wecode-release/main/install.sh | sh
```

Windows PowerShell:

```powershell
irm https://raw.githubusercontent.com/TheShy715/wecode-release/main/install.ps1 | iex
```

The installer selects a published platform ZIP, checks its SHA-256 and installs for the current user. No Rust, Node.js or Python developer environment is required. Unix needs curl, unzip and a SHA-256 utility; Windows needs PowerShell 5.1+ and the binary's runtime prerequisites. Prefer downloading and reviewing a script before executing it; pin its Git commit URL when reproducibility matters.

After installation, follow any displayed PATH instructions, then:

```sh
wecode setup
wecode
# or
wecode web
```

首次安装无需管理员权限，不会启动模型、读取密钥或修改已有配置。当前脚本提供首次安装和同版本重复安装；跨版本升级、回退与卸载的完整验证仍待完成。

## Downloads · 下载

[GitHub Releases](https://github.com/TheShy715/wecode-release/releases) lists the actual supported platforms. The default installer selects the latest stable release. Download and run the script with `--version vX.Y.Z` (Unix) or `-Version vX.Y.Z` (PowerShell) to select an existing version.

Only the latest **three published versions** are retained. Older releases and their binary assets are deleted; version numbers are not reused. Save a local copy if you need a version for longer.

Maintainers: [release contract](docs/release.md) · [development rules](AGENTS.md) · [security](SECURITY.md) · [changelog](CHANGELOG.md).
