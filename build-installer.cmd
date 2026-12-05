@echo off
chcp 65001 >nul
setlocal
rem Run build-installer.ps1 with PowerShell 7 and keep the window open.
set "PS7="
where pwsh >nul 2>nul && set "PS7=pwsh"
if not defined PS7 (
    for %%P in ("%ProgramFiles%\PowerShell\7\pwsh.exe" "D:\Tools\PowerShell\pwsh.exe") do (
        if exist %%~P set "PS7=%%~P"
    )
)
if not defined PS7 (
    echo [WARN] PowerShell 7 not found, falling back to Windows PowerShell 5.1.
    powershell.exe -NoExit -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\build-installer.ps1" %*
    exit /b %errorlevel%
)
"%PS7%" -NoExit -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\build-installer.ps1" %*
