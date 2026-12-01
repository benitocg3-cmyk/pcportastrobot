# Offline fixture only. The fake executable is empty and is never executed.
[CmdletBinding()]
param()
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
$repo = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$fixture = Join-Path $repo ('Build\particle-wrapper-fixture-' + [guid]::NewGuid().ToString('N'))
$install = Join-Path $fixture 'installation avec espaces'
$dump = Join-Path $fixture 'dump avec espaces'
$gfx = Join-Path $dump 'data\prein\effects\gfx'
$null = New-Item -ItemType Directory -Path $gfx
$null = New-Item -ItemType Directory -Path (Join-Path $install 'Build')
$null = New-Item -ItemType File -Path (Join-Path $install 'AstroHybrid.exe')
Set-Content -LiteralPath (Join-Path $install 'Run-AstroHybrid.bat') -Value 'APS5_PATH_OVERLAYS=/app0=%ROOT%mods'
@{ gameDumpPath = $dump } | ConvertTo-Json | Set-Content -LiteralPath (Join-Path $install 'Build\astrohybrid-settings.json') -Encoding UTF8
$xml = @'
<?xml version="1.0" encoding="utf-8"?>
<effect xmlns="http://scei.sony.co.jp/EffectEditor.xsd" xmlns:mstns="http://scei.sony.co.jp/EffectEditor.xsd" xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance">
<mstns:Element xsi:type="mstns:EmitterType" name="Emitter_1" label="Dust" enable="true" SpawnCondition="Once" SpawnCount="30" LifeMax="1" />
<mstns:Element xsi:type="mstns:MaterialType" name="Material_1" enable="true" RendererType="Sprite" MeshType="System" MeshShape="Quad" MeshFilePath="" />
<mstns:Connection outputNode="Material_1" inputNode="Emitter_1" inputPin="4" enable="true" />
</effect>
'@
$source = Join-Path $gfx 'test_break.jpx'
[IO.File]::WriteAllText($source, $xml, [Text.UTF8Encoding]::new($true))
$before = (Get-FileHash -LiteralPath $source -Algorithm SHA256).Hash
$wrapper = Join-Path $repo 'Tools\particles-80.ps1'
& powershell.exe -NoProfile -ExecutionPolicy Bypass -File $wrapper -InstallRoot $install -Action Prepare
if ($LASTEXITCODE -ne 0) { throw 'Preparation wrapper failed.' }
# Exercise the exact portable invocation used by the BAT: no InstallRoot argument.
# An explicit root hid the Windows PowerShell parameter-default bug previously.
$portableTools = Join-Path $install 'Tools'
$null = New-Item -ItemType Directory -Path $portableTools
foreach ($file in 'particles-80.ps1', 'particles_lite.py') {
    Copy-Item -LiteralPath (Join-Path $repo ('Tools\' + $file)) -Destination (Join-Path $portableTools $file)
}
Push-Location -LiteralPath $fixture
try {
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $portableTools 'particles-80.ps1') -Action Prepare
    if ($LASTEXITCODE -ne 0) { throw 'Portable wrapper without InstallRoot failed.' }
} finally { Pop-Location }
$pointer = Get-Content -LiteralPath (Join-Path $install 'Build\particle-profiles\prepared-profile.json') -Raw -Encoding UTF8 | ConvertFrom-Json
$manifest = Get-Content -LiteralPath (Join-Path $pointer.prepared 'profile.json') -Raw -Encoding UTF8 | ConvertFrom-Json
if ($manifest.summary.emitters -ne 1 -or $manifest.files[0].changes[0].new -ne '24') { throw 'Unexpected prepared profile.' }
if (Test-Path -LiteralPath (Join-Path $install 'mods')) { throw 'Prepare must never activate overrides.' }
if ((Get-FileHash -LiteralPath $source -Algorithm SHA256).Hash -ne $before) { throw 'Original fixture was modified.' }
foreach ($file in 'capture-effect-loads.ps1', 'AstroEffectFiles.wprp') {
    Copy-Item -LiteralPath (Join-Path $repo ('Tools\' + $file)) -Destination (Join-Path $portableTools $file)
}
$beforeFiles = @(Get-ChildItem -LiteralPath $install -Recurse -File).Count
$dry = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $portableTools 'capture-effect-loads.ps1')
if ($LASTEXITCODE -ne 0) { throw 'Effect-file diagnostic dry run failed.' }
$plan = $dry | ConvertFrom-Json
if ($plan.installation -ne $install -or -not $plan.starts_before_game -or $plan.launches_game -or $plan.changes_mods) {
    throw 'Unexpected effect-file capture plan.'
}
if (@(Get-ChildItem -LiteralPath $install -Recurse -File).Count -ne $beforeFiles) { throw 'Dry run wrote files.' }
$wpr = Join-Path $env:SystemRoot 'System32\wpr.exe'
& $wpr -profiledetails ((Join-Path $portableTools 'AstroEffectFiles.wprp') + '!AstroEffectFiles.Verbose') -filemode
if ($LASTEXITCODE -ne 0) { throw 'WPR rejected the file-event profile.' }
Write-Host 'PASS: explicit root and portable default root from another working directory, spaced paths, BOM JSON, 30 -> 24, no activation, source intact.'
Write-Host 'PASS: effect-file diagnostic dry run creates no files; WPR accepts the profile without recording.'
