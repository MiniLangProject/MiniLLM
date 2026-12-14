# Opt-in Windows GPU integration test. Downloads a small model when needed.
[CmdletBinding()]
param([string]$ModelPath = '', [string]$CompilerRoot = '', [switch]$WithMedia, [switch]$WithHubDownload, [switch]$WithQwen3)

$ErrorActionPreference = 'Stop'
$repo = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
if ($ModelPath -eq '') {
  & (Join-Path $PSScriptRoot 'setup.ps1') -DownloadTestModel
  $ModelPath = Join-Path $repo 'build/Qwen_Qwen3.5-2B-Q4_K_M.gguf'
}
if (-not (Test-Path -LiteralPath $ModelPath)) { throw "Missing GGUF model: $ModelPath" }
. (Join-Path $PSScriptRoot 'compiler.ps1')
$compilerRoot = Resolve-MiniLangCompilerRoot -Path $CompilerRoot
$compiler = Join-Path $compilerRoot 'build/mlc_win64.exe'
$imports = Prepare-MiniLLMImports -RepositoryRoot $repo -CompilerRoot $compilerRoot
[IO.Directory]::CreateDirectory((Join-Path $repo 'build/windows-x64')) | Out-Null
$runtimeOptions = @('--gc-concurrent', '--gc-limit', '256m', '--heap-reserve', '24g')
$cpuBatchTest = Join-Path $repo 'build/windows-x64/llm_cpu_batch_smoke.exe'
& $compiler (Join-Path $repo 'tests/llm_cpu_batch_smoke.ml') $cpuBatchTest -I $imports --target windows-x64 @runtimeOptions
if ($LASTEXITCODE -ne 0) { throw 'MiniLang CPU batch smoke compilation failed.' }
& $cpuBatchTest
if ($LASTEXITCODE -ne 0) { throw 'MiniLang CPU batch and workers smoke test failed.' }
$vulkanOptions = $runtimeOptions + @('-DMLLM_MINILANG_VULKAN=1')
$vulkanTest = Join-Path $repo 'build/windows-x64/llm_vulkan_smoke.exe'
& $compiler (Join-Path $repo 'tests/llm_vulkan_smoke.ml') $vulkanTest -I $imports --target windows-x64 @vulkanOptions
if ($LASTEXITCODE -ne 0) { throw 'MiniLang Vulkan smoke compilation failed.' }
& $vulkanTest
if ($LASTEXITCODE -ne 0) { throw 'MiniLang Vulkan compute smoke test failed.' }
$ggufTest = Join-Path $repo 'build/windows-x64/llm_gguf_smoke.exe'
& $compiler (Join-Path $repo 'tests/llm_gguf_smoke.ml') $ggufTest -I $imports --target windows-x64 @vulkanOptions
if ($LASTEXITCODE -ne 0) { throw 'MiniLang GGUF smoke compilation failed.' }
& $ggufTest ([IO.Path]::GetFullPath($ModelPath))
if ($LASTEXITCODE -ne 0) { throw 'MiniLang GGUF smoke test failed.' }
$executable = Join-Path $repo 'build/windows-x64/llm_native_smoke.exe'
& $compiler (Join-Path $repo 'tests/llm_native_smoke.ml') $executable -I $imports --target windows-x64 @vulkanOptions
if ($LASTEXITCODE -ne 0) { throw 'MiniLang LLM smoke compilation failed.' }
& $executable ([IO.Path]::GetFullPath($ModelPath))
if ($LASTEXITCODE -ne 0) { throw 'MiniLang LLM GPU smoke test failed.' }
$agent = Join-Path $repo 'build/windows-x64/llm_chat_agent.exe'
& $compiler (Join-Path $repo 'tests/llm_chat_agent.ml') $agent -I $imports --target windows-x64 @vulkanOptions
if ($LASTEXITCODE -ne 0) { throw 'MiniLang chat/agent test compilation failed.' }
Push-Location $repo
try {
  & $agent ([IO.Path]::GetFullPath($ModelPath)) (Join-Path $repo 'examples/chat.json') (Join-Path $repo 'examples/chat.xml')
  if ($LASTEXITCODE -ne 0) { throw 'MiniLang chat/agent integration test failed.' }
} finally {
  Pop-Location
}
$restore = Join-Path $repo 'build/windows-x64/llm_restore_smoke.exe'
& $compiler (Join-Path $repo 'tests/llm_restore_smoke.ml') $restore -I $imports --target windows-x64 @vulkanOptions
if ($LASTEXITCODE -ne 0) { throw 'MiniLang chat restore smoke compilation failed.' }
& $restore ([IO.Path]::GetFullPath($ModelPath)) (Join-Path $repo 'build/windows-x64/restore-smoke.json')
if ($LASTEXITCODE -ne 0) { throw 'MiniLang chat restore smoke test failed.' }
$reasoning = Join-Path $repo 'build/windows-x64/llm_reasoning_smoke.exe'
& $compiler (Join-Path $repo 'tests/llm_reasoning_smoke.ml') $reasoning -I $imports --target windows-x64 @vulkanOptions
if ($LASTEXITCODE -ne 0) { throw 'MiniLang reasoning smoke compilation failed.' }
& $reasoning ([IO.Path]::GetFullPath($ModelPath))
if ($LASTEXITCODE -ne 0) { throw 'MiniLang reasoning smoke test failed.' }
$projectTest = Join-Path $repo 'build/windows-x64/llm_projects_smoke.exe'
& $compiler (Join-Path $repo 'tests/llm_projects_smoke.ml') $projectTest -I $imports --target windows-x64 @vulkanOptions
if ($LASTEXITCODE -ne 0) { throw 'MiniLang project smoke compilation failed.' }
$fixture = Join-Path $repo 'build/windows-x64/project-fixture'
[IO.Directory]::CreateDirectory($fixture) | Out-Null
[IO.File]::WriteAllText((Join-Path $fixture 'notes.txt'), 'Project file')
$projectAppData = Join-Path $repo ('build/windows-x64/project-appdata-' + [guid]::NewGuid().ToString('N'))
[IO.Directory]::CreateDirectory($projectAppData) | Out-Null
$previousAppData = $env:APPDATA
try {
  $env:APPDATA = $projectAppData
  & $projectTest $fixture
  if ($LASTEXITCODE -ne 0) { throw 'MiniLang project smoke test failed.' }
} finally {
  $env:APPDATA = $previousAppData
}
$accessTest = Join-Path $repo 'build/windows-x64/llm_access_smoke.exe'
& $compiler (Join-Path $repo 'tests/llm_access_smoke.ml') $accessTest -I $imports --target windows-x64 @vulkanOptions
if ($LASTEXITCODE -ne 0) { throw 'MiniLang access smoke compilation failed.' }
& $accessTest $fixture
if ($LASTEXITCODE -ne 0) { throw 'MiniLang access smoke test failed.' }
$moduleFixture = Join-Path $repo 'build/windows-x64/module-example'
[IO.Directory]::CreateDirectory($moduleFixture) | Out-Null
$moduleExe = Join-Path $moduleFixture 'text_stats.exe'
& $compiler (Join-Path $repo 'modules/text_stats/text_stats.ml') $moduleExe -I $imports --target windows-x64 @vulkanOptions
if ($LASTEXITCODE -ne 0) { throw 'MiniLang example module compilation failed.' }
Copy-Item -LiteralPath (Join-Path $repo 'modules/text_stats/module.json') -Destination (Join-Path $moduleFixture 'module.json') -Force
$moduleTest = Join-Path $repo 'build/windows-x64/llm_modules_smoke.exe'
& $compiler (Join-Path $repo 'tests/llm_modules_smoke.ml') $moduleTest -I $imports --target windows-x64 @vulkanOptions
if ($LASTEXITCODE -ne 0) { throw 'MiniLang module smoke compilation failed.' }
$moduleAppData = Join-Path $repo ('build/windows-x64/module-appdata-' + [guid]::NewGuid().ToString('N'))
[IO.Directory]::CreateDirectory($moduleAppData) | Out-Null
try {
  $env:APPDATA = $moduleAppData
  & $moduleTest (Join-Path $moduleFixture 'module.json')
  if ($LASTEXITCODE -ne 0) { throw 'MiniLang module smoke test failed.' }
} finally {
  $env:APPDATA = $previousAppData
}
$context = Join-Path $repo 'build/windows-x64/llm_context.exe'
& $compiler (Join-Path $repo 'tests/llm_context.ml') $context -I $imports --target windows-x64 @vulkanOptions
if ($LASTEXITCODE -ne 0) { throw 'MiniLang context test compilation failed.' }
& $context ([IO.Path]::GetFullPath($ModelPath))
if ($LASTEXITCODE -ne 0) { throw 'MiniLang context integration test failed.' }
$limits = Join-Path $repo 'build/windows-x64/llm_limits.exe'
& $compiler (Join-Path $repo 'tests/llm_limits.ml') $limits -I $imports --target windows-x64 @vulkanOptions
if ($LASTEXITCODE -ne 0) { throw 'MiniLang generation limits test compilation failed.' }
& $limits ([IO.Path]::GetFullPath($ModelPath))
if ($LASTEXITCODE -ne 0) { throw 'MiniLang generation limits test failed.' }
$stream = Join-Path $repo 'build/windows-x64/llm_agent_stream.exe'
& $compiler (Join-Path $repo 'tests/llm_agent_stream.ml') $stream -I $imports --target windows-x64 @vulkanOptions
if ($LASTEXITCODE -ne 0) { throw 'MiniLang agent streaming test compilation failed.' }
& $stream ([IO.Path]::GetFullPath($ModelPath)) (Join-Path $repo 'build/windows-x64/agent_stream_test.json')
if ($LASTEXITCODE -ne 0) { throw 'MiniLang agent streaming test failed.' }
$cli = Join-Path $repo 'build/windows-x64/MiniLLCli.exe'
& $compiler (Join-Path $repo 'apps/MiniLLCli.ml') $cli -I $imports --target windows-x64 @vulkanOptions
if ($LASTEXITCODE -ne 0) { throw 'MiniLLCli compilation failed.' }
& $cli --help | Out-Null
if ($LASTEXITCODE -ne 0) { throw 'MiniLLCli smoke test failed.' }
if ($WithQwen3) {
  & (Join-Path $PSScriptRoot 'setup.ps1') -DownloadQwen3TestModel
  $qwen3 = Join-Path $repo 'build/Qwen3-0.6B-Q5_0.gguf'
  $qwen3Output = @('Say only the word sunrise. /no_think', '/exit') | & $cli --model $qwen3 --max-tokens 12
  if ($LASTEXITCODE -ne 0 -or ($qwen3Output -join "`n") -notmatch '\bsunrise\b' -or
      $qwen3Output -notcontains 'Execution backend vulkan-graph') { throw 'Qwen3 Q5_0 Vulkan graph inference failed.' }
  & $cpuBatchTest $qwen3
  if ($LASTEXITCODE -ne 0) { throw 'Qwen3 Q5_0 threaded CPU inference failed.' }
}
$gui = Join-Path $repo 'build/windows-x64/MiniLLMGui.exe'
& $compiler (Join-Path $repo 'apps/MiniLLMGui.ml') $gui -I $imports --target windows-x64 --subsystem windows @vulkanOptions
if ($LASTEXITCODE -ne 0) { throw 'MiniLLMGui compilation failed.' }
$guiLayoutOutput = Join-Path $repo 'build/windows-x64/gui_layout_smoke_test.txt'
Remove-Item -LiteralPath $guiLayoutOutput -ErrorAction SilentlyContinue
$layoutAppData = Join-Path $repo ('build/windows-x64/layout-appdata-' + [guid]::NewGuid().ToString('N'))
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
$previewImage = Join-Path $repo 'build/windows-x64/preview-fixture.png'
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
$attachmentAppData = Join-Path $repo ('build/windows-x64/attachment-appdata-' + [guid]::NewGuid().ToString('N'))
[IO.Directory]::CreateDirectory($attachmentAppData) | Out-Null
$previousAppData = $env:APPDATA
try {
  $env:APPDATA = $attachmentAppData
  foreach ($case in @(
    @{ Mode = '--smoke-preview'; Input = $previewImage },
    @{ Mode = '--smoke-file'; Input = (Join-Path $fixture 'notes.txt') },
    @{ Mode = '--smoke-scroll'; Input = '' }
  )) {
    $resultPath = Join-Path $repo ('build/windows-x64/' + $case.Mode.TrimStart('-') + '-result.txt')
    Remove-Item -LiteralPath $resultPath -ErrorAction SilentlyContinue
    $arguments = @($case.Mode)
    if ($case.Input -ne '') { $arguments += '"' + $case.Input + '"' }
    $arguments += '"' + $resultPath + '"'
    $process = Start-Process -FilePath $gui -WorkingDirectory $repo -ArgumentList $arguments -Wait -PassThru -WindowStyle Hidden
    $expected = 'attachment ok'
    if ($case.Mode -eq '--smoke-scroll') { $expected = 'scroll ok' }
    if ($process.ExitCode -ne 0 -or -not (Test-Path -LiteralPath $resultPath) -or
        -not ((Get-Content -LiteralPath $resultPath -Raw).Contains($expected))) {
      throw "MiniLLMGui attachment/scroll smoke test failed: $($case.Mode)"
    }
  }
} finally {
  $env:APPDATA = $previousAppData
}
$appDataTestRoot = Join-Path $repo 'build/windows-x64/appdata-smoke'
New-Item -ItemType Directory -Force -Path $appDataTestRoot | Out-Null
$guiAppDataOutput = Join-Path $repo 'build/windows-x64/gui_appdata_smoke_test.txt'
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
if ($WithHubDownload) {
  $hubAppData = Join-Path $repo 'build/windows-x64/hub-smoke-appdata'
  New-Item -ItemType Directory -Force -Path $hubAppData | Out-Null
  $hubOutput = Join-Path $repo 'build/windows-x64/gui_hub_smoke_test.txt'
  Remove-Item -LiteralPath $hubOutput -ErrorAction SilentlyContinue
  try {
    $env:APPDATA = $hubAppData
    $hubProcess = Start-Process -FilePath $gui -WorkingDirectory $repo -ArgumentList @('--smoke-hub', 'tensorblock/tinyllama-15M-GGUF', 'tinyllama-15M-Q2_K.gguf', ('"' + $hubOutput + '"')) -Wait -PassThru -WindowStyle Hidden
  } finally {
    $env:APPDATA = $previousAppData
  }
  $hubModel = Join-Path $hubAppData 'MiniLLM/Models/tensorblock--tinyllama-15M-GGUF/tinyllama-15M-Q2_K.gguf'
  if ($hubProcess.ExitCode -ne 0 -or -not (Test-Path -LiteralPath $hubModel) -or
      -not (Test-Path -LiteralPath $hubOutput) -or
      -not ((Get-Content -LiteralPath $hubOutput -Raw).Contains($hubModel)) -or
      (Get-Item -LiteralPath $hubModel).Length -lt 1000000) {
    throw 'MiniLLMGui Hugging Face download smoke test failed.'
  }
}
$guiOutput = Join-Path $repo 'build/windows-x64/gui_smoke_test.txt'
Remove-Item -LiteralPath $guiOutput -ErrorAction SilentlyContinue
$guiProcess = Start-Process -FilePath $gui -WorkingDirectory $repo -ArgumentList @('--smoke', ('"' + [IO.Path]::GetFullPath($ModelPath) + '"'), ('"' + $guiOutput + '"')) -Wait -PassThru -WindowStyle Hidden
if ($guiProcess.ExitCode -ne 0 -or -not (Test-Path -LiteralPath $guiOutput) -or
    -not ((Get-Content -LiteralPath $guiOutput -Raw).Contains('sunrise'))) {
  throw 'MiniLLMGui chat smoke test failed.'
}
$fileChatOutput = Join-Path $repo 'build/windows-x64/gui_file_chat_smoke.txt'
$fileChatSave = Join-Path $repo 'build/windows-x64/gui_file_chat_saved.json'
$fileChatAppData = Join-Path $repo ('build/windows-x64/file-chat-appdata-' + [guid]::NewGuid().ToString('N'))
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
    -not ((Get-Content -LiteralPath $fileChatOutput -Raw).Contains('Datei: notes.txt'))) {
  throw 'MiniLLMGui file chat smoke test failed.'
}
$fileChatDocument = Get-Content -LiteralPath $fileChatSave -Raw | ConvertFrom-Json
if ($fileChatDocument.messages[0].filePaths[0] -ne (Join-Path $fixture 'notes.txt') -or
    $fileChatDocument.messages[0].displayContent -notlike '*Which words*' -or
    $fileChatDocument.messages[0].content -notlike '*Project file*') {
  throw 'MiniLLMGui file attachment persistence failed.'
}
$guiToolOutput = Join-Path $repo 'build/windows-x64/gui_tool_smoke_test.txt'
Remove-Item -LiteralPath $guiToolOutput -ErrorAction SilentlyContinue
$guiToolProcess = Start-Process -FilePath $gui -WorkingDirectory $repo -ArgumentList @('--smoke-tool', ('"' + [IO.Path]::GetFullPath($ModelPath) + '"'), ('"' + $guiToolOutput + '"')) -Wait -PassThru -WindowStyle Hidden
if ($guiToolProcess.ExitCode -ne 0 -or -not (Test-Path -LiteralPath $guiToolOutput)) {
  throw 'MiniLLMGui tool-call smoke test failed.'
}
$guiToolTranscript = Get-Content -LiteralPath $guiToolOutput -Raw
if (-not $guiToolTranscript.Contains('[Tool: add_numbers]') -or
    $guiToolTranscript -notmatch '(?s)\[Ergebnis: 40\.75\].*40\.75') {
  throw 'MiniLLMGui did not execute the MiniLang tool and use its result.'
}
$guiCancelOutput = Join-Path $repo 'build/windows-x64/gui_cancel_smoke_test.txt'
Remove-Item -LiteralPath $guiCancelOutput -ErrorAction SilentlyContinue
$guiCancelProcess = Start-Process -FilePath $gui -WorkingDirectory $repo -ArgumentList @('--smoke-cancel', ('"' + [IO.Path]::GetFullPath($ModelPath) + '"'), ('"' + $guiCancelOutput + '"')) -Wait -PassThru -WindowStyle Hidden
if ($guiCancelProcess.ExitCode -ne 0 -or -not (Test-Path -LiteralPath $guiCancelOutput) -or
    -not ((Get-Content -LiteralPath $guiCancelOutput -Raw).Contains('[Abgebrochen]')) -or
    -not ((Get-Content -LiteralPath $guiCancelOutput -Raw).Contains('sunrise'))) {
  throw 'MiniLLMGui cancel/resume smoke test failed.'
}
$guiSavedChat = Join-Path $repo 'build/windows-x64/gui_saved_chat.json'
$guiSaveOutput = Join-Path $repo 'build/windows-x64/gui_save_load_smoke_test.txt'
Remove-Item -LiteralPath $guiSavedChat, $guiSaveOutput -ErrorAction SilentlyContinue
$guiSaveProcess = Start-Process -FilePath $gui -WorkingDirectory $repo -ArgumentList @('--smoke-save-load', ('"' + [IO.Path]::GetFullPath($ModelPath) + '"'), ('"' + $guiSaveOutput + '"'), ('"' + $guiSavedChat + '"')) -Wait -PassThru -WindowStyle Hidden
if ($guiSaveProcess.ExitCode -ne 0 -or -not (Test-Path -LiteralPath $guiSavedChat) -or
    -not (Test-Path -LiteralPath $guiSaveOutput) -or
    -not ((Get-Content -LiteralPath $guiSaveOutput -Raw).Contains('sunrise')) -or
    (Get-Content -LiteralPath $guiSaveOutput -Raw).Contains('load failed') -or
    (Get-Content -LiteralPath $guiSaveOutput -Raw).Contains('save failed')) {
  throw 'MiniLLMGui save/load smoke test failed.'
}
$guiSettings = Join-Path $repo 'build/windows-x64/gui_tuning_settings.json'
$guiSettingsOutput = Join-Path $repo 'build/windows-x64/gui_settings_smoke_test.txt'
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
  $visionFixture = Join-Path $repo 'build/windows-x64/vision-red-square.png'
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
  $audioFixture = Join-Path $repo 'build/windows-x64/asr-hallo-welt.wav'
  $speech = New-Object -ComObject SAPI.SpVoice
  $speechStream = New-Object -ComObject SAPI.SpFileStream
  $speechStream.Open($audioFixture, 3, $false)
  try {
    $speech.AudioOutputStream = $speechStream
    $null = $speech.Speak('Hallo Welt.')
  } finally {
    $speechStream.Close()
  }
  $media = Join-Path $repo 'build/windows-x64/llm_media.exe'
  & $compiler (Join-Path $repo 'tests/llm_media.ml') $media -I $imports --target windows-x64 @vulkanOptions
  if ($LASTEXITCODE -ne 0) { throw 'MiniLang media test compilation failed.' }
  & $media ([IO.Path]::GetFullPath($ModelPath)) `
    (Join-Path $repo 'build/mmproj-Qwen_Qwen3.5-2B-bf16.gguf') `
    $visionFixture `
    (Join-Path $repo 'build/Qwen3-ASR-0.6B-Q8_0.gguf') `
    (Join-Path $repo 'build/mmproj-Qwen3-ASR-0.6B-Q8_0.gguf') `
    $audioFixture
  if ($LASTEXITCODE -ne 0) { throw 'MiniLang media integration test failed.' }
  $imageOutput = Join-Path $repo 'build/windows-x64/gui_image_smoke_test.txt'
  Remove-Item -LiteralPath $imageOutput -ErrorAction SilentlyContinue
  $imageProcess = Start-Process -FilePath $gui -WorkingDirectory $repo -ArgumentList @('--smoke-image', ('"' + [IO.Path]::GetFullPath($ModelPath) + '"'), ('"' + (Join-Path $repo 'build/mmproj-Qwen_Qwen3.5-2B-bf16.gguf') + '"'), ('"' + $visionFixture + '"'), ('"' + $imageOutput + '"')) -Wait -PassThru -WindowStyle Hidden
  if ($imageProcess.ExitCode -ne 0 -or -not (Test-Path -LiteralPath $imageOutput) -or
      (Get-Content -LiteralPath $imageOutput -Raw) -notmatch 'red') {
    throw 'MiniLLMGui image smoke test failed.'
  }
  $wrongMediaOutput = Join-Path $repo 'build/windows-x64/gui_wrong_media_smoke_test.txt'
  Remove-Item -LiteralPath $wrongMediaOutput -ErrorAction SilentlyContinue
  $wrongMediaProcess = Start-Process -FilePath $gui -WorkingDirectory $repo -ArgumentList @('--smoke-audio', ('"' + [IO.Path]::GetFullPath($ModelPath) + '"'), ('"' + (Join-Path $repo 'build/mmproj-Qwen_Qwen3.5-2B-bf16.gguf') + '"'), ('"' + $audioFixture + '"'), ('"' + $wrongMediaOutput + '"')) -Wait -PassThru -WindowStyle Hidden
  if ($wrongMediaProcess.ExitCode -eq 0 -or -not (Test-Path -LiteralPath $wrongMediaOutput) -or
      -not ((Get-Content -LiteralPath $wrongMediaOutput -Raw).Contains('kein Audio'))) {
    throw 'MiniLLMGui media capability check failed.'
  }
  $audioOutput = Join-Path $repo 'build/windows-x64/gui_audio_smoke_test.txt'
  Remove-Item -LiteralPath $audioOutput -ErrorAction SilentlyContinue
  $audioProcess = Start-Process -FilePath $gui -WorkingDirectory $repo -ArgumentList @('--smoke-audio', ('"' + (Join-Path $repo 'build/Qwen3-ASR-0.6B-Q8_0.gguf') + '"'), ('"' + (Join-Path $repo 'build/mmproj-Qwen3-ASR-0.6B-Q8_0.gguf') + '"'), ('"' + $audioFixture + '"'), ('"' + $audioOutput + '"')) -Wait -PassThru -WindowStyle Hidden
  if ($audioProcess.ExitCode -ne 0 -or -not (Test-Path -LiteralPath $audioOutput) -or
      (Get-Content -LiteralPath $audioOutput -Raw) -notmatch 'Hallo Welt' -or
      (Get-Content -LiteralPath $audioOutput -Raw).Contains('<asr_text>')) {
    throw 'MiniLLMGui audio smoke test failed.'
  }
}
