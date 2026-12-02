[CmdletBinding()]
param(
    [string]$WorkDirectory,
    [string]$LlvmDirectory,
    [ValidateRange(1, 16)][int]$Parallel = 4
)
$ErrorActionPreference = 'Stop'
if ($env:GITHUB_ACTIONS -ne 'true') {
    throw 'This build runs on GitHub Actions. It does not install tools or change the local game.'
}
$root = Split-Path -Parent $PSScriptRoot
if (-not $WorkDirectory) { $WorkDirectory = Join-Path $root 'Build\vulkan-renderer' }
if (-not $LlvmDirectory) { $LlvmDirectory = Join-Path $env:RUNNER_TEMP 'llvm-22.1.3' }
if (Test-Path -LiteralPath $WorkDirectory) { throw "Use a new build directory: $WorkDirectory" }
New-Item -ItemType Directory -Path $WorkDirectory -Force | Out-Null
$work = (Resolve-Path -LiteralPath $WorkDirectory).Path
function Invoke-Checked([string]$Program, [string[]]$NativeArguments) {
    & $Program @NativeArguments
    if ($LASTEXITCODE -ne 0) { throw "$Program failed ($LASTEXITCODE)" }
}
function Checkout-Pinned([string]$Repository, [string]$Revision, [string]$Destination, [string[]]$SparsePaths) {
    Invoke-Checked git @('clone', '--filter=blob:none', '--no-checkout', '--config', 'core.autocrlf=false', "https://github.com/$Repository.git", $Destination)
    if ($SparsePaths) {
        Invoke-Checked git (@('-C', $Destination, 'sparse-checkout', 'set', '--cone') + $SparsePaths)
    }
    Invoke-Checked git @('-C', $Destination, 'checkout', '--detach', $Revision)
}
$clang = Join-Path $LlvmDirectory 'bin\clang-cl.exe'
if (-not (Test-Path -LiteralPath $clang)) {
    $archive = Join-Path $work 'LLVM-22.1.3-win64.exe'
    Invoke-WebRequest -Uri 'https://github.com/llvm/llvm-project/releases/download/llvmorg-22.1.3/LLVM-22.1.3-win64.exe' -OutFile $archive
    $hash = (Get-FileHash -LiteralPath $archive -Algorithm SHA256).Hash
    if ($hash -ine '72ca54c3b7940615776d8994c0b918a1d8c4981bdcf13b439eaa86a1bd477001') { throw 'LLVM archive checksum mismatch' }
    Invoke-Checked 'C:\Program Files\7-Zip\7z.exe' @('x', '-y', "-o$LlvmDirectory", $archive)
    if (-not (Test-Path -LiteralPath $clang)) { throw 'LLVM extraction did not produce bin/clang-cl.exe' }
}
$llvmBin = Split-Path -Parent $clang
if ($env:GITHUB_ENV) { [IO.File]::AppendAllText($env:GITHUB_ENV, "ASTRO_LLVM_READY=true`n") }
$env:Path = $llvmBin + ';' + $env:Path
$vswhere = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio\Installer\vswhere.exe'
$vsRoot = & $vswhere -latest -products '*' -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath
if ($LASTEXITCODE -ne 0 -or -not $vsRoot) { throw 'Visual C++ tools not found' }
$vcvars = Join-Path $vsRoot 'VC\Auxiliary\Build\vcvars64.bat'
$environmentLines = & $env:ComSpec /d /c ('call "{0}" >nul && set' -f $vcvars)
if ($LASTEXITCODE -ne 0) { throw 'vcvars64 failed' }
foreach ($line in $environmentLines) {
    $separator = $line.IndexOf('=')
    if ($separator -gt 0) {
        [Environment]::SetEnvironmentVariable($line.Substring(0, $separator), $line.Substring($separator + 1), 'Process')
    }
}
$env:Path = $llvmBin + ';' + $env:Path
$glslangArchive = Join-Path $work 'glslang-16.6.0-windows-x86_64-release.zip'
Invoke-WebRequest -Uri 'https://github.com/KhronosGroup/glslang/releases/download/16.6.0/glslang-16.6.0-windows-x86_64-release.zip' -OutFile $glslangArchive
if ((Get-FileHash -LiteralPath $glslangArchive -Algorithm SHA256).Hash -ine '82bf434e69b9bb4829de7e2b4bc2c5e7a7861e53d66cf75e5cc70f5f694a8d9b') {
    throw 'glslang archive checksum mismatch'
}
$glslangDirectory = Join-Path $work 'glslang'
Expand-Archive -LiteralPath $glslangArchive -DestinationPath $glslangDirectory
$glslangPrograms = @(Get-ChildItem -LiteralPath $glslangDirectory -Recurse -File -Filter glslang.exe)
if ($glslangPrograms.Count -ne 1) { throw 'Expected one pinned glslang executable' }
$source = Join-Path $work 'source'
$pin = '744705ee1df4b0acb1af382ff5c32ca4a20aa5f7'
Checkout-Pinned 'Jetsku/KytyPS5' $pin $source @()
Invoke-Checked git @('-C', $source, 'submodule', 'update', '--init', '--recursive', '--depth', '1', '--jobs', '8')
Invoke-Checked git @('-C', $source, 'config', 'user.name', 'AstroHybrid build')
Invoke-Checked git @('-C', $source, 'config', 'user.email', 'build@localhost')
$patches = @(Get-ChildItem -LiteralPath (Join-Path $root 'Source\kyty-hybrid') -Filter '*.patch' | Where-Object {
    [int]$_.Name.Substring(0, 4) -le 97 -or $_.Name -in @('0099-perf-mesh-subgroup-ballot-reuse.patch', '0100-perf-texture-gc-unprotect-batching.patch', '0101-perf-upload-dma-consumer-boundaries.patch', '0102-perf-read-binding-range-signatures.patch', '0103-perf-read-binding-pair-reuse.patch')
} | Sort-Object Name)
if ($patches.Count -ne 102) { throw "Expected 97 preserved runtime patches plus mesh reuse, GC batching, upload consumer boundaries, read range signatures and binding pair reuse; got $($patches.Count)" }
foreach ($patch in $patches) {
    Write-Host "Applying $($patch.Name)"
    Invoke-Checked git @('-C', $source, 'am', '--keep-cr', $patch.FullName)
}
$streamline = Join-Path $work 'streamline'
Checkout-Pinned 'NVIDIA-RTX/Streamline' '625db07d4bca5abc67d781c42af7e7fb0761f1b6' $streamline @('include', 'external/ngx-sdk')
Invoke-Checked git @('-C', $streamline, 'lfs', 'pull', '--include=external/ngx-sdk/lib/Windows_x86_64/nvsdk_ngx_d.lib')
$ngxLibrary = Join-Path $streamline 'external\ngx-sdk\lib\Windows_x86_64\nvsdk_ngx_d.lib'
if ((Get-Item -LiteralPath $ngxLibrary).Length -lt 10000) { throw 'NGX import library is missing or still an LFS pointer' }
$ffx = Join-Path $work 'fidelityfx'
$oldSmudge = $env:GIT_LFS_SKIP_SMUDGE
try {
    $env:GIT_LFS_SKIP_SMUDGE = '1'
    Checkout-Pinned 'GPUOpen-LibrariesAndSDKs/FidelityFX-SDK' '7539ae8b6568ad29ed78a753404351daf3b5cca7' $ffx @('Kits/FidelityFX/api/include', 'Kits/FidelityFX/upscalers/include', 'Kits/FidelityFX/framegeneration/include')
} finally { $env:GIT_LFS_SKIP_SMUDGE = $oldSmudge }
$sourceAlias = 'C:\kyty-src19'
if (Test-Path -LiteralPath $sourceAlias) { throw "PGO source alias already exists: $sourceAlias" }
New-Item -ItemType Junction -Path $sourceAlias -Target $source | Out-Null
$build = Join-Path $work 'build'
$cmakeArgs = @('-S', $sourceAlias, '-B', $build, '-G', 'Ninja',
    '-DCMAKE_BUILD_TYPE=Release', '-DCMAKE_POLICY_VERSION_MINIMUM=3.5',
    "-DKYTY_GLSLANG_VALIDATOR=$($glslangPrograms[0].FullName.Replace('\','/'))",
    "-DCMAKE_C_COMPILER=$($clang.Replace('\','/'))", "-DCMAKE_CXX_COMPILER=$($clang.Replace('\','/'))",
    "-DCMAKE_LINKER=$(($llvmBin + '\lld-link.exe').Replace('\','/'))",
    "-DCMAKE_AR=$(($llvmBin + '\llvm-lib.exe').Replace('\','/'))",
    '-DCMAKE_JOB_POOLS=link_pool=1', '-DCMAKE_JOB_POOL_LINK=link_pool',
    '-DKYTY_BUILD_LAUNCHER=OFF', '-DKYTY_EMULATOR_IPO=ON', '-DKYTY_CP_DIAGNOSTICS=OFF',
    '-DKYTY_MARCH=', '-DKYTY_BUILD_ORIGIN=Source',
    '-DKYTY_PGO_USE=C:/kyty-src19/tools/pgo/u59-int21-1.profdata',
    "-DKYTY_NGX_SDK_DIR=$($streamline.Replace('\','/'))/external/ngx-sdk",
    "-DKYTY_STREAMLINE_DIR=$($streamline.Replace('\','/'))",
    "-DKYTY_FFX_SDK_DIR=$($ffx.Replace('\','/'))/Kits/FidelityFX")
Invoke-Checked cmake $cmakeArgs
$ninjaText = [IO.File]::ReadAllText((Join-Path $build 'build.ninja'))
foreach ($define in 'KYTY_NGX=1', 'KYTY_STREAMLINE=1', 'KYTY_FFX=1') {
    if (-not $ninjaText.Contains($define)) { throw "Required renderer feature not compiled: $define" }
}
$targets = @('kyty_emulator', 'shader_cfg_tests', 'device_compat_tests', 'memory_tracker_tests', 'binding_path_tests', 'cp_recorder_tests', 'cp_sequencer_tests', 'page_manager_tests', 'image_cache_gc_policy_tests', 'upload_consumer_boundary_tests', 'read_range_serials_tests', 'binding_pair_policy_tests', 'draw_prep_tests', 'profiler_counter_tests')
Invoke-Checked cmake (@('--build', $build, '--target') + $targets + @('--parallel', [string]$Parallel))
Invoke-Checked ctest @('--test-dir', $build, '--output-on-failure', '--timeout', '180', '-R', '^(shader_cfg|device_compat|memory_tracker|binding_path|cp_recorder|cp_sequencer|page_manager|image_cache_gc_policy|upload_consumer_boundary|memory_tracker_read_ranges|read_range_serials|binding_pair_policy|draw_prep|profiler_counters)$')
$shaderTests = @(Get-ChildItem -LiteralPath $build -Recurse -File -Filter shader_cfg_tests.exe)
if ($shaderTests.Count -ne 1) { throw 'Expected one shader test executable' }
Invoke-Checked $shaderTests[0].FullName @('--mesh-indirect-only')
$artifact = Join-Path $work 'artifact'
New-Item -ItemType Directory -Path $artifact -Force | Out-Null
$linkWrapper = Join-Path $work 'link-hybrid.py'
@'
import importlib.util, pathlib, sys
script, build, output, vcvars = sys.argv[1:]
spec = importlib.util.spec_from_file_location("hybrid_link", script)
module = importlib.util.module_from_spec(spec)
spec.loader.exec_module(module)
module.VCVARS = vcvars
sys.argv = [script, build, output]
module.main()
'@ | Set-Content -LiteralPath $linkWrapper -Encoding UTF8
Invoke-Checked python @('-I', $linkWrapper, (Join-Path $sourceAlias 'tools\hybrid\build_kyty_gpu.py'), $build, $artifact, $vcvars)
$dll = Join-Path $artifact 'kyty_gpu.dll'
if (-not (Test-Path -LiteralPath $dll)) { throw 'Renderer DLL was not produced' }
$tree = & git -C $source rev-parse 'HEAD^{tree}'
if ($LASTEXITCODE -ne 0) { throw 'Cannot record source tree' }
$submodules = & git -C $source submodule status --recursive
$manifest = [ordered]@{
    source_repository = 'Jetsku/KytyPS5'; source_base = $pin; patched_tree = $tree
    fork_commit = $env:GITHUB_SHA; compiler = 'LLVM 22.1.3 clang-cl'; glslang = '16.6.0'; pgo = 'u59-int21-1.profdata'
    ngx_streamline_commit = '625db07d4bca5abc67d781c42af7e7fb0761f1b6'
    fidelityfx_commit = '7539ae8b6568ad29ed78a753404351daf3b5cca7'
    dlss = $true; streamline = $true; fsr = $true; xess = 'preserved canonical source'
    optimization = 'Opt-in reuse of interleaved read binding preparations through two-way candidate selection; unchanged memo entry count and validity certificates'
    opt_in = 'KYTY_BINDING_PAIR_REUSE=1'; opt_out = 'KYTY_BINDING_PAIR_REUSE=0'
    read_range_opt_in = 'KYTY_READ_RANGE_SIGNATURES=1'; read_range_default = 'off'
    upload_consumer_opt_in = 'KYTY_UPLOAD_DMA_CONSUMER_CUT=1'; upload_consumer_default = 'off'
    default_mode = 'off'; gameplay_fps_gain_measured = $false
    dll_sha256 = (Get-FileHash -LiteralPath $dll -Algorithm SHA256).Hash
    patches = @($patches | ForEach-Object { [ordered]@{name=$_.Name;sha256=(Get-FileHash -LiteralPath $_.FullName -Algorithm SHA256).Hash} })
    submodules = @($submodules)
}
$manifest | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath (Join-Path $artifact 'RENDERER-BUILD-INFO.json') -Encoding UTF8
foreach ($patch in $patches) { Copy-Item -LiteralPath $patch.FullName -Destination $artifact }
@'
Experimental AstroHybrid GPU runtime. No game files are included.
This adds opt-in reuse of interleaved read binding preparations in kyty_gpu.dll.
The new path is OFF by default. KYTY_BINDING_PAIR_REUSE=1 enables it.
Unset or KYTY_BINDING_PAIR_REUSE=0 keeps the previous direct memo mapping in this DLL.
Keep the complete existing official runtime and its NVIDIA/AMD/Intel DLLs.
Do not replace the DLL while the game is running. Back up the current DLL first.
GPU visual correctness and FPS must still be compared on the target PC.
All existing native fixes, including the previous GC path, are preserved.
Existing host-before-signal guards and GPU waits are never disabled by this patch.
The installed engine has not been changed automatically. This is an experimental candidate.
This patch does not change shader code generation. Compare warmed runs with identical settings.
Source: https://github.com/benitocg3-cmyk/pcportastrobot (see fork_commit in manifest).
Apply Source/kyty-hybrid/0001 through 0097, 0099, 0100, 0101, 0102 and 0103 to the pinned Kyty source.
'@ | Set-Content -LiteralPath (Join-Path $artifact 'RENDERER-README.txt') -Encoding UTF8
Write-Host "Renderer ready: $dll"

$helperDir = Join-Path $artifact 'Tools'
New-Item -ItemType Directory -Path $helperDir -Force | Out-Null
Copy-Item -LiteralPath (Join-Path $root 'Tools/run-native-memory-test.ps1') -Destination $helperDir
foreach ($name in 'Test_preparation_reference.bat', 'Test_preparation.bat', 'LIRE_PREPARATION.txt') {
    Copy-Item -LiteralPath (Join-Path $root "Tools/release/native-preparation/$name") -Destination $artifact
}
Copy-Item -LiteralPath (Join-Path $root 'Docs/BINDING_PAIR_REUSE.md') -Destination $artifact
