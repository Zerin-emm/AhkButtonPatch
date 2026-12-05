#Requires -Version 5.1
[CmdletBinding()]
param(
    [string]$Iscc = "",
    [string]$Version = "2.0.32"
)

$ErrorActionPreference = "Stop"
$root = Split-Path -Parent $PSScriptRoot
$installer = Join-Path $root "installer"
$out = Join-Path $root "out"
$iss = Join-Path $installer "patch.iss"

$parts = $Version.Split('.')
if ($parts.Count -ne 3 -or ($parts | Where-Object { $_ -notmatch '^\d+$' })) {
    throw "Version must be X.Y.Z, got: $Version"
}
$defines = @(
    "/DPatchVerText=$Version",
    "/DPatchMajor=$($parts[0])",
    "/DPatchMinor=$($parts[1])",
    "/DPatchRev=$($parts[2])"
)
$setupNames = @(
    "AutoHotkey-$Version-patched-x32-x64-setup.exe",
    "AutoHotkey-$Version-patched-x86-setup.exe"
)
New-Item -ItemType Directory -Force $out | Out-Null

# Depends on the two interpreters produced by build.ps1
foreach ($name in "AutoHotkey64.exe", "AutoHotkey32.exe") {
    if (-not (Test-Path (Join-Path $installer "payload\$name"))) {
        throw "Missing $name; run scripts\build.ps1 first."
    }
}

# Locate ISCC.exe
if (-not $Iscc) {
    $isccCmd = Get-Command ISCC.exe -ErrorAction SilentlyContinue
    $paths = @()
    if ($isccCmd) {
        if ($isccCmd.Source) { $paths += $isccCmd.Source }
        if ($isccCmd.Path)   { $paths += $isccCmd.Path }
    }
    $paths += @(
        "C:\Program Files (x86)\Inno Setup 6\ISCC.exe",
        "C:\Program Files\Inno Setup 6\ISCC.exe",
        "D:\Inno Setup 6.6.1\ISCC.exe",
        "D:\wenjian\Project\innosetup\build\test_full\ISCC.exe"
    )
    foreach ($p in $paths) {
        if ($p -and (Test-Path -LiteralPath $p)) {
            $Iscc = $p
            break
        }
    }
}
if (-not $Iscc -or -not (Test-Path -LiteralPath $Iscc)) {
    throw "ISCC.exe (Inno Setup 6) not found. Use -Iscc to specify it."
}

# Two packages from one script: default combo, and /DPatch32Only for x86-only.
Push-Location $installer
try {
    Write-Host "Compiling x64+x32 patch installer (v$Version) ..."
    & $Iscc @defines $iss
    if ($LASTEXITCODE -ne 0) { throw "ISCC compile failed (combo)" }

    Write-Host "Compiling x86-only patch installer (v$Version) ..."
    & $Iscc @defines "/DPatch32Only" $iss
    if ($LASTEXITCODE -ne 0) { throw "ISCC compile failed (x86-only)" }
} finally {
    Pop-Location
}

$shaPath = Join-Path $out "sha256.txt"
$lines = @()
if (Test-Path $shaPath) {
    $lines = @(Get-Content $shaPath | Where-Object { $_ -notmatch '(?i)setup\.exe' })
}
foreach ($name in $setupNames) {
    $setup = Join-Path $out $name
    if (-not (Test-Path $setup)) { throw "Installer not produced: $setup" }
    $hash = (Get-FileHash $setup -Algorithm SHA256).Hash
    $lines += "$hash  $name"
    Write-Host "OK: $name"
    Write-Host "SHA256: $hash"
}
$lines | Set-Content $shaPath -Encoding ascii
