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
  if ((-not (Test-Path -LiteralPath (Join-Path $resolved 'build/mlc_win64.exe')) -and
       -not (Test-Path -LiteralPath (Join-Path $resolved 'mlc.exe'))) -or
      -not (Test-Path -LiteralPath (Join-Path $resolved 'std/fs.ml'))) {
    throw "MiniLang-Compiler fehlt unter '$resolved'. Setze MINILANG_HOME oder -CompilerRoot."
  }
  return $resolved
}

function Prepare-MiniLLMImports {
  param([string]$RepositoryRoot, [string]$CompilerRoot, [string]$ImportRoot, [switch]$GeneratedOnly)

  if (!$ImportRoot) { $ImportRoot = Join-Path $RepositoryRoot 'build/imports' }
  $standard = Join-Path $importRoot 'std'
  New-Item -ItemType Directory -Force -Path $standard | Out-Null
  if (!$GeneratedOnly) {
    Copy-Item -Path (Join-Path $CompilerRoot 'std/*') -Destination $standard -Recurse -Force
    Copy-Item -Path (Join-Path $RepositoryRoot 'std/*.ml') -Destination $standard -Force
  }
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

function Resolve-MiniGuiRoot {
  param([string]$Path = '')

  if (!$Path) { $Path = $env:MINIGUI_HOME }
  $candidates = @($Path)
  if (!$Path) {
    $candidates = @(
      (Join-Path $PSScriptRoot '../../../MiniGui')
      (Join-Path $PSScriptRoot '../../build/minigui-sdk')
      (Join-Path $PSScriptRoot '../../../MiniLangCompilerOptimization/MiniGui')
    )
  }
  foreach ($candidate in $candidates) {
    $resolved = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($candidate)
    $versionFile = Join-Path $resolved 'VERSION'
    if ((Test-Path -LiteralPath $versionFile -PathType Leaf) -and
        (Test-Path -LiteralPath (Join-Path $resolved 'MiniGuiLib/minigui.ml') -PathType Leaf)) {
      $version = [IO.File]::ReadAllText($versionFile).Trim() -as [version]
      if ($version -ge [version]'0.3.0') { return $resolved }
    }
  }
  throw "MiniGui ab Version 0.3.0 fehlt unter '$($candidates -join "', '")'. Setze MINIGUI_HOME oder -MiniGuiRoot auf das MiniGui-Verzeichnis."
}

function Build-MiniLLMGui {
  param(
    [string]$RepositoryRoot,
    [string]$Compiler,
    [string]$Imports,
    [string]$MiniGuiRoot,
    [string]$Executable,
    [string[]]$Options
  )

  & $Compiler (Join-Path $RepositoryRoot 'apps/MiniLLMGui.ml') $Executable -I $Imports -I $MiniGuiRoot --target windows-x64 --subsystem windows -DMINIGUI_SYSTEM_ONLY=1 @Options
  if ($LASTEXITCODE -ne 0) { throw 'MiniLLMGui compilation failed.' }
}
