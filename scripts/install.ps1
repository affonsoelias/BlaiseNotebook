<#
.SYNOPSIS
    Official BlaiseNotebook Installer for Windows.
    Downloads a verified GitHub Release archive, installs into %USERPROFILE%\.blaisenotebook,
    persists the active release channel (stable | nightly), and updates the User PATH.
#>

param(
    [string]$Version = "",
    [string]$Repo = $(if ($env:BLAISENOTEBOOK_UPGRADE_REPO) { $env:BLAISENOTEBOOK_UPGRADE_REPO } else { "affonsoelias/BlaiseNotebook" }),
    [string]$InstallRoot = $(if ($env:BLAISENOTEBOOK_HOME) { $env:BLAISENOTEBOOK_HOME } else { Join-Path $env:USERPROFILE ".blaisenotebook" }),
    [string]$Channel = "",
    [switch]$Nightly,
    [switch]$AllowUnsigned,
    [switch]$NoPathUpdate
)

$ErrorActionPreference = "Stop"

# Normalize channel aliases (main -> stable, develop/dev -> nightly)
$ResolvedChannel = "stable"
if (-not [string]::IsNullOrWhiteSpace($Channel)) {
    switch ($Channel.Trim().ToLowerInvariant()) {
        "main"    { $ResolvedChannel = "stable" }
        "stable"  { $ResolvedChannel = "stable" }
        "develop" { $ResolvedChannel = "nightly"; $Nightly = $true }
        "dev"     { $ResolvedChannel = "nightly"; $Nightly = $true }
        "nightly" { $ResolvedChannel = "nightly"; $Nightly = $true }
        default   { throw "Invalid channel '$Channel'. Valid options: stable or nightly." }
    }
} elseif ($Nightly) {
    $ResolvedChannel = "nightly"
}

Write-Host "========================================================" -ForegroundColor Cyan
Write-Host "  BlaiseNotebook Official Installer (Windows)           " -ForegroundColor Cyan
Write-Host "========================================================" -ForegroundColor Cyan

$apiHeaders = @{ "User-Agent" = "BlaiseNotebook-Installer"; "Accept" = "application/vnd.github.v3+json" }
if ($Version) {
    $verTag = if ($Version.StartsWith("v")) { $Version } else { "v$Version" }
    $releaseUrl = "https://api.github.com/repos/$Repo/releases/tags/$verTag"
    $release = Invoke-RestMethod -Uri $releaseUrl -Headers $apiHeaders
} elseif ($Nightly) {
    $releases = Invoke-RestMethod -Uri "https://api.github.com/repos/$Repo/releases?per_page=15" -Headers $apiHeaders
    $release = $releases | Where-Object { $_.prerelease -or ($_.tag_name -like "*nightly*") } | Select-Object -First 1
    if (-not $release) { $release = $releases | Select-Object -First 1 }
} else {
    $releaseUrl = "https://api.github.com/repos/$Repo/releases/latest"
    $release = Invoke-RestMethod -Uri $releaseUrl -Headers $apiHeaders
}

if (-not $release) {
    throw "No published release found for repository $Repo."
}

$asset = $release.assets | Where-Object {
    ($_.name -match "windows") -and ($_.name -match "x86_64|x64|amd64") -and ($_.name -notmatch "\.(sha256|sig|asc)$")
} | Select-Object -First 1

if (-not $asset) {
    throw "No compatible Windows x86_64 archive found in release $($release.tag_name)."
}

$sumAsset = $release.assets | Where-Object {
    $_.name -eq "$($asset.name).sha256" -or $_.name -eq "SHA256SUMS.txt"
} | Select-Object -First 1

$tmpDir = Join-Path $env:TEMP ("blaisenotebook_install_" + [Guid]::NewGuid().ToString("N"))
New-Item -ItemType Directory -Path $tmpDir -Force | Out-Null

try {
    $pkgPath = Join-Path $tmpDir $asset.name
    $extDir = Join-Path $tmpDir "extracted"
    Write-Host "[1/4] Downloading $($asset.name) ($($release.tag_name))..."
    Invoke-WebRequest -Uri $asset.browser_download_url -OutFile $pkgPath -Headers $apiHeaders -UseBasicParsing

    Write-Host "[2/4] Verifying SHA-256 integrity..."
    $computedHash = (Get-FileHash -Path $pkgPath -Algorithm SHA256).Hash.ToLowerInvariant()
    if ($sumAsset) {
        $rawContent = (Invoke-WebRequest -Uri $sumAsset.browser_download_url -Headers $apiHeaders -UseBasicParsing).Content
        $sumText = if ($rawContent -is [byte[]]) { [System.Text.Encoding]::UTF8.GetString($rawContent) } else { [string]$rawContent }
        if ($sumText.ToLowerInvariant() -notmatch [regex]::Escape($computedHash)) {
            throw "SHA-256 verification failed for $($asset.name)!"
        }
        Write-Host "      [OK] Checksum verified: $computedHash" -ForegroundColor Green
    } elseif (-not $AllowUnsigned) {
        throw "No SHA-256 checksum asset found. Pass -AllowUnsigned to override."
    }

    Write-Host "[3/4] Installing into $InstallRoot..."
    Expand-Archive -Path $pkgPath -DestinationPath $extDir -Force
    $exeSrc = Get-ChildItem -Path $extDir -Recurse -Filter "bvnb.exe" | Select-Object -First 1
    if (-not $exeSrc) { throw "bvnb.exe not found inside archive." }

    $srcRoot = Split-Path -Parent $exeSrc.DirectoryName
    if (-not (Test-Path (Join-Path $srcRoot "frontend"))) {
        $srcRoot = $extDir
    }

    New-Item -ItemType Directory -Path $InstallRoot -Force | Out-Null
    $binDest = Join-Path $InstallRoot "bin"
    New-Item -ItemType Directory -Path $binDest -Force | Out-Null

    $oldExe = Join-Path $binDest "bvnb.exe"
    $bakExe = Join-Path $binDest "bvnb.bak.exe"
    $staleOld = Join-Path $binDest "bvnb.old.exe"
    if (Test-Path $oldExe) {
        Copy-Item $oldExe $bakExe -Force
        if (Test-Path $staleOld) {
            Remove-Item $staleOld -Force -ErrorAction SilentlyContinue
        }
        Move-Item -Path $oldExe -Destination $staleOld -Force
    }
    Copy-Item (Join-Path $exeSrc.DirectoryName "*") $binDest -Recurse -Force

    foreach ($relDir in @("frontend", "examples", "docs", "scripts")) {
        $src = Join-Path $srcRoot $relDir
        $dst = Join-Path $InstallRoot $relDir
        if (Test-Path $src) {
            if (Test-Path $dst) { Remove-Item $dst -Recurse -Force }
            Copy-Item $src $dst -Recurse -Force
        }
    }

    foreach ($metaFile in @("demo.bynb", "VERSION", "README.md", "ROADMAP.md", "LICENSE", "CHANGELOG.md")) {
        $fSrc = Join-Path $srcRoot $metaFile
        if (Test-Path $fSrc) {
            Copy-Item $fSrc (Join-Path $InstallRoot $metaFile) -Force
        }
    }

    # Persist release channel in ~/.blaisenotebook/config.json
    $cfgPath = Join-Path $InstallRoot "config.json"
    $cfgObj = @{}
    if (Test-Path $cfgPath) {
        try {
            $parsed = Get-Content $cfgPath -Raw | ConvertFrom-Json
            foreach ($prop in $parsed.PSObject.Properties) {
                $cfgObj[$prop.Name] = $prop.Value
            }
        } catch {
            $cfgObj = @{}
        }
    }
    $cfgObj["channel"] = $ResolvedChannel
    ($cfgObj | ConvertTo-Json -Depth 4) | Set-Content -Path $cfgPath -Encoding UTF8

    if (-not $NoPathUpdate) {
        $userPath = [Environment]::GetEnvironmentVariable("Path", "User")
        if ($userPath -notlike "*$binDest*") {
            $newPath = if ([string]::IsNullOrWhiteSpace($userPath)) { $binDest } else { "$userPath;$binDest" }
            [Environment]::SetEnvironmentVariable("Path", $newPath, "User")
            Write-Host "      [OK] Added $binDest to User PATH." -ForegroundColor Green
        }
    }

    Write-Host "[4/4] Installed cleanly! (channel: $ResolvedChannel)" -ForegroundColor Green
    & (Join-Path $binDest "bvnb.exe") --version
} finally {
    if (Test-Path $tmpDir) { Remove-Item $tmpDir -Recurse -Force }
}
