[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)][string]$TracePath,
    [Parameter(Mandatory = $true)][string]$ReportDirectory
)
$ErrorActionPreference = 'Stop'
$trace = (Resolve-Path -LiteralPath $TracePath).Path
$xperf = Join-Path ([Environment]::GetEnvironmentVariable('ProgramFiles(x86)')) 'Windows Kits\10\Windows Performance Toolkit\xperf.exe'
if (-not (Test-Path -LiteralPath $xperf)) {
    $found = Get-Command xperf.exe -ErrorAction SilentlyContinue
    if ($found) { $xperf = $found.Source }
}
New-Item -ItemType Directory -Path $ReportDirectory -Force | Out-Null
$result = [ordered]@{
    status = 'not_checked'; trace = $trace; reasons = @()
    first_reliable_cswitch_seconds = $null; lost_events = $null
    last_cswitch_seconds = $null; measurement_end_seconds = $null
}
if (-not (Test-Path -LiteralPath $xperf)) {
    $result.reasons = @('Xperf absent : couverture a verifier pendant l analyse.')
} else {
    function Export-Trace([string]$OutputPath, [string[]]$Actions) {
        $nativeOutput = & $xperf -i $trace -o $OutputPath -e ($OutputPath + '.errors.txt') @Actions 2>&1 | Out-String
        if ($LASTEXITCODE -ne 0) { throw "Analyse Xperf impossible : $nativeOutput" }
    }
    $statsPath = Join-Path $ReportDirectory 'trace-stats.txt'
    Export-Trace $statsPath @('-a', 'tracestats')
    $stats = [IO.File]::ReadAllText($statsPath)
    if ($stats -match 'Total # Lost Events\s*:\s*(\d+)') { $result.lost_events = [long]$Matches[1] }
    $prefix = Join-Path $ReportDirectory 'first-events.csv'
    Export-Trace $prefix @('-a', 'dumper', '-range', '0', '250000')
    $first = Select-String -LiteralPath $prefix -Pattern '^\s*FirstReliableCSwitchEventTimeStamp,\s*(\d+)\s*$' | Select-Object -First 1
    if ($first) { $result.first_reliable_cswitch_seconds = [long]$first.Matches[0].Groups[1].Value / 1e6 }
    $metadataPath = Join-Path (Split-Path -Parent $trace) 'trace-info.json'
    if (Test-Path -LiteralPath $metadataPath) {
        $metadata = Get-Content -LiteralPath $metadataPath -Raw | ConvertFrom-Json
        if ($metadata.started -and $metadata.recorded_seconds -and
            $stats -match '(?m)^Start time \(UTC\)\s*:\s*(\d{4}/\d{2}/\d{2}:\d{2}:\d{2}:\d{2}\.\d+)') {
            $traceStart = [datetime]::ParseExact($Matches[1], 'yyyy/MM/dd:HH:mm:ss.fffffff', [Globalization.CultureInfo]::InvariantCulture)
            $measurementStart = ([datetimeoffset]$metadata.started).UtcDateTime
            $end = [long](($measurementStart - $traceStart).TotalMilliseconds * 1000 + [double]$metadata.recorded_seconds * 1e6)
            $result.measurement_end_seconds = $end / 1e6
            $tail = Join-Path $ReportDirectory 'last-events.csv'
            Export-Trace $tail @('-a', 'dumper', '-range', [string][math]::Max(0, $end - 500000), [string]$end)
            $last = Select-String -LiteralPath $tail -Pattern '^\s*CSwitch,\s*(\d+),' | Select-Object -Last 1
            if ($last) { $result.last_cswitch_seconds = [long]$last.Matches[0].Groups[1].Value / 1e6 }
            if ([double]$metadata.recorded_seconds -lt [double]$metadata.duration_requested - 0.5) {
                $result.reasons += 'Enregistrement arrete avant la duree demandee.'
            }
        }
    }
    if ($null -eq $result.first_reliable_cswitch_seconds) {
        $result.reasons += 'Debut fiable des changements de threads non trouve.'
    } elseif ($result.first_reliable_cswitch_seconds -gt 1.0) {
        $result.reasons += 'Le debut de la trace detaillee manque.'
    }
    if ($null -eq $result.lost_events) { $result.reasons += 'Nombre de pertes non verifie.' }
    elseif ($result.lost_events -gt 0) { $result.reasons += 'Windows signale des evenements perdus.' }
    if ($null -eq $result.measurement_end_seconds -or $null -eq $result.last_cswitch_seconds) {
        $result.reasons += 'Fin de la mesure non verifiee.'
    } elseif ($result.last_cswitch_seconds -lt $result.measurement_end_seconds - 0.5) {
        $result.reasons += 'Les changements de threads ne couvrent pas la fin de la mesure.'
    }
    $result.status = if ($result.reasons.Count -eq 0) { 'coverage_ok' } else { 'incomplete_or_unverified' }
}
$result | ConvertTo-Json | Set-Content -LiteralPath (Join-Path $ReportDirectory 'coverage.json') -Encoding UTF8
if ($result.status -eq 'coverage_ok') {
    Write-Host 'Couverture OK : debut et fin de la mesure presents, aucune perte ETW signalee.'
} else {
    Write-Warning ('Couverture incomplete ou non verifiee : ' + ($result.reasons -join ' '))
}
$result | ConvertTo-Json
