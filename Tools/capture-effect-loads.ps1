[CmdletBinding()]
param(
    [string]$InstallRoot,
    [ValidateRange(30, 180)][int]$Seconds = 120,
    [switch]$StopOnly,
    [switch]$Run
)
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
if ([string]::IsNullOrWhiteSpace($InstallRoot)) { $InstallRoot = Split-Path -Parent $PSScriptRoot }
$install = (Resolve-Path -LiteralPath $InstallRoot).Path
$profile = Join-Path $PSScriptRoot 'AstroEffectFiles.wprp'
$wpr = Join-Path $env:SystemRoot 'System32\wpr.exe'
$traceRoot = Join-Path $install 'Build\effect-file-traces'
$statePath = Join-Path $traceRoot 'active-session.json'
$session = 'AstroEffectFiles'
foreach ($file in $profile, $wpr, (Join-Path $install 'AstroHybrid.exe')) {
    if (-not (Test-Path -LiteralPath $file -PathType Leaf)) { throw ('Fichier manquant : ' + $file) }
}
if (-not $Run) {
    [ordered]@{
        installation = $install; requires_administrator = $true; seconds_maximum = $Seconds
        starts_before_game = $true; launches_game = $false; changes_mods = $false
        cpu_samples_or_stacks = $false; file_mode = 'Sequential'; kernel_buffer_mib = 64
        maximum_trace_file_mib = 512; output_root = $traceRoot; stop_only = [bool]$StopOnly
    } | ConvertTo-Json
    return
}
$principal = [Security.Principal.WindowsPrincipal]::new([Security.Principal.WindowsIdentity]::GetCurrent())
if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    throw 'Faire clic droit sur Verifier_chargement_effets.bat, puis Executer en tant qu administrateur.'
}
function Save-EffectTrace([string]$Destination) {
    $result = & $wpr -stop $Destination -skipPdbGen -instancename $session 2>&1 | Out-String
    if ($LASTEXITCODE -ne 0) { throw ('Sauvegarde WPR refusee : ' + $result) }
}
if ($StopOnly) {
    $active = Get-Content -LiteralPath $statePath -Raw -Encoding UTF8 | ConvertFrom-Json
    $allowed = [IO.Path]::GetFullPath($traceRoot).TrimEnd('\') + '\'
    $destination = [IO.Path]::GetFullPath($active.trace)
    if (-not $active.active -or $active.session -ne $session -or
        -not $destination.StartsWith($allowed, [StringComparison]::OrdinalIgnoreCase)) {
        throw 'Aucune session de verification de fichiers valide.'
    }
    Save-EffectTrace $destination
    $active.active = $false
    $active | ConvertTo-Json | Set-Content -LiteralPath $statePath -Encoding UTF8
    Write-Host ('Trace sauvegardee : ' + $destination)
    return
}
if (Test-Path -LiteralPath $statePath) {
    $old = Get-Content -LiteralPath $statePath -Raw -Encoding UTF8 | ConvertFrom-Json
    if ($old.active) { throw 'Une verification est deja active. Utiliser Arreter_verification_effets.bat.' }
}
$runtime = [IO.Path]::GetFullPath((Join-Path $install 'Build\RunHybrid'))
$games = @(Get-Process -Name 'AstroBot*' -ErrorAction SilentlyContinue | Where-Object {
    $_.Path -and [IO.Path]::GetDirectoryName($_.Path) -eq $runtime
})
if ($games.Count) { throw 'Fermer le jeu avant de commencer : il faut enregistrer son chargement initial.' }
$drive = [IO.DriveInfo]::new([IO.Path]::GetPathRoot($install))
if ($drive.AvailableFreeSpace -lt 3GB) { throw 'Il faut au moins 3 Go libres pour la trace et sa sauvegarde.' }
$capture = Join-Path $traceRoot ((Get-Date -Format 'yyyyMMdd-HHmmss') + '-' + [guid]::NewGuid().ToString('N').Substring(0,6))
$temp = Join-Path $capture 'wpr-temp'
$trace = Join-Path $capture 'effect-files.etl'
$null = New-Item -ItemType Directory -Path $temp
$metadata = [ordered]@{ session=$session; trace=$trace; active=$false; state='prepared'; started=$null; finished=$null
    error=$null; stop_reason='duration'; duration_requested=$Seconds; recorded_seconds=0; game_pids=@() }
$metadata | ConvertTo-Json | Set-Content -LiteralPath (Join-Path $capture 'trace-info.json') -Encoding UTF8
$started = $false
try {
    $result = & $wpr -start ($profile + '!AstroEffectFiles.Verbose') -filemode -recordtempto $temp -instancename $session 2>&1 | Out-String
    if ($LASTEXITCODE -ne 0) { throw ('Demarrage WPR refuse : ' + $result) }
    $started = $true
    $metadata.active = $true; $metadata.state = 'recording'; $metadata.started = (Get-Date).ToString('o')
    $metadata | ConvertTo-Json | Set-Content -LiteralPath $statePath -Encoding UTF8
    Write-Host 'ENREGISTREMENT ACTIF. Lance maintenant le jeu normalement, depuis ton lanceur habituel.'
    Write-Host 'Ne lance pas le jeu depuis une fenetre administrateur.'
    Write-Host 'Rejoins la zone habituelle et detruis quelques objets ou ennemis.'
    Write-Host ('Reviens dans cette fenetre et appuie sur ENTREE pour terminer, ou attends ' + $Seconds + ' secondes.')
    $clock = [Diagnostics.Stopwatch]::StartNew()
    $seen = @{}
    while ($clock.Elapsed.TotalSeconds -lt $Seconds) {
        foreach ($game in @(Get-Process -Name 'AstroBot*' -ErrorAction SilentlyContinue)) {
            if ($game.Path -and [IO.Path]::GetDirectoryName($game.Path) -eq $runtime) { $seen[$game.Id] = $true }
        }
        if ($drive.AvailableFreeSpace -lt 2GB) { $metadata.stop_reason='low_disk_space'; break }
        if (-not [Console]::IsInputRedirected -and [Console]::KeyAvailable) {
            if ([Console]::ReadKey($true).Key -eq [ConsoleKey]::Enter) { $metadata.stop_reason='user_enter'; break }
        }
        Start-Sleep -Milliseconds 500
    }
    $metadata.game_pids = @($seen.Keys)
    $metadata.recorded_seconds = [math]::Round($clock.Elapsed.TotalSeconds, 3)
} catch {
    $metadata.error = $_.Exception.Message
    throw
} finally {
    try {
        if ($started) {
            Save-EffectTrace $trace
            $metadata.active=$false; $metadata.state='saved'
            $metadata | ConvertTo-Json | Set-Content -LiteralPath $statePath -Encoding UTF8
        }
    } finally {
        $metadata.finished=(Get-Date).ToString('o')
        $metadata | ConvertTo-Json | Set-Content -LiteralPath (Join-Path $capture 'trace-info.json') -Encoding UTF8
    }
}
if (-not $metadata.game_pids.Count) { Write-Warning 'Aucun processus de jeu observe : la trace ne valide pas le chargement du jeu.' }
Write-Host ('Trace des fichiers terminee : ' + $trace)
Write-Host 'Le jeu reste ouvert. Aucune modification du profil de particules ou des reglages.'
