# Opt-in Windows GPU integration test. Downloads a small model when needed.
[CmdletBinding()]
param([string]$ModelPath = '', [string]$CompilerRoot = '', [switch]$WithMedia, [switch]$WithHubDownload, [switch]$WithQwen3, [ValidateSet('Vulkan','CUDA','OpenCL')] [string]$Backend = 'Vulkan', [string]$NvrtcBin = '', [string]$MiniGuiRoot = '')

$ErrorActionPreference = 'Stop'
$repo = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
. (Join-Path $PSScriptRoot 'compiler.ps1')
$compilerRoot = Resolve-MiniLangCompilerRoot -Path $CompilerRoot
$compiler = Join-Path $compilerRoot 'build/mlc_win64.exe'
if (!(Test-Path -LiteralPath $compiler)) { $compiler = Join-Path $compilerRoot 'mlc.exe' }
$MiniGuiRoot = Resolve-MiniGuiRoot -Path $MiniGuiRoot
if ($ModelPath -eq '') {
  & (Join-Path $PSScriptRoot 'setup.ps1') -DownloadTestModel
  $ModelPath = Join-Path $repo 'build/Qwen_Qwen3.5-2B-Q4_K_M.gguf'
}
if (-not (Test-Path -LiteralPath $ModelPath)) { throw "Missing GGUF model: $ModelPath" }
$imports = Prepare-MiniLLMImports -RepositoryRoot $repo -CompilerRoot $compilerRoot
$outputFolder = "build/windows-x64-$($Backend.ToLowerInvariant())"
[IO.Directory]::CreateDirectory((Join-Path $repo $outputFolder)) | Out-Null
if ($Backend -ne 'Vulkan') {
  & (Join-Path $PSScriptRoot 'build.ps1') -App Cli -CompilerRoot $CompilerRoot -Backend $Backend -NvrtcBin $NvrtcBin
} else {
  & (Join-Path $PSScriptRoot 'build-driver-bridge.ps1') -Output (Join-Path $repo $outputFolder)
  & (Join-Path $PSScriptRoot 'build-model-plugins.ps1') -Compiler $compiler -Imports $imports -Output (Join-Path $repo $outputFolder)
}
$runtimeOptions = @('--no-object-pipeline', '--gc-concurrent', '--gc-limit', '256m', '--heap-reserve', '24g')
$previousAppData = $env:APPDATA
$env:APPDATA = Join-Path $repo ("$outputFolder/smoke-" + [guid]::NewGuid().ToString("N").Substring(0, 8))
[IO.Directory]::CreateDirectory($env:APPDATA) | Out-Null
try {
  foreach ($name in @('llm_json_roundtrip', 'llm_hub_cache', 'llm_model_plugins', 'llm_remote_text')) {
    $standalone = Join-Path $repo "$outputFolder/$name.exe"
    & $compiler (Join-Path $repo "tests/$name.ml") $standalone -I $imports --target windows-x64 @runtimeOptions
    if ($LASTEXITCODE -ne 0) { throw "MiniLang $name compilation failed." }
    & $standalone
    if ($LASTEXITCODE -ne 0) { throw "MiniLang $name failed." }
  }
} finally {
  $env:APPDATA = $previousAppData
}
$generationTest = Join-Path $repo "$outputFolder/llm_generation_smoke.exe"
& $compiler (Join-Path $repo 'tests/llm_generation_smoke.ml') $generationTest -I $imports --target windows-x64 @runtimeOptions
if ($LASTEXITCODE -ne 0) { throw 'MiniLang generation smoke compilation failed.' }
& $generationTest
if ($LASTEXITCODE -ne 0) { throw 'MiniLang generation smoke test failed.' }
$generationCompute = Join-Path $repo "$outputFolder/llm_generation_compute.exe"
& $compiler (Join-Path $repo 'tests/llm_generation_compute.ml') $generationCompute -I $imports --target windows-x64 @runtimeOptions
if ($LASTEXITCODE -ne 0) { throw 'MiniLang generation compute test compilation failed.' }
& $generationCompute
if ($LASTEXITCODE -ne 0) { throw 'Generation compute test failed. Check the OpenCL GPU driver.' }
$cpuBatchTest = Join-Path $repo "$outputFolder/llm_cpu_batch_smoke.exe"
& $compiler (Join-Path $repo 'tests/llm_cpu_batch_smoke.ml') $cpuBatchTest -I $imports --target windows-x64 @runtimeOptions
if ($LASTEXITCODE -ne 0) { throw 'MiniLang CPU batch smoke compilation failed.' }
& $cpuBatchTest
if ($LASTEXITCODE -ne 0) { throw 'MiniLang CPU batch and workers smoke test failed.' }
$gpuOptions = $runtimeOptions + @("-DMLLM_MINILANG_$($Backend.ToUpperInvariant())=1")
if ($Backend -eq 'Vulkan') {
  $vulkanTest = Join-Path $repo "$outputFolder/llm_vulkan_smoke.exe"
  & $compiler (Join-Path $repo 'tests/llm_vulkan_smoke.ml') $vulkanTest -I $imports --target windows-x64 @gpuOptions
  if ($LASTEXITCODE -ne 0) { throw 'MiniLang Vulkan smoke compilation failed.' }
  & $vulkanTest
  if ($LASTEXITCODE -ne 0) { throw 'MiniLang Vulkan compute smoke test failed.' }
}
$ggufTest = Join-Path $repo "$outputFolder/llm_gguf_smoke.exe"
& $compiler (Join-Path $repo 'tests/llm_gguf_smoke.ml') $ggufTest -I $imports --target windows-x64 @gpuOptions
if ($LASTEXITCODE -ne 0) { throw 'MiniLang GGUF smoke compilation failed.' }
& $ggufTest ([IO.Path]::GetFullPath($ModelPath))
if ($LASTEXITCODE -ne 0) { throw 'MiniLang GGUF smoke test failed.' }
$executable = Join-Path $repo "$outputFolder/llm_native_smoke.exe"
& $compiler (Join-Path $repo 'tests/llm_native_smoke.ml') $executable -I $imports --target windows-x64 @gpuOptions
if ($LASTEXITCODE -ne 0) { throw 'MiniLang LLM smoke compilation failed.' }
& $executable ([IO.Path]::GetFullPath($ModelPath))
if ($LASTEXITCODE -ne 0) { throw 'MiniLang LLM GPU smoke test failed.' }
$agent = Join-Path $repo "$outputFolder/llm_chat_agent.exe"
& $compiler (Join-Path $repo 'tests/llm_chat_agent.ml') $agent -I $imports --target windows-x64 @gpuOptions
if ($LASTEXITCODE -ne 0) { throw 'MiniLang chat/agent test compilation failed.' }
Push-Location $repo
try {
  & $agent ([IO.Path]::GetFullPath($ModelPath)) (Join-Path $repo 'examples/chat.json') (Join-Path $repo 'examples/chat.xml')
  if ($LASTEXITCODE -ne 0) { throw 'MiniLang chat/agent integration test failed.' }
} finally {
  Pop-Location
}
$restore = Join-Path $repo "$outputFolder/llm_restore_smoke.exe"
& $compiler (Join-Path $repo 'tests/llm_restore_smoke.ml') $restore -I $imports --target windows-x64 @gpuOptions
if ($LASTEXITCODE -ne 0) { throw 'MiniLang chat restore smoke compilation failed.' }
& $restore ([IO.Path]::GetFullPath($ModelPath)) (Join-Path $repo "$outputFolder/restore-smoke.json")
if ($LASTEXITCODE -ne 0) { throw 'MiniLang chat restore smoke test failed.' }
$reasoning = Join-Path $repo "$outputFolder/llm_reasoning_smoke.exe"
& $compiler (Join-Path $repo 'tests/llm_reasoning_smoke.ml') $reasoning -I $imports --target windows-x64 @gpuOptions
if ($LASTEXITCODE -ne 0) { throw 'MiniLang reasoning smoke compilation failed.' }
& $reasoning ([IO.Path]::GetFullPath($ModelPath))
if ($LASTEXITCODE -ne 0) { throw 'MiniLang reasoning smoke test failed.' }
$projectTest = Join-Path $repo "$outputFolder/llm_projects_smoke.exe"
& $compiler (Join-Path $repo 'tests/llm_projects_smoke.ml') $projectTest -I $imports --target windows-x64 @gpuOptions
if ($LASTEXITCODE -ne 0) { throw 'MiniLang project smoke compilation failed.' }
$fixture = Join-Path $repo "$outputFolder/project-fixture"
[IO.Directory]::CreateDirectory($fixture) | Out-Null
[IO.File]::WriteAllText((Join-Path $fixture 'notes.txt'), 'Project file')
$projectAppData = Join-Path $repo ("$outputFolder/project-appdata-" + [guid]::NewGuid().ToString('N'))
[IO.Directory]::CreateDirectory($projectAppData) | Out-Null
$previousAppData = $env:APPDATA
try {
  $env:APPDATA = $projectAppData
  & $projectTest $fixture
  if ($LASTEXITCODE -ne 0) { throw 'MiniLang project smoke test failed.' }
} finally {
  $env:APPDATA = $previousAppData
}
$accessTest = Join-Path $repo "$outputFolder/llm_access_smoke.exe"
& $compiler (Join-Path $repo 'tests/llm_access_smoke.ml') $accessTest -I $imports --target windows-x64 @gpuOptions
if ($LASTEXITCODE -ne 0) { throw 'MiniLang access smoke compilation failed.' }
& $accessTest $fixture
if ($LASTEXITCODE -ne 0) { throw 'MiniLang access smoke test failed.' }
$moduleFixture = Join-Path $repo "$outputFolder/module-example"
[IO.Directory]::CreateDirectory($moduleFixture) | Out-Null
$moduleExe = Join-Path $moduleFixture 'text_stats.exe'
& $compiler (Join-Path $repo 'modules/text_stats/text_stats.ml') $moduleExe -I $imports --target windows-x64 @gpuOptions
if ($LASTEXITCODE -ne 0) { throw 'MiniLang example module compilation failed.' }
Copy-Item -LiteralPath (Join-Path $repo 'modules/text_stats/module.json') -Destination (Join-Path $moduleFixture 'module.json') -Force
$moduleTest = Join-Path $repo "$outputFolder/llm_modules_smoke.exe"
& $compiler (Join-Path $repo 'tests/llm_modules_smoke.ml') $moduleTest -I $imports --target windows-x64 @gpuOptions
if ($LASTEXITCODE -ne 0) { throw 'MiniLang module smoke compilation failed.' }
$moduleAppData = Join-Path $repo ("$outputFolder/module-appdata-" + [guid]::NewGuid().ToString('N'))
[IO.Directory]::CreateDirectory($moduleAppData) | Out-Null
try {
  $env:APPDATA = $moduleAppData
  & $moduleTest (Join-Path $moduleFixture 'module.json')
  if ($LASTEXITCODE -ne 0) { throw 'MiniLang module smoke test failed.' }
} finally {
  $env:APPDATA = $previousAppData
}
$context = Join-Path $repo "$outputFolder/llm_context.exe"
& $compiler (Join-Path $repo 'tests/llm_context.ml') $context -I $imports --target windows-x64 @gpuOptions
if ($LASTEXITCODE -ne 0) { throw 'MiniLang context test compilation failed.' }
& $context ([IO.Path]::GetFullPath($ModelPath))
if ($LASTEXITCODE -ne 0) { throw 'MiniLang context integration test failed.' }
$limits = Join-Path $repo "$outputFolder/llm_limits.exe"
& $compiler (Join-Path $repo 'tests/llm_limits.ml') $limits -I $imports --target windows-x64 @gpuOptions
if ($LASTEXITCODE -ne 0) { throw 'MiniLang generation limits test compilation failed.' }
& $limits ([IO.Path]::GetFullPath($ModelPath))
if ($LASTEXITCODE -ne 0) { throw 'MiniLang generation limits test failed.' }
$stream = Join-Path $repo "$outputFolder/llm_agent_stream.exe"
& $compiler (Join-Path $repo 'tests/llm_agent_stream.ml') $stream -I $imports --target windows-x64 @gpuOptions
if ($LASTEXITCODE -ne 0) { throw 'MiniLang agent streaming test compilation failed.' }
& $stream ([IO.Path]::GetFullPath($ModelPath)) (Join-Path $repo "$outputFolder/agent_stream_test.json")
if ($LASTEXITCODE -ne 0) { throw 'MiniLang agent streaming test failed.' }
$cli = Join-Path $repo "$outputFolder/MiniLLCli.exe"
& $compiler (Join-Path $repo 'apps/MiniLLCli.ml') $cli -I $imports --target windows-x64 @gpuOptions
if ($LASTEXITCODE -ne 0) { throw 'MiniLLCli compilation failed.' }
& $cli --help | Out-Null
if ($LASTEXITCODE -ne 0) { throw 'MiniLLCli smoke test failed.' }
if ($WithQwen3) {
  & (Join-Path $PSScriptRoot 'setup.ps1') -DownloadQwen3TestModel
  $qwen3 = Join-Path $repo 'build/Qwen3-0.6B-Q5_0.gguf'
  $qwen3Output = @('Say only the word sunrise. /no_think', '/exit') | & $cli --model $qwen3 --max-tokens 12
  if ($LASTEXITCODE -ne 0 -or ($qwen3Output -join "`n") -notmatch '\bsunrise\b' -or
      $qwen3Output -notcontains "Execution backend $($Backend.ToLowerInvariant())-graph") { throw 'Qwen3 Q5_0 GPU graph inference failed.' }
  & $cpuBatchTest $qwen3
  if ($LASTEXITCODE -ne 0) { throw 'Qwen3 Q5_0 threaded CPU inference failed.' }
}
$gui = Join-Path $repo "$outputFolder/MiniLLMGui.exe"
Build-MiniLLMGui -RepositoryRoot $repo -Compiler $compiler -Imports $imports -MiniGuiRoot $MiniGuiRoot `
  -Executable $gui -Options $gpuOptions
& (Join-Path $repo 'tests/llm_gui_events.ps1') -Gui $gui -OutputDirectory (Join-Path $repo $outputFolder)
$guiLayoutOutput = Join-Path $repo "$outputFolder/gui_layout_smoke_test.txt"
Remove-Item -LiteralPath $guiLayoutOutput -ErrorAction SilentlyContinue
$layoutAppData = Join-Path $repo ("$outputFolder/layout-appdata-" + [guid]::NewGuid().ToString('N'))
[IO.Directory]::CreateDirectory($layoutAppData) | Out-Null
$previousAppData = $env:APPDATA
try {
  $env:APPDATA = $layoutAppData
  $guiLayoutProcess = Start-Process -FilePath $gui -WorkingDirectory $repo -ArgumentList @('--smoke-layout', ('"' + $guiLayoutOutput + '"'), ('"' + (Join-Path $moduleFixture 'module.json') + '"')) -Wait -PassThru -WindowStyle Hidden
} finally {
  $env:APPDATA = $previousAppData
}
if ($guiLayoutProcess.ExitCode -ne 0 -or -not (Test-Path -LiteralPath $guiLayoutOutput) -or
    -not ((Get-Content -LiteralPath $guiLayoutOutput -Raw).Contains('drawer ok'))) {
  throw 'MiniLLMGui drawer navigation smoke test failed.'
}
$previewImage = Join-Path $repo "$outputFolder/preview-fixture.png"
Add-Type -AssemblyName System.Drawing
$bitmap = [System.Drawing.Bitmap]::new(160, 96)
$graphics = [System.Drawing.Graphics]::FromImage($bitmap)
try {
  $graphics.Clear([System.Drawing.Color]::CornflowerBlue)
  $graphics.FillRectangle([System.Drawing.Brushes]::Gold, 28, 20, 104, 56)
  $bitmap.Save($previewImage, [System.Drawing.Imaging.ImageFormat]::Png)
} finally {
  $graphics.Dispose()
  $bitmap.Dispose()
}
$attachmentAppData = Join-Path $repo ("$outputFolder/attachment-appdata-" + [guid]::NewGuid().ToString('N'))
[IO.Directory]::CreateDirectory($attachmentAppData) | Out-Null
$previousAppData = $env:APPDATA
try {
  $env:APPDATA = $attachmentAppData
  foreach ($case in @(
    @{ Mode = '--smoke-preview'; Input = $previewImage },
    @{ Mode = '--smoke-file'; Input = (Join-Path $fixture 'notes.txt') },
    @{ Mode = '--smoke-scroll'; Input = '' },
    @{ Mode = '--smoke-markdown'; Input = '' },
    @{ Mode = '--smoke-chat-menu'; Input = $fixture }
  )) {
    $resultPath = Join-Path $repo ("$outputFolder/" + $case.Mode.TrimStart('-') + '-result.txt')
    Remove-Item -LiteralPath $resultPath -ErrorAction SilentlyContinue
    $arguments = @($case.Mode)
    if ($case.Input -ne '') { $arguments += '"' + $case.Input + '"' }
    $arguments += '"' + $resultPath + '"'
    $process = Start-Process -FilePath $gui -WorkingDirectory $repo -ArgumentList $arguments -Wait -PassThru -WindowStyle Hidden
    $expected = 'attachment ok'
    if ($case.Mode -eq '--smoke-scroll') { $expected = 'scroll ok' }
    if ($case.Mode -eq '--smoke-markdown') { $expected = 'markdown ok' }
    if ($case.Mode -eq '--smoke-chat-menu') { $expected = 'chat menu ok' }
    if ($process.ExitCode -ne 0 -or -not (Test-Path -LiteralPath $resultPath) -or
        -not ((Get-Content -LiteralPath $resultPath -Raw).Contains($expected))) {
      throw "MiniLLMGui smoke test failed: $($case.Mode)"
    }
  }
} finally {
  $env:APPDATA = $previousAppData
}
$appDataTestRoot = Join-Path $repo "$outputFolder/appdata-smoke"
New-Item -ItemType Directory -Force -Path $appDataTestRoot | Out-Null
$guiAppDataOutput = Join-Path $repo "$outputFolder/gui_appdata_smoke_test.txt"
Remove-Item -LiteralPath $guiAppDataOutput -ErrorAction SilentlyContinue
$previousAppData = $env:APPDATA
try {
  $env:APPDATA = $appDataTestRoot
  $guiAppDataProcess = Start-Process -FilePath $gui -WorkingDirectory $repo -ArgumentList @('--smoke-appdata', ('"' + [IO.Path]::GetFullPath($ModelPath) + '"'), ('"' + $guiAppDataOutput + '"')) -Wait -PassThru -WindowStyle Hidden
} finally {
  $env:APPDATA = $previousAppData
}
if ($guiAppDataProcess.ExitCode -ne 0 -or -not (Test-Path -LiteralPath (Join-Path $appDataTestRoot 'MiniLLM/settings.json')) -or
    -not ((Get-Content -LiteralPath $guiAppDataOutput -Raw).Contains('appdata ok'))) {
  throw 'MiniLLMGui AppData settings smoke test failed.'
}
$queueRoot = Join-Path $repo "$outputFolder/queue-$([guid]::NewGuid().ToString('N'))"
New-Item -ItemType Directory -Path $queueRoot | Out-Null
$queueOutput = Join-Path $queueRoot 'result.txt'
try {
  $env:APPDATA = $queueRoot
  $queueProcess = Start-Process -FilePath $gui -WorkingDirectory $repo -ArgumentList @('--smoke-queue', ('"' + [IO.Path]::GetFullPath($ModelPath) + '"'), ('"' + $queueOutput + '"')) -Wait -PassThru -WindowStyle Hidden
} finally {
  $env:APPDATA = $previousAppData
}
if ($queueProcess.ExitCode -ne 0 -or -not (Test-Path -LiteralPath $queueOutput) -or
    (Get-Content -LiteralPath $queueOutput -Raw).Trim() -ne 'queue ok') {
  throw 'MiniLLMGui multi-chat queue smoke test failed.'
}
& (Join-Path $repo 'tests/llm_gui_remote.ps1') -Gui $gui -OutputDirectory (Join-Path $repo $outputFolder)
& (Join-Path $repo 'tests/llm_gui_remote.ps1') -Gui $gui -OutputDirectory (Join-Path $repo $outputFolder) -MaxTokens 32
if ($WithHubDownload) {
  $hubAppData = Join-Path $repo "$outputFolder/hub-smoke-appdata"
  New-Item -ItemType Directory -Force -Path $hubAppData | Out-Null
  $hubOutput = Join-Path $repo "$outputFolder/gui_hub_smoke_test.txt"
  $previewOutput = Join-Path $repo "$outputFolder/gui_hub_preview_test.txt"
  Remove-Item -LiteralPath $hubOutput -ErrorAction SilentlyContinue
  Remove-Item -LiteralPath $previewOutput -ErrorAction SilentlyContinue
  try {
    $env:APPDATA = $hubAppData
    $modelScopeTest = Join-Path $repo "$outputFolder/llm_hub_modelscope.exe"
    & $compiler (Join-Path $repo 'tests/llm_hub_modelscope.ml') $modelScopeTest -I $imports --target windows-x64 @gpuOptions
    if ($LASTEXITCODE -ne 0) { throw 'MiniLang ModelScope smoke compilation failed.' }
    & $modelScopeTest
    if ($LASTEXITCODE -ne 0) { throw 'MiniLang ModelScope catalog smoke test failed.' }
    $previewProcess = Start-Process -FilePath $gui -WorkingDirectory $repo -ArgumentList @('--smoke-hub-preview', 'bartowski/Qwen_Qwen3.5-2B-GGUF', 'Qwen_Qwen3.5-2B-Q4_K_M.gguf', ('"' + $previewOutput + '"'), 'mmproj-Qwen_Qwen3.5-2B-bf16.gguf') -Wait -PassThru -WindowStyle Hidden
    if ($previewProcess.ExitCode -ne 0 -or -not (Test-Path -LiteralPath $previewOutput) -or
        (Get-Content -LiteralPath $previewOutput -Raw) -notmatch '(?s)(?:GGUF-Index geprüft|GGUF index checked).*qwen35.*(?:Projektor|projector).*Q4_K.*VRAM.*(?:Bildfragen|image questions)') {
      throw 'MiniLLMGui Hugging Face model preview failed.'
    }
    $previewFolder = Join-Path $hubAppData 'MiniLLM/Models/bartowski--Qwen_Qwen3.5-2B-GGUF'
    if (@(Get-ChildItem -LiteralPath $previewFolder -Recurse -File -ErrorAction SilentlyContinue).Count -ne 0) {
      throw 'The preview must not save the complete model.'
    }
    $hubProcess = Start-Process -FilePath $gui -WorkingDirectory $repo -ArgumentList @('--smoke-hub', 'tensorblock/tinyllama-15M-GGUF', 'tinyllama-15M-Q2_K.gguf', ('"' + $hubOutput + '"')) -Wait -PassThru -WindowStyle Hidden
  } finally {
    $env:APPDATA = $previousAppData
  }
  $hubRepo = Join-Path $hubAppData 'MiniLLM/Models/tensorblock--tinyllama-15M-GGUF'
  $hubModels = @(Get-ChildItem -LiteralPath $hubRepo -Recurse -File -Filter 'tinyllama-15M-Q2_K.gguf' -ErrorAction SilentlyContinue)
  if ($hubProcess.ExitCode -ne 0 -or $hubModels.Count -ne 1 -or $hubModels[0].Directory.Name -notlike 'rev-*' -or
      -not (Test-Path -LiteralPath $hubOutput) -or
      -not ((Get-Content -LiteralPath $hubOutput -Raw).Contains($hubModels[0].FullName)) -or
      $hubModels[0].Length -lt 1000000) {
    throw 'MiniLLMGui Hugging Face download smoke test failed.'
  }
}
function Invoke-IsolatedGuiSmoke([string[]]$SmokeArguments) {
  $appData = Join-Path $repo "$outputFolder/gui-smoke-appdata-$([guid]::NewGuid().ToString('N'))"
  [IO.Directory]::CreateDirectory($appData) | Out-Null
  $originalAppData = $env:APPDATA
  try {
    $env:APPDATA = $appData
    Start-Process -FilePath $gui -WorkingDirectory $repo -ArgumentList $SmokeArguments -Wait -PassThru -WindowStyle Hidden
  } finally {
    $env:APPDATA = $originalAppData
  }
}

$guiOutput = Join-Path $repo "$outputFolder/gui_smoke_test.txt"
Remove-Item -LiteralPath $guiOutput -ErrorAction SilentlyContinue
$guiProcess = Invoke-IsolatedGuiSmoke @('--smoke', ('"' + [IO.Path]::GetFullPath($ModelPath) + '"'), ('"' + $guiOutput + '"'))
if ($guiProcess.ExitCode -ne 0 -or -not (Test-Path -LiteralPath $guiOutput) -or
    (Get-Content -LiteralPath $guiOutput -Raw) -notmatch '(?s)YOU\s+Say only the word sunrise\.\s+MINILLM\s+.*?\bsunrise\b') {
  throw 'MiniLLMGui chat smoke test failed.'
}
$fileChatOutput = Join-Path $repo "$outputFolder/gui_file_chat_smoke.txt"
$fileChatSave = Join-Path $repo "$outputFolder/gui_file_chat_saved.json"
$fileChatAppData = Join-Path $repo ("$outputFolder/file-chat-appdata-" + [guid]::NewGuid().ToString('N'))
[IO.Directory]::CreateDirectory($fileChatAppData) | Out-Null
Remove-Item -LiteralPath $fileChatOutput, $fileChatSave -ErrorAction SilentlyContinue
$previousAppData = $env:APPDATA
try {
  $env:APPDATA = $fileChatAppData
  $fileChatProcess = Start-Process -FilePath $gui -WorkingDirectory $repo -ArgumentList @('--smoke-file-chat', ('"' + [IO.Path]::GetFullPath($ModelPath) + '"'), ('"' + (Join-Path $fixture 'notes.txt') + '"'), ('"' + $fileChatOutput + '"'), ('"' + $fileChatSave + '"')) -Wait -PassThru -WindowStyle Hidden
} finally {
  $env:APPDATA = $previousAppData
}
if ($fileChatProcess.ExitCode -ne 0 -or -not (Test-Path -LiteralPath $fileChatOutput) -or
    -not (Test-Path -LiteralPath $fileChatSave) -or
    -not ((Get-Content -LiteralPath $fileChatOutput -Raw).Contains('File: notes.txt'))) {
  throw 'MiniLLMGui file chat smoke test failed.'
}
$fileChatDocument = Get-Content -LiteralPath $fileChatSave -Raw | ConvertFrom-Json
if ($fileChatDocument.messages[0].filePaths[0] -ne (Join-Path $fixture 'notes.txt') -or
    $fileChatDocument.messages[0].displayContent -notlike '*Which words*' -or
    $fileChatDocument.messages[0].content -notlike '*Project file*') {
  throw 'MiniLLMGui file attachment persistence failed.'
}
$guiToolOutput = Join-Path $repo "$outputFolder/gui_tool_smoke_test.txt"
Remove-Item -LiteralPath $guiToolOutput -ErrorAction SilentlyContinue
$guiToolProcess = Invoke-IsolatedGuiSmoke @('--smoke-tool', ('"' + [IO.Path]::GetFullPath($ModelPath) + '"'), ('"' + $guiToolOutput + '"'))
if ($guiToolProcess.ExitCode -ne 0 -or -not (Test-Path -LiteralPath $guiToolOutput)) {
  throw 'MiniLLMGui tool-call smoke test failed.'
}
$guiToolTranscript = Get-Content -LiteralPath $guiToolOutput -Raw
if (-not $guiToolTranscript.Contains('[Tool: add_numbers]') -or
    $guiToolTranscript -notmatch '(?s)\[Result: 40\.75\].*40\.75') {
  throw 'MiniLLMGui did not execute the MiniLang tool and use its result.'
}
$guiCancelOutput = Join-Path $repo "$outputFolder/gui_cancel_smoke_test.txt"
Remove-Item -LiteralPath $guiCancelOutput -ErrorAction SilentlyContinue
$guiCancelProcess = Invoke-IsolatedGuiSmoke @('--smoke-cancel', ('"' + [IO.Path]::GetFullPath($ModelPath) + '"'), ('"' + $guiCancelOutput + '"'))
if ($guiCancelProcess.ExitCode -ne 0 -or -not (Test-Path -LiteralPath $guiCancelOutput) -or
    -not ((Get-Content -LiteralPath $guiCancelOutput -Raw).Contains('[Cancelled]')) -or
    -not ((Get-Content -LiteralPath $guiCancelOutput -Raw).Contains('sunrise'))) {
  throw 'MiniLLMGui cancel/resume smoke test failed.'
}
$guiSavedChat = Join-Path $repo "$outputFolder/gui_saved_chat.json"
$guiSaveOutput = Join-Path $repo "$outputFolder/gui_save_load_smoke_test.txt"
Remove-Item -LiteralPath $guiSavedChat, $guiSaveOutput -ErrorAction SilentlyContinue
$guiSaveProcess = Start-Process -FilePath $gui -WorkingDirectory $repo -ArgumentList @('--smoke-save-load', ('"' + [IO.Path]::GetFullPath($ModelPath) + '"'), ('"' + $guiSaveOutput + '"'), ('"' + $guiSavedChat + '"')) -Wait -PassThru -WindowStyle Hidden
if ($guiSaveProcess.ExitCode -ne 0 -or -not (Test-Path -LiteralPath $guiSavedChat) -or
    -not (Test-Path -LiteralPath $guiSaveOutput) -or
    -not ((Get-Content -LiteralPath $guiSaveOutput -Raw).Contains('sunrise')) -or
    (Get-Content -LiteralPath $guiSaveOutput -Raw).Contains('load failed') -or
    (Get-Content -LiteralPath $guiSaveOutput -Raw).Contains('save failed')) {
  throw 'MiniLLMGui save/load smoke test failed.'
}
$guiSettings = Join-Path $repo "$outputFolder/gui_tuning_settings.json"
$guiSettingsOutput = Join-Path $repo "$outputFolder/gui_settings_smoke_test.txt"
$guiSettingsValue = Get-Content -LiteralPath (Join-Path $repo 'examples/chat.json') -Raw | ConvertFrom-Json
$guiSettingsValue.modelPath = [IO.Path]::GetFullPath($ModelPath)
$guiSettingsValue.batchTokens = 128
$guiSettingsValue.threads = 2
$guiSettingsValue.topK = 20
$guiSettingsValue.topP = 0.9
$guiSettingsValue.seed = 42
$guiSettingsValue.repeatPenalty = 1.1
$guiSettingsValue.timeoutMs = 180000
$guiSettingsValue.stopSequences = @('unused-stop-sequence')
$guiSettingsValue.contextOverflow = 'error'
$guiSettingsValue.maxToolCalls = 2
$guiSettingsValue.maxSummaryChars = 1024
[IO.File]::WriteAllText($guiSettings, ($guiSettingsValue | ConvertTo-Json -Depth 8), [Text.UTF8Encoding]::new($false))
Remove-Item -LiteralPath $guiSettingsOutput -ErrorAction SilentlyContinue
$guiSettingsProcess = Start-Process -FilePath $gui -WorkingDirectory $repo -ArgumentList @('--smoke-settings', ('"' + $guiSettings + '"'), ('"' + $guiSettingsOutput + '"')) -Wait -PassThru -WindowStyle Hidden
if ($guiSettingsProcess.ExitCode -ne 0 -or -not (Test-Path -LiteralPath $guiSettingsOutput) -or
    -not ((Get-Content -LiteralPath $guiSettingsOutput -Raw).Contains('sunrise'))) {
  throw 'MiniLLMGui tuning settings smoke test failed.'
}
if ($WithMedia) {
  & (Join-Path $PSScriptRoot 'setup.ps1') -DownloadProjector -DownloadAudioTestModel
  $visionFixture = Join-Path $repo "$outputFolder/vision-red-square.png"
  $image = [Drawing.Bitmap]::new(64, 64)
  $draw = [Drawing.Graphics]::FromImage($image)
  try {
    $draw.Clear([Drawing.Color]::White)
    $draw.FillRectangle([Drawing.Brushes]::Red, 8, 8, 48, 48)
    $image.Save($visionFixture, [Drawing.Imaging.ImageFormat]::Png)
  } finally {
    $draw.Dispose()
    $image.Dispose()
  }
  $audioFixture = Join-Path $repo "$outputFolder/asr-hallo-welt.wav"
  $speech = New-Object -ComObject SAPI.SpVoice
  $speechStream = New-Object -ComObject SAPI.SpFileStream
  $speechStream.Open($audioFixture, 3, $false)
  try {
    $speech.AudioOutputStream = $speechStream
    $null = $speech.Speak('Hallo Welt.')
  } finally {
    $speechStream.Close()
  }
  $media = Join-Path $repo "$outputFolder/llm_media.exe"
  & $compiler (Join-Path $repo 'tests/llm_media.ml') $media -I $imports --target windows-x64 @gpuOptions
  if ($LASTEXITCODE -ne 0) { throw 'MiniLang media test compilation failed.' }
  & $media ([IO.Path]::GetFullPath($ModelPath)) `
    (Join-Path $repo 'build/mmproj-Qwen_Qwen3.5-2B-bf16.gguf') `
    $visionFixture `
    (Join-Path $repo 'build/Qwen3-ASR-0.6B-Q8_0.gguf') `
    (Join-Path $repo 'build/mmproj-Qwen3-ASR-0.6B-Q8_0.gguf') `
    $audioFixture
  if ($LASTEXITCODE -ne 0) { throw 'MiniLang media integration test failed.' }
  function Start-IsolatedMediaSmoke {
    param([string[]]$Arguments)
    $savedAppData = $env:APPDATA
    $env:APPDATA = Join-Path $repo ("$outputFolder/media-" + [guid]::NewGuid().ToString("N").Substring(0, 8))
    try {
      [IO.Directory]::CreateDirectory($env:APPDATA) | Out-Null
      return Start-Process -FilePath $gui -WorkingDirectory $repo -ArgumentList $Arguments -Wait -PassThru -WindowStyle Hidden
    } finally {
      $env:APPDATA = $savedAppData
    }
  }
  $imageOutput = Join-Path $repo "$outputFolder/gui_image_smoke_test.txt"
  Remove-Item -LiteralPath $imageOutput -ErrorAction SilentlyContinue
  $imageProcess = Start-IsolatedMediaSmoke -Arguments @('--smoke-image', ('"' + [IO.Path]::GetFullPath($ModelPath) + '"'), ('"' + (Join-Path $repo 'build/mmproj-Qwen_Qwen3.5-2B-bf16.gguf') + '"'), ('"' + $visionFixture + '"'), ('"' + $imageOutput + '"'))
  if ($imageProcess.ExitCode -ne 0 -or -not (Test-Path -LiteralPath $imageOutput) -or
      (Get-Content -LiteralPath $imageOutput -Raw) -notmatch 'red') {
    throw 'MiniLLMGui image smoke test failed.'
  }
  $wrongMediaOutput = Join-Path $repo "$outputFolder/gui_wrong_media_smoke_test.txt"
  Remove-Item -LiteralPath $wrongMediaOutput -ErrorAction SilentlyContinue
  $wrongMediaProcess = Start-IsolatedMediaSmoke -Arguments @('--smoke-audio', ('"' + [IO.Path]::GetFullPath($ModelPath) + '"'), ('"' + (Join-Path $repo 'build/mmproj-Qwen_Qwen3.5-2B-bf16.gguf') + '"'), ('"' + $audioFixture + '"'), ('"' + $wrongMediaOutput + '"'))
  if (-not (Test-Path -LiteralPath $wrongMediaOutput) -or
      -not ((Get-Content -LiteralPath $wrongMediaOutput -Raw).Contains('kein Audio'))) {
    throw 'MiniLLMGui media capability check failed.'
  }
  $audioOutput = Join-Path $repo "$outputFolder/gui_audio_smoke_test.txt"
  Remove-Item -LiteralPath $audioOutput -ErrorAction SilentlyContinue
  $audioProcess = Start-IsolatedMediaSmoke -Arguments @('--smoke-audio', ('"' + (Join-Path $repo 'build/Qwen3-ASR-0.6B-Q8_0.gguf') + '"'), ('"' + (Join-Path $repo 'build/mmproj-Qwen3-ASR-0.6B-Q8_0.gguf') + '"'), ('"' + $audioFixture + '"'), ('"' + $audioOutput + '"'))
  if ($audioProcess.ExitCode -ne 0 -or -not (Test-Path -LiteralPath $audioOutput) -or
      (Get-Content -LiteralPath $audioOutput -Raw) -notmatch 'Hallo Welt' -or
      (Get-Content -LiteralPath $audioOutput -Raw).Contains('<asr_text>')) {
    throw 'MiniLLMGui audio smoke test failed.'
  }
}
