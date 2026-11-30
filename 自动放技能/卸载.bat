@echo off
cd /d "%~dp0"
set "ARG="
if not "%~1"=="" set ARG=-GameDir "%~1"
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0patch.ps1" -Action uninstall %ARG%
echo.
pause
