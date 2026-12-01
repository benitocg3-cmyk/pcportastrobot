@echo off
setlocal
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0Tools\capture-effect-loads.ps1" -Run -StopOnly
set "RESULT=%ERRORLEVEL%"
pause
exit /b %RESULT%
