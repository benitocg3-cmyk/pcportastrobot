[CmdletBinding()]
param([string]$WorkDirectory = '')
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
if (-not $WorkDirectory) { $WorkDirectory = Join-Path $root 'Build\native-converter' }
$work = [IO.Path]::GetFullPath($WorkDirectory)
if (Test-Path -LiteralPath $work) { throw "Use a new build directory: $work" }
New-Item -ItemType Directory -Path $work -Force | Out-Null
function Check([string]$step) { if ($LASTEXITCODE -ne 0) { throw "$step failed ($LASTEXITCODE)" } }

$toolchainZip = Join-Path $work 'winlibs.zip'
Invoke-WebRequest -Uri 'https://github.com/brechtsanders/winlibs_mingw/releases/download/15.2.0posix-14.0.0-ucrt-r7/winlibs-x86_64-posix-seh-gcc-15.2.0-mingw-w64ucrt-14.0.0-r7.zip' -OutFile $toolchainZip
if ((Get-FileHash -LiteralPath $toolchainZip -Algorithm SHA256).Hash -ine 'cb2fbad6162540cdf5e1facdce08d4dac359e8cf64f7f696a99274291763b815') {
    throw 'Pinned WinLibs toolchain checksum mismatch'
}
$toolchain = Join-Path $work 'toolchain'
& 'C:\Program Files\7-Zip\7z.exe' x $toolchainZip "-o$toolchain" -y -bso0 -bsp0
Check 'Toolchain extraction'
$bin = Join-Path $toolchain 'mingw64\bin'
$env:PATH = "$bin;$env:PATH"
& (Join-Path $bin 'g++.exe') --version
Check 'Compiler identification'

$source = Join-Path $work 'source'
$pin = '319621ba2e578bd053b0baba2877fe70520e0737'
git init $source
Check 'Source initialization'
git -C $source config core.autocrlf false
git -C $source config user.name Codex
git -C $source config user.email codex@example.com
git -C $source remote add origin https://github.com/boykopovar/AnyPS5.git
git -C $source fetch --depth 1 origin $pin
Check 'Pinned source fetch'
git -C $source checkout --detach FETCH_HEAD
Check 'Pinned source checkout'
$patches = @(Get-ChildItem -LiteralPath (Join-Path $root 'Source\anyps5') -Filter '*.patch' -File | Sort-Object Name)
$candidate = @($patches | Where-Object Name -like '0041-*')
if ($candidate.Count -ne 1) { throw 'Expected one conversion optimization patch 0041' }
foreach ($patch in $patches | Where-Object Name -notlike '0041-*') {
    git -C $source am --3way --keep-cr $patch.FullName
    Check "Baseline patch $($patch.Name)"
}
$build = Join-Path $work 'build'
$python = (Get-Command python).Source
cmake -S $source -B $build -G 'MinGW Makefiles' -DCMAKE_BUILD_TYPE=Release -DANYPS5_RELINKER_ONLY=ON -DBUILD_TESTING=ON "-DCMAKE_CXX_COMPILER=$bin/g++.exe" "-DCMAKE_MAKE_PROGRAM=$bin/mingw32-make.exe" "-DPython3_EXECUTABLE=$python"
Check 'Baseline configure'
cmake --build $build --target relinker --parallel 4
Check 'Baseline converter build'
$baseline = Join-Path $work 'baseline'
New-Item -ItemType Directory -Path $baseline -Force | Out-Null
Copy-Item -LiteralPath (Join-Path $build 'core\relinker\relinker.exe') -Destination $baseline

git -C $source am --3way --keep-cr $candidate[0].FullName
Check 'Candidate patch'
$sourceEvent = Join-Path $work 'source-event.json'
[IO.File]::WriteAllText($sourceEvent, '{}', (New-Object Text.UTF8Encoding $false))
Push-Location $source
try {
    & $python tools/check_conventions.py --base 'HEAD^' --event $sourceEvent
    Check 'Upstream source conventions'
} finally {
    Pop-Location
}
$test = Join-Path $source 'core\relinker\relinker\tests\test_windows_tls_counter_liveness.py'
$beforeReport = Join-Path $work 'baseline.json'
$afterReport = Join-Path $work 'candidate.json'
& $python $test (Join-Path $baseline 'relinker.exe') --baseline --report $beforeReport
Check 'Baseline fixture execution'
cmake -S $source -B $build
Check 'Candidate configure'
cmake --build $build --target relinker windows_trampoline_builder_tests entry_stub_tests decoder_length_tests red_zone_framer_tests --parallel 4
Check 'Candidate converter build'
$converter = Join-Path $build 'core\relinker\relinker.exe'
& $python $test $converter --report $afterReport
Check 'Candidate fixture execution'
& $python (Join-Path $root 'Tests\compare_native_tls_reports.py') $beforeReport $afterReport |
    Tee-Object -FilePath (Join-Path $work 'comparison.json')
Check 'Generated-code comparison'
ctest --test-dir $build --output-on-failure --parallel 4 -R '^(windows_tls_(zero_fill|protected_entries|thread_pointer)|tls_function_coverage_.*|tls_diagnostics|empty_tls|entry_stub|windows_trampoline_builder|decoder_length|red_zone_framer)$'
Check 'Existing conversion regressions'
$tree = (git -C $source rev-parse 'HEAD^{tree}').Trim()
Check 'Source provenance'
$artifact = Join-Path $work 'artifact'
New-Item -ItemType Directory -Path $artifact -Force | Out-Null
Copy-Item -LiteralPath $converter -Destination $artifact
Copy-Item -LiteralPath $beforeReport, $afterReport, (Join-Path $work 'comparison.json') -Destination $artifact
$hash = (Get-FileHash -LiteralPath $converter -Algorithm SHA256).Hash
@"
AnyPS5 native Windows converter preview
Base: $pin
Canonical series: Source/anyps5/*.patch through 0041
Patched source tree: $tree
Compiler: WinLibs GCC 15.2.0, Release, static runtime
relinker.exe SHA256: $hash
This changes generated Windows TLS code. It is not a graphics preset.
Game conversion and gameplay have not been run by this build.
"@ | Set-Content -LiteralPath (Join-Path $artifact 'CONVERTER-BUILD-INFO.txt') -Encoding UTF8
Write-Host "Native converter ready: $artifact"
