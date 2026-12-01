[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)][string]$InstallRoot,
    [ValidateRange(60, 900)][int]$Seconds = 180,
    [ValidateRange(30, 600)][int]$WaitForGameSeconds = 180,
    [ValidateSet('Current', 'Baseline', 'Candidate')][string]$Variant = 'Current',
    [switch]$StartImmediately,
    [switch]$Run
)
$ErrorActionPreference = 'Stop'
$install = (Resolve-Path -LiteralPath $InstallRoot).Path
$runtime = Join-Path $install 'Build\RunHybrid'
$preset = Join-Path $runtime 'u59-preset.cmd'
$launcherBat = Join-Path $install 'Run-AstroHybrid.bat'
$captureScript = Join-Path $PSScriptRoot 'capture-renderer-profile.ps1'
foreach ($required in $preset, $launcherBat, $captureScript) {
    if (-not (Test-Path -LiteralPath $required -PathType Leaf)) { throw "Missing $required" }
}
$launcherText = [IO.File]::ReadAllText($launcherBat)
if ($launcherText -notmatch '(?im)^\s*if exist .*u59-preset\.cmd.*call ') {
    throw 'This launcher does not load u59-preset.cmd. No file was changed.'
}
$originalBytes = [IO.File]::ReadAllBytes($preset)
$originalText = [Text.Encoding]::UTF8.GetString($originalBytes)
if ($originalText.Contains('ASTROHYBRID_TEMP_GPU_PASS_CAPTURE')) {
    throw 'A previous temporary GPU capture is still configured. Restore its u59-preset.cmd.original backup first.'
}
$root = Split-Path -Parent $PSScriptRoot
$capture = Join-Path $root ('Build\renderer-captures\' + (Get-Date -Format yyyyMMdd-HHmmss) + '-gpu-' + [Guid]::NewGuid().ToString('N').Substring(0, 6))
$profileDir = Join-Path $capture 'gpu-passes'
$diagnostics = [ordered]@{
    KYTY_GPU_OP_PROFILE = '10'
    KYTY_GPU_OP_PROFILE_STAMPS = 'passes'
    KYTY_GPU_OP_PROFILE_MAX = '120'
    KYTY_GPU_OP_PROFILE_DIR = $profileDir
    KYTY_GPU_OP_COUNTERS = '1'
    KYTY_FRAME_TIMES_LOG = (Join-Path $capture 'frames.csv')
    KYTY_CP_GAP_STATS = '1'
    KYTY_CP_GAP_STATS_INTERVAL_MS = '10000'
    KYTY_FAULT_COST_LOG = '10'
}
if ($Variant -ne 'Current') {
    $diagnostics.KYTY_MESH_BALLOT_REUSE = $(if ($Variant -eq 'Baseline') { '0' } else { '1' })
}
$profilePlan = [ordered]@{
    installation = $install
    duration_seconds = $Seconds
    launches_game = $false
    variant = $Variant
    waits_until_player_ready = (-not $StartImmediately)
    temporary_file = $preset
    backup_file = (Join-Path $capture 'u59-preset.cmd.original')
    restores_original_after_game_starts = $true
    diagnostics = $diagnostics
    capture_directory = $capture
}
if (-not $Run) {
    $profilePlan | ConvertTo-Json -Depth 5
    return
}
if ($Variant -ne 'Current') {
    $activeDll = Join-Path $runtime 'kyty_gpu.dll'
    $activeHash = (Get-FileHash -LiteralPath $activeDll -Algorithm SHA256).Hash
    $matchingManifest = $false
    foreach ($manifestPath in (Join-Path $runtime 'RENDERER-BUILD-INFO.json'), (Join-Path $install 'RENDERER-BUILD-INFO.json')) {
        if (Test-Path -LiteralPath $manifestPath -PathType Leaf) {
            $buildInfo = Get-Content -LiteralPath $manifestPath -Raw | ConvertFrom-Json
            if ($buildInfo.dll_sha256 -eq $activeHash) { $matchingManifest = $true; break }
        }
    }
    if (-not $matchingManifest) { throw 'Installe le moteur experimental et son RENDERER-BUILD-INFO.json avant la comparaison. Aucun fichier de lancement n a ete modifie.' }
}
if (Get-Process -Name 'AstroBot*' -ErrorAction SilentlyContinue) {
    throw "Ferme d'abord le jeu, puis relance cette preparation. Le diagnostic doit etre active avant son demarrage."
}
$null = Get-Command nvidia-smi.exe -ErrorAction Stop
New-Item -ItemType Directory -Path $profileDir -Force | Out-Null
$profilePlan | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath (Join-Path $capture 'gpu-pass-profile.json') -Encoding UTF8
[IO.File]::WriteAllBytes($profilePlan.backup_file, $originalBytes)
$extra = "`r`n@rem ASTROHYBRID_TEMP_GPU_PASS_CAPTURE`r`n"
foreach ($key in $diagnostics.Keys) {
    $value = ([string]$diagnostics[$key]).Replace('%', '%%')
    if ($value -match '["\r\n]') { throw "Unsupported diagnostic value for $key" }
    $extra += 'set "' + $key + '=' + $value + '"' + "`r`n"
}
$extraBytes = [Text.Encoding]::UTF8.GetBytes($extra)
$modifiedBytes = [byte[]]::new($originalBytes.Length + $extraBytes.Length)
[Array]::Copy($originalBytes, 0, $modifiedBytes, 0, $originalBytes.Length)
[Array]::Copy($extraBytes, 0, $modifiedBytes, $originalBytes.Length, $extraBytes.Length)
$sha = [Security.Cryptography.SHA256]::Create()
$originalHash = [Convert]::ToBase64String($sha.ComputeHash($originalBytes))
$modifiedHash = [Convert]::ToBase64String($sha.ComputeHash($modifiedBytes))
$script:presetRestored = $false
function Restore-CapturePreset {
    $currentBytes = [IO.File]::ReadAllBytes($preset)
    $currentHash = [Convert]::ToBase64String($sha.ComputeHash($currentBytes))
    if ($currentHash -eq $originalHash) {
        $script:presetRestored = $true
        return
    }
    if ($currentHash -ne $modifiedHash) {
        throw "Le fichier a ete modifie pendant la preparation. Sauvegarde originale : $($profilePlan.backup_file). Restauration automatique annulee pour conserver tes changements."
    }
    [IO.File]::WriteAllBytes($preset, $originalBytes)
    $script:presetRestored = $true
}
$applied = $false
$gameId = $null
$failure = $null
try {
    if ([Convert]::ToBase64String($sha.ComputeHash([IO.File]::ReadAllBytes($preset))) -ne $originalHash) {
        throw 'The runtime preset changed while preparing the capture. No diagnostic was applied.'
    }
    $applied = $true
    [IO.File]::WriteAllBytes($preset, $modifiedBytes)
    Write-Host 'Diagnostic pret. Lance maintenant le jeu avec ta methode habituelle, puis rejoins la zone qui rame.'
    Write-Host 'Cette fenetre ne lance pas le jeu. Garde-la ouverte pendant la capture.'
    Write-Host "Sauvegarde du fichier temporairement modifie : $($profilePlan.backup_file)"
    $waitClock = [Diagnostics.Stopwatch]::StartNew()
    $nextMessage = 30
    while ($waitClock.Elapsed.TotalSeconds -lt $WaitForGameSeconds) {
        $games = @(Get-Process -Name 'AstroBot*' -ErrorAction SilentlyContinue | Where-Object {
            $_.Path -and ([IO.Path]::GetDirectoryName($_.Path) -eq $runtime) -and
                $_.MainWindowHandle -ne [IntPtr]::Zero
        })
        if ($games.Count -gt 1) { throw 'Plusieurs instances du jeu sont ouvertes dans cette installation.' }
        if ($games.Count -eq 1) {
            $gameId = $games[0].Id
            break
        }
        if ($waitClock.Elapsed.TotalSeconds -ge $nextMessage) {
            Write-Host 'En attente de ton lancement habituel du jeu...'
            $nextMessage += 30
        }
        Start-Sleep -Seconds 1
    }
    if ($null -eq $gameId) { throw 'Le jeu n a pas ete lance dans le delai imparti.' }
    Restore-CapturePreset
    Write-Host 'Fichier de lancement restaure. Les diagnostics restent actifs dans cette session du jeu.'
    if (-not $StartImmediately) {
        Write-Host 'Prends le temps de rejoindre la zone a mesurer avec la camera souhaitee.'
        $null = Read-Host 'Une fois sur place, reviens dans cette fenetre et appuie sur Entree pour commencer la mesure'
    }
    [ordered]@{
        measurement_started = (Get-Date).ToString('o')
        variant = $Variant
        frame_log_bytes_before = $(if (Test-Path -LiteralPath $diagnostics.KYTY_FRAME_TIMES_LOG) { (Get-Item -LiteralPath $diagnostics.KYTY_FRAME_TIMES_LOG).Length } else { 0 })
    } | ConvertTo-Json | Set-Content -LiteralPath (Join-Path $capture 'measurement-start.json') -Encoding UTF8
    & $captureScript -InstallRoot $install -Seconds $Seconds -Mode Attach -CaptureDirectory $capture -Run
} catch {
    $failure = $_.Exception.Message
    throw
} finally {
    try {
        if ($applied -and -not $script:presetRestored) { Restore-CapturePreset }
    } finally {
        [ordered]@{
            game_pid = $gameId
            original_preset_restored = $script:presetRestored
            error = $failure
            finished = (Get-Date).ToString('o')
        } | ConvertTo-Json | Set-Content -LiteralPath (Join-Path $capture 'gpu-pass-result.json') -Encoding UTF8
        $sha.Dispose()
    }
}
if (-not (Test-Path -LiteralPath (Join-Path $profileDir 'gpuops-summary.csv'))) {
    Write-Warning 'Aucune mesure de passe GPU recue. Verifier les journaux avant d utiliser cette capture.'
}
Write-Host 'Capture terminee. Tu peux fermer le jeu normalement pour arreter les diagnostics de cette session.'
