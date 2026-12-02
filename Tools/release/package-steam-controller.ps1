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
$controllerPatch = '0098-feat-controller-steam-controller-2026-profile.patch'
$builtPatch = @($manifest.patches | Where-Object { $_.name -eq $controllerPatch })
if ($builtPatch.Count -ne 1 -or (Get-FileHash -LiteralPath (Join-Path $root "Source/kyty-hybrid/$controllerPatch") -Algorithm SHA256).Hash -ine $builtPatch[0].sha256) {
    throw 'The renderer was not built from this Steam Controller patch'
}
if (-not $manifest.dlss -or -not $manifest.streamline -or -not $manifest.fsr) { throw 'Renderer features are missing' }
$download = Join-Path $root ('Build/steam-controller-download-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $download -Force | Out-Null
$archiveName = 'AstroBotPC-AstroHybrid-1.2.33-Windows-x64.zip'
$release = 'https://github.com/imnotsharingmyname/pcportastrobot/releases/download/v1.2.33'
$archive = Join-Path $download $archiveName
Invoke-WebRequest -Uri "$release/$archiveName" -OutFile $archive
Invoke-WebRequest -Uri "$release/$archiveName.sha256" -OutFile ($archive + '.sha256')
$expected = ((Get-Content -LiteralPath ($archive + '.sha256') -Raw).Trim() -split '\s+')[0]
if ($expected -notmatch '^[a-fA-F0-9]{64}$' -or (Get-FileHash -LiteralPath $archive -Algorithm SHA256).Hash -ine $expected) {
    throw 'Official runtime archive checksum mismatch'
}
$official = Join-Path $download 'official'
Expand-Archive -LiteralPath $archive -DestinationPath $official
$launchers = @(Get-ChildItem -LiteralPath $official -Recurse -Force -File -Filter AstroHybrid.exe)
if ($launchers.Count -ne 1) { throw 'Expected one official launcher' }
New-Item -ItemType Directory -Path $OutDirectory -Force | Out-Null
$stage = (Resolve-Path -LiteralPath $OutDirectory).Path
Get-ChildItem -LiteralPath $launchers[0].Directory.FullName -Force | Copy-Item -Destination $stage -Recurse

# Keep the official converter, host libraries, fonts, pipeline lists and GPU redistributables.
# Replace the launcher and renderer with the versions built from this PR.
$app = Join-Path $root 'AstroHybrid.App/bin/Release'
Get-ChildItem -LiteralPath $app -File | Where-Object {
    $_.Extension -in '.exe','.dll' -or $_.Name -eq 'AstroHybrid.exe.config'
} | Copy-Item -Destination $stage -Force
Copy-Item -LiteralPath $renderer -Destination (Join-Path $stage 'Build/RunHybrid/kyty_gpu.dll') -Force
foreach ($file in 'Run-AstroHybrid.bat','Run-AstroHybrid-DLSS.bat','Run-AstroHybrid-FG.bat','NOTICE') {
    Copy-Item -LiteralPath (Join-Path $root $file) -Destination $stage -Force
}
Copy-Item -LiteralPath $manifestPath -Destination $stage
foreach ($directory in 'renderer-source','renderer-licenses') {
    Copy-Item -LiteralPath (Join-Path $RendererDirectory $directory) -Destination $stage -Recurse
}
$docs = Join-Path $stage 'Docs'
New-Item -ItemType Directory -Path $docs -Force | Out-Null
Copy-Item -LiteralPath (Join-Path $root 'Docs/STEAM_CONTROLLER.md') -Destination $docs

$csc = Join-Path $env:WINDIR 'Microsoft.NET/Framework64/v4.0.30319/csc.exe'
& $csc /nologo /target:winexe /optimize+ "/out:$stage/AstroBot Launcher.exe" `
    "/win32icon:$root/AstroHybrid.App/Resources/astrohybrid.ico" `
    "/resource:$root/AstroHybrid.App/Resources/astrohybrid.png,logo.png" `
    /r:System.Windows.Forms.dll /r:System.Drawing.dll (Join-Path $root 'Tools/hybrid/launcher/AstroBotLauncher.cs')
if ($LASTEXITCODE -ne 0) { throw 'Classic launcher build failed' }

$required = @('AstroHybrid.exe','AstroHybrid.exe.config','tools/relinker.exe',
    'Build/RunHybrid/kyty_gpu.dll','Build/RunHybrid/astrohybrid_host.dll',
    'Build/RunHybrid/libs/libc.prx','Build/RunHybrid/libs/libkernel.prx','Build/RunHybrid/libs/libScePad.prx',
    'Build/RunHybrid/PipelineLists/PPSA21567.kyplst')
foreach ($relative in $required) {
    if (-not (Test-Path -LiteralPath (Join-Path $stage $relative) -PathType Leaf)) { throw "Incomplete installer: $relative" }
}
$fonts = @(Get-ChildItem -LiteralPath (Join-Path $stage 'Build/RunHybrid/anyps5-fonts') -File | Where-Object { $_.Extension -in '.ttf','.ttc' })
if ($fonts.Count -lt 20) { throw 'System font substitutes are missing' }

# Exercise the exact release-layout test that selects installation without a development Python build.
$probeSource = Join-Path $download 'ReleaseLayoutProbe.cs'
@'
using System;
using System.IO;
using System.Reflection;
class ReleaseLayoutProbe {
    static int Main(string[] args) {
        var assembly = Assembly.LoadFrom(Path.Combine(args[0], "AstroHybrid.exe"));
        var type = assembly.GetType("AstroHybrid.App.Services.GameSetup", true);
        var setup = Activator.CreateInstance(type, new object[] { args[0] });
        bool ready = (bool)type.GetProperty("IsReleaseLayout").GetValue(setup, null);
        Console.WriteLine("GameSetup.IsReleaseLayout = " + ready);
        return ready ? 0 : 1;
    }
}
'@ | Set-Content -LiteralPath $probeSource -Encoding UTF8
$probe = Join-Path $download 'ReleaseLayoutProbe.exe'
& $csc /nologo /target:exe "/out:$probe" $probeSource
if ($LASTEXITCODE -ne 0) { throw 'Release layout probe compilation failed' }
& $probe $stage
if ($LASTEXITCODE -ne 0) { throw 'Launcher would take the development/Python installation path' }
& (Join-Path $root 'Tests/test_managed_dependencies.ps1') -AppDir $stage
if ($LASTEXITCODE -ne 0) { throw 'Launcher dependency audit failed' }

@'
@echo off
start "" "%~dp0AstroHybrid.exe"
'@ | Set-Content -LiteralPath (Join-Path $stage 'Lancer-AstroHybrid.cmd') -Encoding ASCII
@'
AstroHybrid - Steam Controller (2026)

Cette archive contient le lanceur, le moteur, le convertisseur AnyPS5 et ses
bibliotheques, les polices et les fichiers NVIDIA/AMD/Intel necessaires.

1. Extraire toute l'archive dans un dossier vide.
2. Ouvrir AstroHybrid.exe ou Lancer-AstroHybrid.cmd.
3. Choisir ton propre dump du jeu (.zar ou dossier), puis lancer l'installation.
4. Choisir Steam Controller (2026) dans Controller et activer les mouvements.

Python et une compilation AnyPS5 locale ne sont pas requis pour cette installation.
Les fichiers et l'executable original du jeu ne sont pas inclus : ils sont produits
localement a partir de ton propre dump. La validation materielle reste a effectuer.

Details : Docs/STEAM_CONTROLLER.md
Sources et manifeste : renderer-source et RENDERER-BUILD-INFO.json
'@ | Set-Content -LiteralPath (Join-Path $stage 'LIRE-MOI-STEAM-CONTROLLER.txt') -Encoding UTF8
$bad = @(Get-ChildItem -LiteralPath $stage -Recurse -Force -File | Where-Object {
    ($_.Name -match '^AstroBot.*\.exe$|\.elf$|\.guest\.prx$|eboot|param\.(json|sfo|sfx)$|slot\d+\.bin$' -and $_.Name -ne 'AstroBot Launcher.exe') -or
    $_.FullName -match '\\(app0|_sd_mem|_trophy|_PipelineCache|_HangTrace)\\'
})
if ($bad.Count) { throw 'Game or session files found in installer' }
Write-Host "Complete Steam Controller installer ready: $stage"
