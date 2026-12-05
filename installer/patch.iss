; Version is injectable via ISCC /D (CI passes the auto-discovered upstream tag).
#ifndef PatchVerText
#define PatchVerText "2.0.32"
#endif
#ifndef PatchMajor
#define PatchMajor 2
#endif
#ifndef PatchMinor
#define PatchMinor 0
#endif
#ifndef PatchRev
#define PatchRev 32
#endif

; One script, two packages: default = x64+x32 combo, /DPatch32Only = x86-only.
#ifdef Patch32Only
#define TargetExe "AutoHotkey32.exe"
#define RequiredA "AutoHotkey32.exe"
#define RequiredB "AutoHotkey32.exe"
#define AppNameText "AutoHotkey 补丁（x86）"
#define AppGuid "{{8D2F4B1A-6C3E-4F5A-9B7D-1E2C3A4B5D6F}}"
#define ReplacedText "已替换 AutoHotkey32.exe"
#else
#define TargetExe "AutoHotkey64.exe"
#define RequiredA "AutoHotkey64.exe"
#define RequiredB "AutoHotkey32.exe"
#define AppNameText "AutoHotkey 补丁（x86/x64）"
#define AppGuid "{{8D2F4B1A-6C3E-4F5A-9B7D-1E2C3A4B5D6E}}"
#define ReplacedText "已替换 AutoHotkey64.exe / AutoHotkey32.exe"
#endif

[Setup]
AppId={#AppGuid}
AppName={#AppNameText}
AppVersion={#PatchVerText}-patched
AppPublisher=local build
DefaultDirName={code:GetInstallDir}
DisableProgramGroupPage=yes
OutputDir=..\out
#ifdef Patch32Only
OutputBaseFilename=AutoHotkey-{#PatchVerText}-patched-x86-setup
#else
OutputBaseFilename=AutoHotkey-{#PatchVerText}-patched-x32-x64-setup
#endif
Compression=lzma2
SolidCompression=yes
PrivilegesRequired=lowest
ArchitecturesInstallIn64BitMode=x64compatible
Uninstallable=no
CreateUninstallRegKey=no
VersionInfoVersion={#PatchVerText}.0
VersionInfoProductName=AutoHotkey 补丁

[Languages]
Name: "chinesesimp"; MessagesFile: "ChineseSimplified.isl"

[Files]
#ifndef Patch32Only
Source: "payload\AutoHotkey64.exe"; DestDir: "{code:GetTargetDir}"; Flags: ignoreversion; BeforeInstall: Backup64
#endif
Source: "payload\AutoHotkey32.exe"; DestDir: "{code:GetTargetDir}"; Flags: ignoreversion; BeforeInstall: Backup32

[Code]
var
  TargetDir: String;
  NeedManualDir: Boolean;
  PromptShown: Boolean;

function ResolveTarget(const Base: String): Boolean;
var
  p64, p32: String;
begin
  Result := False;
  TargetDir := '';
  // Installed layout: <install dir>\v2\<exes>
  p64 := AddBackslash(Base) + 'v2\{#RequiredA}';
  p32 := AddBackslash(Base) + 'v2\{#RequiredB}';
  if FileExists(p64) and FileExists(p32) then
  begin
    TargetDir := AddBackslash(Base) + 'v2';
    Result := True;
    Exit;
  end;
  // Portable layout: <AHK root>\<exes>
  p64 := AddBackslash(Base) + '{#RequiredA}';
  p32 := AddBackslash(Base) + '{#RequiredB}';
  if FileExists(p64) and FileExists(p32) then
  begin
    TargetDir := AddBackslash(Base);
    Result := True;
  end;
end;

function GetTargetDir(Param: String): String;
begin
  if TargetDir <> '' then
    Result := TargetDir
  else
    Result := ExpandConstant('{app}\v2');
end;

function GetExeVersionText(const Path: String): String;
var
  MS, LS: Cardinal;
begin
  Result := '';
  if FileExists(Path) and GetVersionNumbers(Path, MS, LS) then
    Result := IntToStr(MS shr 16) + '.' + IntToStr(MS and $FFFF) + '.' + IntToStr(LS shr 16);
end;

function VersionMatches(const Path: String): Boolean;
var
  MS, LS: Cardinal;
begin
  Result := False;
  if FileExists(Path) and GetVersionNumbers(Path, MS, LS) then
    Result := (MS shr 16 = {#PatchMajor}) and
              (MS and $FFFF = {#PatchMinor}) and
              (LS shr 16 = {#PatchRev});
end;

function GetInstallDir(Param: String): String;
var
  v: String;
begin
  if RegQueryStringValue(HKLM, 'SOFTWARE\AutoHotkey', 'InstallDir', v) and (v <> '') then
    Result := v
  else
    Result := ExpandConstant('{autopf}\AutoHotkey');
end;

procedure InitializeWizard;
var
  v: String;
begin
  TargetDir := '';
  NeedManualDir := True;
  PromptShown := False;
  if RegQueryStringValue(HKLM, 'SOFTWARE\AutoHotkey', 'InstallDir', v) and (v <> '') then
    if ResolveTarget(v) then
      NeedManualDir := False;
end;

function ShouldSkipPage(PageID: Integer): Boolean;
begin
  Result := False;
  if (PageID = wpSelectDir) and (not NeedManualDir) then
    Result := True;
end;

procedure CurPageChanged(CurPageID: Integer);
begin
  if (CurPageID = wpSelectDir) and NeedManualDir and (not PromptShown) and (not WizardSilent) then
  begin
    PromptShown := True;
    MsgBox('错误：AHK 未安装或为便携版，未检测到已安装的 AutoHotkey。' + #13#10 + #13#10 +
           '请点击「浏览」选择 AHK 目录：' + #13#10 +
           '  安装版：含 v2 子目录的安装目录（如 D:\Tools\AutoHotkey）' + #13#10 +
           '  便携版：解压后直接含 {#TargetExe} 的目录' + #13#10 + #13#10 +
           '若尚未安装，请点击向导「取消」退出，先安装官方 AutoHotkey v{#PatchVerText}。',
           mbError, MB_OK);
  end;
end;

function NextButtonClick(CurPageID: Integer): Boolean;
var
  ver: String;
begin
  Result := True;
  if CurPageID <> wpSelectDir then Exit;
  if not ResolveTarget(WizardForm.DirEdit.Text) then
  begin
    MsgBox('错误：所选目录中未找到 AHK 解释器（{#TargetExe}）。' + #13#10 +
           '请选择正确的 AHK 安装目录或便携版根目录。', mbError, MB_OK);
    Result := False;
    Exit;
  end;
  if not VersionMatches(TargetDir + '\{#TargetExe}') then
  begin
    ver := GetExeVersionText(TargetDir + '\{#TargetExe}');
    if ver = '' then ver := '未知';
    MsgBox('错误：目标 AutoHotkey 版本为 ' + ver + '，本补丁仅适用于 v{#PatchVerText}。' + #13#10 +
           '请安装对应版本后重试。', mbError, MB_OK);
    Result := False;
  end;
end;

procedure BackupFile(const Path: String);
var
  Bak: String;
begin
  Bak := Path + '.orig-backup';
  if FileExists(Path) and not FileExists(Bak) then
    CopyFile(Path, Bak, False);
end;

procedure Backup64;
begin
  BackupFile(GetTargetDir('') + '\AutoHotkey64.exe');
end;

procedure Backup32;
begin
  BackupFile(GetTargetDir('') + '\AutoHotkey32.exe');
end;

procedure CurStepChanged(CurStep: TSetupStep);
var
  ver: String;
begin
  if CurStep = ssInstall then
  begin
    // Final guard: always resolve against the FINAL {app}, so /DIR and
    // manual directory changes take effect even when the registry was found.
    // Also covers /VERYSILENT where wizard pages are skipped.
    ResolveTarget(ExpandConstant('{app}'));
    if (TargetDir = '') or (not FileExists(TargetDir + '\{#TargetExe}')) then
    begin
      if not WizardSilent then
        MsgBox('错误：AHK 未安装或为便携版，且未正确选择目录。' + #13#10 +
               '请重新运行本补丁并选择 AHK 目录。', mbError, MB_OK);
      Abort;
    end;
    if not VersionMatches(TargetDir + '\{#TargetExe}') then
    begin
      ver := GetExeVersionText(TargetDir + '\{#TargetExe}');
      if ver = '' then ver := '未知';
      if not WizardSilent then
        MsgBox('错误：目标 AutoHotkey 版本为 ' + ver + '，与补丁要求的 v{#PatchVerText} 不符，安装已中止。', mbError, MB_OK);
      Abort;
    end;
  end
  else if CurStep = ssPostInstall then
  begin
    if not WizardSilent then
      MsgBox('{#ReplacedText}（WM_CTLCOLORBTN 修复）。' + #13#10 +
             '原文件已备份为 *.orig-backup，可随时回滚。' + #13#10 +
             '请重启正在运行的 AutoHotkey 脚本。', mbInformation, MB_OK);
  end;
end;
