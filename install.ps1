param([string]$Version = "", [switch]$Uninstall, [switch]$Help)
& {
    param([string]$Version, [bool]$Uninstall, [bool]$Help)
    $ErrorActionPreference = "Stop"
    # Production OpenSSH Ed25519 public key, pinned after a controlled key ceremony.
    # Empty: no first-install trust anchor. A local trusted.pub still requires a valid
    # SHA256SUMS.sig. This is not Microsoft Authenticode or SmartScreen trust.
    $ReleasePubKey = ""
    $installer = "https://raw.githubusercontent.com/TheShy715/wecode-release/main/install.ps1"
    $rerun = "& ([scriptblock]::Create((irm $installer)))"
    if ($Help) {
        Write-Host "Usage: install.ps1 [-Version vX.Y.Z] | -Uninstall"
        Write-Host "Installs or updates WeCode for the current user; no administrator rights. -Version selects (or rolls back to) a published version; -Uninstall removes the program and keeps your configuration, tasks and projects."
        Write-Host "From the web: $rerun -Version vX.Y.Z"
        return
    }
    if ($env:OS -ne "Windows_NT") { throw "Use install.sh on macOS/Linux." }
    if (-not $env:LOCALAPPDATA -or -not (Test-Path -LiteralPath $env:LOCALAPPDATA -PathType Container)) { throw "LOCALAPPDATA is unavailable." }
    $sep = [IO.Path]::DirectorySeparatorChar
    $pathSep = [IO.Path]::PathSeparator
    $root = Join-Path (Join-Path $env:LOCALAPPDATA "Programs") "WeCode"
    $versions = Join-Path $root "versions"
    $current = Join-Path $root "current"
    $trusted = Join-Path $root "trusted.pub"
    $lock = Join-Path $root ".install-lock"
    function Test-Managed([string]$entry) {
        $expanded = [Environment]::ExpandEnvironmentVariables($entry).TrimEnd('\', '/')
        return $expanded.StartsWith($versions + $sep, [StringComparison]::OrdinalIgnoreCase)
    }
    # Replace every installer-managed version directory on a PATH value with $target (or none).
    function Get-ManagedPath([string]$value, [string]$target) {
        $entries = @(($value -split [Regex]::Escape($pathSep)) | Where-Object { $_ -and -not (Test-Managed $_) })
        if ($target) { $entries += $target }
        return ($entries -join $pathSep)
    }
    function Register-ManagedPath([string]$target) {
        $userPath = [Environment]::GetEnvironmentVariable("Path", "User")
        $newPath = Get-ManagedPath $userPath $target
        if ($newPath -ne $userPath) { [Environment]::SetEnvironmentVariable("Path", $newPath, "User") }
        $env:Path = Get-ManagedPath $env:Path $target
    }
    function Test-Running([string]$directory) {
        $prefix = $directory.TrimEnd($sep) + $sep
        return @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.Path -and $_.Path.StartsWith($prefix, [StringComparison]::OrdinalIgnoreCase) }).Count -gt 0
    }
    function Enter-Lock {
        try { New-Item -ItemType Directory -Path $lock -ErrorAction Stop | Out-Null }
        catch { throw "Another installation may be running. Check before removing $lock." }
    }
    if ($Uninstall) {
        if (-not (Test-Path -LiteralPath $root -PathType Container)) { throw "WeCode is not installed by this installer." }
        if ((Test-Path -LiteralPath $versions) -and (Test-Running $versions)) { throw "WeCode is running from the installed program; run 'wecode stop' first." }
        Enter-Lock
        try {
            Register-ManagedPath ""
            foreach ($item in @($versions, $current)) {
                if (Test-Path -LiteralPath $item) { Remove-Item -LiteralPath $item -Recurse -Force }
            }
        } finally { Remove-Item -LiteralPath $lock -Force }
        if (-not (Get-ChildItem -LiteralPath $root -Force)) { Remove-Item -LiteralPath $root -Force }
        Write-Host "WeCode program removed. Your configuration, saved tasks and projects were not touched."
        return
    }
    $repo = "https://github.com/TheShy715/wecode-release"
    $api = "https://api.github.com/repos/TheShy715/wecode-release"
    try { $cpu = [System.Runtime.InteropServices.RuntimeInformation]::OSArchitecture.ToString() }
    catch {
        $cpu = $env:PROCESSOR_ARCHITEW6432
        if (-not $cpu) { $cpu = $env:PROCESSOR_ARCHITECTURE }
    }
    switch -Regex ($cpu) {
        "^(X64|AMD64)$" { $arch = "x86_64" }
        "^(Arm64|AARCH64)$" { $arch = "arm64" }
        default { throw "Unsupported Windows architecture: $cpu" }
    }
    if (-not $Version) {
        $release = Invoke-RestMethod -Uri "$api/releases/latest" -Headers @{"User-Agent"="WeCode-installer";"Accept"="application/vnd.github+json"}
        if ($release.draft -or $release.prerelease) { throw "No stable release is available." }
        $Version = [string]$release.tag_name
    }
    if ($Version -cnotmatch '^v(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$') { throw "Invalid release tag; expected vX.Y.Z." }
    $bundle = "wecode-windows-$arch"
    $asset = "$bundle.zip"
    $dest = Join-Path $versions $Version
    $exe = Join-Path $dest "wecode.exe"
    New-Item -ItemType Directory -Force -Path $versions | Out-Null
    Enter-Lock
    $stage = Join-Path $root (".stage-" + [Guid]::NewGuid().ToString("N"))
    try {
        $command = Get-Command wecode -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($command -and -not (Test-Managed (Split-Path -Parent $command.Source))) { throw "Another wecode command already exists on PATH: $($command.Source)" }
        New-Item -ItemType Directory -Path $stage | Out-Null
        $url = "$repo/releases/download/$Version"
        $checksums = Join-Path $stage "SHA256SUMS"
        Invoke-WebRequest -UseBasicParsing -Uri "$url/SHA256SUMS" -OutFile $checksums
        $signature = Join-Path $stage "SHA256SUMS.sig"
        try { Invoke-WebRequest -UseBasicParsing -Uri "$url/SHA256SUMS.sig" -OutFile $signature }
        catch { if (Test-Path -LiteralPath $signature) { Remove-Item -LiteralPath $signature -Force } }
        $allowed = $null
        if ($env:WECODE_RELEASE_ALLOWED_SIGNERS) { $allowed = $env:WECODE_RELEASE_ALLOWED_SIGNERS }
        elseif (Test-Path -LiteralPath $trusted -PathType Leaf) { $allowed = $trusted }
        elseif ($ReleasePubKey) {
            $parts = $ReleasePubKey.Trim() -split '\s+'
            $allowed = Join-Path $stage "allowed_signers"
            [IO.File]::WriteAllText($allowed, "wecode-release namespaces=`"wecode-release`" $($parts[0]) $($parts[1])`n")
        }
        if ($allowed) {
            if (-not (Test-Path -LiteralPath $signature -PathType Leaf)) { throw "This install requires SHA256SUMS.sig; the release is unsigned." }
            $keygen = Get-Command ssh-keygen -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
            if (-not $keygen) { throw "ssh-keygen (Windows OpenSSH Client) is required to verify the release signature." }
            # Feed SHA256SUMS bytes to stdin unchanged; Start-Process -RedirectStandardInput rewrites text.
            $start = New-Object System.Diagnostics.ProcessStartInfo $keygen.Source
            $start.Arguments = (@("-Y", "verify", "-f", $allowed, "-I", "wecode-release", "-n", "wecode-release", "-s", $signature) | ForEach-Object { '"' + $_ + '"' }) -join " "
            $start.UseShellExecute = $false
            $start.RedirectStandardInput = $true
            $start.RedirectStandardOutput = $true
            $start.RedirectStandardError = $true
            $verify = [Diagnostics.Process]::Start($start)
            $bytes = [IO.File]::ReadAllBytes($checksums)
            $verify.StandardInput.BaseStream.Write($bytes, 0, $bytes.Length)
            $verify.StandardInput.BaseStream.Close()
            $null = $verify.StandardOutput.ReadToEnd()
            $null = $verify.StandardError.ReadToEnd()
            $verify.WaitForExit()
            if ($verify.ExitCode -ne 0) { throw "Release signature verification failed; refusing to continue." }
            if (-not (Test-Path -LiteralPath $trusted)) { Copy-Item -LiteralPath $allowed -Destination $trusted }
        }
        $pattern = '^([0-9a-f]{64})  ' + [Regex]::Escape($asset) + '$'
        $matching = @(Get-Content -LiteralPath $checksums | Where-Object { $_ -cmatch ('\s+' + [Regex]::Escape($asset) + '$') })
        if ($matching.Count -ne 1 -or $matching[0] -cnotmatch $pattern) { throw "No valid checksum for $asset." }
        $expected = $matching[0].Substring(0,64)
        function Assert-Bundle([string]$directory) {
            foreach ($name in @("wecode.exe","wecode-app.exe","wecode-tui.exe","wecode-a2a.exe","wecode-acp.exe","wecode-acp-agent.exe","wecode-mcp.exe","release.json",(Join-Path (Join-Path "web" "dist") "index.html"))) {
                if (-not (Test-Path -LiteralPath (Join-Path $directory $name) -PathType Leaf)) { throw "Missing bundle file: $name" }
            }
            if (-not (Test-Path -LiteralPath (Join-Path (Join-Path (Join-Path $directory "web") "dist") "assets") -PathType Container)) { throw "Incomplete Web bundle." }
        }
        $marker = Join-Path $dest ".wecode-install-sha256"
        if (Test-Path -LiteralPath $dest) {
            if (((Get-Item -LiteralPath $dest).Attributes -band [IO.FileAttributes]::ReparsePoint) -or -not (Test-Path -LiteralPath $marker -PathType Leaf) -or (Get-Content -LiteralPath $marker -Raw).Trim() -cne $expected) { throw "Existing version directory is not a matching managed installation." }
            Assert-Bundle $dest
        } else {
            $zip = Join-Path $stage $asset
            Invoke-WebRequest -UseBasicParsing -Uri "$url/$asset" -OutFile $zip
            if ((Get-FileHash -LiteralPath $zip -Algorithm SHA256).Hash.ToLowerInvariant() -cne $expected) { throw "SHA-256 mismatch; refusing extraction." }
            Add-Type -AssemblyName System.IO.Compression.FileSystem
            $archive = [IO.Compression.ZipFile]::OpenRead($zip)
            try {
                $seen = @{}
                foreach ($item in $archive.Entries) {
                    $name = $item.FullName
                    if (-not $name.StartsWith("$bundle/",[StringComparison]::Ordinal) -or $name -match '[:\\<>|?*"\x00-\x1f]' -or $seen.ContainsKey($name)) { throw "Unsafe or duplicate ZIP path: $name" }
                    foreach ($segment in $name.Split('/')) {
                        if (-not $segment -or $segment -in @(".","..") -or $segment -match '[ .]$' -or $segment -match '^(CON|PRN|AUX|NUL|COM[1-9]|LPT[1-9])(\.|$)') { throw "Unsafe ZIP path: $name" }
                    }
                    if ((($item.ExternalAttributes -shr 16) -band 0xF000) -ne 0x8000) { throw "ZIP member is not a regular file: $name" }
                    $seen[$name] = $true
                }
                foreach ($name in $seen.Keys) {
                    $parts = $name.Split('/')
                    for ($i=1; $i -lt $parts.Length; $i++) {
                        if ($seen.ContainsKey(($parts[0..($i-1)] -join '/'))) { throw "ZIP file/directory collision: $name" }
                    }
                }
                $unpack = Join-Path $stage "unpack"
                New-Item -ItemType Directory -Path $unpack | Out-Null
                foreach ($item in $archive.Entries) {
                    $out = [IO.Path]::Combine($unpack, $item.FullName.Replace('/', $sep))
                    New-Item -ItemType Directory -Force -Path (Split-Path -Parent $out) | Out-Null
                    [IO.Compression.ZipFileExtensions]::ExtractToFile($item,$out,$false)
                }
            } finally { $archive.Dispose() }
            $src = Join-Path $unpack $bundle
            Assert-Bundle $src
            Set-Content -LiteralPath (Join-Path $src ".wecode-install-sha256") -Value $expected -Encoding ASCII
            if (Test-Path -LiteralPath $dest) { throw "Version directory appeared during installation." }
            [IO.Directory]::Move($src,$dest)
        }
        $previous = if (Test-Path -LiteralPath $current -PathType Leaf) { (Get-Content -LiteralPath $current -Raw).Trim() } else { "" }
        $pointer = Join-Path $stage "current"
        Set-Content -LiteralPath $pointer -Value $Version -Encoding ASCII
        Move-Item -LiteralPath $pointer -Destination $current -Force
        Register-ManagedPath $dest
        # Keep the active version and the two most recently installed ones; never remove a running version.
        $installed = @(Get-ChildItem -LiteralPath $versions -Directory -Force | ForEach-Object { Get-Item -LiteralPath (Join-Path $_.FullName ".wecode-install-sha256") -Force -ErrorAction SilentlyContinue } | Sort-Object LastWriteTimeUtc -Descending)
        foreach ($stamp in ($installed | Select-Object -Skip 3)) {
            $directory = Split-Path -Parent $stamp.FullName
            if ((Split-Path -Leaf $directory) -eq $Version -or (Test-Running $directory)) { continue }
            try { Remove-Item -LiteralPath $directory -Recurse -Force }
            catch { Write-Warning "Could not remove old version ${directory}: $($_.Exception.Message)" }
        }
        if ($previous -and $previous -ne $Version) {
            Write-Host "Switched WeCode $previous -> $Version. A running App keeps its version until it is stopped or idle; your configuration and tasks are unchanged."
            Write-Host "Roll back with: $rerun -Version $previous (data is not rolled back)."
        }
        Write-Host "Installed: $exe"
        Write-Host "Open a new terminal if PATH has not refreshed. Next: wecode setup; then wecode or wecode web."
        Write-Host "Update later with: $rerun ; remove with: $rerun -Uninstall"
    } finally {
        if (Test-Path -LiteralPath $stage) { Remove-Item -LiteralPath $stage -Recurse -Force }
        Remove-Item -LiteralPath $lock -Force
    }
} $Version ([bool]$Uninstall) ([bool]$Help)
