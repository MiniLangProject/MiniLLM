// SPDX-License-Identifier: Apache-2.0
package std.llm_remote

import std.bytes as raw
import std.llm as llm
import std.llm_json as json
import std.process as process
import std.string as str
import std.time as clock

extern function WinHttpOpen(agent as wstr, accessType as u32, proxy as ptr, bypass as ptr, flags as u32) from "winhttp.dll" returns ptr
extern function WinHttpConnect(session as ptr, server as wstr, port as u32, reserved as u32) from "winhttp.dll" returns ptr
extern function WinHttpOpenRequest(connection as ptr, verb as wstr, objectName as wstr, version as ptr, referrer as ptr, acceptTypes as ptr, flags as u32) from "winhttp.dll" returns ptr
extern function WinHttpSetTimeouts(handle as ptr, resolveMs as i32, connectMs as i32, sendMs as i32, receiveMs as i32) from "winhttp.dll" returns bool
extern function WinHttpSetOption(handle as ptr, option as u32, data as bytes, size as u32) from "winhttp.dll" returns bool
extern function WinHttpAddRequestHeaders(request as ptr, headers as wstr, length as u32, modifiers as u32) from "winhttp.dll" returns bool
extern function WinHttpSendRequest(request as ptr, headers as ptr, headerLength as u32, optional as ptr, optionalLength as u32, totalLength as u32, context as u64) from "winhttp.dll" returns bool
extern function WinHttpReceiveResponse(request as ptr, reserved as ptr) from "winhttp.dll" returns bool
extern function WinHttpQueryHeaders(request as ptr, level as u32, name as ptr, buffer as bytes, length as bytes, index as ptr) from "winhttp.dll" returns bool
extern function WinHttpQueryDataAvailable(request as ptr, available as bytes) from "winhttp.dll" returns bool
extern function WinHttpReadData(request as ptr, buffer as bytes, capacity as u32, received as bytes) from "winhttp.dll" returns bool
extern function WinHttpCloseHandle(handle as ptr) from "winhttp.dll" returns bool
extern function WideCharToMultiByte(codePage as u32, flags as u32, text as wstr, textLength as i32, data as ptr, length as i32, defaultChar as ptr, usedDefault as ptr) from "kernel32.dll" returns i32

extern function CryptProtectData(input as bytes, description as ptr, entropy as ptr, reserved as ptr, prompt as ptr, flags as u32, output as bytes) from "crypt32.dll" returns bool
extern function CryptUnprotectData(input as bytes, description as ptr, entropy as ptr, reserved as ptr, prompt as ptr, flags as u32, output as bytes) from "crypt32.dll" returns bool
extern function LocalFree(memory as ptr) from "kernel32.dll" returns ptr
extern function CopyRemoteBytes(destination as ptr, source as ptr, count as u64) from "kernel32.dll" symbol "RtlMoveMemory" returns void

const DPAPI_NO_UI = 1
const SECURE_REQUEST = 0x00800000
const DISABLE_FEATURE = 63
const DISABLE_REDIRECTS = 2
const STATUS_CODE_NUMBER = 0x20000013
const MAX_RESPONSE_BYTES = 8388608

function _bad(message)
  return error(1790, message)
end function

function _utf8(text, limit)
  size = WideCharToMultiByte(65001, 0, text, -1, 0, 0, 0, 0)
  if size <= 1 or size > limit then return _bad("Ungültige Länge für UTF-8-Daten.") end if
  data = bytes(size)
  if WideCharToMultiByte(65001, 0, text, -1, nativeBytesPtr(data), size, 0, 0) != size then return _bad("Text konnte nicht als UTF-8 kodiert werden.") end if
  return data
end function

// DATA_BLOB has a DWORD length followed by a pointer at offset 8 on Windows x64.
function _blob(data, size)
  blob = bytes(16)
  pointer = nativeBytesPtr(data)
  raw.writeU32LE(blob, 0, size)
  raw.writeU32LE(blob, 8, pointer & 0xFFFFFFFF)
  raw.writeU32LE(blob, 12, (pointer >> 32) & 0xFFFFFFFF)
  return blob
end function

function _takeBlob(blob)
  size = raw.readU32LE(blob, 0)
  pointer = raw.readU32LE(blob, 8) | (raw.readU32LE(blob, 12) << 32)
  content = bytes(size)
  CopyRemoteBytes(nativeBytesPtr(content), pointer, size)
  LocalFree(pointer)
  return content
end function

function protectKey(key)
  if str.contains(key, "\r") or str.contains(key, "\n") then return _bad("Ungültiger API-Schlüssel.") end if
  data = try(_utf8(key, 2048))
  if typeof(data) == "error" then return data end if
  output = bytes(16)
  if not CryptProtectData(_blob(data, len(data) - 1), 0, 0, 0, 0, DPAPI_NO_UI, output) then return _bad("Windows konnte den API-Schlüssel nicht verschlüsseln.") end if
  return raw.toHex(_takeBlob(output))
end function

function _unprotectKey(cipher)
  data = try(raw.fromHexOrError(cipher))
  if typeof(data) == "error" then return _bad("Der gespeicherte API-Schlüssel ist ungültig.") end if
  output = bytes(16)
  if not CryptUnprotectData(_blob(data, len(data)), 0, 0, 0, 0, DPAPI_NO_UI, output) then return _bad("Windows konnte den Schlüssel nicht entschlüsseln. Gib ihn im Profil erneut ein.") end if
  return raw.decodeUtf8OrError(_takeBlob(output))
end function

struct Endpoint
  host
  port
  route
  secure
end struct

function endpoint(url)
  secure = str.startsWith(url, "https://")
  offset = 8
  if not secure then
    if not str.startsWith(url, "http://") then return _bad("Die Remote-Adresse muss mit https:// oder http:// beginnen.") end if
    offset = 7
  end if
  if str.contains(url, "@") or str.contains(url, "|") or str.contains(url, "?") or str.contains(url, "#") or str.contains(url, "\\") or str.contains(url, "\r") or str.contains(url, "\n") or str.contains(url, "\t") or str.contains(url, " ") then return _bad("Ungültige Remote-Adresse.") end if
  slash = str.indexOf(url, "/", offset)
  authority = str.substr(url, offset, len(url) - offset)
  route = "/v1"
  if slash >= 0 then
    authority = str.substr(url, offset, slash - offset)
    route = str.substr(url, slash, len(url) - slash)
    while str.endsWith(route, "/")
      route = str.substr(route, 0, len(route) - 1)
    end while
    if route == "" then route = "/v1" end if
  end if
  if not str.endsWith(route, "/chat/completions") then route += "/chat/completions" end if
  colon = str.indexOf(authority, ":", 0)
  host = authority
  port = 443
  if not secure then port = 80 end if
  if colon >= 0 then
    host = str.substr(authority, 0, colon)
    port = toNumber(str.substr(authority, colon + 1, len(authority) - colon - 1))
  end if
  host = str.toLowerAscii(host)
  if host == "" or typeof(port) != "int" or port < 1 or port > 65535 then return _bad("Ungültiger Remote-Host oder Port.") end if
  return Endpoint(host, port, route, secure)
end function

function _message(role, content)
  return json.object(["role", "content"], [json.string(role), json.string(content)])
end function

function probeLocal(port, key)
  client = WinHttpOpen("MiniLLM/1.0", 1, 0, 0, 0)
  if client == 0 then return false end if
  defer WinHttpCloseHandle(client)
  WinHttpSetTimeouts(client, 500, 500, 500, 500)
  connection = WinHttpConnect(client, "127.0.0.1", port, 0)
  if connection == 0 then return false end if
  defer WinHttpCloseHandle(connection)
  request = WinHttpOpenRequest(connection, "GET", "/v1/models", 0, 0, 0, 0)
  if request == 0 then return false end if
  defer WinHttpCloseHandle(request)
  option = bytes(4)
  raw.writeU32LE(option, 0, DISABLE_REDIRECTS)
  if not WinHttpSetOption(request, DISABLE_FEATURE, option, 4) then return false end if
  if not WinHttpAddRequestHeaders(request, "Authorization: Bearer " + key + "\r\n", 0xFFFFFFFF, 0x20000000) then return false end if
  if not WinHttpSendRequest(request, 0, 0, 0, 0, 0, 0) or not WinHttpReceiveResponse(request, 0) then return false end if
  status = bytes(4)
  size = bytes(4)
  raw.writeU32LE(size, 0, 4)
  return WinHttpQueryHeaders(request, STATUS_CODE_NUMBER, 0, status, size, 0) and raw.readU32LE(status, 0) == 200
end function

struct RemoteCall
  id
  name
  arguments

  function toJson()
    fn = json.object(["name", "arguments"], [json.string(this.name), json.string(this.arguments)])
    return json.object(["id", "type", "function"], [json.string(this.id), json.string("function"), fn])
  end function
end struct

// Replay complete call/result groups only while their tools are still offered.
// Older histories and independently imported tool messages may lack call IDs.
function _historyEntries(history, schemas)
  names = []
  for each schema in schemas
    names = names + [json.get(json.get(schema, "function"), "name").stringValue]
  end for
  entries = []
  for i = 0 to len(history) - 1
    message = history[i]
    if len(message.mediaPaths) > 0 then return _bad("Dieses Remote-Profil unterstützt Text und Textdateien.") end if
    if message.role == "tool" then continue end if
    valid = false
    group = []
    calls = void
    if message.role == "assistant" and message.remoteCalls != "" and len(names) > 0 then
      calls = try(json.parse(message.remoteCalls))
      if typeof(calls) != "error" and calls.kind == "array" and len(calls.arrayItems) > 0 and len(calls.arrayItems) < len(history) - i then
        valid = true
        for j = 0 to len(calls.arrayItems) - 1
          call = calls.arrayItems[j]
          id = json.get(call, "id")
          tool = json.get(call, "function")
          name = json.get(tool, "name")
          result = history[i + j + 1]
          if id is void or id.kind != "string" or id.stringValue == "" or name is void or name.kind != "string" or result.role != "tool" or result.remoteCallId != id.stringValue then valid = false break end if
          offered = false
          for each allowed in names
            if allowed == name.stringValue then offered = true break end if
          end for
          if not offered then valid = false break end if
          group = group + [json.object(["role", "content", "tool_call_id"], [json.string("tool"), json.string(result.content), id])]
        end for
      end if
    end if
    if valid then
      entries = entries + [json.object(["role", "content", "tool_calls"], [json.string("assistant"), json.string(message.content), calls])] + group
    else if message.role == "user" or message.content != "" then
      entries = entries + [_message(message.role, message.content)]
    end if
  end for
  return entries
end function

// Remote models implement the lifecycle of the local Chat model, with the
// transport owned by the session.
struct RemoteModel
  device

  function close()
    return true
  end function
end struct

struct RemoteSession
  session
  connection
  request
  buffer
  result
  inputTokens
  outputTokens
  startedAt
  firstTokenMs
  finishReason
  timeout
  totalBytes
  scanOffset
  calls = []
  callLimit = 0
  argumentLimit = 0

  static function create()
    return RemoteSession(0, 0, 0, bytes(0), "", 0, 0, 0, -1, "", 30000, 0, 0)
  end function

  function close()
    if this.request != 0 then WinHttpCloseHandle(this.request) this.request = 0 end if
    if this.connection != 0 then WinHttpCloseHandle(this.connection) this.connection = 0 end if
    if this.session != 0 then WinHttpCloseHandle(this.session) this.session = 0 end if
    return true
  end function

  function _fail(message)
    this.close()
    return _bad(message)
  end function

  function cancel()
    this.finishReason = "cancel"
    return this.close()
  end function

  function configure(timeoutMs, stopSequences)
    this.timeout = timeoutMs
    if this.timeout == 0 then this.timeout = 30000 end if
    return true
  end function

  function begin(settings, history, summary, schemas)
    return this.beginWithKey(settings, history, summary, schemas, "")
  end function

  function beginWithKey(settings, history, summary, schemas, loopbackKey)
    this.close()
    this.buffer = bytes(0)
    this.result = ""
    this.inputTokens = 0
    this.outputTokens = 0
    this.firstTokenMs = -1
    this.finishReason = ""
    this.totalBytes = 0
    this.scanOffset = 0
    this.calls = []
    this.callLimit = settings.maxToolCalls
    this.argumentLimit = settings.maxToolArgumentChars
    if len(schemas) == 0 then this.callLimit = 0 end if
    target = try(endpoint(settings.remoteEndpoint))
    if typeof(target) == "error" then return target end if
    authenticated = settings.keyEnvironment != "" or settings.protectedApiKey != ""
    if authenticated and not target.secure and target.host != "localhost" and target.host != "127.0.0.1" then
      return _bad("Für einen API-Schlüssel außerhalb von localhost ist HTTPS erforderlich.")
    end if
    key = ""
    if loopbackKey != "" then
      if target.host != "127.0.0.1" then return _bad("Ein lokaler Laufzeitschlüssel darf nur für Loopback verwendet werden.") end if
      key = loopbackKey
    else if settings.keyEnvironment != "" then
      key = process.environment(settings.keyEnvironment)
      if typeof(key) != "string" or key == "" then return _bad("API-Schlüssel fehlt in " + settings.keyEnvironment + ".") end if
    else if settings.protectedApiKey != "" then
      key = try(_unprotectKey(settings.protectedApiKey))
      if typeof(key) == "error" then return key end if
    end if
    if str.contains(key, "\r") or str.contains(key, "\n") then return _bad("Ungültiger API-Schlüssel.") end if
    entries = []
    system = settings.systemPrompt
    if summary != "" then system += "\n\nConversation summary:\n" + summary end if
    if system != "" then entries = [_message("system", system)] end if
    previous = try(_historyEntries(history, schemas))
    if typeof(previous) == "error" then return previous end if
    entries = entries + previous
    keys = ["model", "messages", "stream"]
    values = [json.string(settings.remoteModel), json.array(entries), json.bool(true)]
    if this.callLimit > 0 then
      keys = keys + ["tools"]
      values = values + [json.array(schemas)]
    end if
    if settings.maxTokens > 0 then
      tokenLimit = "max_tokens"
      if target.host == "api.openai.com" then tokenLimit = "max_completion_tokens" end if
      keys = keys + [tokenLimit]
      values = values + [json.number(settings.maxTokens)]
    end if
    if target.host == "api.openai.com" then
      keys = keys + ["store"]
      values = values + [json.bool(false)]
    end if
    if settings.remoteUsage then
      keys = keys + ["stream_options"]
      values = values + [json.object(["include_usage"], [json.bool(true)])]
    end if
    if settings.remoteSampling then
      keys = keys + ["temperature", "top_p"]
      values = values + [json.number(settings.temperature), json.number(settings.topP)]
    end if
    if loopbackKey != "" then
      keys = keys + ["top_k", "repeat_penalty"]
      values = values + [json.number(settings.topK), json.number(settings.repeatPenalty)]
      if settings.seed > 0 then
        keys = keys + ["seed"]
        values = values + [json.number(settings.seed)]
      end if
    end if
    if len(settings.stopSequences) > 0 then
      stops = []
      for each stop in settings.stopSequences
        stops = stops + [json.string(stop)]
      end for
      keys = keys + ["stop"]
      values = values + [json.array(stops)]
    end if
    payload = try(json.stringify(json.object(keys, values)))
    if typeof(payload) == "error" then return payload end if
    return this.postJson(target, key, payload, "text/event-stream")
  end function

  function postJson(target, key, payload, accept)
    data = try(_utf8(payload, MAX_RESPONSE_BYTES))
    if typeof(data) == "error" then return data end if
    count = len(data)
    this.startedAt = clock.ticks()
    proxy = 0
    if target.host == "127.0.0.1" or target.host == "localhost" then proxy = 1 end if
    this.session = WinHttpOpen("MiniLLM/1.0", proxy, 0, 0, 0)
    if this.session == 0 then return this._fail("WinHTTP konnte nicht gestartet werden.") end if
    if not WinHttpSetTimeouts(this.session, this.timeout, this.timeout, this.timeout, this.timeout) then return this._fail("WinHTTP-Zeitlimit konnte nicht gesetzt werden.") end if
    this.connection = WinHttpConnect(this.session, target.host, target.port, 0)
    if this.connection == 0 then return this._fail("Remote-Host konnte nicht verbunden werden.") end if
    flags = 0
    if target.secure then flags = SECURE_REQUEST end if
    this.request = WinHttpOpenRequest(this.connection, "POST", target.route, 0, 0, 0, flags)
    if this.request == 0 then return this._fail("Remote-Anfrage konnte nicht erstellt werden.") end if
    option = bytes(4)
    raw.writeU32LE(option, 0, DISABLE_REDIRECTS)
    if not WinHttpSetOption(this.request, DISABLE_FEATURE, option, 4) then return this._fail("HTTP-Weiterleitungen konnten nicht deaktiviert werden.") end if
    headers = "Content-Type: application/json\r\nAccept: " + accept + "\r\n"
    if key != "" then headers += "Authorization: Bearer " + key + "\r\n" end if
    if not WinHttpAddRequestHeaders(this.request, headers, 0xFFFFFFFF, 0x20000000) then return this._fail("Remote-Header konnten nicht gesetzt werden.") end if
    if threadStopRequested() then return this._fail("Generierung abgebrochen.") end if
    if not WinHttpSendRequest(this.request, 0, 0, nativeBytesPtr(data), count - 1, count - 1, 0) or not WinHttpReceiveResponse(this.request, 0) then return this._fail("Remote-Anfrage fehlgeschlagen. Prüfe Adresse, Verbindung und Zeitlimit.") end if
    code = bytes(4)
    size = bytes(4)
    raw.writeU32LE(size, 0, 4)
    if not WinHttpQueryHeaders(this.request, STATUS_CODE_NUMBER, 0, code, size, 0) then return this._fail("Remote-HTTP-Status fehlt.") end if
    status = raw.readU32LE(code, 0)
    if status < 200 or status >= 300 then return this._fail("Remote-Server meldet HTTP " + str(status) + ".") end if
    return true
  end function

  function readBody(limit)
    body = bytes(0)
    block = bytes(8192)
    size = bytes(4)
    while true
      if threadStopRequested() then return this._fail("Anfrage abgebrochen.") end if
      if clock.ticks() - this.startedAt >= this.timeout then return this._fail("Zeitlimit der Anfrage erreicht.") end if
      if not WinHttpReadData(this.request, block, len(block), size) then return this._fail("Antwort konnte nicht gelesen werden.") end if
      count = raw.readU32LE(size, 0)
      if count == 0 then return raw.decodeUtf8OrError(body) end if
      if len(body) + count > limit then return this._fail("Antwort ist zu groß.") end if
      body = raw.concat(body, slice(block, 0, count))
    end while
  end function

  function _readLine()
    block = bytes(4096)
    size = bytes(4)
    while true
      while this.scanOffset < len(this.buffer)
        index = this.scanOffset
        this.scanOffset = this.scanOffset + 1
        if this.buffer[index] == 10 then
          line = raw.decodeUtf8OrError(slice(this.buffer, 0, index))
          this.buffer = slice(this.buffer, index + 1, len(this.buffer) - index - 1)
          this.scanOffset = 0
          return line
        end if
      end while
      if threadStopRequested() then this.cancel() return end if
      if clock.ticks() - this.startedAt >= this.timeout then return this._fail("Zeitlimit der Remote-Anfrage erreicht.") end if
      // Read the available bytes so short SSE events reach the chat immediately.
      if not WinHttpQueryDataAvailable(this.request, size) then return this._fail("Verbindung zum Remote-Modell unterbrochen.") end if
      requested = raw.readU32LE(size, 0)
      if requested == 0 then requested = 1 end if
      if requested > len(block) then requested = len(block) end if
      if not WinHttpReadData(this.request, block, requested, size) then return this._fail("Verbindung zum Remote-Modell unterbrochen.") end if
      count = raw.readU32LE(size, 0)
      if count == 0 then
        if len(this.buffer) == 0 then return end if
        line = raw.decodeUtf8OrError(this.buffer)
        this.buffer = bytes(0)
        this.scanOffset = 0
        return line
      end if
      this.totalBytes = this.totalBytes + count
      if this.totalBytes > MAX_RESPONSE_BYTES then return this._fail("Remote-Antwort ist zu groß.") end if
      this.buffer = raw.concat(this.buffer, slice(block, 0, count))
    end while
  end function

  function nextPiece()
    while this.request != 0
      line = try(this._readLine())
      if typeof(line) == "error" then this.close() return line end if
      if line is void then
        if this.finishReason == "" then return this._fail("Remote-Antwort wurde unvollständig beendet.") end if
        this.close()
        return
      end if
      if not str.startsWith(line, "data:") then continue end if
      data = str.trim(str.substr(line, 5, len(line) - 5))
      if data == "[DONE]" then
        if this.finishReason == "" then this.finishReason = "stop" end if
        this.close()
        return
      end if
      frame = try(json.parse(data))
      if typeof(frame) == "error" or frame.kind != "object" then return this._fail("Ungültiges Ereignis vom Remote-Modell.") end if
      failure = json.get(frame, "error")
      if failure is not void and failure.kind != "null" then return this._fail("Der Remote-Server hat die Generierung abgebrochen.") end if
      usage = json.get(frame, "usage")
      if usage is not void and usage.kind == "object" then
        input = json.get(usage, "prompt_tokens")
        output = json.get(usage, "completion_tokens")
        if input is not void and input.kind == "number" then this.inputTokens = input.numberValue end if
        if output is not void and output.kind == "number" then this.outputTokens = output.numberValue end if
      end if
      choices = json.get(frame, "choices")
      if choices is void or choices.kind != "array" or len(choices.arrayItems) == 0 then continue end if
      choice = choices.arrayItems[0]
      reason = json.get(choice, "finish_reason")
      if reason is not void and reason.kind == "string" then this.finishReason = reason.stringValue end if
      delta = json.get(choice, "delta")
      if delta is void then continue end if
      fragments = json.get(delta, "tool_calls")
      if fragments is not void and fragments.kind != "null" then
        received = try(this._receiveCalls(fragments))
        if typeof(received) == "error" then this.close() return received end if
      end if
      content = json.get(delta, "content")
      if content is void or content.kind != "string" or content.stringValue == "" then continue end if
      if this.firstTokenMs < 0 then this.firstTokenMs = clock.ticks() - this.startedAt end if
      this.result = this.result + content.stringValue
      return content.stringValue
    end while
  end function

  function _receiveCalls(fragments)
    if fragments.kind != "array" then return _bad("Ungültige Remote-Werkzeugaufrufe.") end if
    for each fragment in fragments.arrayItems
      index = json.get(fragment, "index")
      if index is void or index.kind != "number" or typeof(index.numberValue) != "int" or index.numberValue < 0 or index.numberValue >= this.callLimit then
        return _bad("Remote-Werkzeugaufruf außerhalb des Aufruflimits.")
      end if
      while len(this.calls) <= index.numberValue
        this.calls = this.calls + [RemoteCall("", "", "")]
      end while
      item = this.calls[index.numberValue]
      kind = json.get(fragment, "type")
      if kind is not void and (kind.kind != "string" or kind.stringValue != "function") then return _bad("Unbekannter Remote-Werkzeugtyp.") end if
      id = json.get(fragment, "id")
      if id is not void and id.kind == "string" and id.stringValue != "" then
        if item.id != "" and item.id != id.stringValue then return _bad("Widersprüchliche Remote-Werkzeug-ID.") end if
        if len(id.stringValue) > 256 then return _bad("Remote-Werkzeug-ID ist zu lang.") end if
        item.id = id.stringValue
      end if
      fn = json.get(fragment, "function")
      name = json.get(fn, "name")
      if name is not void and name.kind == "string" and name.stringValue != "" then
        if item.name != "" and item.name != name.stringValue then return _bad("Widersprüchlicher Remote-Werkzeugname.") end if
        if len(name.stringValue) > 64 then return _bad("Remote-Werkzeugname ist zu lang.") end if
        item.name = name.stringValue
      end if
      arguments = json.get(fn, "arguments")
      if arguments is not void and arguments.kind == "string" then
        if len(item.arguments) + len(arguments.stringValue) > this.argumentLimit * 6 + 4096 then return _bad("Remote-Werkzeugargumente sind zu groß.") end if
        item.arguments = item.arguments + arguments.stringValue
      end if
    end for
    return true
  end function

  function completedCalls()
    if (len(this.calls) > 0) != (this.finishReason == "tool_calls") then return _bad("Unvollständige Remote-Werkzeugantwort.") end if
    seen = []
    for each item in this.calls
      if item.id == "" or item.name == "" or item.arguments == "" then return _bad("Unvollständiger Remote-Werkzeugaufruf.") end if
      for each id in seen
        if id == item.id then return _bad("Doppelte Remote-Werkzeug-ID.") end if
      end for
      seen = seen + [item.id]
    end for
    return this.calls
  end function

  function callHistory()
    calls = []
    for each item in this.calls
      calls = calls + [item.toJson()]
    end for
    return json.stringify(json.array(calls))
  end function

  function stats()
    return llm.GenerationStats(this.inputTokens, this.outputTokens, 0, clock.ticks() - this.startedAt, this.firstTokenMs, this.finishReason)
  end function

  function resultText()
    return this.result
  end function

  function executionBackend() return "remote" end function
end struct
