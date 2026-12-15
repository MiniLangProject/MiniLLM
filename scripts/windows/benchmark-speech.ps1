# SPDX-License-Identifier: Apache-2.0
# Compare independent CLI runs and a shared session with changing text and seeds.
[CmdletBinding()]
param([string]$CompilerRoot = '', [string]$OutputDirectory = '', [switch]$Stream)
$ErrorActionPreference = 'Stop'
$repo = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
. (Join-Path $PSScriptRoot 'compiler.ps1')
$compilerRoot = Resolve-MiniLangCompilerRoot -Path $CompilerRoot
$compiler = Join-Path $compilerRoot 'build/mlc_win64.exe'
$cli = Join-Path $repo 'build/windows-x64/MiniLLCli.exe'
if (!(Test-Path -LiteralPath $cli)) { throw 'Build MiniLLCli with scripts/windows/build.ps1 first.' }
if (!$OutputDirectory) { $OutputDirectory = Join-Path $repo ('build/speech-' + [guid]::NewGuid().ToString('N')) }
$folder = [IO.Directory]::CreateDirectory($OutputDirectory).FullName
$imports = Prepare-MiniLLMImports -RepositoryRoot $repo -CompilerRoot $compilerRoot
$test = if ($Stream) { 'llm_speech_playback' } else { 'llm_speech_series' }
$exe = Join-Path $repo "build/windows-x64/$test.exe"
& $compiler (Join-Path $repo "tests/$test.ml") $exe -I $imports --target windows-x64 --gc-concurrent --gc-limit 256m --heap-reserve 24g -DMLLM_MINILANG_VULKAN=1
if ($LASTEXITCODE) { throw 'Speech series build failed.' }

$reference = @{}
foreach ($row in (Import-Csv -LiteralPath (Join-Path $repo 'benchmarks/rtx-5080-optimized-runs.csv'))) {
  if ($row.Model -eq 'drama3') { $reference[$row.Case] = $row }
}
function Measure-SpeechOutput($case, $path, $round, $position, $seconds) {
  $mode = if ($round -eq 0) { 'Standalone' } elseif ($position -eq 1) { 'First' } else { 'Next' }
  $wav = [IO.File]::ReadAllBytes($path)
  if ($wav.Length -le 44 -or [BitConverter]::ToInt32($wav, 24) -ne 44100 -or
      [BitConverter]::ToInt32($wav, 28) -ne 88200 -or [BitConverter]::ToInt32($wav, 40) -ne $wav.Length - 44) {
    throw "Invalid Drama 3 PCM output in $path"
  }
  $duration = ($wav.Length - 44) / 88200.0
  $hash = (Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash
  $culture = [Globalization.CultureInfo]::InvariantCulture
  $rtf = [math]::Round($seconds / $duration, 4)
  Write-Host "$mode $case $seconds s, RTF $rtf"
  [pscustomobject]@{
    Round = $round; Position = $position; Mode = $mode; Case = $case; Seed = $reference[$case].Seed
    Seconds = $seconds.ToString($culture); AudioSeconds = $duration.ToString($culture)
    RTF = $rtf.ToString($culture); SHA256 = $hash
    MatchesReference = $hash -eq $reference[$case].SHA256
  }
}

$cases = @('long', 'sentence', 'short')
$results = foreach ($case in $cases) {
  $path = Join-Path $folder "single-$case.wav"
  $item = $reference[$case]
  $timer = [Diagnostics.Stopwatch]::StartNew()
  $log = & $cli --generate drama3 --prompt $item.Prompt --seed $item.Seed --output $path
  $timer.Stop()
  if ($LASTEXITCODE) { throw "Standalone synthesis failed. $log" }
  Measure-SpeechOutput $case $path 0 1 ([math]::Round($timer.Elapsed.TotalSeconds, 4))
}
# Rotate which text loads the model. Each text is then measured three times warm.
for ($round = 1; $round -le 3; $round++) {
  $order = $cases + $cases[0]
  $options = @()
  for ($i = 0; $i -lt $order.Length; $i++) {
    $item = $reference[$order[$i]]
    $options += @($item.Prompt, (Join-Path $folder "session-$round-$i.wav"), $item.Seed)
  }
  $log = & $exe @options
  if ($LASTEXITCODE) { throw "Speech series failed. $log" }
  $times = @($log | ForEach-Object { if ($_ -match '^Saved .+ \((\d+) ms\)$') { [int]$Matches[1] } })
  if ($times.Length -ne $order.Length) { throw "Missing speech timings. $log" }
  if ($Stream) {
    $blocks = @($log | Where-Object { $_ -like 'First PCM *' })
    if ($blocks.Length -ne $order.Length) { throw "Missing PCM timings. $log" }
  }
  for ($i = 0; $i -lt $order.Length; $i++) {
    $result = Measure-SpeechOutput $order[$i] $options[3*$i+1] $round ($i+1) ($times[$i] / 1000.0)
    if ($Stream) {
      if ($blocks[$i] -notmatch '^First PCM (\d+) ms, late blocks (\d+)$') { throw 'Invalid PCM timings.' }
      $result | Add-Member -NotePropertyName FirstPcmMs -NotePropertyValue ([int]$Matches[1])
      $result | Add-Member -NotePropertyName LateBlocks -NotePropertyValue ([int]$Matches[2])
      Write-Host $blocks[$i]
    }
    $results += $result
  }
  $cases = @($cases[2], $cases[0], $cases[1])
}
$csv = Join-Path $folder 'speech.csv'
if ($Stream) {
  $csv = Join-Path $folder 'speech-stream.csv'
  # The independent CLI calls run without a sink to check the original output.
  foreach ($row in ($results | Where-Object Mode -eq 'Standalone')) {
    $row | Add-Member -NotePropertyName FirstPcmMs -NotePropertyValue $null
    $row | Add-Member -NotePropertyName LateBlocks -NotePropertyValue $null
  }
}
$results | Export-Csv -LiteralPath $csv -Encoding ascii
Write-Host "Wrote $csv"
foreach ($case in $cases) {
  $hashes = @($results | Where-Object Case -eq $case | Select-Object -ExpandProperty SHA256 -Unique)
  if ($hashes.Length -ne 1) { throw "Session changed the standalone audio for $case." }
}
if ($results.MatchesReference -contains $false) {
  Write-Warning 'Output differs from the original RTX 5080 reference. Check hardware and driver differences.'
}
