// SPDX-License-Identifier: Apache-2.0
package std.llm_remote

import std.bytes as raw
import std.llm as llm
import std.llm_json as json
import std.process as process
import std.string as str
import std.time as clock

extern function _openHttp(agent as bytes, accessType as u32, proxy as ptr, bypass as ptr, flags as u32) from "winhttp.dll" symbol "WinHttpOpen" returns ptr
extern function _connectHttp(session as ptr, server as bytes, port as u32, reserved as u32) from "winhttp.dll" symbol "WinHttpConnect" returns ptr
extern function _openRequest(connection as ptr, verb as bytes, objectName as bytes, version as ptr, referrer as ptr, acceptTypes as ptr, flags as u32) from "winhttp.dll" symbol "WinHttpOpenRequest" returns ptr
extern function WinHttpSetTimeouts(handle as ptr, resolveMs as i32, connectMs as i32, sendMs as i32, receiveMs as i32) from "winhttp.dll" returns bool
extern function WinHttpSetOption(handle as ptr, option as u32, data as bytes, size as u32) from "winhttp.dll" returns bool
extern function _addHeaders(request as ptr, headers as bytes, length as u32, modifiers as u32) from "winhttp.dll" symbol "WinHttpAddRequestHeaders" returns bool
extern function WinHttpSendRequest(request as ptr, headers as ptr, headerLength as u32, optional as ptr, optionalLength as u32, totalLength as u32, context as u64) from "winhttp.dll" returns bool
extern function WinHttpReceiveResponse(request as ptr, reserved as ptr) from "winhttp.dll" returns bool
extern function WinHttpQueryHeaders(request as ptr, level as u32, name as ptr, buffer as bytes, length as bytes, index as ptr) from "winhttp.dll" returns bool
extern function WinHttpQueryDataAvailable(request as ptr, available as bytes) from "winhttp.dll" returns bool
extern function WinHttpReadData(request as ptr, buffer as bytes, capacity as u32, received as bytes) from "winhttp.dll" returns bool
extern function WinHttpCloseHandle(handle as ptr) from "winhttp.dll" returns bool
extern function _toWide(codePage as u32, flags as u32, source as bytes, size as i32, target as bytes, capacity as i32) from "kernel32.dll" symbol "MultiByteToWideChar" returns i32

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

// MiniLang 1.3.37 shares wstr conversion buffers across threads. Own the
// UTF-16 storage until each synchronous WinHTTP call returns. A UTF-8 byte
// contributes at most one UTF-16 code unit. Leave a final zero unit.
function _httpText(text)
  data = bytes(text)
  if len(data) == 0 or raw.indexOf(data, bytes(1, 0), 0) >= 0 then return end if
  wide = bytes(2 * (len(data) + 1), 0)
  if _toWide(65001, 8, data, len(data), wide, len(data)) == 0 then return end if
  return wide
end function

function WinHttpOpen(agent, accessType, proxy, bypass, flags)
  name = _httpText(agent)
  if typeof(name) != "bytes" then return 0 end if
  return _openHttp(name, accessType, proxy, bypass, flags)
end function

function WinHttpConnect(session, server, port, reserved)
  host = _httpText(server)
  if typeof(host) != "bytes" then return 0 end if
  return _connectHttp(session, host, port, reserved)
end function

function WinHttpOpenRequest(connection, verb, objectName, version, referrer, acceptTypes, flags)
  method = _httpText(verb)
  route = _httpText(objectName)
  if typeof(method) != "bytes" or typeof(route) != "bytes" then return 0 end if
  return _openRequest(connection, method, route, version, referrer, acceptTypes, flags)
end function

function WinHttpAddRequestHeaders(request, headers, length, modifiers)
  fields = _httpText(headers)
  if typeof(fields) != "bytes" then return false end if
  if length != 0xFFFFFFFF and (length < 0 or length > len(fields) / 2 - 1) then return false end if
  return _addHeaders(request, fields, length, modifiers)
end function

// MiniLang strings already hold UTF-8. DPAPI and WinHTTP take byte counts.
function _utf8(text, limit)
  data = bytes(text)
  if len(data) == 0 or len(data) >= limit then return _bad("Ungültige Länge für UTF-8-Daten.") end if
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
  if raw.indexOf(data, bytes(1, 0), 0) >= 0 then return _bad("Ungültiger API-Schlüssel.") end if
  if not CryptProtectData(_blob(data, len(data)), 0, 0, 0, 0, DPAPI_NO_UI, output) then return _bad("Windows konnte den API-Schlüssel nicht verschlüsseln.") end if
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

  function begin(settings, history, summary)
    this.close()
    this.buffer = bytes(0)
    this.result = ""
    this.inputTokens = 0
    this.outputTokens = 0
    this.firstTokenMs = -1
    this.finishReason = ""
    this.totalBytes = 0
    this.scanOffset = 0
    target = try(endpoint(settings.remoteEndpoint))
    if typeof(target) == "error" then return target end if
    authenticated = settings.keyEnvironment != "" or settings.protectedApiKey != ""
    if authenticated and not target.secure and target.host != "localhost" and target.host != "127.0.0.1" then
      return _bad("Für einen API-Schlüssel außerhalb von localhost ist HTTPS erforderlich.")
    end if
    key = ""
    if settings.keyEnvironment != "" then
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
    for each message in history
      if len(message.mediaPaths) > 0 then return _bad("Dieses Remote-Profil unterstützt Text und Textdateien.") end if
      if message.role == "user" or message.role == "assistant" then entries = entries + [_message(message.role, message.content)] end if
    end for
    keys = ["model", "messages", "stream"]
    values = [json.string(settings.remoteModel), json.array(entries), json.bool(true)]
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
    data = try(_utf8(payload, MAX_RESPONSE_BYTES))
    if typeof(data) == "error" then return data end if
    count = len(data)
    this.startedAt = clock.ticks()
    this.session = WinHttpOpen("MiniLLM/1.0", 0, 0, 0, 0)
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
    headers = "Content-Type: application/json\r\nAccept: text/event-stream\r\n"
    if key != "" then headers += "Authorization: Bearer " + key + "\r\n" end if
    if not WinHttpAddRequestHeaders(this.request, headers, 0xFFFFFFFF, 0x20000000) then return this._fail("Remote-Header konnten nicht gesetzt werden.") end if
    if threadStopRequested() then return this._fail("Generierung abgebrochen.") end if
    if not WinHttpSendRequest(this.request, 0, 0, nativeBytesPtr(data), count, count, 0) or not WinHttpReceiveResponse(this.request, 0) then return this._fail("Remote-Anfrage fehlgeschlagen. Prüfe Adresse, Verbindung und Zeitlimit.") end if
    code = bytes(4)
    size = bytes(4)
    raw.writeU32LE(size, 0, 4)
    if not WinHttpQueryHeaders(this.request, STATUS_CODE_NUMBER, 0, code, size, 0) then return this._fail("Remote-HTTP-Status fehlt.") end if
    status = raw.readU32LE(code, 0)
    if status < 200 or status >= 300 then return this._fail("Remote-Server meldet HTTP " + str(status) + ".") end if
    return true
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
      content = json.get(delta, "content")
      if content is void or content.kind != "string" or content.stringValue == "" then continue end if
      if this.firstTokenMs < 0 then this.firstTokenMs = clock.ticks() - this.startedAt end if
      this.result = this.result + content.stringValue
      return content.stringValue
    end while
  end function

  function stats()
    return llm.GenerationStats(this.inputTokens, this.outputTokens, 0, clock.ticks() - this.startedAt, this.firstTokenMs, this.finishReason)
  end function

  function resultText()
    return this.result
  end function
end struct
