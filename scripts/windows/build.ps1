# Compile the MiniLang inference engine and its Windows applications.
[CmdletBinding()]
param(
  [string]$CompilerRoot = '',
  [ValidateSet('All', 'Cli', 'Gui')]
  [string]$App = 'All',
  [switch]$CpuOnly,
  [switch]$PortableCpu,
  [ValidateSet('All', 'CPU', 'Vulkan', 'CUDA', 'OpenCL')]
  [string]$Backend = 'All',
  [string]$NvrtcBin = '',
  [ValidatePattern('^compute_[0-9]+$')]
  [string]$CudaArchitecture = 'compute_52',
  [string]$MiniGuiRoot = '',
  [switch]$ProfileCompiler
)

$ErrorActionPreference = 'Stop'
$repo = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
. (Join-Path $PSScriptRoot 'compiler.ps1')
$compilerRoot = Resolve-MiniLangCompilerRoot -Path $CompilerRoot
$compiler = Join-Path $compilerRoot 'build/mlc_win64.exe'
if (!(Test-Path -LiteralPath $compiler)) { $compiler = Join-Path $compilerRoot 'mlc.exe' }
if ($App -in @('All', 'Gui')) { $MiniGuiRoot = Resolve-MiniGuiRoot -Path $MiniGuiRoot }
$imports = Prepare-MiniLLMImports -RepositoryRoot $repo -CompilerRoot $compilerRoot
$output = Join-Path $repo 'build/windows-x64'
$options = @('--no-object-pipeline', '--gc-concurrent', '--gc-limit', '256m', '--heap-reserve', '80g')
if ($ProfileCompiler) { $options += '--profile-compiler' }
if ($CpuOnly) { $Backend = 'CPU' }
if ($Backend -ne 'All') { $output = Join-Path $repo ('build/windows-x64-' + $Backend.ToLowerInvariant()) }
if ($Backend -eq 'CPU') { $options += '-DMLLM_CPU_GUI=1' }
if ($Backend -in @('Vulkan', 'All')) { $options += '-DMLLM_MINILANG_VULKAN=1' }
if ($Backend -in @('CUDA', 'All')) {
    $options += '-DMLLM_MINILANG_CUDA=1'
    $tools = Join-Path $repo 'build/cuda-tools'
    [IO.Directory]::CreateDirectory($tools) | Out-Null
    $nvrtcCompiler = Join-Path $tools 'compile_cuda.exe'
    & $compiler (Join-Path $repo 'scripts/compile_cuda.ml') $nvrtcCompiler -I $imports --target windows-x64
    if ($LASTEXITCODE -ne 0) { throw 'MiniLang CUDA kernel compiler build failed.' }
    if (!$NvrtcBin -and $env:CUDA_PATH) { $NvrtcBin = Join-Path $env:CUDA_PATH 'bin' }
    $previousPath = $env:PATH
    try {
      if ($NvrtcBin) { $env:PATH = "$NvrtcBin;$previousPath" }
      & $nvrtcCompiler (Join-Path $repo 'kernels/decoder.cl') (Join-Path $imports 'std/llm_cuda_program.ml') $CudaArchitecture
      if ($LASTEXITCODE -ne 0) { throw 'CUDA kernel compilation failed. Set -NvrtcBin to the CUDA 12 NVRTC binary directory.' }
    } finally { $env:PATH = $previousPath }
}
if ($Backend -in @('OpenCL', 'All')) {
    $options += '-DMLLM_MINILANG_OPENCL=1'
    $source = [IO.File]::ReadAllText((Join-Path $repo 'kernels/decoder.cl'))
    $literal = ConvertTo-Json -InputObject $source -Compress
    [IO.File]::WriteAllText((Join-Path $imports 'std/llm_device_source.ml'), "package std.llm_device_source`nfunction source() return $literal end function`n")
}
# The Nemotron plugin also uses the optional OpenCL bridge in CPU developer builds.
& (Join-Path $PSScriptRoot 'build-driver-bridge.ps1') -Output $output
$cpuKernels = Join-Path $PSScriptRoot 'build-cpu-kernels.ps1'
if (!$PortableCpu -and (& $cpuKernels -Probe)) {
  & $cpuKernels -Output $output
  $options += '-DMLLM_CPU_AVX2=1'
} else {
  Write-Host 'Using the portable MiniLang CPU decoder.'
}
[IO.Directory]::CreateDirectory($output) | Out-Null
& (Join-Path $PSScriptRoot 'build-model-plugins.ps1') -Compiler $compiler -Imports $imports -Output $output
if ($App -in @('All', 'Cli')) {
  & $compiler (Join-Path $repo 'apps/MiniLLCli.ml') (Join-Path $output 'MiniLLCli.exe') -I $imports --target windows-x64 @options
  if ($LASTEXITCODE -ne 0) { throw 'MiniLLCli compilation failed.' }
}
if ($App -in @('All', 'Gui')) {
  Build-MiniLLMGui -RepositoryRoot $repo -Compiler $compiler -Imports $imports -MiniGuiRoot $MiniGuiRoot `
    -Executable (Join-Path $output 'MiniLLMGui.exe') -Options $options
}
Copy-Item -LiteralPath (Join-Path $repo 'VERSION') -Destination $output
