$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
$helper = Join-Path $repo 'Tools\run-native-memory-test.ps1'
$fixture = Join-Path $repo ('Build\native memory wrapper ' + [Guid]::NewGuid().ToString('N'))
$runtime = Join-Path $fixture 'Build\RunHybrid'
New-Item -ItemType Directory -Path $runtime -Force | Out-Null
[IO.File]::WriteAllText((Join-Path $fixture 'AstroHybrid.exe'), 'synthetic, never executed')
$dll = Join-Path $runtime 'kyty_gpu.dll'
[IO.File]::WriteAllText($dll, 'synthetic renderer payload')
$manifestFile = Join-Path $runtime 'RENDERER-BUILD-INFO.json'
$manifest = @{
    dll_sha256 = (Get-FileHash -LiteralPath $dll -Algorithm SHA256).Hash
    patches = @(@{ name = '0102-perf-read-binding-range-signatures.patch' })
}
$manifest | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath $manifestFile -Encoding UTF8
$global:wrapperSeen = @()
$global:wrapperProcesses = @()
function global:Get-Process {
    [CmdletBinding()]param()
    return $global:wrapperProcesses
}
# Production Start-Process is replaced before invoking the actual helper. No executable,
# launcher, game, GUI, or child process is started by any fixture.
function global:Start-Process {
    param([string]$FilePath, [string]$WorkingDirectory, [switch]$Wait)
    $global:wrapperSeen += [pscustomobject]@{
        File = $FilePath; Directory = $WorkingDirectory; Wait = $Wait.IsPresent
        Upload = $env:KYTY_UPLOAD_DMA_CONSUMER_CUT
        Read = $env:KYTY_READ_RANGE_SIGNATURES
        Pair = $env:KYTY_BINDING_PAIR_REUSE
        Stats = $env:KYTY_BINDING_MEMO_STATS
    }
}
function Assert($Value, [string]$Message) { if (-not $Value) { throw $Message } }
function Expect-Rejection([string]$Pattern, [string]$Mode = 'memoire') {
    $before = $global:wrapperSeen.Count
    try { & $helper -Mode $Mode -InstallRoot $fixture } catch {
        Assert ($_.Exception.Message -like $Pattern) "Unexpected rejection: $_"
        Assert ($global:wrapperSeen.Count -eq $before) 'Rejected trial started a process'
        return
    }
    throw "Expected rejection: $Pattern"
}
$previous = @{}
foreach ($name in 'KYTY_UPLOAD_DMA_CONSUMER_CUT', 'KYTY_READ_RANGE_SIGNATURES', 'KYTY_BINDING_PAIR_REUSE', 'KYTY_BINDING_MEMO_STATS') {
    $previous[$name] = [Environment]::GetEnvironmentVariable($name, 'Process')
    [Environment]::SetEnvironmentVariable($name, 'inherited-sentinel', 'Process')
}
try {
    foreach ($mode in 'reference', 'transferts', 'memoire') {
        & $helper -Mode $mode -InstallRoot $fixture
        $seen = $global:wrapperSeen[-1]
        Assert ($seen.Upload -eq $(if ($mode -eq 'transferts') { '1' } else { '0' })) 'Wrong upload mode'
        Assert ($seen.Read -eq $(if ($mode -eq 'memoire') { '1' } else { '0' })) 'Wrong read signature mode'
        Assert ($seen.Pair -eq '0') 'Preparation experiment leaked into another mode'
        Assert ($seen.Stats -eq '1' -and $seen.Wait) 'Different statistics policy or missing wait'
        Assert ($seen.File -eq (Join-Path $fixture 'AstroHybrid.exe') -and $seen.Directory -eq $fixture) 'Wrong launcher/path'
        foreach ($name in $previous.Keys) {
            Assert ([Environment]::GetEnvironmentVariable($name, 'Process') -eq 'inherited-sentinel') 'Caller environment was not restored'
        }
    }
    Expect-Rejection 'La DLL de preparation 0103*' 'preparation'
    $manifest.patches += @{ name = '0103-perf-read-binding-pair-reuse.patch' }
    $manifest | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath $manifestFile -Encoding UTF8
    foreach ($mode in 'preparation_reference', 'preparation') {
        & $helper -Mode $mode -InstallRoot $fixture
        $seen = $global:wrapperSeen[-1]
        Assert ($seen.Upload -eq '0' -and $seen.Read -eq '0') 'Another experiment leaked into preparation trial'
        Assert ($seen.Pair -eq $(if ($mode -eq 'preparation') { '1' } else { '0' })) 'Preparation mode not selected'
        foreach ($name in $previous.Keys) {
            Assert ([Environment]::GetEnvironmentVariable($name, 'Process') -eq 'inherited-sentinel') 'Caller environment was not restored'
        }
    }
    $global:wrapperProcesses = @([pscustomobject]@{ ProcessName = 'AstroHybrid' })
    Expect-Rejection 'Ferme le jeu*'
    $global:wrapperProcesses = @([pscustomobject]@{ ProcessName = 'AstroBot-NonRT-SoftAssert' })
    Expect-Rejection 'Ferme le jeu*'
    $global:wrapperProcesses = @()
    $manifest.patches[0].name = '0101-perf-upload-dma-consumer-boundaries.patch'
    $manifest | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath $manifestFile -Encoding UTF8
    Expect-Rejection 'La DLL de test memoire 0102*'
    $manifest.patches[0].name = '0102-perf-read-binding-range-signatures.patch'
    $manifest.dll_sha256 = 'wrong'
    $manifest | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath $manifestFile -Encoding UTF8
    Expect-Rejection 'La DLL ne correspond pas*'
    Write-Host 'Native launcher wrapper: 10 cases passed; all process launches mocked.'
} finally {
    foreach ($name in $previous.Keys) { [Environment]::SetEnvironmentVariable($name, $previous[$name], 'Process') }
}
