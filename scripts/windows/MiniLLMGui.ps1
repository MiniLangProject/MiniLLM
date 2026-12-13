# Build and launch the native Windows MiniLang LLM chat window.
[CmdletBinding()]
param(
  [string]$ModelPath = '',
  [string]$SettingsPath = '',
  [string]$CompilerRoot = '',
  [switch]$DownloadTestModel,
  [switch]$CpuOnly
)

$ErrorActionPreference = 'Stop'
$repo = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
if ($DownloadTestModel) {
  & (Join-Path $PSScriptRoot 'setup.ps1') -DownloadTestModel
  if ($ModelPath -eq '') { $ModelPath = Join-Path $repo 'build/Qwen_Qwen3.5-2B-Q4_K_M.gguf' }
}
& (Join-Path $PSScriptRoot 'build.ps1') -App Gui -CompilerRoot $CompilerRoot -CpuOnly:$CpuOnly
$outputFolder = 'build/windows-x64'
if ($CpuOnly) { $outputFolder = 'build/windows-x64-cpu' }
$executable = Join-Path $repo "$outputFolder/MiniLLMGui.exe"
$launchArguments = @()
if ($SettingsPath -ne '') {
  $launchArguments += '"' + $ModelPath + '"'
  $launchArguments += '"' + [IO.Path]::GetFullPath($SettingsPath) + '"'
} elseif ($ModelPath -ne '') {
  $launchArguments += '"' + [IO.Path]::GetFullPath($ModelPath) + '"'
}
if ($launchArguments.Count -eq 0) {
  Start-Process -FilePath $executable -WorkingDirectory $repo -WindowStyle Normal
} else {
  Start-Process -FilePath $executable -WorkingDirectory $repo -ArgumentList $launchArguments -WindowStyle Normal
}
