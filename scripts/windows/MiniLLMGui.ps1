# Build and launch the native Windows MiniLang LLM chat window.
[CmdletBinding()]
param(
  [string]$ModelPath = '',
  [string]$SettingsPath = '',
  [string]$CompilerRoot = '',
  [switch]$DownloadTestModel
)

$ErrorActionPreference = 'Stop'
$repo = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
if ($DownloadTestModel) {
  & (Join-Path $PSScriptRoot 'setup.ps1') -DownloadTestModel
  if ($ModelPath -eq '') { $ModelPath = Join-Path $repo 'build/Qwen_Qwen3.5-2B-Q4_K_M.gguf' }
} else {
  & (Join-Path $PSScriptRoot 'setup.ps1')
}
& (Join-Path $PSScriptRoot 'build.ps1')
. (Join-Path $PSScriptRoot 'compiler.ps1')
$compilerRoot = Resolve-MiniLangCompilerRoot -Path $CompilerRoot
$compiler = Join-Path $compilerRoot 'build/mlc_win64.exe'
$imports = Prepare-MiniLLMImports -RepositoryRoot $repo -CompilerRoot $compilerRoot
$executable = Join-Path $repo 'build/windows-x64/MiniLLMGui.exe'
& $compiler (Join-Path $repo 'apps/MiniLLMGui.ml') $executable -I $imports --target windows-x64 --subsystem windows
if ($LASTEXITCODE -ne 0) { throw 'MiniLLMGui compilation failed.' }
$launchArguments = @()
if ($SettingsPath -ne '') {
  $launchArguments += '"' + $ModelPath + '"'
  $launchArguments += '"' + [IO.Path]::GetFullPath($SettingsPath) + '"'
} elseif ($ModelPath -ne '') {
  $launchArguments += '"' + [IO.Path]::GetFullPath($ModelPath) + '"'
}
if ($launchArguments.Count -eq 0) {
  Start-Process -FilePath $executable -WorkingDirectory $repo
} else {
  Start-Process -FilePath $executable -WorkingDirectory $repo -ArgumentList $launchArguments
}
