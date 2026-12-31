<#
.SYNOPSIS
    Packages a standalone release archive of BlaiseNotebook for Windows x86_64.
    Includes bin/bvnb.exe, frontend/dist, frontend/server/bin/server.exe, kernel daemon,
    packages/, examples/, demo.bynb, docs/, installers, and metadata files.
#>

param(
    [string]$Version = "",
    [string]$OutDir = "dist",
    [switch]$SkipBuild
)

$ErrorActionPreference = "Stop"

$RepoRoot = Split-Path -Parent $PSScriptRoot
Push-Location $RepoRoot

try {
    if ([string]::IsNullOrWhiteSpace($Version)) {
        $verFile = Join-Path $RepoRoot "VERSION"
        if (Test-Path $verFile) {
            $Version = (Get-Content $verFile -Raw).Trim()
        }
        if ([string]::IsNullOrWhiteSpace($Version)) {
            $Version = "1.0.0"
        }
    }

    $CleanVersion = $Version.Trim().TrimStart('v', 'V')

    if (-not $SkipBuild) {
        $buildScript = Join-Path $RepoRoot "build.ps1"
        if (Test-Path $buildScript) {
            & powershell -ExecutionPolicy Bypass -NoProfile -File $buildScript -Version $CleanVersion
            if ($LASTEXITCODE -ne 0) {
                throw "BlaiseNotebook build.ps1 failed with exit code $LASTEXITCODE"
            }
        } else {
            Push-Location (Join-Path $RepoRoot "bin")
            try {
                & fpc -MObjFPC -Sh -O2 -obvnb.exe bvnb.pas
                if ($LASTEXITCODE -ne 0) {
                    throw "FPC build failed with exit code $LASTEXITCODE"
                }
            } finally {
                Pop-Location
            }
        }
    }

    $exePath = Join-Path $RepoRoot "bin\bvnb.exe"
    if (-not (Test-Path $exePath)) {
        throw "BlaiseNotebook CLI binary not found at $exePath"
    }

    if (-not [System.IO.Path]::IsPathRooted($OutDir)) {
        $OutDirFull = [System.IO.Path]::GetFullPath((Join-Path $RepoRoot $OutDir))
    } else {
        $OutDirFull = [System.IO.Path]::GetFullPath($OutDir)
    }
    if (-not (Test-Path $OutDirFull)) {
        New-Item -ItemType Directory -Path $OutDirFull -Force | Out-Null
    }

    $Arch = "x86_64"
    $AssetBase = "blaisenotebook-v$CleanVersion-windows-$Arch"
    $StageDir = Join-Path $OutDirFull "_stage_$AssetBase"
    if (Test-Path $StageDir) { Remove-Item $StageDir -Recurse -Force }
    New-Item -ItemType Directory -Path (Join-Path $StageDir "bin") -Force | Out-Null

    # 1. Official CLI binary
    Copy-Item $exePath (Join-Path $StageDir "bin\bvnb.exe") -Force

    # 2. Built Frontend SPA (if available)
    $feDistSrc = Join-Path $RepoRoot "frontend\dist"
    if (Test-Path $feDistSrc) {
        New-Item -ItemType Directory -Path (Join-Path $StageDir "frontend") -Force | Out-Null
        Copy-Item $feDistSrc (Join-Path $StageDir "frontend\dist") -Recurse -Force
    }

    # 3. Native server binary, Python daemon & modular packages
    $srvBinSrc = Join-Path $RepoRoot "frontend\server\bin\server.exe"
    if (Test-Path $srvBinSrc) {
        New-Item -ItemType Directory -Path (Join-Path $StageDir "frontend\server\bin") -Force | Out-Null
        Copy-Item $srvBinSrc (Join-Path $StageDir "frontend\server\bin\server.exe") -Force
    }

    foreach ($srvSub in @("kernel", "packages")) {
        $src = Join-Path $RepoRoot "frontend\server\$srvSub"
        if (Test-Path $src) {
            New-Item -ItemType Directory -Path (Join-Path $StageDir "frontend\server") -Force | Out-Null
            Copy-Item $src (Join-Path $StageDir "frontend\server\$srvSub") -Recurse -Force
        }
    }

    # 4. Examples, docs & installer scripts
    foreach ($dirRel in @("examples", "docs")) {
        $srcDir = Join-Path $RepoRoot $dirRel
        if (Test-Path $srcDir) {
            Copy-Item $srcDir (Join-Path $StageDir $dirRel) -Recurse -Force
        }
    }

    New-Item -ItemType Directory -Path (Join-Path $StageDir "scripts") -Force | Out-Null
    foreach ($inst in @("install.ps1", "install.sh")) {
        $instSrc = Join-Path $RepoRoot "scripts\$inst"
        if (Test-Path $instSrc) {
            Copy-Item $instSrc (Join-Path $StageDir "scripts\$inst") -Force
        }
    }

    # 5. Root metadata files & stamped VERSION
    foreach ($metaFile in @("demo.bynb", "README.md", "ROADMAP.md", "LICENSE", "CHANGELOG.md")) {
        $fSrc = Join-Path $RepoRoot $metaFile
        if (Test-Path $fSrc) {
            Copy-Item $fSrc (Join-Path $StageDir $metaFile) -Force
        }
    }
    Set-Content -Path (Join-Path $StageDir "VERSION") -Value $CleanVersion -Encoding UTF8

    # 6. Create zip archive and SHA-256 checksums
    $ZipName = "$AssetBase.zip"
    $ZipPath = Join-Path $OutDirFull $ZipName
    if (Test-Path $ZipPath) { Remove-Item $ZipPath -Force }
    Compress-Archive -Path (Join-Path $StageDir "*") -DestinationPath $ZipPath -CompressionLevel Optimal
    Remove-Item $StageDir -Recurse -Force

    $Hash = (Get-FileHash -Path $ZipPath -Algorithm SHA256).Hash.ToLowerInvariant()
    "$Hash  $ZipName" | Set-Content -Path "$ZipPath.sha256" -Encoding ASCII
    $SumsPath = Join-Path $OutDirFull "SHA256SUMS.txt"
    "$Hash  $ZipName" | Set-Content -Path $SumsPath -Encoding ASCII

    Write-Host "[SUCCESS] Packaged: $ZipPath" -ForegroundColor Green
    Write-Host "[SHA256]  $Hash" -ForegroundColor Cyan
} finally {
    Pop-Location
}
