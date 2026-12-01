[CmdletBinding()]
param([string]$OutDirectory = (Join-Path $PSScriptRoot '..\..\Build\effect-load-diagnostic'))
$ErrorActionPreference = 'Stop'
$repo = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
if (Test-Path -LiteralPath $OutDirectory) { throw 'Choisir un nouveau dossier de paquet.' }
$null = New-Item -ItemType Directory -Path (Join-Path $OutDirectory 'Tools')
$files = @{
    'Tools\capture-effect-loads.ps1' = 'Tools\capture-effect-loads.ps1'
    'Tools\AstroEffectFiles.wprp' = 'Tools\AstroEffectFiles.wprp'
    'Tools\release\particles-80\Verifier_chargement_effets.bat' = 'Verifier_chargement_effets.bat'
    'Tools\release\particles-80\Arreter_verification_effets.bat' = 'Arreter_verification_effets.bat'
    'Tools\release\particles-80\LIRE_VERIFICATION_EFFETS.md' = 'LIRE_VERIFICATION_EFFETS.md'
    'NOTICE' = 'NOTICE'
}
foreach ($source in $files.Keys) {
    Copy-Item -LiteralPath (Join-Path $repo $source) -Destination (Join-Path $OutDirectory $files[$source])
}
if (@(Get-ChildItem -LiteralPath $OutDirectory -File -Recurse).Count -ne $files.Count) { throw 'Contenu inattendu du paquet.' }
Write-Host ('Diagnostic prepare, aucun enregistrement lance : ' + [IO.Path]::GetFullPath($OutDirectory))
