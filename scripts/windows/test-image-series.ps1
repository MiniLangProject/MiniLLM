# SPDX-License-Identifier: Apache-2.0
# Compare a variant with an independent, same-seed request. Requires the local image models.
[CmdletBinding()]
param(
  [ValidateSet('flux3', 'flux3-int8', 'sd35', 'sd35-int8', 'all')]
  [string]$Model = 'all'
)
$ErrorActionPreference = 'Stop'
$repo = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
$cli = Join-Path $repo 'build/windows-x64/MiniLLCli.exe'
& $cli --check-generators
if ($LASTEXITCODE) { throw 'OpenCL device check failed.' }
$root = [IO.Directory]::CreateDirectory((Join-Path $repo ('build/image-series-' + [guid]::NewGuid().ToString('N')))).FullName
$models = if ($Model -eq 'all') { @('flux3', 'sd35') } else { $Model }
foreach ($key in $models) {
  $first = Join-Path $root "$key.png"
  $next = Join-Path $root "$key-2.png"
  $single = Join-Path $root "$key-single.png"
  # Non-square image, incomplete attention and convolution tiles.
  $options = @('--generate', $key, '--prompt', 'A red lighthouse on a rocky coast', '--steps', 4, '--width', 336, '--height', 272)
  & $cli @options --output $first --seed 41 --count 2
  if ($LASTEXITCODE) { throw "$key series failed." }
  & $cli @options --output $single --seed 42
  if ($LASTEXITCODE) { throw "$key standalone request failed." }
  $hash = (Get-FileHash -LiteralPath $next).Hash
  if ($hash -ne (Get-FileHash -LiteralPath $single).Hash) { throw "$key series diverged from standalone generation." }
  if ($hash -eq (Get-FileHash -LiteralPath $first).Hash) { throw "$key reused the image for a different seed." }
  Write-Host "$key series OK"
}
