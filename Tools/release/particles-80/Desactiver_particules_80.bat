@echo off
setlocal
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0Tools\particles-80.ps1" -Action Disable
set "RESULT=%ERRORLEVEL%"
pause
exit /b %RESULT%
