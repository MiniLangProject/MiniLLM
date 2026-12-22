# Install the optional CPU runtime and multilingual 160 ms streaming model.
[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
$base = [IO.Path]::GetFullPath((Join-Path $env:APPDATA 'MiniLLM/Speech'))
$destination = Join-Path $base 'Nemotron'
$required = @('sherpa-onnx-c-api.dll', 'onnxruntime.dll', 'onnxruntime_providers_shared.dll', 'encoder.int8.onnx', 'decoder.int8.onnx', 'joiner.int8.onnx', 'tokens.txt')
$missing = @($required | Where-Object { !(Test-Path -LiteralPath (Join-Path $destination $_) -PathType Leaf) })
if ($missing.Count -eq 0) {
  Write-Host "Nemotron ist bereits eingerichtet. $destination"
  return
}

$assets = Import-Csv -LiteralPath (Join-Path $PSScriptRoot '../nemotron-assets.csv')
$runtime = ($assets | Where-Object Model -eq 'nemotron-runtime').File -replace '\.tar\.bz2$', ''
$model = ($assets | Where-Object Model -eq 'nemotron-model').File -replace '\.tar\.bz2$', ''
$stage = [IO.Path]::GetFullPath((Join-Path $base ('.nemotron-' + [guid]::NewGuid().ToString('N'))))
if ([IO.Path]::GetDirectoryName($stage) -ne $base) { throw 'Ungültiges temporäres Verzeichnis.' }
[IO.Directory]::CreateDirectory($stage) | Out-Null
try {
  foreach ($asset in $assets) {
    $archive = Join-Path $stage $asset.File
    & curl.exe -fL --retry 2 -o $archive $asset.Url
    if ($LASTEXITCODE -ne 0) { throw "Download fehlgeschlagen ($($asset.File))." }
    if ((Get-FileHash -LiteralPath $archive -Algorithm SHA256).Hash -ne $asset.Sha256) { throw "Prüfsumme stimmt nicht ($($asset.File))." }
    & tar.exe -xf $archive -C $stage
    if ($LASTEXITCODE -ne 0) { throw "Archiv konnte nicht entpackt werden ($($asset.File))." }
  }

  $payload = Join-Path $stage 'payload'
  [IO.Directory]::CreateDirectory($payload) | Out-Null
  foreach ($name in $required) {
    $source = Join-Path $stage $model
    if ($name.EndsWith('.dll')) { $source = Join-Path (Join-Path $stage $runtime) 'lib' }
    Copy-Item -LiteralPath (Join-Path $source $name) -Destination $payload
  }
  if ([IO.Directory]::Exists($destination)) {
    foreach ($name in $required) {
      Copy-Item -LiteralPath (Join-Path $payload $name) -Destination $destination -Force
    }
  } else {
    [IO.Directory]::Move($payload, $destination)
  }
  Write-Host "Nemotron ist eingerichtet. $destination"
} finally {
  if ([IO.Directory]::Exists($stage)) { [IO.Directory]::Delete($stage, $true) }
}
