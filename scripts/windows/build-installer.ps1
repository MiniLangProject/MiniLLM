# Package the existing Windows Vulkan build with Inno Setup 6.
[CmdletBinding()]
param([string]$IsccPath = '')

$ErrorActionPreference = 'Stop'
$repo = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
$version = (Get-Content -LiteralPath (Join-Path $repo 'VERSION') -Raw).Trim()
if ($version -notmatch '^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$') {
  throw 'VERSION must contain MAJOR.MINOR.PATCH.'
}

$binaries = Join-Path $repo 'build/windows-x64'
$files = @('MiniLLMGui.exe', 'MiniLLCli.exe', 'minillm_plugin_abi.dll')
foreach ($source in Get-ChildItem -LiteralPath (Join-Path $repo 'model-plugins') -Filter '*.ml' -File) {
  $files += "model-plugins/minillm-model-$($source.BaseName).dll"
}
foreach ($name in $files) {
  if (!(Test-Path -LiteralPath (Join-Path $binaries $name) -PathType Leaf)) {
    throw "Missing $name. Run scripts/windows/build.ps1 -Backend Vulkan first."
  }
}

if (!$IsccPath) {
  $command = Get-Command ISCC.exe -CommandType Application -ErrorAction SilentlyContinue
  if ($command) { $IsccPath = $command.Source }
}
if (!$IsccPath) {
  $roots = @(Join-Path $env:LOCALAPPDATA 'Programs') + @(${env:ProgramFiles(x86)}, $env:ProgramFiles)
  $IsccPath = $roots | Where-Object { $_ } | ForEach-Object {
    Join-Path $_ 'Inno Setup 6/ISCC.exe'
  } | Where-Object { Test-Path -LiteralPath $_ -PathType Leaf } | Select-Object -First 1
}
if (!$IsccPath -or !(Test-Path -LiteralPath $IsccPath -PathType Leaf)) {
  throw 'Inno Setup 6 compiler not found. Install Inno Setup 6 or pass -IsccPath.'
}
$IsccPath = (Resolve-Path -LiteralPath $IsccPath).Path

$packages = Join-Path $repo 'build/packages'
[IO.Directory]::CreateDirectory($packages) | Out-Null
$definition = Join-Path $repo 'installer/MiniLLM.iss'
& $IsccPath "/DAppVersion=$version" "/DSourceDir=$binaries" "/DOutputDir=$packages" $definition
if ($LASTEXITCODE -ne 0) { throw "Inno Setup failed with exit code $LASTEXITCODE." }
