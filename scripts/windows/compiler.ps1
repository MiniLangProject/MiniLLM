function Resolve-MiniLangCompilerRoot {
  param([string]$Path = '')

  if ($Path -eq '') { $Path = $env:MINILANG_HOME }
  if ($Path -eq '') {
    $candidates = @(
      (Join-Path $PSScriptRoot '../../../MiniLangCompilerML'),
      (Join-Path $PSScriptRoot '../../../MiniLang/MiniLangCompilerML')
    )
    foreach ($candidate in $candidates) {
      if (Test-Path -LiteralPath (Join-Path $candidate 'build/mlc_win64.exe')) {
        $Path = $candidate
        break
      }
    }
    if ($Path -eq '') { $Path = $candidates[0] }
  }
  $resolved = [IO.Path]::GetFullPath($Path)
  if (-not (Test-Path -LiteralPath (Join-Path $resolved 'build/mlc_win64.exe')) -or
      -not (Test-Path -LiteralPath (Join-Path $resolved 'std/fs.ml'))) {
    throw "MiniLang-Compiler fehlt unter '$resolved'. Setze MINILANG_HOME oder -CompilerRoot."
  }
  return $resolved
}

function Prepare-MiniLLMImports {
  param([string]$RepositoryRoot, [string]$CompilerRoot)

  $importRoot = Join-Path $RepositoryRoot 'build/imports'
  $standard = Join-Path $importRoot 'std'
  New-Item -ItemType Directory -Force -Path $standard | Out-Null
  Copy-Item -Path (Join-Path $CompilerRoot 'std/*') -Destination $standard -Recurse -Force
  Copy-Item -Path (Join-Path $RepositoryRoot 'std/*.ml') -Destination $standard -Force
  $source = [IO.File]::ReadAllText((Join-Path $RepositoryRoot 'kernels/generation.cl'))
  $literal = ConvertTo-Json -InputObject $source -Compress
  [IO.File]::WriteAllText((Join-Path $standard 'llm_generation_source.ml'), "package std.llm_generation_source`nfunction source() return $literal end function`n")
  $assets = @('generators.csv', 'nemotron-assets.csv') | ForEach-Object {
    [IO.File]::ReadAllText((Join-Path $RepositoryRoot "scripts/$_")).Replace("`r`n", "`n").TrimEnd()
  }
  $assets = $assets -join "`n"
  $literal = ConvertTo-Json -InputObject $assets -Compress
  [IO.File]::WriteAllText((Join-Path $standard 'llm_generator_assets.ml'), "package std.llm_generator_assets`nfunction csv() return $literal end function`n")
  return $importRoot
}
