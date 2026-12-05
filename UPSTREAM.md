# 上游锚点

CI 会**自动发现**上游最新正式 `vX.Y.Z` tag 并按该版本编译、发布；补丁本身仍锚定在
`source/script_gui.cpp` 的两处改动上。上游只要没动这两处，新版就能直接套用；
一旦 `git apply --check` 失配，构建当场中止，按下面的「失配排查」重锚。

| 项 | 值 |
|---|---|
| 上游仓库 | `AutoHotkey/AutoHotkey` |
| 补丁验证版本 | `v2.0.32`（本地默认；`v2.0.33` 已实测 `git apply --check` 通过） |
| tag 形态 | `vX.Y.Z`，提取规则：去掉前导 `v`，剩余必须是 `X.Y.Z` |
| Release tag | 沿用上游官方 tag，资产名固定资产名（无版本号后缀），无说明文档 |
| 版本注入 | `build-installer.ps1 -Version` → ISCC `/DPatchVerText /DPatchMajor /DPatchMinor /DPatchRev` |
| 补丁文件 | `patches/0001-gui-button-background.patch` |

## 各层职责

| 路径 | 生命周期 |
|---|---|
| `patches/0001-*.patch` | **唯一**修改上游源码的地方；先过锚点预检，再 `git apply --check` |
| `scripts/build.ps1` | 下载 tag → 锚点预检 → apply → MSBuild x64/x32 → 写 `installer/payload` 与 `out` |
| `scripts/check-anchors.ps1` | 编译前校验上游代码形态；官方修复/重构即中止并输出代码变动详情 |
| `scripts/build-installer.ps1` | 完全独立：只读 `installer/payload` + `patch.iss`，出两个安装包，不进上游树 |
| `scripts/verify.ps1` | 用 `tests/button.ahk` 渲染窗口，与 `tests/reference/button-patched.png` 做 ROI diff 门禁 |
| `installer/patch.iss`、`ChineseSimplified.isl` | 独立 Inno 打包层；一个脚本两个包（`/DPatch32Only`），含版本校验与便携版识别 |
| `.github/workflows/build.yml` | 每天 08:30（UTC 00:30）resolve（gh api 发现 tag + release 去重）→ 编译 → 门禁 → 打包 → Release |
| `work/` | 上游源码缓存，gitignore，可随时整目录删除重建 |

## 改动位置（v2.0.32 基线）

文件 `source/script_gui.cpp`，函数 `GuiWindowProc`：

1. **插入**：在 `WM_CTLCOLORDLG` 分支（`SetBkColor(... mBackgroundColorWin); return ... mBackgroundBrushWin;`）之后，新增 `case WM_CTLCOLORBTN:`，返回 `pgui->mBackgroundBrushWin`。
2. **删除**：`case WM_CTLCOLORSTATIC / WM_CTLCOLORLISTBOX / WM_CTLCOLOREDIT / WM_CTLCOLORBTN` 组合里的 `case WM_CTLCOLORBTN:` 一行。

补丁注释含标记 `With visual styles, a themed push button`，`scripts/build.ps1` 用它判断是否已应用，避免重复打补丁。

## 锚点失配的排查顺序

`check-anchors.ps1` 在 apply 之前就会拦下变动，报告已给出文件路径、行号、期望/实际逐行 diff、
上下文片段与诊断；`git apply --check` 失败时还会补打印 git 原文。按报告走：

0. **先看「检查 1」**：若报告出现"上游新增了独立的 `WM_CTLCOLORBTN` 分支 —— 极可能官方已修复"，
   **不要继续打补丁**。核对官方实现，确认修复后让本仓库退役（或按新写法重做补丁）。
   这是本门禁最主要的用途：防止官方已修、我们仍重复 patch，直到像素测试才报错。
1. 打开上游 `source/script_gui.cpp` 的 `GuiWindowProc`，按上面的「插入 / 删除」找对应逻辑
2. 判断上游怎么变的：改名、挪文件、分支重组、整段删除
3. 若 `WM_CTLCOLORDLG` 仍在且 `mBackgroundBrushWin` 仍是 Gui 背景刷 → 按新写法重做这两处，重新生成 patch
4. 若上游自己实现了 `WM_CTLCOLORBTN` → 判断补丁还需不需要；不需要就删掉该 patch 并让本仓库退役
5. 重跑 `build.ps1`，确认出现 `[OK] 锚点与 v2.0.32 基线一致` 后才 `Applying patch`，退出码 0
6. 跑 `.\scripts\verify.ps1` 对 x64 / x32 各一次，确认按钮边缘是 `#FFFFFF` 而不是 `#F0F0F0`
7. 更新本文件的「补丁验证版本」

## 版本同步点

CI 自动发现 tag 后，`build.ps1 -Tag vX.Y.Z` 与 `build-installer.ps1 -Version X.Y.Z` 同时注入，
`patch.iss` 的 `PatchMajor / PatchMinor / PatchRev / PatchVerText` 由 `/D` 覆盖，
所以安装包的 PE 版本校验、产物名、Release tag 三者始终一致。

本地默认仍是 `2.0.32`；手工换版本时两个脚本要传同一个版本号：

```powershell
.\scripts\build.ps1 -Tag v2.0.33
.\scripts\build-installer.ps1 -Version 2.0.33
```

`workflow_dispatch` 填 `tag` 可指定上游版本；留空自动发现最新正式版。
Release 已存在同名 tag 时 `resolve` 会跳过整次构建。
