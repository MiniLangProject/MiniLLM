# Build the Windows x64 LLM bridge against pinned llama.cpp b12870.
[CmdletBinding()]
param(
  [string]$LlamaSource = "$PSScriptRoot/../../build/deps/llama.cpp",
  [string]$LlamaBinaries = "$PSScriptRoot/../../build/llama-b12870-vulkan",
  [string]$OutputDir = "$PSScriptRoot/../../build/windows-x64"
)

$ErrorActionPreference = 'Stop'
$LlamaSource = [IO.Path]::GetFullPath($LlamaSource)
$LlamaBinaries = [IO.Path]::GetFullPath($LlamaBinaries)
$OutputDir = [IO.Path]::GetFullPath($OutputDir)
if (-not (Test-Path -LiteralPath (Join-Path $LlamaSource 'include/llama.h'))) { throw 'llama.cpp b12870 headers are required.' }
if (-not (Test-Path -LiteralPath (Join-Path $LlamaBinaries 'llama.dll'))) { throw 'llama.cpp b12870 Vulkan DLLs are required.' }
$revision = & git -C $LlamaSource rev-parse --short=7 HEAD
if ($LASTEXITCODE -ne 0 -or $revision -ne 'c2d2fc6') { throw "Expected llama.cpp b12870 (c2d2fc6), found $revision." }
New-Item -ItemType Directory -Force -Path $OutputDir | Out-Null
Copy-Item -Path (Join-Path $LlamaBinaries '*.dll') -Destination $OutputDir -Force

$exports = @{
  'llama' = @(
    'llama_backend_init','llama_log_set','llama_model_default_params','llama_context_default_params',
    'llama_sampler_chain_default_params','llama_model_load_from_file','llama_model_free',
    'llama_model_get_vocab','llama_model_has_encoder','llama_model_chat_template','llama_init_from_model','llama_free',
    'llama_n_ctx','llama_n_batch','llama_get_memory','llama_memory_clear','llama_memory_seq_rm',
    'llama_batch_ext_init','llama_batch_ext_free','llama_batch_ext_clear',
    'llama_batch_ext_add_token','llama_batch_ext_set_pos','llama_batch_ext_set_output_logits',
    'llama_process','llama_sampler_chain_init','llama_sampler_chain_add',
    'llama_sampler_init_greedy','llama_sampler_init_top_k','llama_sampler_init_top_p',
    'llama_sampler_init_temp','llama_sampler_init_dist','llama_sampler_init_penalties',
    'llama_vocab_n_tokens','llama_sampler_free','llama_sampler_reset',
    'llama_tokenize','llama_token_to_piece','llama_sampler_sample','llama_vocab_is_eog'
  )
  'ggml' = @('ggml_backend_load_all','ggml_backend_dev_count','ggml_backend_dev_get')
  'ggml-base' = @('ggml_backend_dev_name','ggml_backend_dev_type','ggml_backend_dev_memory','ggml_log_set')
  'mtmd' = @('mtmd_context_params_default','mtmd_init_from_file','mtmd_free','mtmd_helper_log_set','mtmd_support_vision',
    'mtmd_support_audio','mtmd_helper_init_opt_default','mtmd_helper_bitmap_init_from_file',
    'mtmd_bitmap_free','mtmd_helper_video_free','mtmd_bitmap_is_audio','mtmd_input_chunks_init',
    'mtmd_input_chunks_free','mtmd_tokenize','mtmd_helper_get_n_pos','mtmd_helper_eval_chunks')
}
foreach ($library in $exports.Keys) {
  $def = Join-Path $OutputDir "$library.def"
  @("LIBRARY $library.dll", 'EXPORTS') + $exports[$library] | Set-Content -LiteralPath $def -Encoding ascii
}

$vswhere = "${env:ProgramFiles(x86)}/Microsoft Visual Studio/Installer/vswhere.exe"
if (-not (Test-Path -LiteralPath $vswhere)) { throw 'Visual Studio C++ x64 build tools are required.' }
$vs = & $vswhere -latest -products '*' -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath
if (-not $vs) { $vs = & $vswhere -all -products '*' -property installationPath | Select-Object -First 1 }
if (-not $vs) { throw 'Visual Studio C++ x64 build tools are required.' }
$devcmd = Join-Path $vs 'Common7/Tools/VsDevCmd.bat'
$source = Join-Path $PSScriptRoot '../../native/minilang_llm.cpp'
$include = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../native/include'))
$llamaInclude = Join-Path $LlamaSource 'include'
$ggmlInclude = Join-Path $LlamaSource 'ggml/include'
$mtmdInclude = Join-Path $LlamaSource 'tools/mtmd'
$compileCmd = Join-Path $OutputDir 'compile.cmd'
@"
@echo off
call "$devcmd" -arch=x64 -host_arch=x64 >nul
if errorlevel 1 exit /b 1
lib /nologo /machine:x64 /def:"$OutputDir/llama.def" /out:"$OutputDir/llama.lib"
if errorlevel 1 exit /b 1
lib /nologo /machine:x64 /def:"$OutputDir/ggml.def" /out:"$OutputDir/ggml.lib"
if errorlevel 1 exit /b 1
lib /nologo /machine:x64 /def:"$OutputDir/ggml-base.def" /out:"$OutputDir/ggml-base.lib"
if errorlevel 1 exit /b 1
lib /nologo /machine:x64 /def:"$OutputDir/mtmd.def" /out:"$OutputDir/mtmd.lib"
if errorlevel 1 exit /b 1
cl /nologo /std:c++17 /EHsc /MD /O2 /W4 /LD /I"$include" /I"$llamaInclude" /I"$ggmlInclude" /I"$mtmdInclude" "$source" /Fo"$OutputDir/minilang_llm.obj" /link /OUT:"$OutputDir/minilang_llm.dll" /IMPLIB:"$OutputDir/minilang_llm.lib" "$OutputDir/llama.lib" "$OutputDir/ggml.lib" "$OutputDir/ggml-base.lib" "$OutputDir/mtmd.lib"
"@ | Set-Content -LiteralPath $compileCmd -Encoding ascii
& $env:ComSpec /d /c $compileCmd
if ($LASTEXITCODE -ne 0) { throw 'native LLM bridge build failed.' }
Write-Host "Wrote: $OutputDir/minilang_llm.dll"
