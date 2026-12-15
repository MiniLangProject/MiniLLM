# Download optional local model weights. No admin rights needed.
[CmdletBinding()]
param(
  [Parameter(Mandatory)]
  [ValidateSet('flux3', 'sd35', 'drama3', 'all')]
  [string]$Model,
  [string]$Root = $env:MINILLM_GENERATORS
)
$ErrorActionPreference = 'Stop'
if (!$Root) {
  $base = Join-Path $PSScriptRoot '../..'
  if (!(Test-Path -LiteralPath (Join-Path $base 'MiniLLCli.exe'))) { $base = Join-Path $base 'build' }
  $Root = Join-Path $base 'generators'
}
$Root = [IO.Path]::GetFullPath($Root)
$manifest = Import-Csv -LiteralPath (Join-Path $PSScriptRoot '../generators.csv')

function Get-GeneratorAsset([string]$Url, [string]$Destination, [string]$Sha256) {
  if (Test-Path -LiteralPath $Destination) {
    if ((Get-FileHash -LiteralPath $Destination -Algorithm SHA256).Hash -ne $Sha256) {
      throw "Unexpected SHA-256, leaving existing file unchanged: $Destination"
    }
    return
  }
  $part = "$Destination.part"
  Write-Host "Downloading $Url"
  & curl.exe --fail --location --proto '=https' --retry 4 --continue-at - --output $part $Url
  if ($LASTEXITCODE -ne 0) { throw "Download failed. Run setup again to resume: $part" }
  if ((Get-FileHash -LiteralPath $part -Algorithm SHA256).Hash -ne $Sha256) {
    Remove-Item -LiteralPath $part
    throw "SHA-256 mismatch: $Url"
  }
  Move-Item -LiteralPath $part -Destination $Destination
}

[IO.Directory]::CreateDirectory($Root) | Out-Null
foreach ($key in 'flux3', 'sd35', 'drama3') {
  if ($Model -notin @('all', $key)) { continue }
  foreach ($asset in $manifest | Where-Object Model -eq $key) {
    Get-GeneratorAsset $asset.Url (Join-Path $Root $asset.File) $asset.Sha256
  }
  Write-Host "$key ready in $Root"
}
