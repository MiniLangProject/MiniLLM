# Build and run the native MiniLang chat CLI.
[CmdletBinding()]
param(
  [string]$ModelPath = '',
  [string]$ProjectorPath = '',
  [string]$SettingsPath = '',
  [string]$CompilerRoot = '',
  [switch]$DemoTools,
  [ValidateSet('All', 'CPU', 'Vulkan', 'CUDA', 'OpenCL')]
  [string]$Backend = 'All',
  [string]$NvrtcBin = '',
  [switch]$CpuOnly,
  [ValidateSet('flux3', 'flux3-int8', 'sd35', 'sd35-int8', 'drama3')]
  [string]$Generate,
  [string]$Prompt,
  [string]$OutputPath,
  [switch]$ListGenerators,
  [switch]$CheckGenerators,
  [Parameter(ValueFromRemainingArguments = $true)]
  [string[]]$ChatOptions
)

$ErrorActionPreference = 'Stop'
$repo = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
$exampleJson = [IO.Path]::GetFullPath((Join-Path $repo 'examples/chat.json'))
$exampleXml = [IO.Path]::GetFullPath((Join-Path $repo 'examples/chat.xml'))
$usingExampleSettings = $SettingsPath -ne '' -and ([IO.Path]::GetFullPath($SettingsPath) -eq $exampleJson -or [IO.Path]::GetFullPath($SettingsPath) -eq $exampleXml)
if ($CheckGenerators) {
  $ChatOptions = @('--check-generators')
} elseif ($ListGenerators) {
  $ChatOptions = @('--list-generators')
} elseif ($Generate) {
  if (!$Prompt -or !$OutputPath) { throw 'Use -Generate with -Prompt and -OutputPath.' }
  $ChatOptions = @('--generate', $Generate, '--prompt', $Prompt, '--output', [IO.Path]::GetFullPath($OutputPath)) + $ChatOptions
}
$standaloneMode = $ChatOptions -and $ChatOptions[0] -in @('--generate', '--list-generators', '--check-generators', '--devices', '--list-models', '--help')
if ($standaloneMode -and ($ModelPath -or $ProjectorPath -or $SettingsPath -or $DemoTools)) {
  throw 'This command cannot be combined with a chat model, projector, chat settings or demo tools.'
}
if (!$standaloneMode -and $ModelPath -eq '' -and $SettingsPath -eq '') {
  & (Join-Path $PSScriptRoot 'setup.ps1') -DownloadTestModel
  $ModelPath = Join-Path $repo 'build/Qwen_Qwen3.5-2B-Q4_K_M.gguf'
} elseif ($ModelPath -eq '' -and $usingExampleSettings) {
  & (Join-Path $PSScriptRoot 'setup.ps1') -DownloadTestModel
}
& (Join-Path $PSScriptRoot 'build.ps1') -App Cli -CompilerRoot $CompilerRoot -Backend $Backend -NvrtcBin $NvrtcBin -CpuOnly:$CpuOnly
$outputFolder = 'build/windows-x64'
if ($CpuOnly) { $Backend = 'CPU' }
if ($Backend -ne 'All') { $outputFolder += "-$($Backend.ToLowerInvariant())" }
$executable = Join-Path $repo "$outputFolder/MiniLLCli.exe"
$arguments = @()
if ($SettingsPath -ne '') { $arguments += @('--settings', [IO.Path]::GetFullPath($SettingsPath)) }
if ($ModelPath -ne '') { $arguments += @('--model', [IO.Path]::GetFullPath($ModelPath)) }
if ($ProjectorPath -ne '') { $arguments += @('--projector', [IO.Path]::GetFullPath($ProjectorPath)) }
if ($DemoTools) { $arguments += '--demo-tools' }
if ($CpuOnly -and !$standaloneMode) { $arguments += '--cpu' }
if ($ChatOptions) { $arguments += $ChatOptions }
Push-Location $repo
try {
  & $executable @arguments
  if ($LASTEXITCODE -ne 0) { throw "MiniLLCli exited with code $LASTEXITCODE." }
} finally {
  Pop-Location
}
