# Build the GPU driver ABI bridge. The resulting DLL imports only system APIs.
param([Parameter(Mandatory)][string]$Output)

$ErrorActionPreference = 'Stop'
$compiler = Get-Command cl.exe -ErrorAction SilentlyContinue
if (!$compiler) {
    $vswhere = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio/Installer/vswhere.exe'
    if (!(Test-Path -LiteralPath $vswhere)) { throw 'Install Visual Studio x64 Build Tools to build the driver bridge.' }
    $studio = & $vswhere -latest -products '*' -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath
    if (!$studio) { throw 'Install Visual Studio x64 Build Tools to build the driver bridge.' }
    Import-Module (Join-Path $studio 'Common7/Tools/Microsoft.VisualStudio.DevShell.dll')
    Enter-VsDevShell -VsInstallPath $studio -SkipAutomaticLocation -DevCmdArguments '-arch=x64 -host_arch=x64'
    $compiler = Get-Command cl.exe
}

$source = Join-Path $PSScriptRoot '../../native/driver_bridge.c'
$directory = (New-Item -ItemType Directory -Force $Output).FullName
$object = Join-Path $directory 'tmp/driver_bridge.obj'
[IO.Directory]::CreateDirectory((Split-Path -Parent $object)) | Out-Null
& $compiler.Source /nologo /O2 /GS- /Zl /c $source "/Fo$object"
if ($LASTEXITCODE) { throw 'Cannot compile the MiniLLM driver bridge.' }
$linker = Join-Path (Split-Path -Parent $compiler.Source) 'link.exe'
& $linker /nologo /dll /noentry /nodefaultlib /noimplib /machine:x64 /dynamicbase /nxcompat "/implib:$directory/tmp/MiniLLMDrivers.lib" "/out:$directory/MiniLLMDrivers.dll" $object kernel32.lib
if ($LASTEXITCODE) { throw 'Cannot link the MiniLLM driver bridge.' }
