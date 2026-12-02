@echo off
setlocal
set "HELPER=%~dp0Tools\diagnose-native-stutter.ps1"
set "INSTALL=%~dp0."
if not exist "%HELPER%" (
  set "HELPER=%~dp0..\..\diagnose-native-stutter.ps1"
  set "INSTALL=%~dp0..\..\..\astro exe"
)
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%HELPER%" -InstallRoot "%INSTALL%" -Seconds 60 -Run
pause
