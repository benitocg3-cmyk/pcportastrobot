[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)][string]$InstallRoot,
    [ValidateRange(5, 30)][int]$Seconds = 15,
    [switch]$StopOnly,
    [switch]$Run
)
$ErrorActionPreference = 'Stop'
$install = (Resolve-Path -LiteralPath $InstallRoot).Path
$runtime = Join-Path $install 'Build\RunHybrid'
$profile = Join-Path $PSScriptRoot 'AstroHybridStutter.wprp'
$wpr = Join-Path $env:SystemRoot 'System32\wpr.exe'
$traceRoot = Join-Path $install 'Build\cpu-traces'
$sessionFile = Join-Path $traceRoot 'active-session.json'
$session = 'AstroHybridStutter'
$capture = Join-Path $traceRoot ((Get-Date -Format 'yyyyMMdd-HHmmss') + '-' + [guid]::NewGuid().ToString('N').Substring(0, 6))
$trace = Join-Path $capture 'destructions.etl'
$recordTemp = Join-Path $capture 'wpr-temp'
foreach ($path in $profile, $wpr, (Join-Path $install 'AstroHybrid.exe')) {
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { throw "Missing $path" }
}
if (-not $Run) {
    [ordered]@{
        installation = $install; duration_seconds = $Seconds; requires_administrator = $true
        launches_game = $false; changes_runtime_files = $false; stop_only = [bool]$StopOnly
        recording_profile = $profile; recording_mode = 'File'; kernel_buffer_mib = 128
        maximum_trace_file_mib = 2048; minimum_free_space_gib = 5; overwrites_early_events = $false
        recording_session = $session; output_trace = $trace
    } | ConvertTo-Json
    return
}
$identity = [Security.Principal.WindowsIdentity]::GetCurrent()
$principal = [Security.Principal.WindowsPrincipal]::new($identity)
if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    throw 'Ferme cette fenetre, puis fais clic droit sur le fichier BAT et Executer en tant qu administrateur.'
}
function Stop-AstroRecorder([string]$Destination) {
    $stopOutput = & $wpr -stop $Destination -skipPdbGen -instancename $session 2>&1 | Out-String
    if ($LASTEXITCODE -ne 0) { throw "WPR ne peut pas sauvegarder cette session : $stopOutput" }
    Write-Host $stopOutput
}
if ($StopOnly) {
    if (-not (Test-Path -LiteralPath $sessionFile)) { throw 'Aucune session AstroHybrid enregistree par ce script.' }
    $active = Get-Content -LiteralPath $sessionFile -Raw | ConvertFrom-Json
    $savedTrace = [IO.Path]::GetFullPath($active.trace)
    $allowedRoot = [IO.Path]::GetFullPath($traceRoot).TrimEnd([IO.Path]::DirectorySeparatorChar) + [IO.Path]::DirectorySeparatorChar
    if ($active.session -ne $session -or -not $active.active -or
        -not $savedTrace.StartsWith($allowedRoot, [StringComparison]::OrdinalIgnoreCase)) {
        throw 'La session enregistree ne correspond pas a une trace AstroHybrid active.'
    }
    Stop-AstroRecorder $savedTrace
    $active.active = $false
    $active | ConvertTo-Json | Set-Content -LiteralPath $sessionFile -Encoding UTF8
    Write-Host "Trace sauvegardee : $savedTrace"
    return
}
$games = @(Get-Process -Name 'AstroBot*' -ErrorAction SilentlyContinue | Where-Object {
    $_.Path -and ([IO.Path]::GetDirectoryName($_.Path) -eq $runtime) -and
        $_.MainWindowHandle -ne [IntPtr]::Zero
})
if ($games.Count -ne 1) { throw 'Lance d abord une seule instance du jeu avec ta methode habituelle, puis rejoins la zone qui ralentit.' }
$game = $games[0]
$drive = [IO.DriveInfo]::new([IO.Path]::GetPathRoot($install))
if ($drive.AvailableFreeSpace -lt 5GB) { throw 'Il faut au moins 5 Go libres pour la trace temporaire et sa sauvegarde.' }
Write-Host 'CAPTURE COMPLETE V2 : fichier sequentiel, sans remplacement du debut.'
Write-Host 'Le jeu doit avoir ete relance normalement depuis le dernier test GPU.'
Write-Host 'Place-toi dans la zone ou les destructions provoquent les ralentissements.'
$null = Read-Host 'Appuie sur Entree quand tu es pret. Tu auras ensuite cinq secondes pour retourner dans le jeu'
New-Item -ItemType Directory -Path $capture -Force | Out-Null
New-Item -ItemType Directory -Path $recordTemp -Force | Out-Null
$metadata = [ordered]@{
    game_pid = $game.Id; game_path = $game.Path; duration_requested = $Seconds
    renderer_sha256 = (Get-FileHash -LiteralPath (Join-Path $runtime 'kyty_gpu.dll') -Algorithm SHA256).Hash
    profile = $profile; trace = $trace; session = $session
    state = 'prepared'; error = $null; capture_version = 2; recording_mode = 'File'
    kernel_buffer_mib = 128; maximum_trace_file_mib = 2048; stop_reason = 'duration'
}
$metadata | ConvertTo-Json | Set-Content -LiteralPath (Join-Path $capture 'trace-info.json') -Encoding UTF8
$settings = Join-Path $install 'Build\astrohybrid-settings.json'
if (Test-Path -LiteralPath $settings) { Copy-Item -LiteralPath $settings -Destination $capture }
Write-Host 'Retourne maintenant dans le jeu. Debut de la trace dans cinq secondes.'
Start-Sleep -Seconds 5
$started = $false
try {
    $startOutput = & $wpr -start ($profile + '!AstroHybridStutter.Verbose') -filemode -recordtempto $recordTemp -instancename $session 2>&1 | Out-String
    if ($LASTEXITCODE -ne 0) { throw "WPR ne peut pas demarrer : $startOutput" }
    $started = $true
    [ordered]@{session=$session;trace=$trace;active=$true} | ConvertTo-Json |
        Set-Content -LiteralPath $sessionFile -Encoding UTF8
    $metadata.state = 'recording'
    $metadata.started = (Get-Date).ToString('o')
    Write-Host "ENREGISTREMENT : bouge et detruis les objets pendant $Seconds secondes."
    $clock = [Diagnostics.Stopwatch]::StartNew()
    $spaceCheckAt = 0.0
    while ($clock.Elapsed.TotalSeconds -lt $Seconds -and -not $game.HasExited) {
        if ($clock.Elapsed.TotalSeconds -ge $spaceCheckAt) {
            $spaceCheckAt = $clock.Elapsed.TotalSeconds + 1
            if ($drive.AvailableFreeSpace -lt 3GB) {
                $metadata.stop_reason = 'low_disk_space'
                Write-Warning 'Espace disque bas : sauvegarde anticipee de la trace.'
                break
            }
        }
        Start-Sleep -Milliseconds 250
    }
    if ($game.HasExited) { $metadata.stop_reason = 'game_exited' }
    $metadata.recorded_seconds = [math]::Round($clock.Elapsed.TotalSeconds, 3)
} catch {
    $metadata.error = $_.Exception.Message
    throw
} finally {
    try {
        if ($started) {
            Stop-AstroRecorder $trace
            $metadata.state = 'saved'
            [ordered]@{session=$session;trace=$trace;active=$false} | ConvertTo-Json |
                Set-Content -LiteralPath $sessionFile -Encoding UTF8
        }
    } finally {
        $metadata.finished = (Get-Date).ToString('o')
        $metadata | ConvertTo-Json | Set-Content -LiteralPath (Join-Path $capture 'trace-info.json') -Encoding UTF8
    }
}
try {
    & (Join-Path $PSScriptRoot 'Test-StutterTrace.ps1') -TracePath $trace -ReportDirectory (Join-Path $capture 'quality')
} catch {
    Write-Warning ("La trace est sauvegardee, mais son controle de couverture n'a pas abouti : " + $_.Exception.Message)
}
foreach ($name in 'hybrid-run.out.log', 'hybrid-run.err.log') {
    $source = Join-Path $install ('Logs\' + $name)
    if (Test-Path -LiteralPath $source) { Copy-Item -LiteralPath $source -Destination $capture }
}
Write-Host "Trace terminee : $trace"
Write-Host 'Le jeu reste ouvert. Tu peux le fermer normalement.'
