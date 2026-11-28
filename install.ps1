param([string]$Version = "", [switch]$Help)
& {
    param([string]$Version, [bool]$Help)
    $ErrorActionPreference = "Stop"
    if ($Help) { Write-Host "Usage: install.ps1 [-Version vX.Y.Z]"; return }
    if ($env:OS -ne "Windows_NT") { throw "Use install.sh on macOS/Linux." }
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
    if (-not $env:LOCALAPPDATA -or -not (Test-Path -LiteralPath $env:LOCALAPPDATA -PathType Container)) { throw "LOCALAPPDATA is unavailable." }
    $bundle = "wecode-windows-$arch"
    $asset = "$bundle.zip"
    $root = Join-Path $env:LOCALAPPDATA "Programs\WeCode"
    $versions = Join-Path $root "versions"
    $dest = Join-Path $versions $Version
    $exe = Join-Path $dest "wecode.exe"
    New-Item -ItemType Directory -Force -Path $versions | Out-Null
    $lock = Join-Path $root ".install-lock"
    try { New-Item -ItemType Directory -Path $lock -ErrorAction Stop | Out-Null }
    catch { throw "Another installation may be running. Check before removing $lock." }
    $stage = Join-Path $root (".stage-" + [Guid]::NewGuid().ToString("N"))
    try {
        $userPath = [Environment]::GetEnvironmentVariable("Path","User")
        $pathEntries = @($userPath -split ";" | Where-Object { $_ })
        foreach ($p in $pathEntries) {
            $expanded = [Environment]::ExpandEnvironmentVariables($p).TrimEnd('\')
            if ($expanded.StartsWith($versions + "\",[StringComparison]::OrdinalIgnoreCase) -and $expanded -ine $dest) { throw "Another managed version is on PATH. Automatic version switching is not yet supported." }
        }
        $command = Get-Command wecode -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($command -and ($command.CommandType -ne "Application" -or $command.Source -ine $exe)) { throw "Another wecode command already exists on PATH." }
        New-Item -ItemType Directory -Path $stage | Out-Null
        $url = "$repo/releases/download/$Version"
        $checksums = Join-Path $stage "SHA256SUMS"
        Invoke-WebRequest -UseBasicParsing -Uri "$url/SHA256SUMS" -OutFile $checksums
        $pattern = '^([0-9a-f]{64})  ' + [Regex]::Escape($asset) + '$'
        $matching = @(Get-Content -LiteralPath $checksums | Where-Object { $_ -cmatch ('\s+' + [Regex]::Escape($asset) + '$') })
        if ($matching.Count -ne 1 -or $matching[0] -cnotmatch $pattern) { throw "No valid checksum for $asset." }
        $expected = $matching[0].Substring(0,64)
        function Check-Bundle([string]$directory) {
            foreach ($name in @("wecode.exe","wecode-app.exe","wecode-tui.exe","wecode-a2a.exe","wecode-acp.exe","wecode-acp-agent.exe","wecode-mcp.exe","release.json","web\dist\index.html")) {
                if (-not (Test-Path -LiteralPath (Join-Path $directory $name) -PathType Leaf)) { throw "Missing bundle file: $name" }
            }
            if (-not (Test-Path -LiteralPath (Join-Path $directory "web\dist\assets") -PathType Container)) { throw "Incomplete Web bundle." }
        }
        $marker = Join-Path $dest ".wecode-install-sha256"
        if (Test-Path -LiteralPath $dest) {
            if (((Get-Item -LiteralPath $dest).Attributes -band [IO.FileAttributes]::ReparsePoint) -or -not (Test-Path -LiteralPath $marker -PathType Leaf) -or (Get-Content -LiteralPath $marker -Raw).Trim() -cne $expected) { throw "Existing version directory is not a matching managed installation." }
            Check-Bundle $dest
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
                    $out = Join-Path $unpack ($item.FullName.Replace('/','\'))
                    New-Item -ItemType Directory -Force -Path (Split-Path -Parent $out) | Out-Null
                    [IO.Compression.ZipFileExtensions]::ExtractToFile($item,$out,$false)
                }
            } finally { $archive.Dispose() }
            $src = Join-Path $unpack $bundle
            Check-Bundle $src
            Set-Content -LiteralPath (Join-Path $src ".wecode-install-sha256") -Value $expected -Encoding ASCII
            [IO.Directory]::Move($src,$dest)
        }
        $known = @($pathEntries | ForEach-Object { [Environment]::ExpandEnvironmentVariables($_).TrimEnd('\') })
        if ($known -inotcontains $dest) {
            $newPath = if ($userPath) { $userPath.TrimEnd(';') + ";" + $dest } else { $dest }
            [Environment]::SetEnvironmentVariable("Path",$newPath,"User")
        }
        if (($env:Path -split ";") -inotcontains $dest) { $env:Path = $env:Path.TrimEnd(';') + ";" + $dest }
        Write-Host "Installed: $exe"
        Write-Host "Open a new terminal if PATH has not refreshed. Next: wecode setup; then wecode or wecode web."
    } finally {
        if (Test-Path -LiteralPath $stage) { Remove-Item -LiteralPath $stage -Recurse -Force }
        Remove-Item -LiteralPath $lock -Force
    }
} $Version ([bool]$Help)
