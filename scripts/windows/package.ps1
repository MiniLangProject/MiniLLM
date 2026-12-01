# Package the Windows GUI, CLI and native DLLs. GGUF weights are separate.
[CmdletBinding()]
param(
  [string]$LlamaSource = "$PSScriptRoot/../../build/deps/llama.cpp",
  [string]$LlamaBinaries = "$PSScriptRoot/../../build/llama-b12870-vulkan"
)
$ErrorActionPreference = 'Stop'
$repo = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
$root = Join-Path $repo 'build'
$bin = Join-Path $root 'windows-x64'
$license = Join-Path ([IO.Path]::GetFullPath($LlamaSource)) 'LICENSE'
if (-not (Test-Path -LiteralPath (Join-Path $bin 'MiniLLCli.exe')) -or
    -not (Test-Path -LiteralPath (Join-Path $bin 'MiniLLMGui.exe')) -or
    -not (Test-Path -LiteralPath (Join-Path $bin 'minilang_llm.dll')) -or
    -not (Test-Path -LiteralPath $license)) {
  throw 'Build the Windows bridge, MiniLLCli and MiniLLMGui before packaging.'
}
$packages = Join-Path $root 'packages'
New-Item -ItemType Directory -Force -Path $packages | Out-Null
$stage = Join-Path $packages ('.windows-x64.' + [guid]::NewGuid().ToString('N'))
$target = Join-Path $stage 'MiniLLM-windows-x64'
New-Item -ItemType Directory -Force -Path $target | Out-Null
try {
  Copy-Item -LiteralPath (Join-Path $bin 'MiniLLCli.exe') -Destination $target
  Copy-Item -LiteralPath (Join-Path $bin 'MiniLLMGui.exe') -Destination $target
  foreach ($name in @('minilang_llm.dll', 'llama.dll', 'mtmd.dll', 'ggml.dll',
                     'ggml-base.dll', 'ggml-vulkan.dll', 'libomp.dll')) {
    $path = Join-Path $bin $name
    if (Test-Path -LiteralPath $path) { Copy-Item -LiteralPath $path -Destination $target }
  }
  Get-ChildItem -LiteralPath $bin -Filter 'ggml-cpu-*.dll' -File | Copy-Item -Destination $target
  Copy-Item -LiteralPath $license -Destination (Join-Path $target 'LLAMA_CPP_LICENSE')
  $openMpLicense = Join-Path ([IO.Path]::GetFullPath($LlamaBinaries)) 'LICENSE-LLVM-OpenMP'
  if (-not (Test-Path -LiteralPath $openMpLicense)) { throw 'Missing LLVM OpenMP license in the upstream binary archive.' }
  Copy-Item -LiteralPath $openMpLicense -Destination $target
  Copy-Item -LiteralPath (Join-Path $repo 'LICENSE') -Destination (Join-Path $target 'MINILLM_LICENSE')
  @'
Place a GGUF model outside this package, then run the desktop chat:
  .\MiniLLMGui.exe C:\path\to\model.gguf
Or start MiniLLMGui.exe without a model and use the Downloads tab to fetch a
public GGUF directly from Hugging Face.
Downloaded models: %APPDATA%\MiniLLM\Models
Saved app settings: %APPDATA%\MiniLLM\settings.json
For terminal chat, run:
  .\MiniLLCli.exe --model C:\path\to\model.gguf
For image or audio input in the GUI, select a matching projector before loading the model.
In the CLI, also pass --projector C:\path\to\mmproj.gguf.
Model weights are distributed separately under their own licenses.
See MINILLM_LICENSE, LLAMA_CPP_LICENSE and LICENSE-LLVM-OpenMP.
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
