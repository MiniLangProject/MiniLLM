# Build the shared runtime ABI and the model libraries for a Windows build.
param(
  [Parameter(Mandatory)][string]$Compiler,
  [Parameter(Mandatory)][string]$Imports,
  [Parameter(Mandatory)][string]$Output,
  [switch]$UseDefaultGc
)

$ErrorActionPreference = 'Stop'
$source = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../model-plugins'))
$destination = Join-Path $Output 'model-plugins'
[IO.Directory]::CreateDirectory($destination) | Out-Null
$options = @('--target', 'windows-x64', '--emit', 'library')
if (!$UseDefaultGc) { $options += '--gc-concurrent' }
$abi = Join-Path $Imports 'minillm_plugin_abi.dll'
& $Compiler (Join-Path $source 'abi/host.ml') $abi @options
if ($LASTEXITCODE -ne 0) { throw 'MiniLLM model plugin ABI build failed.' }

foreach ($plugin in Get-ChildItem -LiteralPath $source -Filter '*.ml' -File) {
  $image = Join-Path $destination "minillm-model-$($plugin.BaseName).dll"
  & $Compiler $plugin.FullName $image @options
  if ($LASTEXITCODE -ne 0) { throw "Model plugin build failed: $($plugin.BaseName)" }
}
