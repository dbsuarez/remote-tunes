@echo off
rem Rebuilds the song pack (see rebuild_pack.ps1 for the choices). Double-click, or:  rebuild_pack.cmd -Push
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0rebuild_pack.ps1" %*
echo.
pause
