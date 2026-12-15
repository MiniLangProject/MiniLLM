# Package the Windows GUI and CLI. GGUF weights are separate.
[CmdletBinding()]
param()
$ErrorActionPreference = 'Stop'
$repo = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
$root = Join-Path $repo 'build'
$bin = Join-Path $root 'windows-x64'
if (-not (Test-Path -LiteralPath (Join-Path $bin 'MiniLLCli.exe')) -or
    -not (Test-Path -LiteralPath (Join-Path $bin 'MiniLLMGui.exe'))) {
  throw 'Build MiniLLCli and MiniLLMGui with scripts/windows/build.ps1 before packaging.'
}
$packages = Join-Path $root 'packages'
New-Item -ItemType Directory -Force -Path $packages | Out-Null
$stage = Join-Path $packages ('.windows-x64.' + [guid]::NewGuid().ToString('N'))
$target = Join-Path $stage 'MiniLLM-windows-x64'
New-Item -ItemType Directory -Force -Path $target | Out-Null
try {
  Copy-Item -LiteralPath (Join-Path $bin 'MiniLLCli.exe') -Destination $target
  Copy-Item -LiteralPath (Join-Path $bin 'MiniLLMGui.exe') -Destination $target
  Copy-Item -LiteralPath (Join-Path $repo 'LICENSE') -Destination (Join-Path $target 'MINILLM_LICENSE')
  New-Item -ItemType Directory -Force -Path (Join-Path $target 'scripts/windows') | Out-Null
  Copy-Item -LiteralPath (Join-Path $repo 'scripts/generators.csv') -Destination (Join-Path $target 'scripts')
  Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'setup-generators.ps1') -Destination (Join-Path $target 'scripts/windows')
  @'
Place a GGUF model outside this package, then run the desktop chat:
  .\MiniLLMGui.exe C:\path\to\model.gguf
Or start MiniLLMGui.exe without a model and use the Downloads tab to fetch a
public GGUF directly from Hugging Face.
Downloaded models: %APPDATA%\MiniLLM\Models
Saved app settings: %APPDATA%\MiniLLM\settings.json
Install the Vulkan driver for your GPU before starting either application.
For terminal chat, run:
  .\MiniLLCli.exe --model C:\path\to\model.gguf
For image or audio input in the GUI, select a matching projector before loading the model.
In the CLI, also pass --projector C:\path\to\mmproj.gguf.
This GPU build also requires the system OpenCL loader.
Local image and speech generation uses the GPU OpenCL driver and optional model files.
Run .\scripts\windows\setup-generators.ps1 -Model flux3 (or sd35, drama3, all).
Choose a generator in a new chat or run .\MiniLLCli.exe --help for CLI options.
Model weights are distributed separately under their own licenses.
See MINILLM_LICENSE.
'@ | Set-Content -LiteralPath (Join-Path $target 'README.txt') -Encoding ascii
  $archive = Join-Path $packages 'MiniLLM-windows-x64.zip'
  Compress-Archive -LiteralPath $target -DestinationPath $archive -Force
  Write-Host "Wrote: $archive"
} finally {
  $resolvedStage = [IO.Path]::GetFullPath($stage)
  $resolvedPackages = [IO.Path]::GetFullPath($packages).TrimEnd('\', '/') + [IO.Path]::DirectorySeparatorChar
  if (-not $resolvedStage.StartsWith($resolvedPackages, [StringComparison]::OrdinalIgnoreCase)) {
    throw 'Refusing to remove staging outside the package directory.'
  }
  Remove-Item -LiteralPath $resolvedStage -Recurse -Force
}
