[CmdletBinding()]
param([Parameter(Mandatory = $true)][string]$OutDirectory)
$ErrorActionPreference = 'Stop'
$root = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
if (Test-Path -LiteralPath $OutDirectory) { throw 'Use a new diagnostic package directory.' }
$out = [IO.Path]::GetFullPath($OutDirectory)
$tools = Join-Path $out 'Tools'
New-Item -ItemType Directory -Path $tools -Force | Out-Null
foreach ($name in 'Tracer_les_saccades.bat', 'Arreter_trace_CPU.bat') {
    $source = Join-Path $PSScriptRoot ('stutter-trace\' + $name)
    $text = [IO.File]::ReadAllText($source)
    $crlf = [string][char]13 + [char]10
    [IO.File]::WriteAllText((Join-Path $out $name), ($text -replace '\r?\n', $crlf), [Text.Encoding]::ASCII)
}
foreach ($name in 'capture-stutter-trace.ps1', 'AstroHybridStutter.wprp') {
    Copy-Item -LiteralPath (Join-Path $root ('Tools\' + $name)) -Destination $tools
}
Copy-Item -LiteralPath (Join-Path $root 'NOTICE') -Destination $out
@'
Diagnostic des saccades AstroHybrid - 30 secondes

Extrais TOUT le contenu a cote du lanceur AstroHybrid.exe.
Fusionne le dossier Tools avec celui deja present.

1. Ferme le jeu utilise pour le dernier comparatif GPU.
2. Relance le jeu avec ta methode habituelle pour conserver le profil de manette.
3. Rejoins la zone qui ralentit, avec des objets a detruire.
4. Clic droit sur Tracer_les_saccades.bat, Executer en tant qu'administrateur.
5. Appuie sur Entree une fois pret, puis retourne dans le jeu dans les cinq secondes.
6. Bouge et casse les objets pendant 30 secondes. Le script arrete la trace seul.
7. Attends le message de fin. Tu peux ensuite fermer le jeu normalement.

Resultat : Build\cpu-traces\<date>\destructions.etl.
Le dossier contient aussi les informations de capture et les journaux du jeu.
Si la console a ete fermee pendant l'enregistrement, lance Arreter_trace_CPU.bat
en administrateur pour sauvegarder et arreter uniquement cette session.

La capture observe les attentes des threads, les lectures de fichiers et les
defauts de pages necessitant une lecture disque. Elle utilise Windows WPR, un
tampon memoire limite a 256 Mio, et demande les droits administrateur.
Elle ne lance pas le jeu, ne change pas les reglages et ne modifie pas Steam.
L'enregistrement peut ajouter un peu de charge : ce test sert au diagnostic.
La trace peut contenir des chemins de fichiers et de l'activite d'autres
processus. Elle reste locale : ne la publie pas sur GitHub.

Sources : https://github.com/benitocg3-cmyk/pcportastrobot/pull/4
'@ | Set-Content -LiteralPath (Join-Path $out 'LIRE-MOI-SACCADES.txt') -Encoding ASCII
foreach ($relative in 'Tracer_les_saccades.bat', 'Arreter_trace_CPU.bat', 'Tools\capture-stutter-trace.ps1', 'Tools\AstroHybridStutter.wprp') {
    if (-not (Test-Path -LiteralPath (Join-Path $out $relative) -PathType Leaf)) { throw "Missing diagnostic file: $relative" }
}
Write-Host "Portable stutter diagnostic ready: $out"
