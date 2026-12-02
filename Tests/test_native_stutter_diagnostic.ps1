$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
$helper = Join-Path $repo 'Tools\diagnose-native-stutter.ps1'
$fixture = Join-Path $repo ('Build\diagnostic fixture ' + [Guid]::NewGuid().ToString('N'))
$runtime = Join-Path $fixture 'Build\RunHybrid'
$logDir = Join-Path $fixture 'Logs'
New-Item -ItemType Directory -Path $runtime, $logDir -Force | Out-Null
[IO.File]::WriteAllText((Join-Path $fixture 'AstroHybrid.exe'), 'synthetic; never executed')
$dll = Join-Path $runtime 'kyty_gpu.dll'
[IO.File]::WriteAllText($dll, 'synthetic diagnostic payload')
$manifestFile = Join-Path $runtime 'RENDERER-BUILD-INFO.json'
$manifest = @{ cp_diagnostics = $false; source_base = '744705ee1df4b0acb1af382ff5c32ca4a20aa5f7'; dll_sha256 = (Get-FileHash -LiteralPath $dll -Algorithm SHA256).Hash }
$manifest | ConvertTo-Json | Set-Content -LiteralPath $manifestFile -Encoding UTF8
$global:diagSeen = @()
$global:diagProcesses = @()
$global:diagReady = $false
$global:diagProduceCounters = $true
$global:diagThrowLaunch = $false
function global:Get-Process { [CmdletBinding()]param(); return $global:diagProcesses }
function global:Start-Process {
    param([string]$FilePath, [string]$WorkingDirectory)
    if ($global:diagThrowLaunch) { throw 'Synthetic launch failure' }
    $global:diagSeen += [pscustomobject]@{
        File = $FilePath; Directory = $WorkingDirectory
        Commit = $env:KYTY_CP_COMMIT_STATS; Gaps = $env:KYTY_CP_GAP_STATS
        Upload = $env:KYTY_UPLOAD_DMA_CONSUMER_CUT; Read = $env:KYTY_READ_RANGE_SIGNATURES
    }
}
function global:Read-Host {
    param([string]$Prompt)
    $global:diagReady = $true
    return ''
}
function global:Start-Sleep {
    param([int]$Seconds)
    if (-not $global:diagReady -or $Seconds -ne 60) { throw 'Timer started before readiness' }
    if ($global:diagProduceCounters) {
        Add-Content -LiteralPath (Join-Path $logDir 'hybrid-run.out.log') -Value "CpGaps 1s: synthetic"
    }
}
function Assert($Value, [string]$Message) { if (-not $Value) { throw $Message } }
function Expect-Rejection([string]$Pattern) {
    $before = $global:diagSeen.Count
    try { & $helper -InstallRoot $fixture -Run } catch {
        Assert ($_.Exception.Message -like $Pattern) "Unexpected rejection: $_"
        Assert ($global:diagSeen.Count -eq $before) 'Rejected trial started a process'
        return
    }
    throw "Expected rejection: $Pattern"
}
$previous = @{}
foreach ($name in 'KYTY_CP_COMMIT_STATS','KYTY_CP_GAP_STATS','KYTY_CP_GAP_STATS_INTERVAL_MS','KYTY_BINDING_MEMO_STATS','KYTY_UPLOAD_DMA_CONSUMER_CUT','KYTY_READ_RANGE_SIGNATURES','KYTY_BINDING_PAIR_REUSE') {
    $previous[$name] = [Environment]::GetEnvironmentVariable($name, 'Process')
    [Environment]::SetEnvironmentVariable($name, 'sentinel', 'Process')
}
try {
    & $helper -InstallRoot $fixture | Out-Null
    Assert ($global:diagSeen.Count -eq 0 -and -not (Test-Path -LiteralPath (Join-Path $fixture 'Build\native-diagnostics'))) 'Plan mode caused side effects'
    foreach ($name in $previous.Keys) { Assert ([Environment]::GetEnvironmentVariable($name, 'Process') -eq 'sentinel') 'Plan changed environment' }
    $manifest.source_base = 'unknown'
    $manifest | ConvertTo-Json | Set-Content -LiteralPath $manifestFile -Encoding UTF8
    Expect-Rejection 'Cette version native ne correspond pas*'
    $manifest.source_base = '744705ee1df4b0acb1af382ff5c32ca4a20aa5f7'
    $correctHash = $manifest.dll_sha256
    $manifest.dll_sha256 = 'wrong'
    $manifest | ConvertTo-Json | Set-Content -LiteralPath $manifestFile -Encoding UTF8
    Expect-Rejection 'La DLL ne correspond pas*'
    $manifest.dll_sha256 = $correctHash
    $manifest | ConvertTo-Json | Set-Content -LiteralPath $manifestFile -Encoding UTF8
    $global:diagProcesses = @([pscustomobject]@{ ProcessName = 'AstroHybrid' })
    Expect-Rejection 'Ferme le jeu*'
    $global:diagProcesses = @()
    [IO.File]::WriteAllText((Join-Path $logDir 'hybrid-run.out.log'), "before logs`n")
    & $helper -InstallRoot $fixture -Run
    $seen = $global:diagSeen[-1]
    Assert ($seen.Commit -eq '0' -and $seen.Gaps -eq '1' -and $seen.Upload -eq '0' -and $seen.Read -eq '0') 'Diagnostic flags incorrect'
    Assert ($seen.File -eq (Join-Path $fixture 'AstroHybrid.exe') -and $seen.Directory -eq $fixture) 'Launcher path incorrect'
    $plans = @(Get-ChildItem -LiteralPath (Join-Path $fixture 'Build\native-diagnostics') -Directory | ForEach-Object { Get-Content -LiteralPath (Join-Path $_.FullName 'plan.json') -Raw | ConvertFrom-Json })
    Assert ($plans.Count -eq 1 -and $plans[0].counters_observed -and $plans[0].ready_utc -and $plans[0].finished_utc) 'Counters/readiness/archive missing'
    $global:diagProduceCounters = $false
    & $helper -InstallRoot $fixture -Run -WarningAction SilentlyContinue
    $plans = @(Get-ChildItem -LiteralPath (Join-Path $fixture 'Build\native-diagnostics') -Directory | ForEach-Object { Get-Content -LiteralPath (Join-Path $_.FullName 'plan.json') -Raw | ConvertFrom-Json })
    Assert (@($plans | Where-Object { -not $_.counters_observed }).Count -eq 1) 'Stale counters from before readiness wrongly accepted'
    $global:diagThrowLaunch = $true
    Expect-Rejection 'Synthetic launch failure'
    foreach ($name in $previous.Keys) { Assert ([Environment]::GetEnvironmentVariable($name, 'Process') -eq 'sentinel') 'Caller environment not restored on failure' }
    Write-Host 'Native stutter diagnostic: 7 cases passed. Launch, readiness input and waiting mocked; no game started.'
} finally {
    foreach ($name in $previous.Keys) { [Environment]::SetEnvironmentVariable($name, $previous[$name], 'Process') }
}
