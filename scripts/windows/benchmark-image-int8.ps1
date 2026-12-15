# SPDX-License-Identifier: Apache-2.0
# Compare single requests with four consecutive seeds at 1024 x 1024.
[CmdletBinding()]
param(
  [string]$Cli = '',
  [string]$OutputDirectory = '',
  [ValidateRange(1, 10)][int]$Rounds = 3,
  [ValidateSet('flux3', 'sd35')][string]$Model = 'flux3',
  [ValidateRange(1, 100)][int]$Steps
)
$ErrorActionPreference = 'Stop'
if (!$PSBoundParameters.ContainsKey('Steps')) {
  $Steps = if ($Model -eq 'sd35') { 30 } else { 16 }
}
$repo = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
if (!$Cli) { $Cli = Join-Path $repo 'build/windows-x64/MiniLLCli.exe' }
$Cli = (Resolve-Path -LiteralPath $Cli).Path
if (!$OutputDirectory) {
  $OutputDirectory = Join-Path $repo ('build/' + $Model + '-benchmark-' + (Get-Date -Format 'yyyyMMdd-HHmmss-fff'))
}
if (Test-Path -LiteralPath $OutputDirectory) { throw "Use a fresh output directory: $OutputDirectory" }
$folder = [IO.Directory]::CreateDirectory($OutputDirectory).FullName
$text = 'A red and white lighthouse on a rocky coast at sunset, sky reflected in the water, oil painting'
$csv = Join-Path $folder 'runs.csv'
& $Cli --check-generators | Set-Content (Join-Path $folder 'hardware.txt')
if ($LASTEXITCODE) { throw 'Device check failed.' }
(Get-FileHash -LiteralPath $Cli).Hash | Add-Content (Join-Path $folder 'hardware.txt')
Write-Host "Results in $folder"

function Invoke-ImageTrial([string]$Key, [int]$Round, [int]$Count) {
  $stem = "$Key-r$Round-c$Count"
  $output = Join-Path $folder "$stem.png"
  $timer = [Diagnostics.Stopwatch]::StartNew()
  $lines = & $Cli --generate $Key --width 1024 --height 1024 --steps $Steps --seed 42 --prompt $text --output $output --count $Count
  $timer.Stop()
  $lines | Add-Content (Join-Path $folder 'generation.log')
  if ($LASTEXITCODE) { throw "Failed to generate $stem. $lines" }
  $times = @($lines | ForEach-Object { if ($_ -match '\((\d+) ms\)$') { [int]$Matches[1] / 1000 } })
  if ($Count -eq 1) { $times = @($timer.Elapsed.TotalSeconds) }
  if ($times.Count -ne $Count) { throw "Missing timings for $stem" }
  for ($i = 0; $i -lt $Count; $i++) {
    $file = if ($i -eq 0) { "$stem.png" } else { "$stem-$($i + 1).png" }
    $mode = if ($Count -eq 1) { 'Single' } elseif ($i -eq 0) { 'SeriesStart' } else { 'SeriesNext' }
    $path = Join-Path $folder $file
    $bytes = [IO.File]::ReadAllBytes($path)
    foreach ($offset in 16, 20) {
      if ([Net.IPAddress]::NetworkToHostOrder([BitConverter]::ToInt32($bytes, $offset)) -ne 1024) { throw "Wrong image dimensions in $file" }
    }
    [pscustomobject]@{
      Model=$Key; Steps=$Steps; Mode=$mode; Round=$Round; Seed=42+$i
      Seconds=$times[$i].ToString('F4', [Globalization.CultureInfo]::InvariantCulture)
      SHA256=(Get-FileHash -LiteralPath $path).Hash; File=$file
    } | Export-Csv -LiteralPath $csv -Encoding UTF8 -Append
  }
  Write-Host "$stem $times"
}

for ($r = 1; $r -le $Rounds; $r++) {
  Invoke-ImageTrial ($Model + '-int8') $r 1
  if ($r -eq 2 -or $Rounds -eq 1) { Invoke-ImageTrial $Model 1 4 }
  Invoke-ImageTrial ($Model + '-int8') $r 4
}
$rows = Import-Csv -LiteralPath $csv
foreach ($group in ($rows | Group-Object Model, Seed)) {
  if (@($group.Group.SHA256 | Sort-Object -Unique).Count -ne 1) { throw "Different images for $($group.Name)" }
}
foreach ($group in ($rows | Group-Object Model, Mode)) {
  $values = @($group.Group | ForEach-Object { [double]::Parse($_.Seconds, [Globalization.CultureInfo]::InvariantCulture) } | Sort-Object)
  $mid = [int][Math]::Floor($values.Count / 2)
  $median = ($values[$mid] + $values[$values.Count - 1 - $mid]) / 2
  Write-Host "$($group.Name) median $median s"
}
