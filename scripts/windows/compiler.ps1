function Resolve-MiniLangCompilerRoot {
  param([string]$Path = '')

  if ($Path -eq '') { $Path = $env:MINILANG_HOME }
  if ($Path -eq '') { $Path = Join-Path $PSScriptRoot '../../../MiniLangCompilerML' }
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
  return $importRoot
}
