#Requires -Version 5.1
[CmdletBinding()]
param(
    [string]$ExePath = "",
    [string]$Reference = "",
    [string]$OutDir = "",
    [int]$Tolerance = 0,
    [int]$MaxReport = 20,
    [switch]$UpdateBaseline,
    [switch]$StrictFull,
    [switch]$WarnOnly
)

$ErrorActionPreference = "Stop"
$root = Split-Path -Parent $PSScriptRoot
if (-not $ExePath)   { $ExePath   = Join-Path $root "out\AutoHotkey64.exe" }
if (-not $Reference) { $Reference = Join-Path $root "tests\reference\button-patched.png" }
if (-not $OutDir)    { $OutDir    = Join-Path $root "out\verify" }
$buttonAhk = Join-Path $root "tests\button.ahk"

New-Item -ItemType Directory -Force $OutDir | Out-Null
Add-Type -AssemblyName System.Drawing
if (-not ("VerifyCapture" -as [type])) {
    Add-Type @"
using System;
using System.Runtime.InteropServices;
public class VerifyCapture {
  [DllImport("user32.dll")] public static extern bool PrintWindow(IntPtr h, IntPtr hdc, uint flags);
  [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
  public struct RECT { public int Left, Top, Right, Bottom; }
}
"@
}

# Region where the fix is visible: button rectangle corners/edges.
# Only baseline pixels that are pure white are compared, so font/ClearType
# and theme differences elsewhere cannot cause false positives.
$roi = @{ X = 26; Y = 49; W = 124; H = 36 }

function Fail([string]$msg) {
    if ($WarnOnly) {
        Write-Host "[WARN] $msg（-WarnOnly，跳过）" -ForegroundColor Yellow
        exit 0
    }
    Write-Host "[FAIL] $msg" -ForegroundColor Red
    exit 1
}

if (-not (Test-Path $ExePath))   { Fail "解释器不存在: $ExePath" }
if (-not (Test-Path $buttonAhk)) { Fail "缺少 AHK 脚本: $buttonAhk" }
if (-not (Test-Path $Reference) -and -not $UpdateBaseline) { Fail "缺少基线图片: $Reference" }

# 1. Run the SAME AHK script on the candidate interpreter and capture its window.
$tag = [IO.Path]::GetFileNameWithoutExtension($ExePath)
$renderPath = Join-Path $OutDir "render_$tag.png"
$p = Start-Process -FilePath $ExePath -ArgumentList "`"$buttonAhk`"" -PassThru
$g = $null
for ($i = 0; $i -lt 60; $i++) {
    Start-Sleep -Milliseconds 100
    $g = Get-Process -Id $p.Id -ErrorAction SilentlyContinue
    if ($g -and $g.MainWindowHandle -ne 0) { break }
}
if (-not $g -or $g.MainWindowHandle -eq 0) {
    Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue
    Fail "AHK 窗口未出现（解释器启动失败或脚本报错）。exe=$ExePath script=$buttonAhk"
}
Start-Sleep -Milliseconds 700
$r = New-Object VerifyCapture+RECT
[VerifyCapture]::GetWindowRect($g.MainWindowHandle, [ref]$r) | Out-Null
$w = $r.Right - $r.Left
$h = $r.Bottom - $r.Top
$bmp = New-Object System.Drawing.Bitmap $w, $h
$gr = [System.Drawing.Graphics]::FromImage($bmp)
$hdc = $gr.GetHdc()
[VerifyCapture]::PrintWindow($g.MainWindowHandle, $hdc, 2) | Out-Null
$gr.ReleaseHdc($hdc)
$bmp.Save($renderPath, [System.Drawing.Imaging.ImageFormat]::Png)
$gr.Dispose()
$bmp.Dispose()
Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue

if ($UpdateBaseline) {
    New-Item -ItemType Directory -Force (Split-Path -Parent $Reference) | Out-Null
    Copy-Item $renderPath $Reference -Force
    Write-Host "[BASELINE] $Reference ($w x $h)"
    exit 0
}

# 2. Load baseline + render, verify dimensions.
$render = [System.Drawing.Bitmap]::FromFile($renderPath)
$ref = [System.Drawing.Bitmap]::FromFile($Reference)
if ($render.Width -ne $ref.Width -or $render.Height -ne $ref.Height) {
    $msg = "渲染图尺寸 $($render.Width)x$($render.Height) 与基线 $($ref.Width)x$($ref.Height) 不一致。" +
           " 可能是 DPI 缩放或主题差异；用 -UpdateBaseline 重建基线。"
    $render.Dispose(); $ref.Dispose()
    Fail $msg
}

# 3. Single pass: ROI strict diff (white baseline pixels only) + full-image stats.
$checked = 0
$fails = New-Object System.Collections.ArrayList
$fullDiff = 0
$maxDelta = 0
$minX = 2147483647; $minY = 2147483647; $maxX = -1; $maxY = -1
for ($y = 0; $y -lt $render.Height; $y++) {
    for ($x = 0; $x -lt $render.Width; $x++) {
        $ca = $render.GetPixel($x, $y)
        $cb = $ref.GetPixel($x, $y)
        $dR = [Math]::Abs($ca.R - $cb.R)
        $dG = [Math]::Abs($ca.G - $cb.G)
        $dB = [Math]::Abs($ca.B - $cb.B)
        $d = [Math]::Max($dR, [Math]::Max($dG, $dB))
        if ($d -gt 0) {
            $fullDiff++
            if ($d -gt $maxDelta) { $maxDelta = $d }
            if ($x -lt $minX) { $minX = $x }
            if ($x -gt $maxX) { $maxX = $x }
            if ($y -lt $minY) { $minY = $y }
            if ($y -gt $maxY) { $maxY = $y }
        }
        if ($x -ge $roi.X -and $x -lt ($roi.X + $roi.W) -and
            $y -ge $roi.Y -and $y -lt ($roi.Y + $roi.H) -and
            $cb.R -eq 255 -and $cb.G -eq 255 -and $cb.B -eq 255) {
            $checked++
            if ($d -gt $Tolerance) {
                [void]$fails.Add([pscustomobject]@{
                    X = $x; Y = $y
                    Expected = ("#{0:X2}{1:X2}{2:X2}" -f $cb.R, $cb.G, $cb.B)
                    Actual   = ("#{0:X2}{1:X2}{2:X2}" -f $ca.R, $ca.G, $ca.B)
                    Delta    = $d
                })
            }
        }
    }
}

Write-Host "render   : $renderPath ($($render.Width)x$($render.Height))"
Write-Host "baseline : $Reference"
Write-Host ("ROI      : ({0},{1}) {2}x{3}, white pixels checked={4}, tolerance={5}" -f `
            $roi.X, $roi.Y, $roi.W, $roi.H, $checked, $Tolerance)
if ($fullDiff -gt 0) {
    Write-Host ("full diff: {0} px, bbox=({1},{2})-({3},{4}), max channel delta={5}" -f `
                $fullDiff, $minX, $minY, $maxX, $maxY, $maxDelta)
} else {
    Write-Host "full diff: 0 px (identical)"
}

$bad = ($fails.Count -gt 0) -or ($StrictFull -and $fullDiff -gt 0)
if ($bad) {
    Write-Host ""
    Write-Host "[FAIL] 渲染结果与基线不一致" -ForegroundColor Red
    Write-Host ("  ROI 不符像素: {0} / {1}" -f $fails.Count, $checked)
    $n = [Math]::Min($fails.Count, $MaxReport)
    for ($i = 0; $i -lt $n; $i++) {
        $f = $fails[$i]
        Write-Host ("  ({0},{1}) expected {2} actual {3} delta={4}" -f `
                    $f.X, $f.Y, $f.Expected, $f.Actual, $f.Delta)
    }
    if ($fails.Count -gt $n) { Write-Host "  ... 其余 $($fails.Count - $n) 个不符点已省略（用 -MaxReport 调整）" }
    $f0 = @($fails | Where-Object { $_.Actual -eq '#F0F0F0' }).Count
    if ($f0 -gt 0) {
        Write-Host ("  诊断: {0} 个不符点为 #F0F0F0 (COLOR_BTNFACE)。" -f $f0)
        Write-Host "        按钮圆角外仍残留直角灰色矩形 —— 目标 exe 未包含 WM_CTLCOLORBTN 补丁，或补丁未生效。"
    } else {
        Write-Host "  诊断: 差异不是 #F0F0F0，可能是主题/DPI/字体环境不同；用 -UpdateBaseline 重建基线后复核。"
    }
    if ($StrictFull -and $fullDiff -gt 0) {
        Write-Host ("  -StrictFull: 全图存在 {0} 个差异像素" -f $fullDiff)
    }
    $render.Dispose(); $ref.Dispose()
    if ($WarnOnly) {
        Write-Host ""
        Write-Host "[WARN] 仅警告，不阻断（-WarnOnly）。" -ForegroundColor Yellow
        Write-Host "       GitHub 托管 runner 无交互桌面会话，按钮常按经典样式绘制，"
        Write-Host "       主题圆角补丁在该环境不产生可见差异；像素门禁以本地运行为准。"
        exit 0
    }
    exit 1
}

$render.Dispose(); $ref.Dispose()
Write-Host "[PASS] 按钮渲染与已补丁基线一致（$checked 个纯白采样点全部匹配）" -ForegroundColor Green
exit 0
