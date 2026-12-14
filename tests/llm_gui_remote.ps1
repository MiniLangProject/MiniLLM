# Verify profile persistence, DPAPI, and SSE using a loopback-only server.
param(
  [Parameter(Mandatory)] [string]$Gui,
  [Parameter(Mandatory)] [string]$OutputDirectory,
  [ValidateRange(0,8192)] [int]$MaxTokens = 0
)

$ErrorActionPreference = 'Stop'
$root = Join-Path $OutputDirectory "remote-$([guid]::NewGuid().ToString('N'))"
New-Item -ItemType Directory -Path $root | Out-Null
$probe = [Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback, 0)
$probe.Start()
$port = $probe.LocalEndpoint.Port
$probe.Stop()
$ready = Join-Path $root 'ready'
$requestSeen = Join-Path $root 'request-seen'
$server = Start-Job -ArgumentList $port, $ready, $requestSeen, $MaxTokens -ScriptBlock {
  param($port, $ready, $requestSeen, $maxTokens)
  $ErrorActionPreference = 'Stop'
  $http = [Net.HttpListener]::new()
  $http.Prefixes.Add("http://127.0.0.1:$port/")
  $http.Start()
  [IO.File]::WriteAllText($ready, 'ready')
  try {
    $context = $http.GetContext()
    $req = $context.Request
    $reader = [IO.StreamReader]::new($req.InputStream)
    try { $body = $reader.ReadToEnd() | ConvertFrom-Json } finally { $reader.Dispose() }
    $hasLimit = $null -ne $body.PSObject.Properties['max_tokens']
    if ($req.HttpMethod -ne 'POST' -or $req.Url.AbsolutePath -ne '/v1/chat/completions' -or
        $req.Headers['Authorization'] -ne 'Bearer minillm-smoke-key' -or
        $body.model -ne 'mock/unicode' -or $body.messages[-1].content -notmatch 'sunrise' -or !$body.stream -or
        ($maxTokens -eq 0 -and $hasLimit) -or ($maxTokens -gt 0 -and (!$hasLimit -or $body.max_tokens -ne $maxTokens))) {
      $context.Response.StatusCode = 400
      $context.Response.Close()
      throw 'Unexpected remote request.'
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
    $newline = [string][char]10
    $data = [Text.Encoding]::UTF8.GetBytes(($frames -join ($newline + $newline)) + $newline)
    $context.Response.ContentLength64 = $data.Length
    $context.Response.OutputStream.Write($data, 0, $data.Length)
    $context.Response.Close()
  } finally { $http.Close() }
}

$previousAppData = $env:APPDATA
try {
  for ($i = 0; $i -lt 100 -and !(Test-Path -LiteralPath $ready); $i++) {
    Start-Sleep -Milliseconds 100
  }
  if (!(Test-Path -LiteralPath $ready)) { Receive-Job $server; throw 'Remote fixture did not start.' }
  $env:APPDATA = $root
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
} finally {
  $env:APPDATA = $previousAppData
  Remove-Job -Job $server -Force
}
