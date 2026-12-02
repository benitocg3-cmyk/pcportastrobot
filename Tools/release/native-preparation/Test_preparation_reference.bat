@echo off
setlocal
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0Tools\run-native-memory-test.ps1" -InstallRoot "%~dp0." -Mode preparation_reference
if errorlevel 1 pause
exit /b %ERRORLEVEL%
