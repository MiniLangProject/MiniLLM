# End-to-end generation benchmark. Requires local weights and a GPU build.
[CmdletBinding()]
param(
  [ValidateSet('flux3', 'sd35', 'drama3', 'all')]
  [string]$Model = 'all',
  [ValidateRange(1, 30)][int]$Repeats = 3,
  [string]$Cli = '',
  [string]$OutputDirectory = '',
  [switch]$NoTelemetry
)
$ErrorActionPreference = 'Stop'
$repo = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
if (!$Cli) { $Cli = Join-Path $repo 'build/windows-x64/MiniLLCli.exe' }
$Cli = (Resolve-Path -LiteralPath $Cli).Path
if (!$OutputDirectory) {
  $OutputDirectory = Join-Path $repo ('build/benchmark-' + (Get-Date -Format 'yyyyMMdd-HHmmss-fff'))
}
if (Test-Path -LiteralPath $OutputDirectory) { throw "Use a fresh output directory: $OutputDirectory" }
$folder = [IO.Directory]::CreateDirectory($OutputDirectory).FullName
Write-Host "Results in $folder"
$imageText = 'A red and white lighthouse on a rocky coast at sunset, sky reflected in the water, oil painting'
$cases = @(
  @{ Key='flux3'; Side=512; Steps=4; Text=$imageText }
  @{ Key='sd35'; Side=512; Steps=4; Text=$imageText }
  @{ Key='drama3'; Text='Hallo Welt.'; Label='short'; Seed=42 }
  @{ Key='flux3'; Side=1024; Steps=4; Text=$imageText }
  @{ Key='sd35'; Side=1024; Steps=4; Text=$imageText }
  @{ Key='drama3'; Text='Hallo, hier spricht Mini L L M. Der Leuchtturm steht am Meer.'; Label='sentence'; Seed=23 }
  @{ Key='flux3'; Side=1024; Steps=16; Text=$imageText }
  @{ Key='sd35'; Side=1024; Steps=28; Text=$imageText }
) | Where-Object { $Model -eq 'all' -or $_.Key -eq $Model }
$monitor = $null
$smi = Get-Command nvidia-smi.exe -ErrorAction SilentlyContinue
$info = [ordered]@{
  Executable = $Cli
  SHA256 = (Get-FileHash -LiteralPath $Cli).Hash
  Cpu = (Get-CimInstance Win32_Processor).Name
  MemoryGiB = [Math]::Round((Get-CimInstance Win32_ComputerSystem).TotalPhysicalMemory / 1GB, 1)
  OpenCLDevice = $env:MINILLM_GPU_DEVICE
  Files = (& $Cli --list-generators)
  Repeats = $Repeats
}
if ($smi -and !$NoTelemetry) {
  $info.Gpu = (& $smi.Source --query-gpu=index,name,driver_version,memory.total,power.limit --format=csv)
}
$info | ConvertTo-Json | Set-Content -LiteralPath (Join-Path $folder 'system.json') -Encoding UTF8
try {
  if ($smi -and !$NoTelemetry) {
    $monitor = Start-Process -FilePath $smi.Source -WindowStyle Hidden -PassThru -RedirectStandardOutput (Join-Path $folder 'gpu.csv') -ArgumentList @(
      '--query-gpu=timestamp,index,utilization.gpu,memory.used,power.draw,temperature.gpu,clocks.sm',
      '--format=csv,nounits', '-lms', '500'
    )
    Start-Sleep -Seconds 1
  }
  for ($round = 1; $round -le $Repeats; $round++) {
    foreach ($case in $cases) {
      $key = $case.Key
      $audio = $key -eq 'drama3'
      $seed = if ($audio) { $case.Seed } else { 42 }
      $label = if ($audio) { $case.Label } else { "$($case.Side)-$($case.Steps)" }
      $ext = if ($audio) { 'wav' } else { 'png' }
      $name = "$key-$label-$round.$ext"
      $output = Join-Path $folder $name
      $options = @('--generate', $key, '--prompt', $case.Text, '--seed', $seed, '--output', $output, '--backend', 'opencl')
      if ($audio) { $options += @('--cpu-expert-layers', 20) }
      else { $options += @('--width', $case.Side, '--height', $case.Side, '--steps', $case.Steps) }
      $start = [DateTimeOffset]::Now
      $timer = [Diagnostics.Stopwatch]::StartNew()
      & $Cli @options
      $timer.Stop()
      $end = [DateTimeOffset]::Now
      if ($LASTEXITCODE -ne 0) { throw "Generation failed for $name with exit code $LASTEXITCODE" }
      $seconds = $timer.Elapsed.TotalSeconds
      $data = [IO.File]::ReadAllBytes($output)
      $duration = $null
      $rtf = $null
      if ($audio) {
        $duration = [BitConverter]::ToUInt32($data,40) / [BitConverter]::ToUInt32($data,28)
        $rtf = [Math]::Round($seconds / $duration,4)
        $hits = 0
        for ($i = 44; $i + 1 -lt $data.Length -and $hits -lt 100; $i += 32) {
          if ([Math]::Abs([int][BitConverter]::ToInt16($data,$i)) -gt 256) { $hits++ }
        }
        if ($hits -lt 100) { throw "Silent output: $name" }
      } else {
        $width = [Net.IPAddress]::NetworkToHostOrder([BitConverter]::ToInt32($data,16))
        $height = [Net.IPAddress]::NetworkToHostOrder([BitConverter]::ToInt32($data,20))
        if ($width -ne $case.Side -or $height -ne $case.Side) { throw "Wrong dimensions: $name" }
      }
      [pscustomobject]@{
        Model=$key; Case=$label; Round=$round; Seed=$seed; Side=$case.Side; Steps=$case.Steps
        Seconds=[Math]::Round($seconds,4); AudioSeconds=$duration; RTF=$rtf
        Start=$start.ToString('o'); End=$end.ToString('o'); Output=$name
        SHA256=(Get-FileHash -LiteralPath $output).Hash; Prompt=$case.Text
      } | Export-Csv -LiteralPath (Join-Path $folder 'runs.csv') -NoTypeInformation -Encoding UTF8 -Append
      Write-Host "$name $([Math]::Round($seconds,2)) s"
    }
  }
} finally {
  if ($monitor -and !$monitor.HasExited) { $monitor.Kill(); $monitor.WaitForExit() }
}
