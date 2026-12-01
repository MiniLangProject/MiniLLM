# Fetch the pinned llama.cpp source and optional small GGUF smoke-test model.
[CmdletBinding()]
param([switch]$DownloadTestModel, [switch]$DownloadProjector, [switch]$DownloadAudioTestModel)

$ErrorActionPreference = 'Stop'
$repo = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
$root = Join-Path $repo 'build'
$source = Join-Path $root 'deps/llama.cpp'
$archive = Join-Path $root 'llama-b12870-bin-win-vulkan-x64.zip'
$binaries = Join-Path $root 'llama-b12870-vulkan'
$model = Join-Path $root 'Qwen_Qwen3.5-2B-Q4_K_M.gguf'
$projector = Join-Path $root 'mmproj-Qwen_Qwen3.5-2B-bf16.gguf'
$audioModel = Join-Path $root 'Qwen3-ASR-0.6B-Q8_0.gguf'
$audioProjector = Join-Path $root 'mmproj-Qwen3-ASR-0.6B-Q8_0.gguf'
New-Item -ItemType Directory -Force -Path $root | Out-Null
New-Item -ItemType Directory -Force -Path (Join-Path $root 'deps') | Out-Null

if (-not (Test-Path -LiteralPath (Join-Path $source 'include/llama.h'))) {
  & git -c core.longpaths=true clone --depth 1 --branch b12870 'https://github.com/ggml-org/llama.cpp.git' $source
  if ($LASTEXITCODE -ne 0) { throw 'Could not clone llama.cpp b12870.' }
}
$revision = & git -C $source rev-parse --short=7 HEAD
if ($LASTEXITCODE -ne 0 -or $revision -ne 'c2d2fc6') { throw "Expected llama.cpp b12870 (c2d2fc6), found $revision." }

if (-not (Test-Path -LiteralPath $archive)) {
  & curl.exe -L --fail --retry 3 -o $archive 'https://github.com/ggml-org/llama.cpp/releases/download/b12870/llama-b12870-bin-win-vulkan-x64.zip'
  if ($LASTEXITCODE -ne 0) { throw 'Could not download llama.cpp Vulkan binaries.' }
}
$actual = (Get-FileHash -LiteralPath $archive -Algorithm SHA256).Hash
if ($actual -ne '7F24623BB33948E04CA9310343CB9DA4BC7C4A46E3993A58FF011D02FF201ED0') { throw 'llama.cpp Vulkan archive checksum mismatch.' }
if (-not (Test-Path -LiteralPath (Join-Path $binaries 'llama.dll'))) {
  Expand-Archive -LiteralPath $archive -DestinationPath $binaries -Force
}

if ($DownloadTestModel) {
  if (-not (Test-Path -LiteralPath $model)) {
    & curl.exe -L --fail --retry 3 --continue-at - -o $model 'https://huggingface.co/bartowski/Qwen_Qwen3.5-2B-GGUF/resolve/7d26695454df6de5fbcce2e58681e62dae06ce43/Qwen_Qwen3.5-2B-Q4_K_M.gguf?download=true'
    if ($LASTEXITCODE -ne 0) { throw 'Could not download the test GGUF model.' }
  }
  $actual = (Get-FileHash -LiteralPath $model -Algorithm SHA256).Hash
  if ($actual -ne '57A1085840F497D764A7FC5D346922DBDE961EFB54CC792EA81D694FD846A1D8') { throw 'Test GGUF checksum mismatch.' }
  Write-Host "Test model: $model"
}
if ($DownloadProjector) {
  if (-not (Test-Path -LiteralPath $projector)) {
    & curl.exe -L --fail --retry 3 --continue-at - -o $projector 'https://huggingface.co/bartowski/Qwen_Qwen3.5-2B-GGUF/resolve/7d26695454df6de5fbcce2e58681e62dae06ce43/mmproj-Qwen_Qwen3.5-2B-bf16.gguf?download=true'
    if ($LASTEXITCODE -ne 0) { throw 'Could not download the Qwen test projector.' }
  }
  $actual = (Get-FileHash -LiteralPath $projector -Algorithm SHA256).Hash
  if ($actual -ne '91EA86496A1C02D7CD32FBFA963E103D2A512FA29CA4A22DCA1A9C92C3FD30D8') { throw 'Qwen projector checksum mismatch.' }
  Write-Host "Test projector: $projector"
}
if ($DownloadAudioTestModel) {
  if (-not (Test-Path -LiteralPath $audioModel)) {
    & curl.exe -L --fail --retry 3 --continue-at - -o $audioModel 'https://huggingface.co/ggml-org/Qwen3-ASR-0.6B-GGUF/resolve/b98bf43/Qwen3-ASR-0.6B-Q8_0.gguf?download=true'
    if ($LASTEXITCODE -ne 0) { throw 'Could not download Qwen3 ASR test model.' }
  }
  if ((Get-FileHash -LiteralPath $audioModel -Algorithm SHA256).Hash -ne '05C9E10CECB37F6FC0CAC0E786195DBA82F12C15021F0B8A09473DBF3B6F090D') { throw 'Qwen3 ASR model checksum mismatch.' }
  if (-not (Test-Path -LiteralPath $audioProjector)) {
    & curl.exe -L --fail --retry 3 --continue-at - -o $audioProjector 'https://huggingface.co/ggml-org/Qwen3-ASR-0.6B-GGUF/resolve/b98bf43/mmproj-Qwen3-ASR-0.6B-Q8_0.gguf?download=true'
    if ($LASTEXITCODE -ne 0) { throw 'Could not download Qwen3 ASR projector.' }
  }
  if ((Get-FileHash -LiteralPath $audioProjector -Algorithm SHA256).Hash -ne '3B5E371A03E7D14BC1B5A66F38FF3C5EEC3A99B3F96DEB72B3814DA9ADAFB16D') { throw 'Qwen3 ASR projector checksum mismatch.' }
  Write-Host "Audio test model: $audioModel"
}
Write-Host "llama.cpp b12870 ready: $binaries"
