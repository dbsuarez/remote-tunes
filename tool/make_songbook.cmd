@echo off
rem Makes the printed songbook PDFs (see make_songbook.ps1 for the choices). Double-click, or:  make_songbook.cmd -Title "My Songbook"
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0make_songbook.ps1" %*
echo.
pause
