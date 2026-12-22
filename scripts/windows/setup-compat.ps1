# Install the pinned llama.cpp runtime used by the Windows model plugins.
[CmdletBinding()]
param([string]$Archive)

$ErrorActionPreference = 'Stop'
$version = 'b12870'
$filename = "llama-$version-bin-win-vulkan-x64.zip"
$expectedHash = '7f24623bb33948e04ca9310343cb9da4bc7c4a46e3993a58ff011d02ff201ed0'
$root = Join-Path $env:LOCALAPPDATA 'MiniLLM/compat'
$destination = Join-Path $root $version
if (Test-Path -LiteralPath (Join-Path $destination 'llama-server.exe')) {
  Write-Output "MiniLLM compatibility runtime ready in $destination"
  return
}
if (Test-Path -LiteralPath $destination) { throw "Partial installation at $destination. Move that directory before reinstalling." }
$stage = Join-Path $root ("setup-" + [guid]::NewGuid().ToString('N'))
[IO.Directory]::CreateDirectory($stage) | Out-Null
try {
  if (!$Archive) {
    $Archive = Join-Path $stage $filename
    & curl.exe --fail --location --proto '=https' --retry 3 --output $Archive "https://github.com/ggml-org/llama.cpp/releases/download/$version/$filename"
    if ($LASTEXITCODE -ne 0) { throw 'llama.cpp download failed.' }
  }
  if ((Get-FileHash -LiteralPath $Archive -Algorithm SHA256).Hash -ne $expectedHash) { throw 'llama.cpp archive hash mismatch.' }
  $files = Join-Path $stage 'runtime'
  Expand-Archive -LiteralPath $Archive -DestinationPath $files
  if (!(Test-Path -LiteralPath (Join-Path $files 'llama-server.exe'))) { throw 'llama-server.exe is missing from the archive.' }
  [IO.Directory]::Move($files, $destination)
  Write-Output "MiniLLM compatibility runtime ready in $destination"
} finally {
  $resolvedStage = [IO.Path]::GetFullPath($stage)
  $resolvedRoot = [IO.Path]::GetFullPath($root).TrimEnd('\', '/') + [IO.Path]::DirectorySeparatorChar
  if (!$resolvedStage.StartsWith($resolvedRoot, [StringComparison]::OrdinalIgnoreCase)) { throw 'Setup staging location is outside MiniLLM.' }
  Remove-Item -LiteralPath $resolvedStage -Recurse -Force
}
