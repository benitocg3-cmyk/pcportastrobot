[CmdletBinding()]
param(
    [string]$InstallRoot,
    [ValidateRange(30, 180)][int]$Seconds = 60,
    [switch]$Run
)
$ErrorActionPreference = 'Stop'
if (-not $InstallRoot) { $InstallRoot = Split-Path -Parent $PSScriptRoot }
$root = (Resolve-Path -LiteralPath $InstallRoot).Path
$launcher = Join-Path $root 'AstroHybrid.exe'
$runtime = Join-Path $root 'Build\RunHybrid'
$dll = Join-Path $runtime 'kyty_gpu.dll'
$manifestFile = Join-Path $runtime 'RENDERER-BUILD-INFO.json'
if (-not (Test-Path -LiteralPath $launcher -PathType Leaf)) { throw "Lanceur absent : $launcher" }
$manifest = Get-Content -LiteralPath $manifestFile -Raw | ConvertFrom-Json
if ($manifest.source_base -ne '744705ee1df4b0acb1af382ff5c32ca4a20aa5f7') {
    throw 'Cette version native ne correspond pas au compteur CP verifie. Diagnostic annule.'
}
if ((Get-FileHash -LiteralPath $dll -Algorithm SHA256).Hash -ine $manifest.dll_sha256) {
    throw 'La DLL ne correspond pas au manifeste natif : lancement annule.'
}
$flags = [ordered]@{
    KYTY_UPLOAD_DMA_CONSUMER_CUT = '0'
    KYTY_READ_RANGE_SIGNATURES = '0'
    KYTY_BINDING_PAIR_REUSE = '0'
    KYTY_CP_COMMIT_STATS = '0'
    KYTY_CP_GAP_STATS = '1'
    KYTY_CP_GAP_STATS_INTERVAL_MS = '1000'
    KYTY_BINDING_MEMO_STATS = '1'
}
$plan = [ordered]@{
    purpose = 'Diagnostic du temps CP avec la DLL actuelle; ne mesure pas un gain de FPS'
    installation = $root; seconds_after_ready = $Seconds
    wait_until_in_scene = $true; launches_normal_launcher = $true
    starts_game_automatically = $false; stops_game_automatically = $false
    modifies_graphics_input_or_system_settings = $false
    flags = $flags; dll_sha256 = $manifest.dll_sha256
}
if (-not $Run) { $plan | ConvertTo-Json -Depth 5; return }
if (@(Get-Process -ErrorAction SilentlyContinue | Where-Object {
    $_.ProcessName -eq 'AstroHybrid' -or $_.ProcessName -like 'AstroBot*'
}).Count -ne 0) { throw 'Ferme le jeu et le lanceur avant ce diagnostic.' }
$capture = Join-Path $root ('Build\native-diagnostics\' + (Get-Date -Format yyyyMMdd-HHmmss) + '-' + [Guid]::NewGuid().ToString('N').Substring(0, 6))
New-Item -ItemType Directory -Path $capture -Force | Out-Null
$previous = @{}
foreach ($name in $flags.Keys) { $previous[$name] = [Environment]::GetEnvironmentVariable($name, 'Process') }
$logs = @('hybrid-run.out.log', 'hybrid-run.err.log')
function Save-Logs([string]$Prefix) {
    foreach ($name in $logs) {
        $source = Join-Path $root ('Logs\' + $name)
        if (Test-Path -LiteralPath $source -PathType Leaf) {
            Copy-Item -LiteralPath $source -Destination (Join-Path $capture ($Prefix + $name))
        }
    }
}
Save-Logs 'before-'
Copy-Item -LiteralPath $manifestFile -Destination $capture
$plan | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath (Join-Path $capture 'plan.json') -Encoding UTF8
try {
    foreach ($name in $flags.Keys) { [Environment]::SetEnvironmentVariable($name, $flags[$name], 'Process') }
    Start-Process -FilePath $launcher -WorkingDirectory $root
    Write-Host 'Lance le jeu normalement, puis va dans la zone qui saccade. Le chronometre ne tourne pas encore.'
    Write-Host 'Une fois dans la zone, reviens a cette console et appuie sur Entree, puis retourne jouer.'
    [void](Read-Host 'Pret dans la zone')
    $offsets = [ordered]@{}
    foreach ($name in $logs) {
        $source = Join-Path $root ('Logs\' + $name)
        $offsets[$name] = if (Test-Path -LiteralPath $source) { (Get-Item -LiteralPath $source).Length } else { 0 }
    }
    $plan.ready_utc = [DateTime]::UtcNow.ToString('o')
    $plan.log_offsets_at_ready = $offsets
    Write-Host "Pendant $Seconds secondes : bouge, combats les ennemis et casse des objets dans cette zone."
    Start-Sleep -Seconds $Seconds
    Save-Logs 'after-'
    $plan.finished_utc = [DateTime]::UtcNow.ToString('o')
    $out = Join-Path $capture 'after-hybrid-run.out.log'
    $verified = $false
    if (Test-Path -LiteralPath $out) {
        $stream = [IO.File]::OpenRead($out)
        try {
            if ($stream.Length -ge $offsets['hybrid-run.out.log']) {
                [void]$stream.Seek($offsets['hybrid-run.out.log'], [IO.SeekOrigin]::Begin)
                $reader = [IO.StreamReader]::new($stream)
                $text = $reader.ReadToEnd()
                $plan.counter_windows = [regex]::Matches($text, '(?m)^CpGaps [^\r\n]*').Count
                $verified = $plan.counter_windows -gt 0
            }
        } finally { $stream.Dispose() }
    }
    $plan.counters_observed = $verified
    if (-not $verified) { Write-Warning 'Compteur CP non observe : ce dossier ne valide pas le diagnostic. Ne pas en deduire un goulot.' }
    Write-Host "Diagnostic termine : $capture"
    Write-Host 'Le jeu reste ouvert. Les FPS de ce mode de diagnostic ne sont pas un resultat de performance.'
} finally {
    foreach ($name in $previous.Keys) { [Environment]::SetEnvironmentVariable($name, $previous[$name], 'Process') }
    Save-Logs 'final-'
    $plan | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath (Join-Path $capture 'plan.json') -Encoding UTF8
}
