[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)][string]$RendererDirectory,
    [Parameter(Mandatory = $true)][string]$OutDirectory
)
$ErrorActionPreference = 'Stop'
$root = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
if (Test-Path -LiteralPath $OutDirectory) { throw 'Use a new package directory.' }
$renderer = Join-Path $RendererDirectory 'kyty_gpu.dll'
$manifestPath = Join-Path $RendererDirectory 'RENDERER-BUILD-INFO.json'
$manifest = Get-Content -LiteralPath $manifestPath -Raw | ConvertFrom-Json
if ((Get-FileHash -LiteralPath $renderer -Algorithm SHA256).Hash -ine $manifest.dll_sha256) { throw 'Renderer hash mismatch' }
$patchPath = Join-Path $root 'Source\kyty-hybrid\0099-perf-mesh-subgroup-ballot-reuse.patch'
$builtPatch = @($manifest.patches | Where-Object { $_.name -eq '0099-perf-mesh-subgroup-ballot-reuse.patch' })
if ($builtPatch.Count -ne 1 -or (Get-FileHash -LiteralPath $patchPath -Algorithm SHA256).Hash -ine $builtPatch[0].sha256) { throw 'Package source does not match the compiled optimization' }
if (-not $manifest.dlss -or -not $manifest.streamline -or -not $manifest.fsr) { throw 'Runtime features missing in renderer manifest' }
New-Item -ItemType Directory -Path $OutDirectory -Force | Out-Null
$download = Join-Path $root ('Build\vulkan-package-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $download -Force | Out-Null
$archiveName = 'AstroBotPC-AstroHybrid-1.2.33-Windows-x64.zip'
$release = 'https://github.com/imnotsharingmyname/pcportastrobot/releases/download/v1.2.33'
$archive = Join-Path $download $archiveName
Invoke-WebRequest -Uri "$release/$archiveName" -OutFile $archive
Invoke-WebRequest -Uri "$release/$archiveName.sha256" -OutFile ($archive + '.sha256')
$expected = ((Get-Content -LiteralPath ($archive + '.sha256') -Raw).Trim() -split '\s+')[0]
if ($expected -notmatch '^[a-fA-F0-9]{64}$' -or (Get-FileHash -LiteralPath $archive -Algorithm SHA256).Hash -ine $expected) { throw 'Official archive checksum mismatch' }
$installer = Join-Path $OutDirectory 'installer'
Expand-Archive -LiteralPath $archive -DestinationPath $installer
$launchers = @(Get-ChildItem -LiteralPath $installer -Recurse -Force -File -Filter AstroHybrid.exe)
if ($launchers.Count -ne 1) { throw 'Expected one official launcher' }
$stage = $launchers[0].Directory.FullName
$targets = @(Get-ChildItem -LiteralPath $stage -Recurse -Force -File -Filter kyty_gpu.dll)
if ($targets.Count -eq 0) { throw 'Official package contains no GPU runtime to replace' }
foreach ($target in $targets) { Copy-Item -LiteralPath $renderer -Destination $target.FullName -Force }
$patchPackage = Join-Path $OutDirectory 'gpu-update'
New-Item -ItemType Directory -Path $patchPackage -Force | Out-Null
Copy-Item -LiteralPath $renderer -Destination $patchPackage
foreach ($destination in $stage, $patchPackage) {
    Copy-Item -LiteralPath $manifestPath -Destination $destination
    Copy-Item -LiteralPath (Join-Path $root 'NOTICE') -Destination $destination -Force
    $sourceDir = Join-Path $destination 'renderer-source'
    $patchDir = Join-Path $sourceDir 'Source\kyty-hybrid'
    $toolsDir = Join-Path $sourceDir 'Tools'
    New-Item -ItemType Directory -Path $patchDir, $toolsDir -Force | Out-Null
    foreach ($entry in $manifest.patches) {
        $sourcePatch = Join-Path $root ('Source\kyty-hybrid\' + $entry.name)
        if ((Get-FileHash -LiteralPath $sourcePatch -Algorithm SHA256).Hash -ine $entry.sha256) { throw "Source mismatch: $($entry.name)" }
        Copy-Item -LiteralPath $sourcePatch -Destination $patchDir
    }
    Copy-Item -LiteralPath (Join-Path $root 'Tools\build-vulkan-renderer.ps1') -Destination $toolsDir
    $license = Join-Path $destination 'renderer-licenses'
    New-Item -ItemType Directory -Path $license -Force | Out-Null
    Invoke-WebRequest -Uri 'https://raw.githubusercontent.com/Jetsku/KytyPS5/744705ee1df4b0acb1af382ff5c32ca4a20aa5f7/LICENSE' -OutFile (Join-Path $license 'GPL-2.0.txt')
    Invoke-WebRequest -Uri 'https://raw.githubusercontent.com/Jetsku/KytyPS5/744705ee1df4b0acb1af382ff5c32ca4a20aa5f7/LICENSES/Kyty-MIT.txt' -OutFile (Join-Path $license 'Kyty-MIT.txt')
    @'
AstroHybrid - version experimentale du traducteur graphique PS5 vers Vulkan

Changement : reutilisation de masques de sous-groupes identiques dans un meme
bloc de shader de geometrie. Les appels, barrieres et changements de bloc
invalident cette reutilisation. Aucun prereglage graphique n'est modifie.

Installation existante : ferme le jeu, sauvegarde Build\RunHybrid\kyty_gpu.dll
et le dossier _PipelineCache, puis copie la nouvelle DLL et son fichier
RENDERER-BUILD-INFO.json dans Build\RunHybrid.
Ne remplace pas les autres DLL NVIDIA/AMD/Intel et conserve ton lancement habituel.
Le paquet complet contient aussi le lanceur officiel et tous ses fichiers.

La justesse visuelle et le gain de FPS restent a verifier sur le PC cible.
Le premier lancement reconstruit les caches : comparer apres cette preparation.
KYTY_MESH_BALLOT_REUSE=0 retablit l'emission originale pour la comparaison.

Sources : https://github.com/benitocg3-cmyk/pcportastrobot/pull/3
Base Kyty : 744705ee1df4b0acb1af382ff5c32ca4a20aa5f7
Les correctifs exacts et le script de compilation sont dans renderer-source.
Le manifeste donne leurs SHA256, le compilateur et les revisions des SDK.
Credits AstroHybrid : https://github.com/imnotsharingmyname/pcportastrobot
'@ | Set-Content -LiteralPath (Join-Path $destination 'LIRE-MOI-MOTEUR-GPU.txt') -Encoding UTF8
}
foreach ($helper in 'capture-gpu-passes.ps1', 'capture-renderer-profile.ps1') {
    Copy-Item -LiteralPath (Join-Path $root ('Tools\' + $helper)) -Destination (Join-Path $stage 'Tools') -Force
}
foreach ($script in 'Comparer_GPU_baseline.bat', 'Comparer_GPU_optimise.bat') {
    Copy-Item -LiteralPath (Join-Path $PSScriptRoot ('gpu-comparison\' + $script)) -Destination $stage
}
@'
@echo off
setlocal
echo Ferme le jeu avant de preparer le diagnostic.
echo Lance-le ensuite avec ta methode habituelle.
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0Tools\capture-gpu-passes.ps1" -InstallRoot "%~dp0." -Seconds 180 -Run
pause
'@ | Set-Content -LiteralPath (Join-Path $stage 'Mesurer_passes_GPU.bat') -Encoding ASCII
& (Join-Path $root 'Tests\test_managed_dependencies.ps1') -AppDir $stage
if ($LASTEXITCODE -ne 0) { throw 'Launcher dependency audit failed' }
$bad = @(Get-ChildItem -LiteralPath $OutDirectory -Recurse -Force -File | Where-Object {
    ($_.Name -match '^AstroBot.*\.exe$|\.elf$|\.guest\.prx$|eboot|param\.(json|sfo|sfx)$|slot\d+\.bin$' -and $_.Name -ne 'AstroBot Launcher.exe') -or
    $_.FullName -match '\\(app0|_sd_mem|_trophy|_PipelineCache|_HangTrace)\\'
})
if ($bad.Count) { throw 'Game or session files found in package' }
Write-Host "GPU update and complete installer ready: $OutDirectory"
