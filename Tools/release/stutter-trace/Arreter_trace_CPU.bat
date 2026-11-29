@echo off
setlocal
echo A utiliser en administrateur si la fenetre de capture a ete fermee avant la fin.
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0Tools\capture-stutter-trace.ps1" -InstallRoot "%~dp0." -StopOnly -Run
pause
