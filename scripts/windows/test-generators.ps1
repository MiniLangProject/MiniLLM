# Run the installed models in the desktop inference queue and reload the saved outputs.
[CmdletBinding()]
param(
  [ValidateSet('flux3', 'flux3-int8', 'sd35', 'sd35-int8', 'drama3', 'all')]
  [string]$Model = 'all',
  [switch]$Play
)
$ErrorActionPreference = 'Stop'
$repo = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
$gui = Join-Path $repo 'build/windows-x64/MiniLLMGui.exe'
$root = Join-Path $repo ('build/generation-test-' + [guid]::NewGuid().ToString('N'))
$previousAppData = $env:APPDATA
try {
  $models = if ($Model -eq 'all') { @('drama3', 'sd35', 'flux3') } else { $Model }
  foreach ($key in $models) {
    $env:APPDATA = [IO.Directory]::CreateDirectory((Join-Path $root $key)).FullName
    $log = Join-Path $env:APPDATA 'result.txt'
    $options = @('--smoke-generate', $key, ('"' + $log + '"'))
    if ($Play -and $key -eq 'drama3') { $options += '--play' }
    $process = Start-Process -FilePath $gui -WindowStyle Hidden -Wait -PassThru -ArgumentList $options
    if ($process.ExitCode -ne 0 -or !(Test-Path -LiteralPath $log)) {
      throw "$key failed to start. Check the build and run setup-generators.ps1 -Model $key."
    }
    $text = Get-Content -LiteralPath $log -Raw -Encoding UTF8
    $extension = if ($key -eq 'drama3') { 'wav' } else { 'png' }
    $files = @(Get-ChildItem -LiteralPath (Join-Path $env:APPDATA 'MiniLLM/Generated') -Filter "$key-*.$extension")
    if ($files.Count -ne 1 -or $files[0].Length -lt 1024 -or !$text.Contains($files[0].FullName) -or $text.Contains('Bildvorschau nicht verfügbar')) {
      throw "$key failed to generate or reload its output. $text"
    }
    if ($key -eq 'drama3') {
      $wav = [IO.File]::ReadAllBytes($files[0].FullName)
      $audible = 0
      for ($i = 44; $i + 1 -lt $wav.Length; $i += 32) {
        if ([Math]::Abs([int][BitConverter]::ToInt16($wav, $i)) -gt 256) { $audible++ }
      }
      if ($audible -lt 100 -or $wav.Length -gt (44100 * 2 * 15 + 44)) {
        throw 'Drama 3 produced silence or excessive audio for the short test prompt.'
      }
    }
    Write-Host "$key OK $($files[0].FullName)"
  }
} finally {
  $env:APPDATA = $previousAppData
}
