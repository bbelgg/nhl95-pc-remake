@echo off
rem Setup-OriginalGameFiles.bat
rem Launches the PowerShell setup that populates assets/original_gamefiles/
rem from an NHL 95 ISO image or extracted installation directory.
setlocal EnableExtensions

set "SCRIPT_DIR=%~dp0"

powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%SCRIPT_DIR%setup-original-gamefiles.ps1" %*
if errorlevel 1 (
    exit /b 1
)
exit /b 0
