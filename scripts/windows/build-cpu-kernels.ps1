# Assemble the optional Windows CPU math kernels without a C runtime.
param([Parameter(Mandatory)][string]$Output)
$ErrorActionPreference = 'Stop'
$root = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
$assembler = Get-Command ml64.exe -ErrorAction SilentlyContinue
if ($assembler) {
    $bin = Split-Path -Parent $assembler.Source
} else {
    $vswhere = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio/Installer/vswhere.exe'
    if (Test-Path -LiteralPath $vswhere) {
        $vs = & $vswhere -latest -products '*' -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath
        if ($vs) {
            $version = (Get-Content -LiteralPath "$vs/VC/Auxiliary/Build/Microsoft.VCToolsVersion.default.txt" -Raw).Trim()
            $bin = Join-Path $vs "VC/Tools/MSVC/$version/bin/Hostx64/x64"
        }
    }
}
if (!$bin -or !(Test-Path -LiteralPath "$bin/ml64.exe") -or !(Test-Path -LiteralPath "$bin/link.exe")) {
    throw 'Install the Visual Studio x64 build tools with MASM or use the portable CPU build.'
}
$dir = (New-Item -ItemType Directory -Force $Output).FullName
$obj = Join-Path $dir "MiniLLMCpu-$PID.obj"
try {
    & "$bin/ml64.exe" /nologo /c "/Fo$obj" "$root/kernels/cpu_x64.asm"
    if ($LASTEXITCODE) {throw 'Cannot assemble MiniLLM CPU kernels'}
    $exports = 'CpuReady','CpuProject','CpuNorm','CpuGate','CpuConv','CpuRankUpdate','CpuRotate','CpuAttend','CpuBest' | ForEach-Object { "/export:$_" }
    & "$bin/link.exe" /nologo /dll /noentry /nodefaultlib /noimplib /machine:x64 /dynamicbase /nxcompat /Brepro "/out:$dir/MiniLLMCpu.dll" @exports $obj
    if ($LASTEXITCODE) {throw 'Cannot link MiniLLM CPU kernels'}
} finally {
    if (Test-Path -LiteralPath $obj) { Remove-Item -LiteralPath $obj }
}
