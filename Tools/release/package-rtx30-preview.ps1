[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)][string]$OutDirectory,
    [string]$AppDirectory = ''
)

$ErrorActionPreference = 'Stop'
$root = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
if (-not $AppDirectory) { $AppDirectory = Join-Path $root 'AstroHybrid.App\bin\Release' }
if (Test-Path -LiteralPath $OutDirectory) { throw "Choose a new output directory: $OutDirectory" }

# Use the exact public runtime release matching this fork's source snapshot.
# This builds a launcher preview; it does not pretend that Kyty patch 0098 was compiled.
$version = '1.2.33'
$assetName = "AstroBotPC-AstroHybrid-$version-Windows-x64.zip"
$baseUrl = "https://github.com/imnotsharingmyname/pcportastrobot/releases/download/v$version"
$downloadDirectory = Join-Path $root ('Build\rtx30-download-' + [Guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $downloadDirectory -Force | Out-Null
$archive = Join-Path $downloadDirectory $assetName
$checksum = $archive + '.sha256'
Invoke-WebRequest -Uri "$baseUrl/$assetName" -OutFile $archive
Invoke-WebRequest -Uri "$baseUrl/$assetName.sha256" -OutFile $checksum
$expectedHash = ((Get-Content -LiteralPath $checksum -Raw).Trim() -split '\s+')[0]
if ($expectedHash -notmatch '^[0-9a-fA-F]{64}$') { throw 'Invalid upstream SHA256 file' }
$actualHash = (Get-FileHash -LiteralPath $archive -Algorithm SHA256).Hash
if ($actualHash -ine $expectedHash) { throw 'Upstream release checksum mismatch' }

Expand-Archive -LiteralPath $archive -DestinationPath $OutDirectory
$launchers = @(Get-ChildItem -LiteralPath $OutDirectory -Filter AstroHybrid.exe -Recurse -File)
if ($launchers.Count -ne 1) { throw 'Expected one launcher in the upstream release' }
$stage = $launchers[0].Directory.FullName
foreach ($relative in 'tools\relinker.exe', 'Build\RunHybrid\kyty_gpu.dll',
                       'Build\RunHybrid\astrohybrid_host.dll', 'Build\RunHybrid\libs\libc.prx',
                       'Build\RunHybrid\libs\libkernel.prx', 'Run-AstroHybrid.bat') {
    if (-not (Test-Path -LiteralPath (Join-Path $stage $relative) -PathType Leaf)) {
        throw "Runtime release is missing $relative"
    }
}

Get-ChildItem -LiteralPath $AppDirectory -File |
    Where-Object { $_.Extension -in '.exe', '.dll', '.config' } |
    Copy-Item -Destination $stage -Force
& (Join-Path $root 'Tests\test_managed_dependencies.ps1') -AppDir $stage
if ($LASTEXITCODE -ne 0) { throw 'Packaged managed dependency audit failed' }

$sourceCommit = (git -C $root rev-parse HEAD).Trim()
if ($LASTEXITCODE -ne 0) { throw 'Cannot record launcher source revision' }
$runtimeHash = (Get-FileHash -LiteralPath (Join-Path $stage 'Build\RunHybrid\kyty_gpu.dll') -Algorithm SHA256).Hash
$utf8 = New-Object Text.UTF8Encoding $false
[IO.File]::WriteAllText((Join-Path $stage 'RTX30-BUILD-INFO.txt'), @"
AstroHybrid RTX 30 launcher preview
Launcher source: https://github.com/benitocg3-cmyk/pcportastrobot/commit/$sourceCommit
Runtime source/release: https://github.com/imnotsharingmyname/pcportastrobot/releases/tag/v$version
Upstream archive SHA256: $actualHash
Unmodified kyty_gpu.dll SHA256: $runtimeHash

The launcher includes the opt-in RTX 30 profile and explicit feature selection.
The GPU runtime is the unmodified official $version binary, not a build of patch 0098.
The runtime ignores the new preset-K hint. The profile's existing lighting, resolution,
FPS ceiling and Reflex options still work. FPS gains remain unmeasured on RTX 30 hardware.
All upstream runtime licences and notices are retained in this package.
"@, $utf8)

[IO.File]::WriteAllText((Join-Path $stage 'LIRE-MOI-RTX30.txt'), @"
AstroHybrid - aperçu du lanceur RTX 3000

1. Extraire tout le dossier dans un nouvel emplacement sur un disque local.
2. Ouvrir AstroHybrid.exe depuis ce dossier.
3. Sélectionner le dossier du dump du jeu, puis Check source et Install.
4. Dans Graphics, choisir Apply RTX 30 performance pour essayer le profil.

Le jeu sera préparé dans Build\RunHybrid, à côté de ce lanceur.
Conserver ensemble le fichier EXE, les DLL, le fichier .config et les sous-dossiers.
Le profil réduit la résolution interne et peut réduire le niveau de détail.
Le plafond de 60 FPS ne garantit pas 60 FPS dans toutes les scènes.
Le choix explicite du modèle DLSS K attend encore un moteur recompilé ;
ce paquet conserve le moteur officiel 1.2.33. Voir RTX30-BUILD-INFO.txt.
"@, $utf8)

$forbidden = @(Get-ChildItem -LiteralPath $stage -Recurse -File | Where-Object {
    ($_.Name -match '^AstroBot.*\.exe$|\.elf$|\.guest\.prx$|eboot|param\.(json|sfo|sfx)$|slot\d+\.bin$' -and
     $_.Name -ne 'AstroBot Launcher.exe') -or
    $_.FullName -match '\\(app0|_sd_mem|_trophy|_PipelineCache|_HangTrace)\\'
})
if ($forbidden.Count) { throw 'Game or session files found in preview package' }

$hashLines = Get-ChildItem -LiteralPath $stage -Recurse -File | Sort-Object FullName | ForEach-Object {
    $relative = $_.FullName.Substring($stage.Length + 1).Replace('\', '/')
    '{0}  {1}' -f (Get-FileHash -LiteralPath $_.FullName -Algorithm SHA256).Hash.ToLowerInvariant(), $relative
}
[IO.File]::WriteAllLines((Join-Path $stage 'RTX30-SHA256.txt'), [string[]]$hashLines, $utf8)
Write-Host "Launcher preview ready: $stage"
