# AhkButtonPatch

> AutoHotkey v2 Gui 按钮背景补丁。

给 AutoHotkey v2 的 Gui 按钮补上 `WM_CTLCOLORBTN` 处理，让主题按钮圆角外的矩形跟随 Gui 背景色，消除白底界面上的 `#F0F0F0` 灰框。

| 版本 | 按钮左边缘像素（白底） |
|---|---|
| 官方 v2.0.32 | `#F0F0F0`（灰框） |
| 本补丁 | `#FFFFFF`（与背景一致） |

![补丁前后对比](docs/button-comparison.png)

图注：同一份 AHK 脚本、同一台机器渲染。上排为整窗（橙框标出按钮），中排为按钮区域放大 4x，
下排是逐像素差异图（红色 = 补丁前后不同的 328 个像素，全部为 `#F0F0F0 → #FFFFFF`）。

本仓库**不含上游源码**，只做两件事：

1. 从官方 tag 拉源码 → 应用补丁 → 用 MSBuild 编译出 `AutoHotkey64.exe` / `AutoHotkey32.exe`；
2. 用 Inno Setup 把这两个 exe 打成中文 patch 安装包，原地替换已安装的 AHK。

构建链：

```text
clone/download tag → check-anchors.ps1 预检 → patches/0001-*.patch → msbuild x64 + x32
                   → installer/payload → ISCC patch.iss → out/*setup.exe
```

## 补丁改了什么

| label | 文件 | 效果 |
|---|---|---|
| ctlcolorbtn | `source/script_gui.cpp` | 新增 `WM_CTLCOLORBTN` 分支，返回 Gui 背景刷 |
| remove-from-group | `source/script_gui.cpp` | 从「不处理」的 case 组移除 `WM_CTLCOLORBTN` |

只有两处、共 +12 / -1 行，锚点取自 **v2.0.32**；上游移动代码就按 [UPSTREAM.md](UPSTREAM.md) 重锚。

## 构建

环境：Windows 10/11 x64、Visual Studio 2022 / Build Tools（Desktop development with C++）、Windows SDK 10、Git、PowerShell 5.1 或 7、Inno Setup 6。

**推荐用仓库根目录的 `.cmd`（用 PowerShell 7 启动且 `-NoExit` 保留窗口）**：

```bat
build.cmd                 :: 生成两个解释器
build-installer.cmd        :: 生成 patch 安装包
```

也可以直接调用脚本：

```powershell
.\scripts\build.ps1                 # 默认上游 v2.0.32
.\scripts\build.ps1 -Tag v2.0.32
.\scripts\build.ps1 -ZipPath D:\cache\ahk-2.0.32.zip
.\scripts\build-installer.ps1                  # 默认版本 2.0.32
.\scripts\build-installer.ps1 -Version 2.0.33  # CI 自动发现上游 tag 时注入
```

> 资源管理器右键「使用 PowerShell 运行」调用的是 **Windows PowerShell 5.1** 且不带 `-NoExit`：
> 脚本已兼容 5.1，能正常执行，但结束后窗口会自动关闭。
> 想右键也保留窗口，可双击导入 `use-pwsh7-context-menu.reg`（把菜单指向 pwsh 7 + `-NoExit`），
> 用 `use-pwsh7-context-menu-undo.reg` 撤销。

产物（`out\`，已被 gitignore）：

```text
AutoHotkey64.exe                              1,288,192
AutoHotkey32.exe                                986,112
AutoHotkey-2.0.32-patched-x32-x64-setup.exe    patch 安装包
sha256.txt                                     三个产物的校验值
```

`installer\payload\` 是打包输入目录，由 `build.ps1` 自动填充，不放进版本库。

## 安装

双击 `AutoHotkey-2.0.32-patched-x32-x64-setup.exe`：

- 简体中文界面；
- **版本校验**：读取目标 `AutoHotkey64.exe` 的 PE 版本号，必须是 `2.0.32`（补丁锚点），
  否则报错并中止，原文件不会被改动；
- **已安装**（`HKLM\SOFTWARE\AutoHotkey\InstallDir` 有效）→ 跳过选择目录页，直接显示“准备安装”；
- **未检测到已安装 / 便携版** → 保留选择目录页并弹窗提示：用「浏览」选 AHK 目录，
  或点向导「取消」退出。支持两种布局：
  - 安装版：`D:\Tools\AutoHotkey\v2\AutoHotkey64.exe`
  - 便携版：`D:\AHK\AutoHotkey64.exe`（zip 解压后的根目录）
- 所选目录必须同时有 `AutoHotkey64.exe` 和 `AutoHotkey32.exe`，否则拒绝继续；
- 替换两个 exe，原文件备份为 `*.orig-backup`；完成后提示重启正在运行的脚本；
- 静默安装同样执行以上校验（不弹框，失败返回非 0 退出码）。

静默安装：

```powershell
$env:TEMP = "C:\Temp"   # 若默认 TEMP 有 ACL 限制
.\out\AutoHotkey-2.0.32-patched-x32-x64-setup.exe /VERYSILENT /DIR="D:\Tools\AutoHotkey"
```

## 目录

```text
build.cmd                                    用 pwsh 7 -NoExit 运行 build.ps1
build-installer.cmd                          用 pwsh 7 -NoExit 运行 build-installer.ps1
patches/0001-gui-button-background.patch   补丁本体（git apply）
scripts/build.ps1                           下载 → 锚点预检 → apply → msbuild x64/x32 → 产物
scripts/check-anchors.ps1                   补丁前校验上游代码形态，变动即报错
scripts/build-installer.ps1                 ISCC 编译 patch.iss → 两个安装包（/D 注入版本）
scripts/verify.ps1                          渲染图 vs 基线 diff，失败即中止
tests/button.ahk                            固定布局的白底按钮 GUI
tests/reference/button-patched.png          已补丁基线
tests/reference/button-stock.png            未补丁对照
docs/button-comparison.png                  README 用的补丁前后对比图
installer/patch.iss                         Inno 脚本（中文、跳过目录页、备份原文件）
installer/ChineseSimplified.isl             简体中文语言文件
installer/payload/                          打包输入（忽略）
use-pwsh7-context-menu*.reg                 可选：右键菜单改用 PowerShell 7 并保留窗口
.github/workflows/build.yml                 每天 08:30 检测上游 → 编译 → 门禁 → 打包 → Release
UPSTREAM.md                                 上游锚点与重锚步骤
```

## 发布物

本地产物（带版本号，由 `build-installer.ps1 -Version` 控制）：

| 文件 | 说明 |
|---|---|
| `AutoHotkey64.exe` / `AutoHotkey32.exe` | 带补丁的解释器，可单独替换 |
| `AutoHotkey-<ver>-patched-x32-x64-setup.exe` | 中文 patch 安装包（同时替换 x64 / x32） |
| `AutoHotkey-<ver>-patched-x86-setup.exe` | 32 位专用 patch 包（只替换 `AutoHotkey32.exe`） |
| `sha256.txt` | 上述产物的校验值 |

两个安装包由**同一个** `installer/patch.iss` 编译：默认出合包，`/DPatch32Only` 出 32 位包；
版本常量通过 ISCC `/D` 注入，CI 把自动发现的上游版本传进来。

### GitHub Release

CI 的 `resolve` job 用 `gh api` 自动发现上游最新正式 `vX.Y.Z` tag（**每天 08:30 北京时间**
定时 + 手动输入 + tag push），`gh release view` 去重；`build` job 编译、跑像素门禁、打两个包后创建 Release：

- **定时**：`cron: "30 0 * * *"`（UTC 00:30 = 北京时间 08:30，`Asia/Shanghai`）
- **tag 沿用官方 tag**（如 `v2.0.33`）
- **无说明文档**（`--notes ""`；默认不写 release body）
- **标记为 latest**（`--latest`），`releases/latest/download/<固定资产名>` 永远指向最新
- **固定资产名，无版本号后缀**：
  `AutoHotkey64.exe`、`AutoHotkey32.exe`、`AutoHotkey-patch-setup.exe`、
  `AutoHotkey-patch-x86-setup.exe`、`sha256.txt`

上游未发新版本时，`resolve` 发现同名 Release 已存在 → `build` 直接跳过，不重复编译。
`concurrency` 保证同一时间只有一个发布流程，且不会打断正在跑的构建。

## 编译前门禁：锚点预检

`build.ps1` 在 `git apply` **之前**调用 [scripts/check-anchors.ps1](scripts/check-anchors.ps1)，
逐项确认上游 `source/script_gui.cpp` 里"需要被修改的代码"仍是 v2.0.32 基线形态：

| 检查 | 内容 |
|---|---|
| 1 | 不存在独立的 `case WM_CTLCOLORBTN:` 分支（**官方已修复**的特征） |
| 2 | `WM_CTLCOLORDLG` 返回块两行完整、紧邻，后面仍接 scrollbars 注释 |
| 3 | `WM_CTLCOLORSTATIC / LISTBOX / EDIT / BTN` 四行组合顺序完全一致 |

源码已带补丁标记 → 跳过（幂等）；三项全通过 → 才允许 apply。
任一失败 → 构建**在编译前**以非 0 退出码中止，并输出详尽报告：

```text
[FAIL] 补丁锚点预检未通过：上游需要被修改的代码已变动，禁止打补丁
  文件 / 总行数 / 三项检测结果
  检查 1: 'case WM_CTLCOLORBTN:' 出现次数与行号、组合内外分布
          诊断: 上游新增独立分支 —— 极可能官方已修复，本补丁已过时
          该分支上下文（带行号）
  检查 2: 期望连续两行 vs 实际（= 一致 / - 期望 / + 实际）、WM_CTLCOLORDLG 附近代码
  检查 3: 期望四行 vs 实际逐行 diff、组合附近代码
  结论: 补丁未应用；处理顺序 = 判断是否官方修复 → 重锚/退役 → 重跑
```

单独排查某个源码文件：

```powershell
.\scripts\check-anchors.ps1 -GuiPath <path\to\script_gui.cpp>
```

`git apply --check` 保留为最后一道上下文校验；失败时同样打印 git 原文与补丁/源码路径。

## 验证（自动化像素回归）

同一套 AHK 代码 [tests/button.ahk](tests/button.ahk) 分别跑在 x64 / x32 解释器上，
用 `PrintWindow` 输出渲染图，与内置基线 [tests/reference/button-patched.png](tests/reference/button-patched.png)
做 diff（效果见顶部 [对比图](docs/button-comparison.png)）：

```powershell
.\scripts\verify.ps1 -ExePath .\out\AutoHotkey64.exe
.\scripts\verify.ps1 -ExePath .\out\AutoHotkey32.exe
```

判定区域是按钮矩形外那圈（实测差异区 `(28,51)-(147,82)`，328 px），
**只比较基线里为纯白 `#FFFFFF` 的点**（928 个采样点），跳过文字 / 边框 / 按钮填充，
所以字体、ClearType、主题的细微差别不会误报。全图差异只做统计，不判失败（`-StrictFull` 可开启）。

失败时输出：

```text
[FAIL] 渲染结果与基线不一致
  ROI 不符像素: 304 / 928
  (28,51) expected #FFFFFF actual #F0F0F0 delta=15
  ...
  诊断: 304 个不符点为 #F0F0F0 (COLOR_BTNFACE)。
        按钮圆角外仍残留直角灰色矩形 —— 目标 exe 未包含 WM_CTLCOLORBTN 补丁，或补丁未生效。
```

CI 在编译后对两个解释器各跑一次，失败即中止构建。

| 参数 | 作用 |
|---|---|
| `-ExePath` | 待验证的解释器（默认 `out\AutoHotkey64.exe`） |
| `-Reference` | 基线图片（默认 `tests\reference\button-patched.png`） |
| `-UpdateBaseline` | 用当前渲染覆盖基线（换 DPI / 主题环境后重建） |
| `-Tolerance` | 每通道容差，默认 `0` |
| `-StrictFull` | 全图出现任何差异即失败 |
| `-MaxReport` | 报错列出的不符点数量，默认 `20` |
| `-WarnOnly` | 只打印报告并 `exit 0`，不阻断（CI 用） |

> **CI 差异说明**：GitHub 托管 runner 没有交互桌面会话，按钮常按经典（非主题）样式绘制，
> 主题圆角补丁在该环境不产生可见差异，因此 CI 用 `-WarnOnly` 只记录警告并上传渲染图
> （artifact `verify-renders-<tag>`）；**严格门禁（不跑 `-WarnOnly`）以本地运行为准**。

[tests/reference/button-stock.png](tests/reference/button-stock.png) 是**未打补丁**的对照图，
用来人工确认差异；门禁自检可用官方 exe 跑 `verify.ps1`，应稳定报出上面的错误。

## 已知取舍

- 只做 Windows x64 / x32：补丁替换的是官方解释器的两个 PE，没有 macOS / Linux 目标。
- 不做代码签名：安装器与 exe 首次运行会有 SmartScreen「未知发布者」提示，与官方产物一致。
- 不做自动更新 / 镜像源：这是**补丁**而非产品分发，装一次即可；上游合并修复后本仓库退役。
- Release 不带说明文档，资产用固定资产名；tag 沿用上游官方 tag。
- 补丁只有两处，但 `check-anchors.ps1` 逐项校验插入块、四行 case 组与独立分支；
  `git apply --check` 只作为最后一道上下文校验。
- 像素基线在 **100% DPI / Win11 浅色主题** 下生成；其它环境用 `-UpdateBaseline` 重建后再复核。
- 补丁只覆盖 `WM_CTLCOLORBTN` 的 Gui 窗口路径；owner-draw 按钮不受影响。
- 上游 `script_gui.cpp` 改动会让 `git apply` 失败（脚本中止），按 [UPSTREAM.md](UPSTREAM.md) 重锚。
- 补丁按 GPL-2.0 分发，上游版权归 AutoHotkey 作者。上游合并等价修复后本仓库即可退役。
