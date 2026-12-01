@echo off
setlocal
if not exist "%~dp0AstroHybrid.exe" goto wrong_folder
if not exist "%~dp0Tools\capture-gpu-passes.ps1" goto missing_tools
echo Mesure du nouveau traducteur : optimisation des masques activee.
echo Ferme d'abord le jeu, puis lance-le avec ta methode habituelle quand le script le demande.
echo Rejoins le meme point de depart, avec les objets intacts.
echo Pendant les 90 secondes, refais le meme trajet et casse les memes objets dans le meme ordre.
echo La mesure attendra ta confirmation une fois sur place. Garde les memes reglages.
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0Tools\capture-gpu-passes.ps1" -InstallRoot "%~dp0." -Seconds 90 -Variant Candidate -Run
if errorlevel 1 goto failed
echo Ferme le jeu normalement apres la mesure.
pause
exit /b 0
:wrong_folder
echo Place ce fichier et le dossier Tools a cote du lanceur AstroHybrid.exe.
pause
exit /b 1
:missing_tools
echo Le dossier Tools fourni avec les deux scripts manque.
echo Extrais tout le contenu du paquet de comparaison a cote de AstroHybrid.exe.
pause
exit /b 1
:failed
echo La mesure n'a pas abouti. Consulte le message ci-dessus.
pause
exit /b 1
