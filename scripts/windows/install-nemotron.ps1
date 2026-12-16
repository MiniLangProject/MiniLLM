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

$runtime = 'sherpa-onnx-v1.13.8-win-x64-shared-MT-Release-no-tts-lib'
$model = 'sherpa-onnx-nemotron-3.5-asr-streaming-0.6b-160ms-int8-2026-06-11'
$releases = 'https://github.com/k2-fsa/sherpa-onnx/releases/download'
$stage = [IO.Path]::GetFullPath((Join-Path $base ('.nemotron-' + [guid]::NewGuid().ToString('N'))))
if ([IO.Path]::GetDirectoryName($stage) -ne $base) { throw 'Ungültiges temporäres Verzeichnis.' }
[IO.Directory]::CreateDirectory($stage) | Out-Null
try {
  $assets = @(
    @{Name = $runtime; Release = 'v1.13.8'; Hash = 'A1253E665C4F236119C443C8932A8ACFCA32A546C78C05962D483C9A0EAE21B7'},
    @{Name = $model; Release = 'asr-models'; Hash = 'A81909A1780D84CFF16D73C15E13E67D9D81D8839FAF14870D507D8499F7A61A'}
  )
  foreach ($asset in $assets) {
    $archive = Join-Path $stage ($asset.Name + '.tar.bz2')
    & curl.exe -fL --retry 2 -o $archive "$releases/$($asset.Release)/$($asset.Name).tar.bz2"
    if ($LASTEXITCODE -ne 0) { throw "Download fehlgeschlagen ($($asset.Name))." }
    if ((Get-FileHash -LiteralPath $archive -Algorithm SHA256).Hash -ne $asset.Hash) { throw "Prüfsumme stimmt nicht ($($asset.Name))." }
    & tar.exe -xf $archive -C $stage
    if ($LASTEXITCODE -ne 0) { throw "Archiv konnte nicht entpackt werden ($($asset.Name))." }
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
