[CmdletBinding()]
param([string]$OutDirectory = (Join-Path $PSScriptRoot '..\..\Build\particles-80-package'))
$ErrorActionPreference = 'Stop'
$repo = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
if (Test-Path -LiteralPath $OutDirectory) { throw 'Choisir un nouveau dossier de paquet.' }
$null = New-Item -ItemType Directory -Path $OutDirectory
$null = New-Item -ItemType Directory -Path (Join-Path $OutDirectory 'Tools')
$files = @{
    'Tools\particles_lite.py' = 'Tools\particles_lite.py'
    'Tools\particles-80.ps1' = 'Tools\particles-80.ps1'
    'Tools\release\particles-80\Preparer_particules_80.bat' = 'Preparer_particules_80.bat'
    'Tools\release\particles-80\Activer_particules_80.bat' = 'Activer_particules_80.bat'
    'Tools\release\particles-80\Desactiver_particules_80.bat' = 'Desactiver_particules_80.bat'
    'Tools\release\particles-80\LIRE_PARTICULES.md' = 'LIRE_PARTICULES.md'
    'NOTICE' = 'NOTICE'
}
foreach ($source in $files.Keys) {
    Copy-Item -LiteralPath (Join-Path $repo $source) -Destination (Join-Path $OutDirectory $files[$source])
}
$actual = @(Get-ChildItem -LiteralPath $OutDirectory -File -Recurse)
if ($actual.Count -ne $files.Count) { throw 'Le paquet contient un nombre de fichiers inattendu.' }
Write-Host ('Paquet sans donnees du jeu : ' + [IO.Path]::GetFullPath($OutDirectory))
