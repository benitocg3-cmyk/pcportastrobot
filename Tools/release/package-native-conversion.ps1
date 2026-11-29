[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)][string]$Converter,
    [Parameter(Mandatory = $true)][string]$OutDirectory
)
$ErrorActionPreference = 'Stop'
$root = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
if (Test-Path -LiteralPath $OutDirectory) { throw "Use a new output directory: $OutDirectory" }
$download = Join-Path $root ('Build\native-package-' + [Guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $download -Force | Out-Null
$asset = 'AstroBotPC-AstroHybrid-1.2.33-Windows-x64.zip'
$url = 'https://github.com/imnotsharingmyname/pcportastrobot/releases/download/v1.2.33'
$archive = Join-Path $download $asset
Invoke-WebRequest -Uri "$url/$asset" -OutFile $archive
Invoke-WebRequest -Uri "$url/$asset.sha256" -OutFile ($archive + '.sha256')
$expected = ((Get-Content -LiteralPath ($archive + '.sha256') -Raw).Trim() -split '\s+')[0]
$archiveHash = (Get-FileHash -LiteralPath $archive -Algorithm SHA256).Hash
if ($expected -notmatch '^[a-fA-F0-9]{64}$' -or $expected -ine $archiveHash) { throw 'Official runtime archive checksum mismatch' }
Expand-Archive -LiteralPath $archive -DestinationPath $OutDirectory
$launchers = @(Get-ChildItem -LiteralPath $OutDirectory -Filter AstroHybrid.exe -Recurse -File)
if ($launchers.Count -ne 1) { throw 'Expected one upstream launcher' }
$stage = $launchers[0].Directory.FullName
$target = Join-Path $stage 'tools\relinker.exe'
if (-not (Test-Path -LiteralPath $target -PathType Leaf)) { throw 'Missing installer converter' }
$oldHash = (Get-FileHash -LiteralPath $target -Algorithm SHA256).Hash
$newHash = (Get-FileHash -LiteralPath $Converter -Algorithm SHA256).Hash
if ($oldHash -eq $newHash) { throw 'The converter was not rebuilt' }
Copy-Item -LiteralPath $Converter -Destination $target -Force
Copy-Item -LiteralPath (Join-Path (Split-Path -Parent $Converter) 'CONVERTER-BUILD-INFO.txt') -Destination $stage
Copy-Item -LiteralPath (Join-Path $root 'Source\anyps5\0041-perf-relinker-windows-tls-counter-liveness.patch') -Destination $stage
& (Join-Path $root 'Tests\test_managed_dependencies.ps1') -AppDir $stage
if ($LASTEXITCODE -ne 0) { throw 'Launcher dependency audit failed' }
@"
AstroHybrid - aperçu du convertisseur natif Windows

Ce paquet remplace tools\relinker.exe par un convertisseur recompilé.
Il raccourcit certains accès TLS dans le code Windows produit à partir du jeu PS5.
Le lanceur, le moteur GPU et leurs réglages sont ceux de la version officielle 1.2.33.

1. Extraire tout le paquet dans un nouveau dossier.
2. Ouvrir AstroHybrid.exe et sélectionner le dump du jeu.
3. Lancer une nouvelle installation/conversion pour générer les nouveaux EXE.

Remplacer uniquement le lanceur ne transforme pas un AstroBot.exe déjà converti.
Les cas non prouvés sûrs conservent les anciennes séquences TLS.
Les tests utilisent des programmes synthétiques ; aucun gain de FPS en jeu n'est encore mesuré.

Source : https://github.com/benitocg3-cmyk/pcportastrobot
Archive officielle SHA256 : $archiveHash
Ancien convertisseur SHA256 : $oldHash
Nouveau convertisseur SHA256 : $newHash
"@ | Set-Content -LiteralPath (Join-Path $stage 'LIRE-MOI-CONVERSION.txt') -Encoding UTF8
$bad = @(Get-ChildItem -LiteralPath $stage -Recurse -File | Where-Object {
    ($_.Name -match '^AstroBot.*\.exe$|\.elf$|\.guest\.prx$|eboot|param\.(json|sfo|sfx)$|slot\d+\.bin$' -and $_.Name -ne 'AstroBot Launcher.exe') -or
    $_.FullName -match '\\(app0|_sd_mem|_trophy|_PipelineCache|_HangTrace)\\'
})
if ($bad.Count) { throw 'Game/session files found in package' }
Write-Host "Native conversion package ready: $stage"
