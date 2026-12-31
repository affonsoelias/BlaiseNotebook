param(
    [string]$Version = ""
)

$ErrorActionPreference = 'Stop'

$RootDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$BinDir = Join-Path $RootDir 'bin'
$SrcFile = Join-Path $BinDir 'bvnb.pas'
$TargetNew = Join-Path $BinDir 'bvnb_new.exe'
$TargetExe = Join-Path $BinDir 'bvnb.exe'
$TargetBak = Join-Path $BinDir 'bvnb.bak.exe'

if (-not [string]::IsNullOrWhiteSpace($Version)) {
    $env:BVNB_BUILD_VERSION = $Version.Trim().TrimStart('v', 'V')
} elseif ([string]::IsNullOrWhiteSpace($env:BVNB_BUILD_VERSION)) {
    $verFile = Join-Path $RootDir 'VERSION'
    if (Test-Path $verFile) {
        $env:BVNB_BUILD_VERSION = (Get-Content $verFile -Raw).Trim().TrimStart('v', 'V')
    }
    if ([string]::IsNullOrWhiteSpace($env:BVNB_BUILD_VERSION)) {
        $env:BVNB_BUILD_VERSION = '1.0.0'
    }
}

function Find-FpcExecutable {
    $cmd = Get-Command fpc -ErrorAction SilentlyContinue
    if ($cmd) { return $cmd.Source }

    $candidates = @(
        'C:\lazarus\fpc\3.2.2\bin\x86_64-win64\fpc.exe',
        'C:\lazarus\fpc\3.2.0\bin\x86_64-win64\fpc.exe',
        'D:\lazarus\fpc\3.2.2\bin\x86_64-win64\fpc.exe',
        'C:\FPC\3.2.2\bin\i386-win32\fpc.exe'
    )
    foreach ($cand in $candidates) {
        if (Test-Path $cand) { return $cand }
    }
    return $null
}

Write-Host '================================================================'
Write-Host '  BlaiseNotebook CLI Native Build (Windows / PowerShell)'
Write-Host '================================================================'

if (-not (Test-Path $SrcFile)) {
    Write-Host "[ERROR] Source file not found: $SrcFile" -ForegroundColor Red
    exit 1
}

$FpcExe = Find-FpcExecutable
if (-not $FpcExe) {
    Write-Host '[ERROR] Free Pascal Compiler (fpc) was not detected in PATH or standard Lazarus folders.' -ForegroundColor Red
    Write-Host '        Install Lazarus IDE / FPC 3.2.2+: https://www.lazarus-ide.org/'
    exit 1
}

Write-Host "  [+] FPC Compiler: $FpcExe"
Write-Host "  [+] Target Version: $($env:BVNB_BUILD_VERSION)"
Write-Host '  [+] Compiling bin\bvnb.pas -> bin\bvnb_new.exe ...'

Push-Location $BinDir
try {
    if (Test-Path $TargetNew) { Remove-Item -Force $TargetNew }
    & $FpcExe -MObjFPC -Sh -O2 '-obvnb_new.exe' bvnb.pas
    $exitCode = $LASTEXITCODE
} finally {
    Pop-Location
}

if (($exitCode -eq 0) -and (Test-Path $TargetNew)) {
    if (Test-Path $TargetExe) {
        Copy-Item -Force $TargetExe $TargetBak
        Write-Host '  [BACKUP] Previous binary preserved at bin\bvnb.bak.exe'
    }
    Move-Item -Force $TargetNew $TargetExe
    Write-Host ''
    Write-Host '  [SUCCESS] BlaiseNotebook CLI built cleanly: bin\bvnb.exe' -ForegroundColor Green
    & $TargetExe --version
    Write-Host ''
    Write-Host '  Next step (if not already in PATH):'
    Write-Host "    Add '$BinDir' to your User PATH, then run: bvnb doctor"
    Write-Host '================================================================'
    exit 0
} else {
    if (Test-Path $TargetNew) { Remove-Item -Force $TargetNew }
    Write-Host ''
    Write-Host '  [ERROR] Compilation failed. See Free Pascal output above.' -ForegroundColor Red
    if (Test-Path $TargetExe) {
        Write-Host '  [SAFETY] Existing bin\bvnb.exe was NOT modified and remains functional.' -ForegroundColor Yellow
    }
    Write-Host '================================================================'
    exit 1
}
