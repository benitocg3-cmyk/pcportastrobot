@echo off
setlocal
if not exist "%~dp0AstroHybrid.exe" goto wrong_folder
echo Relance d'abord le jeu normalement et rejoins la zone qui ralentit.
echo Ce diagnostic doit etre ouvert avec clic droit, Executer en tant qu'administrateur.
echo Il enregistre 30 secondes de calculs CPU, attentes et lectures de fichiers.
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0Tools\capture-stutter-trace.ps1" -InstallRoot "%~dp0." -Seconds 30 -Run
if errorlevel 1 goto failed
pause
exit /b 0
:wrong_folder
echo Extrais le paquet a cote du lanceur AstroHybrid.exe.
pause
exit /b 1
:failed
echo La trace n'a pas abouti. Consulte le message ci-dessus.
echo Si la fenetre a ete fermee pendant une trace, utilise Arreter_trace_CPU.bat en administrateur.
pause
exit /b 1
