# Package the Windows GUI and CLI. GGUF weights are separate.
[CmdletBinding()]
param([string]$GuiPath = '')
$ErrorActionPreference = 'Stop'
$repo = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
$root = Join-Path $repo 'build'
$bin = Join-Path $root 'windows-x64'
if (-not $GuiPath) { $GuiPath = Join-Path $bin 'MiniLLMGui.exe' }
if (-not (Test-Path -LiteralPath (Join-Path $bin 'MiniLLCli.exe')) -or
    -not (Test-Path -LiteralPath $GuiPath)) {
  throw 'Build MiniLLCli and MiniLLMGui with scripts/windows/build.ps1 before packaging.'
}
$packages = Join-Path $root 'packages'
New-Item -ItemType Directory -Force -Path $packages | Out-Null
$stage = Join-Path $packages ('.windows-x64.' + [guid]::NewGuid().ToString('N'))
$target = Join-Path $stage 'MiniLLM-windows-x64'
New-Item -ItemType Directory -Force -Path $target | Out-Null
try {
  Copy-Item -LiteralPath (Join-Path $bin 'MiniLLCli.exe') -Destination $target
  $cpuKernels = Join-Path $bin 'MiniLLMCpu.dll'
  if (Test-Path -LiteralPath $cpuKernels) { Copy-Item -LiteralPath $cpuKernels -Destination $target }
  Copy-Item -LiteralPath $GuiPath -Destination (Join-Path $target 'MiniLLMGui.exe')
  Copy-Item -LiteralPath (Join-Path $bin 'minillm_plugin_abi.dll') -Destination $target
  Copy-Item -LiteralPath (Join-Path $bin 'MiniLLMDrivers.dll') -Destination $target
  Copy-Item -LiteralPath (Join-Path $bin 'VERSION') -Destination $target
  $pluginTarget = Join-Path $target 'model-plugins'
  [IO.Directory]::CreateDirectory($pluginTarget) | Out-Null
  foreach ($source in Get-ChildItem -LiteralPath (Join-Path $repo 'model-plugins') -Filter '*.ml' -File) {
    $image = Join-Path $bin "model-plugins/minillm-model-$($source.BaseName).dll"
    Copy-Item -LiteralPath $image -Destination $pluginTarget
  }
  Copy-Item -LiteralPath (Join-Path $repo 'LICENSE') -Destination (Join-Path $target 'MINILLM_LICENSE')
  New-Item -ItemType Directory -Force -Path (Join-Path $target 'scripts/windows') | Out-Null
  Copy-Item -LiteralPath (Join-Path $repo 'scripts/generators.csv') -Destination (Join-Path $target 'scripts')
  Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'setup-generators.ps1') -Destination (Join-Path $target 'scripts/windows')
  Copy-Item -LiteralPath (Join-Path $repo 'scripts/nemotron-assets.csv') -Destination (Join-Path $target 'scripts')
  Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'install-nemotron.ps1') -Destination (Join-Path $target 'scripts/windows')
  @'
Place a GGUF model outside this package, then run the desktop chat:
  .\MiniLLMGui.exe C:\path\to\model.gguf
Or start MiniLLMGui.exe without a model and use the Downloads tab to fetch a
public GGUF directly from Hugging Face.
Downloaded models: %APPDATA%\MiniLLM\Models
Saved app settings: %APPDATA%\MiniLLM\settings.json
Install a compatible GPU driver to use Vulkan, CUDA or OpenCL.
For terminal chat, run:
  .\MiniLLCli.exe --model C:\path\to\model.gguf
For image or audio input in the GUI, select a matching projector before loading the model.
In the CLI, also pass --projector C:\path\to\mmproj.gguf.
Run .\MiniLLCli.exe --devices to list the available devices.
Local image and speech generation uses the GPU OpenCL driver and optional model files.
Before downloading models, open PowerShell in this directory and run
  .\MiniLLCli.exe --check-generators
The probe checks the OpenCL compiler and a small matrix product. A full model
needs more memory. Shared memory on an integrated GPU includes system RAM.
To select another OpenCL GPU, set $env:MINILLM_GPU_DEVICE='1' (indices start at 0).
Copy your existing generators folder next to MiniLLCli.exe, set
$env:MINILLM_GENERATORS to its full path or download the models below.
Open Settings > Model catalog > Setup or run
  .\MiniLLCli.exe --setup-generator flux3
Replace flux3 with sd35 or drama3 to install another generator. For FLUX INT8
on NVIDIA GPUs with compute capability 8.0 or later, run
  .\MiniLLCli.exe --setup-generator flux3-int8
This optional variant shares the text encoder and VAE with flux3. Select
FLUX 3 Image Klein INT8 in the desktop app or use --generate flux3-int8.
Stable Diffusion 3.5 Medium INT8 uses the same files as sd35. On a compatible
NVIDIA GPU, choose SD 3.5 Medium INT8 in a new chat or use --generate sd35-int8.
Check installed files with .\MiniLLCli.exe --list-generators
For two image variants with consecutive seeds, run
  .\MiniLLCli.exe --generate flux3 --prompt "A red fox" --seed 23 --count 2 --output fox.png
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
