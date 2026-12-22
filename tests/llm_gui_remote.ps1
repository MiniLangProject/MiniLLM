# Verify profile persistence, DPAPI, and SSE using a loopback-only server.
param(
  [Parameter(Mandatory)] [string]$Gui,
  [Parameter(Mandatory)] [string]$OutputDirectory,
  [ValidateRange(0,8192)] [int]$MaxTokens = 0,
  [switch]$Tools,
  [switch]$Revoke
)

$ErrorActionPreference = 'Stop'
if ($Tools -and $Revoke) { throw 'Choose Tools or Revoke.' }
$root = Join-Path $OutputDirectory "remote-$([guid]::NewGuid().ToString('N'))"
New-Item -ItemType Directory -Path $root | Out-Null
$probe = [Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback, 0)
$probe.Start()
$port = $probe.LocalEndpoint.Port
$probe.Stop()
$ready = Join-Path $root 'ready'
$requestSeen = Join-Path $root 'request-seen'
$server = Start-Job -ArgumentList $port, $ready, $requestSeen, $MaxTokens, ([bool]$Tools), ([bool]$Revoke) -ScriptBlock {
  param($port, $ready, $requestSeen, $maxTokens, $tools, $revoke)
  $ErrorActionPreference = 'Stop'
  $http = [Net.HttpListener]::new()
  $http.Prefixes.Add("http://127.0.0.1:$port/")
  $http.Start()
  [IO.File]::WriteAllText($ready, 'ready')
  function Send-Frames($context, $frames) {
    $context.Response.ContentType = 'text/event-stream; charset=utf-8'
    $newline = [string][char]10
    $data = [Text.Encoding]::UTF8.GetBytes(($frames -join ($newline + $newline)) + $newline)
    $context.Response.ContentLength64 = $data.Length
    $context.Response.OutputStream.Write($data, 0, $data.Length)
    $context.Response.Close()
  }
  function Read-Request($context) {
    $reader = [IO.StreamReader]::new($context.Request.InputStream)
    try { return $reader.ReadToEnd() | ConvertFrom-Json } finally { $reader.Dispose() }
  }
  try {
    $context = $http.GetContext()
    $req = $context.Request
    $body = Read-Request $context
    $hasLimit = $null -ne $body.PSObject.Properties['max_tokens']
    if ($req.HttpMethod -ne 'POST' -or $req.Url.AbsolutePath -ne '/v1/chat/completions' -or
        $req.Headers['Authorization'] -ne 'Bearer minillm-smoke-key' -or
        $body.model -ne 'mock/unicode' -or $body.messages[-1].content -notmatch 'sunrise' -or !$body.stream -or
        ($maxTokens -eq 0 -and $hasLimit) -or ($maxTokens -gt 0 -and (!$hasLimit -or $body.max_tokens -ne $maxTokens))) {
      $context.Response.StatusCode = 400
      $context.Response.Close()
      throw 'Unexpected remote request.'
    }
    if ($tools) {
      $offered = @($body.tools | ForEach-Object { $_.function.name })
      if ($offered -notcontains 'read_project_file' -or $offered -notcontains 'apply_project_edit' -or
          $offered -notcontains 'update_work_plan' -or $offered -contains 'web_search' -or $offered -contains 'list_allowed_files') {
        throw 'Remote tool definitions ignored the chat permissions.'
      }
      Send-Frames $context @(
        'data: {"choices":[{"delta":{"tool_calls":[{"index":0,"id":"read","type":"function","function":{"name":"read_project_file","arguments":"{\"path\":"}},{"index":1,"id":"edit","type":"function","function":{"name":"apply_project_edit","arguments":"{\"path\":\"notes.txt\",\"before\":\"before\",\"after\":\"after\"}"}}]}}]}',
        'data: {"choices":[{"delta":{"tool_calls":[{"index":0,"function":{"arguments":"\"notes.txt\"}"}}]},"finish_reason":"tool_calls"}]}',
        'data: [DONE]'
      )
      $context = $http.GetContext()
      $followup = Read-Request $context
      $requested = $followup.messages[-3].tool_calls
      if ($requested.Count -ne 2 -or $requested[0].id -ne 'read' -or $requested[1].id -ne 'edit' -or
          $followup.messages[-2].role -ne 'tool' -or $followup.messages[-2].tool_call_id -ne 'read' -or
          $followup.messages[-2].content -ne 'before' -or $followup.messages[-1].role -ne 'tool' -or
          $followup.messages[-1].tool_call_id -ne 'edit' -or $followup.messages[-1].content -notmatch 'after') {
        throw 'Remote follow-up did not preserve the calls and their results.'
      }
    } elseif ($revoke) {
      $offered = @($body.tools | ForEach-Object { $_.function.name })
      if ($offered -notcontains 'update_work_plan' -or $offered -contains 'read_project_file' -or
          ($body.messages | ConvertTo-Json -Depth 9 -Compress) -match 'tool_call_id|tool_calls|private-fixture-content') {
        throw 'Revoked project tools or their history reached the provider.'
      }
    } elseif ($null -ne $body.PSObject.Properties['tools']) {
      throw 'Tool schemas were sent without remote permission.'
    }
    [IO.File]::WriteAllText($requestSeen, 'ok')
    $context.Response.ContentType = 'text/event-stream; charset=utf-8'
    $frames = @(
      'data: {"choices":[{"delta":{"content":"Gr\u00fc\u00dfe, "},"finish_reason":null}]}',
      'data: {"choices":[{"delta":{"content":"sch\u00f6n \ud83d\ude00"},"finish_reason":null}]}',
      'data: {"choices":[{"delta":{},"finish_reason":"stop"}]}',
      'data: {"choices":[],"usage":{"prompt_tokens":10,"completion_tokens":6}}',
      'data: [DONE]'
    )
    Send-Frames $context $frames
  } finally { $http.Close() }
}

$previousAppData = $env:APPDATA
try {
  for ($i = 0; $i -lt 100 -and !(Test-Path -LiteralPath $ready); $i++) {
    Start-Sleep -Milliseconds 100
  }
  if (!(Test-Path -LiteralPath $ready)) { Receive-Job $server; throw 'Remote fixture did not start.' }
  $env:APPDATA = $root
  if ($Tools -or $Revoke) {
    $profileRoot = Join-Path $root 'MiniLLM'
    $projectRoot = Join-Path $root 'fixture-project'
    [IO.Directory]::CreateDirectory($profileRoot) | Out-Null
    [IO.Directory]::CreateDirectory($projectRoot) | Out-Null
    [IO.File]::WriteAllText((Join-Path $projectRoot 'notes.txt'), 'before')
    $projectId = [guid]::NewGuid().ToString()
    $workspace = @{
      version = 1
      activeProjectId = $projectId
      projects = @(@{ id = $projectId; name = 'Fixture'; folder = $projectRoot })
      defaultPolicy = @{
        tools = @('read_project_file', 'write_project_file')
        plugins = @('project_files', 'project_work')
        remoteTools = $true
      }
    }
    if ($Revoke) {
      $id = [guid]::NewGuid().ToString()
      $workspace.activeChatId = $id
      $workspace.chats = @(@{
        id = $id; title = 'Existing chat'; projectId = $projectId
        policy = @{ tools = @('read_project_file'); plugins = @('project_work'); remoteTools = $true }
      })
      $historyRoot = Join-Path $profileRoot 'Chats'
      [IO.Directory]::CreateDirectory($historyRoot) | Out-Null
      $history = @{
        version = 1; modelPath = "remote:http://127.0.0.1:$port/v1|mock/unicode"; profile = 'remote'; summary = ''
        messages = @(
          @{ role = 'user'; content = 'Read notes'; mediaPaths = @() },
          @{ role = 'assistant'; content = ''; mediaPaths = @(); remoteCalls = '[{"id":"prior","type":"function","function":{"name":"read_project_file","arguments":"{\"path\":\"notes.txt\"}"}}]' },
          @{ role = 'tool'; content = 'private-fixture-content'; mediaPaths = @(); remoteCallId = 'prior' },
          @{ role = 'assistant'; content = 'Done'; mediaPaths = @() }
        )
      }
      [IO.File]::WriteAllText((Join-Path $historyRoot "$id.json"), ($history | ConvertTo-Json -Depth 8))
    }
    [IO.File]::WriteAllText((Join-Path $profileRoot 'workspace.json'), ($workspace | ConvertTo-Json -Depth 8))
  }
  $config = Join-Path $root 'remote.json'
  $output = Join-Path $root 'result.txt'
  $settings = @{ remoteEndpoint = "http://127.0.0.1:$port/v1"; remoteModel = 'mock/unicode' }
  if ($MaxTokens -gt 0) { $settings.maxTokens = $MaxTokens }
  $json = $settings | ConvertTo-Json
  [IO.File]::WriteAllText($config, $json, [Text.UTF8Encoding]::new($false))
  $proc = Start-Process -FilePath $Gui -ArgumentList @('--smoke-remote', ('"' + $config + '"'), ('"' + $output + '"')) -PassThru -WindowStyle Hidden
  if (!$proc.WaitForExit(60000)) {
    Stop-Process -Id $proc.Id
    throw "Remote GUI timed out. Artifacts are in $root."
  }
  Receive-Job $server
  $expected = "Gr$([char]0xFC)$([char]0xDF)e, sch$([char]0xF6)n $([char]::ConvertFromUtf32(0x1F600))"
  if ($proc.ExitCode -ne 0 -or !(Test-Path -LiteralPath $requestSeen) -or
      !(Test-Path -LiteralPath $output) -or ![IO.File]::ReadAllText($output).Contains($expected)) {
    throw "Remote profile or streamed response failed. Artifacts are in $root."
  }
  $profiles = [IO.File]::ReadAllText((Join-Path $root 'MiniLLM/model-profiles.json'))
  $workspace = [IO.File]::ReadAllText((Join-Path $root 'MiniLLM/workspace.json')) | ConvertFrom-Json
  if ($profiles.Contains('minillm-smoke-key') -or $workspace.chats[0].lastTokensPerSecond -le 0) {
    throw "Remote credential protection or usage accounting failed. Artifacts are in $root."
  }
  Write-Output 'Remote model profile, encrypted key, streamed UTF-8, and token usage passed.'
  if ($Tools) {
    if ([IO.File]::ReadAllText((Join-Path $projectRoot 'notes.txt')) -ne 'after') { throw 'Project edit did not persist.' }
    $savedChat = Get-ChildItem (Join-Path $root 'MiniLLM/Chats') -Filter '*.json' | Select-Object -First 1
    $messages = ([IO.File]::ReadAllText($savedChat.FullName) | ConvertFrom-Json).messages
    if ($messages[-3].remoteCallId -ne 'read' -or $messages[-2].remoteCallId -ne 'edit') { throw 'Remote tool results were not saved with their call IDs.' }
    Write-Output 'Fragmented parallel tool calls, chat permissions, project edits and saved call IDs passed.'
  }
  if ($Revoke) { Write-Output 'Revoked tools and private tool history were omitted from the request.' }
} finally {
  $env:APPDATA = $previousAppData
  Remove-Job -Job $server -Force
}
