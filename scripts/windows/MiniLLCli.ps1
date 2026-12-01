# Build and run the native MiniLang chat CLI.
[CmdletBinding()]
param(
  [string]$ModelPath = '',
  [string]$ProjectorPath = '',
  [string]$SettingsPath = '',
  [string]$CompilerRoot = '',
  [switch]$DemoTools,
  [Parameter(ValueFromRemainingArguments = $true)]
  [string[]]$ChatOptions
)

$ErrorActionPreference = 'Stop'
$repo = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
$exampleJson = [IO.Path]::GetFullPath((Join-Path $repo 'examples/chat.json'))
$exampleXml = [IO.Path]::GetFullPath((Join-Path $repo 'examples/chat.xml'))
$usingExampleSettings = $SettingsPath -ne '' -and ([IO.Path]::GetFullPath($SettingsPath) -eq $exampleJson -or [IO.Path]::GetFullPath($SettingsPath) -eq $exampleXml)
if ($ModelPath -eq '' -and $SettingsPath -eq '') {
  & (Join-Path $PSScriptRoot 'setup.ps1') -DownloadTestModel
  $ModelPath = Join-Path $repo 'build/Qwen_Qwen3.5-2B-Q4_K_M.gguf'
} elseif ($ModelPath -eq '' -and $usingExampleSettings) {
  & (Join-Path $PSScriptRoot 'setup.ps1') -DownloadTestModel
} else {
  & (Join-Path $PSScriptRoot 'setup.ps1')
}
& (Join-Path $PSScriptRoot 'build.ps1')
. (Join-Path $PSScriptRoot 'compiler.ps1')
$compilerRoot = Resolve-MiniLangCompilerRoot -Path $CompilerRoot
$compiler = Join-Path $compilerRoot 'build/mlc_win64.exe'
$imports = Prepare-MiniLLMImports -RepositoryRoot $repo -CompilerRoot $compilerRoot
$executable = Join-Path $repo 'build/windows-x64/MiniLLCli.exe'
& $compiler (Join-Path $repo 'apps/MiniLLCli.ml') $executable -I $imports --target windows-x64
if ($LASTEXITCODE -ne 0) { throw 'MiniLang chat CLI compilation failed.' }
$arguments = @()
if ($SettingsPath -ne '') { $arguments += @('--settings', [IO.Path]::GetFullPath($SettingsPath)) }
if ($ModelPath -ne '') { $arguments += @('--model', [IO.Path]::GetFullPath($ModelPath)) }
if ($ProjectorPath -ne '') { $arguments += @('--projector', [IO.Path]::GetFullPath($ProjectorPath)) }
if ($DemoTools) { $arguments += '--demo-tools' }
if ($ChatOptions) { $arguments += $ChatOptions }
Push-Location $repo
try {
  & $executable @arguments
  if ($LASTEXITCODE -ne 0) { throw "MiniLang chat exited with code $LASTEXITCODE." }
} finally {
  Pop-Location
}
