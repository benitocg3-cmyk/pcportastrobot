[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)][string]$InstallRoot,
    [ValidateRange(60, 900)][int]$Seconds = 300,
    [ValidateSet('Attach', 'Launch')][string]$Mode = 'Attach',
    [string]$CaptureDirectory,
    [switch]$Run
)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$install = (Resolve-Path -LiteralPath $InstallRoot).Path
$app = Join-Path $install 'AstroHybrid.exe'
$runtime = Join-Path $install 'Build\RunHybrid'
$settingsPath = Join-Path $install 'Build\astrohybrid-settings.json'
foreach ($required in $app, $settingsPath, (Join-Path $runtime 'kyty_gpu.dll'), (Join-Path $runtime 'AstroBot.exe')) {
    if (-not (Test-Path -LiteralPath $required -PathType Leaf)) { throw "Missing $required" }
}
$settings = Get-Content -LiteralPath $settingsPath -Raw | ConvertFrom-Json
$smi = (Get-Command nvidia-smi.exe -ErrorAction Stop).Source
$capture = if ($CaptureDirectory) { [IO.Path]::GetFullPath($CaptureDirectory) } else {
    Join-Path $root ('Build\renderer-captures\' + (Get-Date -Format yyyyMMdd-HHmmss) + '-' + [Guid]::NewGuid().ToString('N').Substring(0, 6))
}
$diagnostics = [ordered]@{
    KYTY_CP_GAP_STATS = '1'
    KYTY_CP_GAP_STATS_INTERVAL_MS = '10000'
    KYTY_FAULT_COST_LOG = '10'
    KYTY_DRAW_RUN_STATS = '1'
    KYTY_FRAME_TIMES_LOG = (Join-Path $capture 'frames.csv')
}
if ($Mode -eq 'Attach') { $diagnostics = [ordered]@{} }
$plan = [ordered]@{
    installation = $install
    duration_seconds = $Seconds
    mode = $Mode
    launches_game = ($Mode -eq 'Launch')
    application = $(if ($Mode -eq 'Launch') { $app } else { $null })
    arguments = $(if ($Mode -eq 'Launch') { '--play' } else { $null })
    graphics = [ordered]@{
        lighting = $settings.lighting; size = $settings.size; fps = $settings.fps
        upscaler = $settings.upscale; frame_generation = $settings.fgmode
        fsr_frame_generation = $settings.fsrfg; fixed1080p = $settings.fixed1080p
        vsync = $settings.vsync; reflex = $settings.lowlatency
    }
    diagnostics = $diagnostics
    startup_diagnostics_enabled_by_capture = ($Mode -eq 'Launch')
    capture_directory = $capture
    game_stopped_automatically = $false
}
if (-not $Run) {
    $plan | ConvertTo-Json -Depth 5
    return
}
$attachedGame = $null
if ($Mode -eq 'Attach') {
    $games = @(Get-Process -Name 'AstroBot*' -ErrorAction SilentlyContinue | Where-Object {
        $_.Path -and ([IO.Path]::GetDirectoryName($_.Path) -eq $runtime)
    })
    if ($games.Count -eq 0) { throw "Lance d'abord le jeu avec ta methode habituelle, puis relance cette capture. Installation attendue : $install" }
    if ($games.Count -ne 1) { throw 'Plusieurs jeux sont ouverts dans cette installation. Garde une seule instance pour la capture.' }
    $attachedGame = $games[0]
} elseif (Get-Process -Name 'AstroBot*' -ErrorAction SilentlyContinue) {
    throw 'Close the existing game before starting a launch-mode capture.'
}
New-Item -ItemType Directory -Path $capture -Force | Out-Null
$plan | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath (Join-Path $capture 'plan.json') -Encoding UTF8
Copy-Item -LiteralPath $settingsPath -Destination (Join-Path $capture 'settings-before.json')
Get-FileHash -LiteralPath $app, (Join-Path $runtime 'kyty_gpu.dll') -Algorithm SHA256 |
    Select-Object Path, Hash | ConvertTo-Json | Set-Content -LiteralPath (Join-Path $capture 'binaries.json') -Encoding UTF8
$monitor = $null
$launcher = $null
$logOffsetsBefore = [ordered]@{}
foreach ($name in 'hybrid-run.out.log', 'hybrid-run.err.log', 'astrohybrid-debug.log') {
    $source = Join-Path $install ('Logs\' + $name)
    if (Test-Path -LiteralPath $source -PathType Leaf) { $logOffsetsBefore[$name] = (Get-Item -LiteralPath $source).Length }
}
try {
    $monitor = Start-Process -FilePath $smi -ArgumentList '--query-gpu=timestamp,index,name,driver_version,utilization.gpu,memory.used,memory.total,power.draw,clocks.gr,temperature.gpu', '--format=csv', '--loop-ms=1000' -PassThru -WindowStyle Hidden -RedirectStandardOutput (Join-Path $capture 'gpu.csv') -RedirectStandardError (Join-Path $capture 'gpu-errors.log')
    if ($Mode -eq 'Launch') {
        $psi = New-Object Diagnostics.ProcessStartInfo
        $psi.FileName = $app
        $psi.Arguments = '--play'
        $psi.WorkingDirectory = $install
        $psi.UseShellExecute = $false
        $psi.CreateNoWindow = $true
        foreach ($key in $diagnostics.Keys) { $psi.EnvironmentVariables[$key] = $diagnostics[$key] }
        $launcher = [Diagnostics.Process]::Start($psi)
    } else {
        Write-Host "Capture du jeu deja ouvert (PID $($attachedGame.Id)). Le lancement et le profil de manette restent ceux que tu utilises habituellement."
    }
    $clock = [Diagnostics.Stopwatch]::StartNew()
    $cpuRows = [Collections.Generic.List[object]]::new()
    $nextMessage = 30
    while ($clock.Elapsed.TotalSeconds -lt $Seconds) {
        if ($attachedGame) {
            if ($attachedGame.HasExited) { break }
            $processes = @(Get-Process -Id $attachedGame.Id -ErrorAction SilentlyContinue)
        } else {
            $processes = @(Get-Process -Name 'AstroBot*' -ErrorAction SilentlyContinue | Where-Object {
                $_.Path -and ([IO.Path]::GetDirectoryName($_.Path) -eq $runtime)
            })
        }
        foreach ($process in $processes) {
            $cpuRows.Add([pscustomobject]@{
                elapsed_seconds = [math]::Round($clock.Elapsed.TotalSeconds, 3)
                pid = $process.Id; cpu_seconds = $process.CPU
                working_set_bytes = $process.WorkingSet64
            })
        }
        if ($launcher -and $launcher.HasExited -and $clock.Elapsed.TotalSeconds -gt 10) { break }
        if ($clock.Elapsed.TotalSeconds -ge $nextMessage) {
            Write-Host ("Capture: {0:N0}/{1} seconds" -f $clock.Elapsed.TotalSeconds, $Seconds)
            $nextMessage += 30
        }
        Start-Sleep -Seconds 1
    }
    $cpuRows | Export-Csv -LiteralPath (Join-Path $capture 'cpu.csv') -NoTypeInformation -Encoding UTF8
} finally {
    if ($monitor -and -not $monitor.HasExited) { Stop-Process -Id $monitor.Id -Force }
    foreach ($name in 'hybrid-run.out.log', 'hybrid-run.err.log', 'astrohybrid-debug.log') {
        $source = Join-Path $install ('Logs\' + $name)
        if (Test-Path -LiteralPath $source -PathType Leaf) { Copy-Item -LiteralPath $source -Destination $capture }
    }
    [ordered]@{
        mode = $Mode
        launcher_pid = $(if ($launcher) { $launcher.Id } else { $null })
        launcher_exited = $(if ($launcher) { $launcher.HasExited } else { $null })
        game_pid = $(if ($attachedGame) { $attachedGame.Id } else { $null })
        log_offsets_before = $logOffsetsBefore
        capture_finished = (Get-Date).ToString('o')
    } | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath (Join-Path $capture 'result.json') -Encoding UTF8
}
Write-Host "Capture ready: $capture"
