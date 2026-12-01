@echo off
rem Double-click: makes evened-out copies of the new sounds in docs\ambiance\for-app
rem (subfolders too, except iDoser) into docs\ambiance\for-app-even. Run "even_ambience.bat --all" to do every sound again.
call python "%~dp0even_ambience.py" "%~dp0..\docs\ambiance\for-app" "%~dp0..\docs\ambiance\for-app-even" --skip iDoser %*
echo.
pause
