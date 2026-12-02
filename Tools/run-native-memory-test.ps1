[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)][ValidateSet('reference', 'transferts', 'memoire', 'preparation', 'preparation_reference')][string]$Mode,
    [string]$InstallRoot
)
$ErrorActionPreference = 'Stop'
if (-not $InstallRoot) { $InstallRoot = Split-Path -Parent $PSScriptRoot }
$root = (Resolve-Path -LiteralPath $InstallRoot).Path
$launcher = Join-Path $root 'AstroHybrid.exe'
$runtime = Join-Path $root 'Build\RunHybrid'
$manifestFile = Join-Path $runtime 'RENDERER-BUILD-INFO.json'
$dll = Join-Path $runtime 'kyty_gpu.dll'
if (-not (Test-Path -LiteralPath $launcher)) { throw "Lanceur absent : $launcher" }
$running = @(Get-Process -ErrorAction SilentlyContinue | Where-Object {
    $_.ProcessName -eq 'AstroHybrid' -or $_.ProcessName -like 'AstroBot*'
})
if ($running.Count -ne 0) { throw 'Ferme le jeu et le lanceur AstroHybrid avant de choisir un mode de test.' }
$manifest = Get-Content -LiteralPath $manifestFile -Raw | ConvertFrom-Json
if (@($manifest.patches | Where-Object { $_.name -eq '0102-perf-read-binding-range-signatures.patch' }).Count -ne 1) {
    throw 'La DLL de test memoire 0102 doit etre installee dans Build\RunHybrid avec son manifeste.'
}
if ($Mode -like 'preparation*' -and @($manifest.patches | Where-Object { $_.name -eq '0103-perf-read-binding-pair-reuse.patch' }).Count -ne 1) {
    throw 'La DLL de preparation 0103 doit etre installee avec son manifeste pour ces deux modes.'
}
if ((Get-FileHash -LiteralPath $dll -Algorithm SHA256).Hash -ine $manifest.dll_sha256) {
    throw 'La DLL ne correspond pas au manifeste : lancement annule.'
}
# Child-process environment only. Never change the preset, settings, input or system environment.
$previous = @{}
foreach ($name in 'KYTY_UPLOAD_DMA_CONSUMER_CUT', 'KYTY_READ_RANGE_SIGNATURES', 'KYTY_BINDING_PAIR_REUSE', 'KYTY_BINDING_MEMO_STATS') {
    $previous[$name] = [Environment]::GetEnvironmentVariable($name, 'Process')
}
try {
    $env:KYTY_UPLOAD_DMA_CONSUMER_CUT = if ($Mode -eq 'transferts') { '1' } else { '0' }
    $env:KYTY_READ_RANGE_SIGNATURES = if ($Mode -eq 'memoire') { '1' } else { '0' }
    $env:KYTY_BINDING_PAIR_REUSE = if ($Mode -eq 'preparation') { '1' } else { '0' }
    $env:KYTY_BINDING_MEMO_STATS = '1'
    Write-Host "Mode : $Mode"
    Write-Host "Transferts : $env:KYTY_UPLOAD_DMA_CONSUMER_CUT ; memoire : $env:KYTY_READ_RANGE_SIGNATURES ; preparation : $env:KYTY_BINDING_PAIR_REUSE"
    Write-Host 'Le lanceur habituel va ouvrir. Garde les memes reglages pour comparer les modes.'
    Write-Host 'Un seul changement natif est actif par mode. Aucun enregistrement de performances automatique.'
    Start-Process -FilePath $launcher -WorkingDirectory $root -Wait
} finally {
    foreach ($name in $previous.Keys) {
        [Environment]::SetEnvironmentVariable($name, $previous[$name], 'Process')
    }
}
