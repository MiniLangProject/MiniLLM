# Install the multilingual 160 ms streaming model and the desktop CPU runtime.
[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
$base = [IO.Path]::GetFullPath((Join-Path $env:APPDATA 'MiniLLM/Speech'))
$destination = Join-Path $base 'Nemotron'
$weights = @('encoder.int8.onnx', 'decoder.int8.onnx', 'joiner.int8.onnx', 'tokens.txt')
$libraries = @('sherpa-onnx-c-api.dll', 'onnxruntime.dll', 'onnxruntime_providers_shared.dll')
$required = $weights + $libraries
$missing = @($required | Where-Object { !(Test-Path -LiteralPath (Join-Path $destination $_) -PathType Leaf) })
if ($missing.Count -eq 0) {
  Write-Host "Nemotron ist bereits eingerichtet. $destination"
  return
}

$asset = Import-Csv -LiteralPath (Join-Path $PSScriptRoot '../nemotron-assets.csv') | Where-Object Model -eq 'nemotron-model'
$runtime = 'sherpa-onnx-v1.13.8-win-x64-shared-MT-Release-no-tts-lib'
$downloads = @(
  @{ File = $asset.File; Url = $asset.Url; Sha256 = $asset.Sha256; Folder = ($asset.File -replace '\.tar\.bz2$', ''); Files = $weights },
  @{
    File = "$runtime.tar.bz2"
    Url = "https://github.com/k2-fsa/sherpa-onnx/releases/download/v1.13.8/$runtime.tar.bz2"
    Sha256 = 'A1253E665C4F236119C443C8932A8ACFCA32A546C78C05962D483C9A0EAE21B7'
    Folder = "$runtime/lib"
    Files = $libraries
  }
)
$stage = [IO.Path]::GetFullPath((Join-Path $base ('.nemotron-' + [guid]::NewGuid().ToString('N'))))
if ([IO.Path]::GetDirectoryName($stage) -ne $base) { throw 'Ungültiges temporäres Verzeichnis.' }
[IO.Directory]::CreateDirectory($stage) | Out-Null
try {
  $payload = Join-Path $stage 'payload'
  [IO.Directory]::CreateDirectory($payload) | Out-Null
  foreach ($download in $downloads) {
    $files = @($download.Files | Where-Object { $_ -in $missing })
    if ($files.Count -eq 0) { continue }
    $archive = Join-Path $stage $download.File
    & curl.exe -fL --retry 2 -o $archive $download.Url
    if ($LASTEXITCODE -ne 0) { throw "Download fehlgeschlagen ($($download.File))." }
    if ((Get-FileHash -LiteralPath $archive -Algorithm SHA256).Hash -ne $download.Sha256) { throw "Prüfsumme stimmt nicht ($($download.File))." }
    & tar.exe -xf $archive -C $stage
    if ($LASTEXITCODE -ne 0) { throw "Archiv konnte nicht entpackt werden ($($download.File))." }
    $source = Join-Path $stage $download.Folder
    foreach ($name in $files) {
      Copy-Item -LiteralPath (Join-Path $source $name) -Destination $payload
    }
  }
  if ([IO.Directory]::Exists($destination)) {
    foreach ($name in $missing) {
      Copy-Item -LiteralPath (Join-Path $payload $name) -Destination $destination -Force
    }
  } else {
    [IO.Directory]::Move($payload, $destination)
  }
  Write-Host "Nemotron ist eingerichtet. $destination"
} finally {
  if ([IO.Directory]::Exists($stage)) { [IO.Directory]::Delete($stage, $true) }
}
