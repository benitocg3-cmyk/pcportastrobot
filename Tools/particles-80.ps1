[CmdletBinding()]
param(
    [ValidateSet('Prepare', 'Enable', 'Disable')][string]$Action = 'Prepare',
    [string]$InstallRoot
)
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

function Find-ExistingPython {
    $candidates = @()
    foreach ($command in @(Get-Command python.exe -All -ErrorAction SilentlyContinue)) {
        if ($command.Source -notlike '*\WindowsApps\*') {
            $candidates += [pscustomobject]@{ Program = $command.Source; Prefix = @() }
        }
    }
    $pythonRoots = @((Join-Path $env:LOCALAPPDATA 'Programs\Python'),
                     (Join-Path $env:USERPROFILE 'AppData\Local\Programs\Python')) | Select-Object -Unique
    foreach ($pythonRoot in $pythonRoots) {
        if (Test-Path -LiteralPath $pythonRoot) {
            foreach ($file in @(Get-ChildItem -Path (Join-Path $pythonRoot 'Python*\python.exe') -File -ErrorAction SilentlyContinue)) {
                $candidates += [pscustomobject]@{ Program = $file.FullName; Prefix = @() }
            }
        }
    }
    $launcher = Get-Command py.exe -ErrorAction SilentlyContinue
    if ($launcher) { $candidates += [pscustomobject]@{ Program = $launcher.Source; Prefix = @('-3') } }
    foreach ($candidate in $candidates) {
        $prefix = @($candidate.Prefix)
        try {
            & $candidate.Program @prefix -I -c 'import sys; sys.exit(0 if sys.version_info >= (3,9) else 1)' 2>$null
            if ($LASTEXITCODE -eq 0) { return $candidate }
        } catch { continue }
    }
    throw 'Python 3.9 ou plus recent est requis. Aucun logiciel ne sera installe automatiquement.'
}

try {
    # Windows PowerShell may not populate PSScriptRoot during parameter binding.
    # Resolve the portable default here, after the script body has started.
    if ([string]::IsNullOrWhiteSpace($InstallRoot)) {
        $InstallRoot = Split-Path -Parent $PSScriptRoot
    }
    $install = (Resolve-Path -LiteralPath $InstallRoot).Path
    foreach ($file in 'AstroHybrid.exe', 'Run-AstroHybrid.bat') {
        if (-not (Test-Path -LiteralPath (Join-Path $install $file) -PathType Leaf)) {
            throw 'Extraire les BAT et le dossier Tools a cote de AstroHybrid.exe.'
        }
    }
    $tool = Join-Path $PSScriptRoot 'particles_lite.py'
    if (-not (Test-Path -LiteralPath $tool -PathType Leaf)) { throw 'Tools\particles_lite.py manque.' }
    $python = Find-ExistingPython
    $pythonPrefix = @($python.Prefix)
    $profileRoot = Join-Path $install 'Build\particle-profiles'
    $pointer = Join-Path $profileRoot 'prepared-profile.json'
    $arguments = @()
    switch ($Action) {
        'Prepare' {
            $settingsFile = Join-Path $install 'Build\astrohybrid-settings.json'
            $settings = Get-Content -LiteralPath $settingsFile -Raw -Encoding UTF8 | ConvertFrom-Json
            if (-not $settings.gameDumpPath) { throw 'Le dossier du dump manque dans les reglages AstroHybrid.' }
            $prepared = Join-Path $profileRoot ('prepared-' + (Get-Date -Format 'yyyyMMdd-HHmmss') + '-' + [guid]::NewGuid().ToString('N').Substring(0,6))
            $arguments = @('prepare', '--dump-root', $settings.gameDumpPath, '--out', $prepared)
        }
        'Enable' {
            if ($env:APS5_PATH_OVERLAYS) { throw 'APS5_PATH_OVERLAYS est deja defini. Le routage des mods doit etre examine avant activation.' }
            if (-not (Test-Path -LiteralPath $pointer)) { throw 'Lancer d abord Preparer_particules_80.bat.' }
            $prepared = (Get-Content -LiteralPath $pointer -Raw -Encoding UTF8 | ConvertFrom-Json).prepared
            $resolved = (Resolve-Path -LiteralPath $prepared).Path
            $prefix = [IO.Path]::GetFullPath($profileRoot).TrimEnd('\') + '\'
            if (-not $resolved.StartsWith($prefix, [StringComparison]::OrdinalIgnoreCase)) {
                throw 'Le profil prepare ne se trouve pas dans cette installation.'
            }
            $arguments = @('enable', '--profile', $resolved, '--install-root', $install)
        }
        'Disable' { $arguments = @('disable', '--install-root', $install) }
    }
    & $python.Program @pythonPrefix -I $tool @arguments
    if ($LASTEXITCODE -ne 0) { throw 'Operation refusee ou incomplete. Voir le message ci-dessus.' }
    switch ($Action) {
        'Prepare' {
            @{ prepared = $prepared } | ConvertTo-Json | Set-Content -LiteralPath $pointer -Encoding UTF8
            Write-Host ('Profil prepare, NON active : ' + (Join-Path $prepared 'profile.json'))
            Write-Host 'Fermer le jeu, puis lancer Activer_particules_80.bat pour essayer ce profil.'
        }
        'Enable' { Write-Host 'Profil active. Lancer le jeu normalement, puis recharger le niveau.' }
        'Disable' { Write-Host 'Profil desactive. Les effets originaux seront utilises au prochain lancement.' }
    }
    exit 0
} catch {
    Write-Host ('Particules : ' + $_.Exception.Message) -ForegroundColor Red
    exit 1
}
