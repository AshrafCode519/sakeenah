<#
.SYNOPSIS
    Builds the Windows Release executable, portable ZIP, and Inno Setup installer (.exe) for Sakeenah.
.EXAMPLE
    powershell -ExecutionPolicy Bypass -File scripts/build_windows_setup.ps1
#>

param(
    [switch]$SkipFlutterBuild,
    [switch]$RequireInstaller
)

$ErrorActionPreference = "Stop"

$RepoRoot = Resolve-Path (Join-Path $PSScriptRoot "..")
Set-Location $RepoRoot

Write-Host "==========================================================" -ForegroundColor Cyan
Write-Host "   Sakeenah Windows Release & Setup Installer Builder     " -ForegroundColor Cyan
Write-Host "==========================================================" -ForegroundColor Cyan

# 1. Read version from pubspec.yaml
$pubspec = Get-Content -Path (Join-Path $RepoRoot "pubspec.yaml") -Raw
$versionMatch = [regex]::Match($pubspec, '(?m)^version:\s*([^+\r\n\s]+)')
$Version = if ($versionMatch.Success) { $versionMatch.Groups[1].Value.Trim() } else { "1.0.0" }
Write-Host "Detected version: $Version" -ForegroundColor Green

# 2. Build Flutter Windows Release unless skipped
if (-not $SkipFlutterBuild) {
    if (-not (Get-Command flutter -ErrorAction SilentlyContinue)) {
        throw "Flutter SDK not found in PATH. Install Flutter or pass -SkipFlutterBuild if already built."
    }
    Write-Host "Enabling Windows desktop and fetching packages..." -ForegroundColor Yellow
    flutter config --enable-windows-desktop
    flutter pub get

    Write-Host "Building Windows release (flutter build windows --release)..." -ForegroundColor Yellow
    flutter build windows --release
    if ($LASTEXITCODE -ne 0) {
        throw "flutter build windows --release failed with exit code $LASTEXITCODE"
    }
}

# 3. Locate compiled Release output directory
$ReleaseCandidates = @(
    (Join-Path $RepoRoot "build\windows\x64\runner\Release"),
    (Join-Path $RepoRoot "build\windows\runner\Release")
)
$ReleaseDir = $ReleaseCandidates | Where-Object { Test-Path (Join-Path $_ "sakeenah.exe") } | Select-Object -First 1

if (-not $ReleaseDir) {
    throw "Could not find compiled sakeenah.exe in build\windows\x64\runner\Release or build\windows\runner\Release."
}
Write-Host "Found release bundle at: $ReleaseDir" -ForegroundColor Green

$BuildOutDir = Join-Path $RepoRoot "build"
New-Item -ItemType Directory -Force -Path $BuildOutDir | Out-Null

# 4. Create Portable ZIP archive
$ZipPath = Join-Path $BuildOutDir "sakeenah-windows-x64.zip"
if (Test-Path $ZipPath) {
    Remove-Item $ZipPath -Force
}
Write-Host "Creating portable ZIP archive: $ZipPath" -ForegroundColor Yellow
Compress-Archive -Path (Join-Path $ReleaseDir "*") -DestinationPath $ZipPath -CompressionLevel Optimal
Write-Host "Created portable ZIP: $ZipPath" -ForegroundColor Green

# 5. Locate Inno Setup Compiler (ISCC.exe)
$IsccCandidates = @(
    (Get-Command iscc -ErrorAction SilentlyContinue | Select-Object -ExpandProperty Source -ErrorAction SilentlyContinue),
    (Join-Path ${env:ProgramFiles(x86)} "Inno Setup 6\ISCC.exe"),
    (Join-Path $env:ProgramFiles "Inno Setup 6\ISCC.exe"),
    (Join-Path $env:LOCALAPPDATA "Programs\Inno Setup 6\ISCC.exe")
) | Where-Object { $_ -and (Test-Path $_) }

$IsccPath = $IsccCandidates | Select-Object -First 1

if (-not $IsccPath) {
    if ($RequireInstaller) {
        throw "Inno Setup 6 (ISCC.exe) was not found on PATH or standard install directories."
    }
    Write-Warning "Inno Setup 6 (ISCC.exe) was not found."
    Write-Host "To build the Windows Setup .exe installer locally, install Inno Setup 6:" -ForegroundColor Yellow
    Write-Host "  winget install JRSoftware.InnoSetup" -ForegroundColor White
    Write-Host "  # or: choco install innosetup -y" -ForegroundColor White
    Write-Host "Portable ZIP was still created at: $ZipPath" -ForegroundColor Green
    exit 0
}

Write-Host "Found Inno Setup compiler: $IsccPath" -ForegroundColor Green

$InnoDir = Split-Path -Parent $IsccPath
$ArabicIslPath = Join-Path $InnoDir "Languages\Arabic.isl"
$IssPath = Join-Path $PSScriptRoot "windows_setup.iss"

$IsccArgs = @(
    "/DMyAppVersion=$Version",
    "/DSourceDir=$ReleaseDir",
    "/DOutputDir=$BuildOutDir"
)
if (Test-Path $ArabicIslPath) {
    $IsccArgs += "/DHasArabicIsl=1"
}
$IsccArgs += $IssPath

Write-Host "Compiling Windows Setup installer..." -ForegroundColor Yellow
& $IsccPath @IsccArgs
if ($LASTEXITCODE -ne 0) {
    throw "ISCC.exe failed with exit code $LASTEXITCODE"
}

$SetupExe = Join-Path $BuildOutDir "sakeenah-$Version-windows-setup.exe"
if (Test-Path $SetupExe) {
    Write-Host "SUCCESS! Windows Setup installer created at:" -ForegroundColor Green
    Write-Host "  $SetupExe" -ForegroundColor White
} else {
    throw "Expected Setup installer not found at $SetupExe"
}
