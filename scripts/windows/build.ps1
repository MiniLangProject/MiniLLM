# Compile the MiniLang inference engine and its Windows applications.
[CmdletBinding()]
param(
  [string]$CompilerRoot = '',
  [ValidateSet('All', 'Cli', 'Gui')]
  [string]$App = 'All',
  [switch]$CpuOnly
)

$ErrorActionPreference = 'Stop'
$repo = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
. (Join-Path $PSScriptRoot 'compiler.ps1')
$compilerRoot = Resolve-MiniLangCompilerRoot -Path $CompilerRoot
$compiler = Join-Path $compilerRoot 'build/mlc_win64.exe'
$imports = Prepare-MiniLLMImports -RepositoryRoot $repo -CompilerRoot $compilerRoot
$output = Join-Path $repo 'build/windows-x64'
$options = @('--gc-concurrent', '--gc-limit', '256m', '--heap-reserve', '24g')
if ($CpuOnly) {
  $output = Join-Path $repo 'build/windows-x64-cpu'
  $options += '-DMLLM_CPU_GUI=1'
} else {
  $options += '-DMLLM_MINILANG_VULKAN=1'
}
[IO.Directory]::CreateDirectory($output) | Out-Null
if ($App -in @('All', 'Cli')) {
  & $compiler (Join-Path $repo 'apps/MiniLLCli.ml') (Join-Path $output 'MiniLLCli.exe') -I $imports --target windows-x64 @options
  if ($LASTEXITCODE -ne 0) { throw 'MiniLLCli compilation failed.' }
}
if ($App -in @('All', 'Gui')) {
  & $compiler (Join-Path $repo 'apps/MiniLLMGui.ml') (Join-Path $output 'MiniLLMGui.exe') -I $imports --target windows-x64 --subsystem windows @options
  if ($LASTEXITCODE -ne 0) { throw 'MiniLLMGui compilation failed.' }
}
