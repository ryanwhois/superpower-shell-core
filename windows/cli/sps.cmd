@echo off
setlocal
where pwsh.exe >nul 2>nul
if errorlevel 1 (
    echo SPS requires PowerShell 7 or newer. Install it from https://aka.ms/powershell
    exit /b 1
)
pwsh.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%~dp0sps.ps1" %*
exit /b %errorlevel%
