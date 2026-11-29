[CmdletBinding()]
param([Parameter(Mandatory = $true)][string]$OutDirectory)
$ErrorActionPreference = 'Stop'
$root = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
if (Test-Path -LiteralPath $OutDirectory) { throw 'Use a new comparison package directory.' }
$out = [IO.Path]::GetFullPath($OutDirectory)
$tools = Join-Path $out 'Tools'
New-Item -ItemType Directory -Path $tools -Force | Out-Null
foreach ($name in 'Comparer_GPU_baseline.bat', 'Comparer_GPU_optimise.bat') {
    $source = Join-Path $PSScriptRoot ('gpu-comparison\' + $name)
    $text = [IO.File]::ReadAllText($source)
    [IO.File]::WriteAllText((Join-Path $out $name), ($text -replace '\r?\n', "`r`n"), [Text.Encoding]::ASCII)
}
foreach ($name in 'capture-gpu-passes.ps1', 'capture-renderer-profile.ps1') {
    Copy-Item -LiteralPath (Join-Path $root ('Tools\' + $name)) -Destination $tools
}
Copy-Item -LiteralPath (Join-Path $root 'NOTICE') -Destination $out
@'
Comparaison du traducteur GPU AstroHybrid

Extrais TOUT le contenu de ce paquet dans le dossier du lanceur AstroHybrid.exe.
Les deux fichiers Comparer_GPU_*.bat doivent etre juste a cote de AstroHybrid.exe.
Fusionne le dossier Tools avec celui deja present.

Installe d'abord la nouvelle DLL GPU et son RENDERER-BUILD-INFO.json.
Le script verifie que ce manifeste correspond au moteur installe.

1. Ferme le jeu et ouvre Comparer_GPU_baseline.bat.
2. Lance le jeu avec ta methode habituelle pour conserver ton profil de manette.
3. Rejoins un point de depart dans la zone qui ralentit, avec les objets intacts.
4. Reviens dans la fenetre du script, appuie sur Entree, puis retourne dans le jeu.
5. Pendant 90 secondes, bouge et casse les objets qui provoquent les ralentissements.
6. Attends la fin de la mesure, puis ferme le jeu normalement.
7. Recommence avec Comparer_GPU_optimise.bat : meme point de depart, meme trajet,
   memes destructions, memes reglages. Relance le niveau pour retrouver les objets intacts.

Les rapports sont dans Build\renderer-captures du dossier du lanceur.
La sauvegarde du fichier de lancement temporairement modifie est dans chaque capture.
Le fichier de lancement est restaure des que le jeu a demarre.

Sources : https://github.com/benitocg3-cmyk/pcportastrobot/pull/4
'@ | Set-Content -LiteralPath (Join-Path $out 'LIRE-MOI-COMPARAISON.txt') -Encoding ASCII
$required = @('Comparer_GPU_baseline.bat', 'Comparer_GPU_optimise.bat', 'Tools\capture-gpu-passes.ps1', 'Tools\capture-renderer-profile.ps1')
foreach ($relative in $required) {
    if (-not (Test-Path -LiteralPath (Join-Path $out $relative) -PathType Leaf)) { throw "Missing comparison file: $relative" }
}
Write-Host "Portable comparison scripts ready: $out"
