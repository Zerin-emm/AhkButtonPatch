#Requires -Version 5.1
[CmdletBinding()]
param(
    [string]$Tag = "v2.0.32",
    [string]$ZipPath = ""
)

$ErrorActionPreference = "Stop"
$root = Split-Path -Parent $PSScriptRoot
$work = Join-Path $root "work"
$payload = Join-Path $root "installer\payload"
$out = Join-Path $root "out"
$ver = $Tag.TrimStart('v')
$srcDir = Join-Path $work "AutoHotkey-$ver"
$patch = Join-Path $root "patches\0001-gui-button-background.patch"
$sln = Join-Path $srcDir "AutoHotkeyx.sln"

New-Item -ItemType Directory -Force $work, $payload, $out | Out-Null

# 1. Get upstream source
if (-not (Test-Path $sln)) {
    if (-not $ZipPath) {
        $ZipPath = Join-Path $work "ahk-$ver.zip"
        if (-not (Test-Path $ZipPath)) {
            Write-Host "Downloading AutoHotkey $Tag ..."
            $ProgressPreference = 'SilentlyContinue'
            Invoke-WebRequest -Uri "https://codeload.github.com/AutoHotkey/AutoHotkey/zip/refs/tags/$Tag" -OutFile $ZipPath -TimeoutSec 180
        }
    }
    if (-not (Test-Path $ZipPath)) { throw "Source zip not found: $ZipPath" }
    Expand-Archive -Path $ZipPath -DestinationPath $work -Force
}
if (-not (Test-Path $sln)) { throw "Source tree incomplete: $srcDir" }

# 2. Apply patch (idempotent: skip if already applied)
$gui = Join-Path $srcDir "source\script_gui.cpp"
$marker = "With visual styles, a themed push button"
if (Select-String -Path $gui -Pattern $marker -SimpleMatch -Quiet) {
    Write-Host "Patch already applied, skipping."
} else {
    # Preflight: verify the exact upstream code shape BEFORE applying the patch.
    # This catches official fixes / refactors at the source, instead of letting a
    # duplicated patch slip through and fail later in the pixel gate.
    Write-Host "Preflight: checking upstream anchors ..."
    & (Join-Path $PSScriptRoot "check-anchors.ps1") -GuiPath $gui

    Write-Host "Applying patch ..."
    $gitOut = & git -C $srcDir apply --check $patch 2>&1
    if ($LASTEXITCODE -ne 0) {
        Write-Host "[FAIL] git apply --check 失败（锚点预检通过，但补丁仍失配）" -ForegroundColor Red
        $gitOut | ForEach-Object { Write-Host "  git: $_" }
        Write-Host "  补丁文件: $patch"
        Write-Host "  源码文件: $gui"
        Write-Host "  上游可能有空白/注释级变动；按 UPSTREAM.md 重锚。"
        throw "Patch does not apply to $Tag."
    }
    git -C $srcDir apply $patch
    if ($LASTEXITCODE -ne 0) { throw "git apply failed" }
}

# 3. Locate MSBuild environment
$vswhere = "${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer\vswhere.exe"
if (-not (Test-Path $vswhere)) { throw "vswhere.exe not found. Install Visual Studio 2022 or Build Tools." }
$vcvars = & $vswhere -latest -products * -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -find "VC\Auxiliary\Build\vcvars64.bat" | Select-Object -First 1
if (-not $vcvars) { throw "vcvars64.bat not found (needs Desktop development with C++ workload)." }

# 3.1 Clear case-duplicate environment variables.
# MSBuild's CL task uses a case-sensitive .NET Framework dictionary for the
# child process environment; NO_PROXY/no_proxy duplicates cause MSB6001.
$envMap = [Environment]::GetEnvironmentVariables()
$dupKeys = @()
foreach ($k in $envMap.Keys) {
    if ($k -cmatch '^[a-z_]+$' -and $envMap.ContainsKey($k.ToUpperInvariant())) {
        $dupKeys += $k
    }
}
if ($dupKeys.Count) {
    Write-Host "Clearing duplicate-case env vars: $($dupKeys -join ', ')"
    foreach ($k in $dupKeys) {
        Remove-Item "Env:$k" -ErrorAction SilentlyContinue
        Remove-Item "Env:$($k.ToUpperInvariant())" -ErrorAction SilentlyContinue
    }
}

# 4. Build both Release interpreters
foreach ($platform in "x64", "Win32") {
    Write-Host "Building Release $platform ..."
    cmd /c "call `"$vcvars`" >nul && msbuild `"$sln`" /p:Configuration=Release /p:Platform=$platform /m /v:m /nologo"
    if ($LASTEXITCODE -ne 0) { throw "MSBuild ($platform) failed" }
}

# 5. Publish to installer/payload (packing input) and out (distribution)
$lines = @()
foreach ($name in "AutoHotkey64.exe", "AutoHotkey32.exe") {
    $src = Join-Path $srcDir "bin\$name"
    if (-not (Test-Path $src)) { throw "Missing output: $src" }
    Copy-Item $src (Join-Path $payload $name) -Force
    $dst = Join-Path $out $name
    Copy-Item $src $dst -Force
    $hash = (Get-FileHash $dst -Algorithm SHA256).Hash
    $lines += "$hash  $name"
    Write-Host "$name  $hash"
}
$lines | Set-Content (Join-Path $out "sha256.txt") -Encoding ascii
Write-Host "Done: $out"
