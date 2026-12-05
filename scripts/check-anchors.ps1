#Requires -Version 5.1
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [string]$GuiPath
)

$ErrorActionPreference = "Stop"

# Baseline anchors of AutoHotkey v2.0.32 source/script_gui.cpp (GuiWindowProc).
# The patch inserts a WM_CTLCOLORBTN branch after the WM_CTLCOLORDLG return
# block, and removes "case WM_CTLCOLORBTN:" from the 4-case group.
$expectedInsert = @(
    'SetBkColor((HDC)wParam, pgui->mBackgroundColorWin);',
    'return (LRESULT)pgui->mBackgroundBrushWin;'
)
$expectedGroup = @(
    'case WM_CTLCOLORSTATIC:',
    'case WM_CTLCOLORLISTBOX:',
    'case WM_CTLCOLOREDIT:',
    'case WM_CTLCOLORBTN:'
)
$scrollComment = '// It seems that scrollbars belong to controls'

if (-not (Test-Path $GuiPath)) {
    Write-Host "[FAIL] 锚点预检: 找不到源码文件 $GuiPath" -ForegroundColor Red
    throw "Patch anchor preflight failed: source file missing"
}

$text = [IO.File]::ReadAllText($GuiPath, [Text.UTF8Encoding]::new($false))
$lines = @($text -split "\r?\n")

function FindLine([string]$needle, [int]$from = 0) {
    for ($i = $from; $i -lt $lines.Count; $i++) {
        if ($lines[$i].Contains($needle)) { return $i }
    }
    return -1
}

function ShowContext([int]$center, [int]$before = 5, [int]$after = 9) {
    $s = [Math]::Max(0, $center - $before)
    $e = [Math]::Min($lines.Count - 1, $center + $after)
    for ($i = $s; $i -le $e; $i++) {
        Write-Host ("    {0,6}: {1}" -f ($i + 1), $lines[$i])
    }
}

function ShowPairDiff([string[]]$expected, [string[]]$actual) {
    $n = [Math]::Max($expected.Count, $actual.Count)
    for ($i = 0; $i -lt $n; $i++) {
        $e = if ($i -lt $expected.Count) { $expected[$i] } else { '(无)' }
        $a = if ($i -lt $actual.Count) { $actual[$i] } else { '(无)' }
        if ($e -ne $a) {
            Write-Host ("    - 期望: {0}" -f $e)
            Write-Host ("    + 实际: {0}" -f $a)
        } else {
            Write-Host ("    = 一致: {0}" -f $e)
        }
    }
}

# --- Check 0: patch already applied (marker present) ---
if ($text.Contains('With visual styles, a themed push button')) {
    Write-Host "[OK] 检测到补丁标记，源码已打过补丁，锚点校验跳过。"
    return
}

# --- Check 1: no independent WM_CTLCOLORBTN branch (official fix) ---
$btnLines = @()
for ($i = 0; $i -lt $lines.Count; $i++) {
    if ($lines[$i].Trim() -eq 'case WM_CTLCOLORBTN:') { $btnLines += $i }
}
$groupStart = FindLine 'case WM_CTLCOLORSTATIC:'
$outsideGroup = @()
foreach ($i in $btnLines) {
    if ($groupStart -lt 0 -or $i -lt $groupStart -or $i -gt ($groupStart + 3)) {
        $outsideGroup += $i
    }
}
$check1 = ($btnLines.Count -eq 1) -and ($outsideGroup.Count -eq 0)

# --- Check 2: insert anchor block intact ---
$dlgLine = FindLine 'case WM_CTLCOLORDLG:'
$setLine = FindLine $expectedInsert[0]
$retLine = FindLine $expectedInsert[1]
$scrollLine = FindLine $scrollComment
$check2 = ($dlgLine -ge 0) -and ($setLine -ge 0) -and ($retLine -eq $setLine + 1) -and
          ($setLine -gt $dlgLine) -and ($setLine -lt $dlgLine + 12) -and
          ($scrollLine -gt $retLine)
$actualInsert = @()
if ($setLine -ge 0) {
    $actualInsert += $lines[$setLine].Trim()
    if ($setLine + 1 -lt $lines.Count) { $actualInsert += $lines[$setLine + 1].Trim() }
}

# --- Check 3: 4-case group intact ---
$actualGroup = @()
if ($groupStart -ge 0) {
    for ($k = 0; $k -lt 4; $k++) {
        if ($groupStart + $k -lt $lines.Count) { $actualGroup += $lines[$groupStart + $k].Trim() }
    }
}
$check3 = (($actualGroup -join '|') -eq ($expectedGroup -join '|'))

if ($check1 -and $check2 -and $check3) {
    Write-Host "[OK] 锚点与 v2.0.32 基线一致（插入块、四行 case 组、无独立 WM_CTLCOLORBTN 分支），允许打补丁。"
    return
}

# ---------------- detailed failure report ----------------
Write-Host ""
Write-Host "[FAIL] 补丁锚点预检未通过：上游需要被修改的代码已变动，禁止打补丁" -ForegroundColor Red
Write-Host ("  文件      : {0}" -f $GuiPath)
Write-Host ("  总行数    : {0}" -f $lines.Count)
Write-Host ("  检测结果  : 独立分支={0}  插入块={1}  四行组合={2}" -f $check1, $check2, $check3)
Write-Host ""

Write-Host "==== 检查 1 / 官方是否已自行实现 WM_CTLCOLORBTN ====" -ForegroundColor Yellow
Write-Host ("  状态      : {0}" -f $(if ($check1) { "PASS" } else { "FAIL" }))
Write-Host ("  'case WM_CTLCOLORBTN:' 出现次数: {0}，行号: {1}" -f `
            $btnLines.Count, $(if ($btnLines.Count) { ($btnLines | ForEach-Object { $_ + 1 }) -join ', ' } else { '(无)' }))
Write-Host ("  组合内行号范围: {0} ~ {1}" -f $(if ($groupStart -ge 0) { $groupStart + 1 } else { -1 }), $(if ($groupStart -ge 0) { $groupStart + 4 } else { -1 }))
Write-Host ("  组合外出现行号: {0}" -f $(if ($outsideGroup.Count) { ($outsideGroup | ForEach-Object { $_ + 1 }) -join ', ' } else { '(无)' }))
if (-not $check1) {
    if ($outsideGroup.Count -gt 0) {
        Write-Host "  诊断      : 上游新增了独立的 WM_CTLCOLORBTN 分支 —— 极可能官方已修复此问题，本补丁已过时。"
        Write-Host "  建议      : 不要继续打补丁；核对官方修复实现，确认后让本仓库退役或按 UPSTREAM.md 重锚。"
        foreach ($i in $outsideGroup) {
            Write-Host ("  该分支上下文（第 {0} 行附近）:" -f ($i + 1))
            ShowContext $i 4 10
        }
    } elseif ($btnLines.Count -eq 0) {
        Write-Host "  诊断      : 源码中已完全没有 'case WM_CTLCOLORBTN:' —— 上游可能删掉了该分支（已修复或重构）。"
        Write-Host ("  WM_CTLCOLORSTATIC 附近上下文:")
        if ($groupStart -ge 0) { ShowContext $groupStart 3 10 }
    } else {
        Write-Host "  诊断      : 'case WM_CTLCOLORBTN:' 出现次数异常，四行组合结构已改变。"
        if ($btnLines.Count) { ShowContext $btnLines[0] 4 10 }
    }
}
Write-Host ""

Write-Host "==== 检查 2 / 插入锚点（WM_CTLCOLORDLG 返回块） ====" -ForegroundColor Yellow
Write-Host ("  状态      : {0}" -f $(if ($check2) { "PASS" } else { "FAIL" }))
Write-Host ("  相关行号  : WM_CTLCOLORDLG={0}  SetBkColor={1}  return={2}  scrollComment={3}" -f `
            $(if ($dlgLine -ge 0) { $dlgLine + 1 } else { -1 }),
            $(if ($setLine -ge 0) { $setLine + 1 } else { -1 }),
            $(if ($retLine -ge 0) { $retLine + 1 } else { -1 }),
            $(if ($scrollLine -ge 0) { $scrollLine + 1 } else { -1 }))
Write-Host "  期望连续两行 vs 实际:"
ShowPairDiff $expectedInsert $actualInsert
Write-Host "  WM_CTLCOLORDLG 附近实际代码:"
if ($dlgLine -ge 0) { ShowContext $dlgLine 2 12 }
Write-Host ""

Write-Host "==== 检查 3 / 四行 case 组合 ====" -ForegroundColor Yellow
Write-Host ("  状态      : {0}" -f $(if ($check3) { "PASS" } else { "FAIL" }))
Write-Host ("  'case WM_CTLCOLORSTATIC:' 行号: {0}" -f $(if ($groupStart -ge 0) { $groupStart + 1 } else { -1 }))
Write-Host "  期望 vs 实际（逐行）:"
ShowPairDiff $expectedGroup $actualGroup
Write-Host "  组合附近实际代码:"
if ($groupStart -ge 0) { ShowContext $groupStart 3 12 }
Write-Host ""

Write-Host "==== 结论 ====" -ForegroundColor Red
Write-Host "  补丁未应用。上游 '被修改代码' 与锚点不一致，继续 patch 会产出语义重复/损坏的解释器。"
Write-Host "  处理顺序: 1) 判断是否官方已修复（检查 1）; 2) 按 UPSTREAM.md 重锚或让仓库退役; 3) 重跑构建。"
throw "Patch anchor preflight failed (see detailed report above)"
