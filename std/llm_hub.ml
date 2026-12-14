// SPDX-License-Identifier: Apache-2.0
// Windows Hugging Face GGUF downloader. No external runtime or process.
package std.llm_hub

import std.process as process
import std.path as path
import std.fs as fs
import std.io.file as files
import std.string as strings
import std.bytes as rawbytes
import std.llm_gguf as gguf
import std.llm_loaders as loaders
import std.math as math

extern function WinHttpOpen(agent as wstr, accessType as u32, proxy as ptr, bypass as ptr, flags as u32) from "winhttp.dll" returns ptr
extern function WinHttpConnect(session as ptr, server as wstr, port as u32, reserved as u32) from "winhttp.dll" returns ptr
extern function WinHttpOpenRequest(connection as ptr, verb as wstr, objectName as wstr, version as ptr, referrer as ptr, acceptTypes as ptr, flags as u32) from "winhttp.dll" returns ptr
extern function WinHttpSetTimeouts(handle as ptr, resolveMs as i32, connectMs as i32, sendMs as i32, receiveMs as i32) from "winhttp.dll" returns bool
extern function WinHttpAddRequestHeaders(request as ptr, headers as wstr, length as u32, modifiers as u32) from "winhttp.dll" returns bool
extern function WinHttpSendRequest(request as ptr, headers as ptr, headerLength as u32, optional as ptr, optionalLength as u32, totalLength as u32, context as u64) from "winhttp.dll" returns bool
extern function WinHttpReceiveResponse(request as ptr, reserved as ptr) from "winhttp.dll" returns bool
extern function WinHttpQueryHeaders(request as ptr, level as u32, name as ptr, buffer as bytes, length as bytes, index as ptr) from "winhttp.dll" returns bool
extern function WinHttpReadData(request as ptr, buffer as bytes, capacity as u32, received as bytes) from "winhttp.dll" returns bool
extern function WinHttpCloseHandle(handle as ptr) from "winhttp.dll" returns bool

const HUB_ERROR = 1786
const WINHTTP_FLAG_SECURE = 0x00800000
const WINHTTP_QUERY_STATUS_CODE_NUMBER = 0x20000013
const WINHTTP_QUERY_CONTENT_LENGTH = 5
const WINHTTP_QUERY_CONTENT_RANGE = 53
const WINHTTP_QUERY_ETAG = 54
const CHUNK_BYTES = 65536
const FILE_CHANGED = "Die Datei hat sich seit der Prüfung geändert. Bitte erneut prüfen."

struct HubEvent
  kind
  message
  doneBytes
  totalBytes
  path
end struct

struct DownloadState
  session
  connection
  request
  file
  partialPath
end struct

struct Preset
  title
  repo
  filename
  projector
  revision
  textTests
  projectorTests
end struct

function presets()
  return [
    Preset("Qwen3.5 2B · Q4_K_M (Chat + Bild)", "bartowski/Qwen_Qwen3.5-2B-GGUF", "Qwen_Qwen3.5-2B-Q4_K_M.gguf", "mmproj-Qwen_Qwen3.5-2B-bf16.gguf", "7d26695454df6de5fbcce2e58681e62dae06ce43", "Chat, Tool Calls", "Bildfragen"),
    Preset("Llama 3.2 1B · Q4_K_M (Chat)", "bartowski/Llama-3.2-1B-Instruct-GGUF", "Llama-3.2-1B-Instruct-Q4_K_M.gguf", "", "main", "", ""),
    Preset("Qwen3 ASR 0.6B · Q8_0 (Audio)", "ggml-org/Qwen3-ASR-0.6B-GGUF", "Qwen3-ASR-0.6B-Q8_0.gguf", "mmproj-Qwen3-ASR-0.6B-Q8_0.gguf", "b98bf43", "", "Transkription"),
    Preset("Qwen3 0.6B · Q5_0 (Chat)", "second-state/Qwen3-0.6B-GGUF", "Qwen3-0.6B-Q5_0.gguf", "", "9c1e90ceb7ee4dfe02235b861aa08f0640f89459", "Chat", "")
  ]
end function

function matchingPreset(repo, filename)
  for each preset in presets()
    if preset.repo == repo and preset.filename == filename then return preset end if
  end for
end function

struct Preview
  report
  projectorBytes
  tested
  modelStamp
  projectorStamp
end struct

struct FileStamp
  size
  etag
end struct

function _bad(message)
  return error(HUB_ERROR, message)
end function

function appDirectory()
  appData = process.environment("APPDATA")
  if typeof(appData) != "string" or appData == "" then return _bad("APPDATA ist nicht verfügbar.") end if
  return path.join(appData, "MiniLLM")
end function

function modelsDirectory()
  base = try(appDirectory())
  if typeof(base) == "error" then return base end if
  return path.join(base, "Models")
end function

function settingsPath()
  base = try(appDirectory())
  if typeof(base) == "error" then return base end if
#if defined(MLLM_CPU_GUI)
  return path.join(base, "settings-cpu.json")
#else
  return path.join(base, "settings.json")
#endif
end function

function ensureDirectories()
  base = try(appDirectory())
  if typeof(base) == "error" then return base end if
  created = try(files.createDirectory(base))
  if typeof(created) == "error" then return created end if
  models = path.join(base, "Models")
  created = try(files.createDirectory(models))
  if typeof(created) == "error" then return created end if
  return models
end function

function _safeSegment(value)
  if typeof(value) != "string" or value == "" or len(value) > 160 or value == "." or value == ".." then return false end if
  allowed = "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_-."
  if strings.endsWith(value, ".") then return false end if
  for i = 0 to len(value) - 1
    if not strings.contains(allowed, value[i]) then return false end if
  end for
  return true
end function

function _validate(repo, filename, revision)
  parts = strings.split(repo, "/")
  if len(parts) != 2 or not _safeSegment(parts[0]) or not _safeSegment(parts[1]) then return _bad("Repository als Autor/Name angeben.") end if
  if not _safeSegment(filename) or not strings.endsWith(strings.toLowerAscii(filename), ".gguf") then return _bad("Dateiname muss eine GGUF-Datei ohne Unterordner sein.") end if
  if not _safeSegment(revision) then return _bad("Ungültige Hugging-Face-Revision.") end if
  return true
end function

function modelPath(repo, filename)
  valid = try(_validate(repo, filename, "main"))
  if typeof(valid) == "error" then return valid end if
  models = try(modelsDirectory())
  if typeof(models) == "error" then return models end if
  parts = strings.split(repo, "/")
  return path.join(path.join(models, parts[0] + "--" + parts[1]), filename)
end function

function installed()
  models = try(ensureDirectories())
  if typeof(models) == "error" then return models end if
  folders = fs.listDir(models)
  if typeof(folders) == "error" then return folders end if
  result = []
  if len(folders) > 0 then
    for i = 0 to len(folders) - 1
      folder = path.join(models, folders[i])
      if fs.isDir(folder) then
        names = fs.listDir(folder)
        if typeof(names) == "array" and len(names) > 0 then
          for j = 0 to len(names) - 1
            candidate = path.join(folder, names[j])
            lower = strings.toLowerAscii(names[j])
            if strings.endsWith(lower, ".gguf") and not strings.startsWith(lower, "mmproj") and fs.isFile(candidate) then result = result + [candidate] end if
          end for
        end if
      end if
    end for
  end if
  return result
end function

function _cleanup(state)
  if state.file is not void then ignored = state.file.close() state.file = void end if
  if state.request != 0 then WinHttpCloseHandle(state.request) state.request = 0 end if
  if state.connection != 0 then WinHttpCloseHandle(state.connection) state.connection = 0 end if
  if state.session != 0 then WinHttpCloseHandle(state.session) state.session = 0 end if
end function

function _fail(state, message)
  _cleanup(state)
  if state.partialPath != "" and fs.exists(state.partialPath) then fs.delete(state.partialPath) end if
  return _bad(message)
end function

function _request(state, repo, filename, revision, range)
  state.session = WinHttpOpen("MiniLLM/1.0", 0, 0, 0, 0)
  if state.session == 0 then return _bad("WinHTTP konnte nicht gestartet werden.") end if
  WinHttpSetTimeouts(state.session, 15000, 15000, 15000, 30000)
  state.connection = WinHttpConnect(state.session, "huggingface.co", 443, 0)
  if state.connection == 0 then return _bad("Hugging Face ist nicht erreichbar.") end if
  resource = "/" + repo + "/resolve/" + revision + "/" + filename + "?download=true"
  state.request = WinHttpOpenRequest(state.connection, "GET", resource, 0, 0, 0, WINHTTP_FLAG_SECURE)
  if state.request == 0 then return _bad("Hugging-Face-Anfrage konnte nicht erstellt werden.") end if
  if range then
    header = "Range: bytes=0-" + str(gguf.MAX_INDEX_BYTES - 1) + "\r\nAccept-Encoding: identity"
    if not WinHttpAddRequestHeaders(state.request, header, 0xFFFFFFFF, 0x20000000) then
      return _bad("GGUF-Header-Anfrage konnte nicht vorbereitet werden.")
    end if
  end if
  if not WinHttpSendRequest(state.request, 0, 0, 0, 0, 0, 0) or not WinHttpReceiveResponse(state.request, 0) then
    return _bad("Hugging-Face-Anfrage konnte nicht gestartet werden.")
  end if
  status = bytes(4)
  size = bytes(4)
  rawbytes.writeU32LE(size, 0, 4)
  if not WinHttpQueryHeaders(state.request, WINHTTP_QUERY_STATUS_CODE_NUMBER, 0, status, size, 0) then
    return _bad("HTTP-Status konnte nicht gelesen werden.")
  end if
  code = rawbytes.readU32LE(status, 0)
  if code == 200 or (range and code == 206) then return code end if
  return _bad("Hugging Face antwortete mit HTTP " + str(code) + ". Geschützte Modelle benötigen eine Freigabe.")
end function

function _header(request, level)
  data = bytes(512)
  size = bytes(4)
  rawbytes.writeU32LE(size, 0, len(data))
  if WinHttpQueryHeaders(request, level, 0, data, size, 0) then return decode16Z(data) end if
  return ""
end function

function _contentLength(request)
  value = toNumber(_header(request, WINHTTP_QUERY_CONTENT_LENGTH))
  if typeof(value) == "int" and value > 0 then return value end if
  return 0
end function

function _rangeLength(request)
  header = _header(request, WINHTTP_QUERY_CONTENT_RANGE)
  parts = strings.split(header, "/")
  if len(parts) != 2 or not strings.startsWith(parts[0], "bytes 0-") then
    return _bad("Hugging Face lieferte keinen gültigen GGUF-Dateianfang.")
  end if
  last = toNumber(strings.substr(parts[0], 8, len(parts[0]) - 8))
  total = toNumber(parts[1])
  if typeof(last) != "int" or typeof(total) != "int" or last < 0 or last >= total or last >= gguf.MAX_INDEX_BYTES then
    return _bad("Ungültige Länge der GGUF-Teilantwort.")
  end if
  return [last + 1, total]
end function

// Evaluate a single response in growing prefixes and stop reading as soon
// as all metadata and tensor descriptors are available.
function _readPrefix(request, status)
  total = _contentLength(request)
  limit = gguf.MAX_INDEX_BYTES
  if status == 206 then
    sizes = _rangeLength(request)
    limit = sizes[0]
    total = sizes[1]
  else if total > 0 then
    limit = math.min(limit, total)
  end if
  if limit < 24 then return _bad("GGUF-Datei ist zu kurz.") end if
  block = bytes(CHUNK_BYTES)
  amount = bytes(4)
  done = 0
  prefix = bytes(math.min(limit, CHUNK_BYTES))
  while true
    while done < len(prefix)
      if threadStopRequested() then return _bad("GGUF-Prüfung abgebrochen.") end if
      if not WinHttpReadData(request, block, math.min(CHUNK_BYTES, len(prefix) - done), amount) then
        return _bad("Netzwerkfehler beim Lesen des GGUF-Headers.")
      end if
      count = rawbytes.readU32LE(amount, 0)
      if count == 0 then break end if
      copyBytes(prefix, done, block, 0, count)
      done = done + count
    end while
    if done < 24 then return _bad("GGUF-Datei ist zu kurz.") end if
    data = prefix
    if done < len(prefix) then data = slice(prefix, 0, done) end if
    report = try(gguf.inspectIndex(data, total))
    if typeof(report) != "error" or report.message != gguf.INCOMPLETE_INDEX then return report end if
    if done < len(prefix) or done >= limit then return _bad("GGUF-Metadaten sind unvollständig oder der Index ist größer als 64 MiB.") end if
    next = bytes(math.min(limit, len(prefix) * 2))
    copyBytes(next, 0, prefix, 0, done)
    prefix = next
  end while
end function

function _inspectFile(repo, filename, revision)
  valid = _validate(repo, filename, revision)
  target = modelPath(repo, filename)
  if fs.isFile(target) then
    header = gguf.open(target)
    closed = header.close()
    return [header, FileStamp(header.fileSize, "")]
  end if
  state = DownloadState(0, 0, 0, void, "")
  status = try(_request(state, repo, filename, revision, true))
  result = status
  if typeof(status) != "error" then result = try(_readPrefix(state.request, status)) end if
  etag = ""
  if typeof(result) != "error" then etag = _header(state.request, WINHTTP_QUERY_ETAG) end if
  _cleanup(state)
  if typeof(result) == "error" then return result end if
  return [result, FileStamp(result.fileSize, etag)]
end function

function inspect(repo, filename, revision, projectorName, context)
  if typeof(context) != "int" or context < 64 or context > 131072 then
    return _bad("Kontextgröße zwischen 64 und 131072 wählen.")
  end if
  checkedModel = _inspectFile(repo, filename, revision)
  projector = void
  projectorBytes = 0
  projectorStamp = void
  if projectorName != "" then
    checkedProjector = _inspectFile(repo, projectorName, revision)
    projector = checkedProjector[0]
    projectorStamp = checkedProjector[1]
    projectorBytes = projector.fileSize
  end if
  report = loaders.inspect(checkedModel[0], context, projector)
  tested = []
  preset = matchingPreset(repo, filename)
  if preset is not void and revision == preset.revision and revision != "main" then
    if preset.textTests != "" then tested = [preset.textTests] end if
    if projectorName == preset.projector and preset.projectorTests != "" then tested = tested + [preset.projectorTests] end if
  end if
  return Preview(report, projectorBytes, tested, checkedModel[1], projectorStamp)
end function

function _matchesStamp(expected, size, etag)
  if expected is void then return true end if
  if expected.size > 0 and size > 0 and expected.size != size then return false end if
  if expected.etag != "" and etag != "" and expected.etag != etag then return false end if
  return true
end function

function download(repo, filename, revision, events, expected = void)
  valid = try(_validate(repo, filename, revision))
  if typeof(valid) == "error" then return valid end if
  target = try(modelPath(repo, filename))
  if typeof(target) == "error" then return target end if
  if fs.isFile(target) then
    size = fs.fileSize(target)
    if not _matchesStamp(expected, size, "") then return _bad(FILE_CHANGED) end if
    return target
  end if
  models = try(ensureDirectories())
  if typeof(models) == "error" then return models end if
  folder = path.directoryName(target)
  created = try(files.createDirectory(folder))
  if typeof(created) == "error" then return created end if
  state = DownloadState(0, 0, 0, void, target + ".part")
  if fs.exists(state.partialPath) then fs.delete(state.partialPath) end if
  status = try(_request(state, repo, filename, revision, false))
  if typeof(status) == "error" then return _fail(state, status.message) end if
  total = _contentLength(state.request)
  if not _matchesStamp(expected, total, _header(state.request, WINHTTP_QUERY_ETAG)) then return _fail(state, FILE_CHANGED) end if
  state.file = files.createNew(state.partialPath)
  if typeof(state.file) == "error" then state.file = void return _fail(state, "Temporäre Modelldatei konnte nicht angelegt werden.") end if
  received = bytes(4, 0)
  chunk = bytes(65536, 0)
  done = 0
  nextReport = 0
  while true
    if threadStopRequested() then return _fail(state, "Download abgebrochen.") end if
    rawbytes.writeU32LE(received, 0, 0)
    if not WinHttpReadData(state.request, chunk, 65536, received) then return _fail(state, "Netzwerkfehler beim Herunterladen.") end if
    count = rawbytes.readU32LE(received, 0)
    if count == 0 then break end if
    written = state.file.writeAt(done, chunk, 0, count)
    if typeof(written) == "error" then return _fail(state, "Modelldatei konnte nicht geschrieben werden.") end if
    done = done + count
    if done >= nextReport then
      if events is not void then events.Send(HubEvent("progress", filename, done, total, target)) end if
      nextReport = done + 4194304
    end if
  end while
  if total > 0 and done != total then return _fail(state, "Download ist unvollständig.") end if
  if not _matchesStamp(expected, done, "") then return _fail(state, FILE_CHANGED) end if
  if done < 1024 then return _fail(state, "Antwort enthält keine gültige GGUF-Datei.") end if
  header = bytes(4, 0)
  readCount = state.file.readAt(0, header, 0, 4)
  if typeof(readCount) == "error" or header[0] != 71 or header[1] != 71 or header[2] != 85 or header[3] != 70 then return _fail(state, "Antwort ist keine GGUF-Datei.") end if
  flushed = state.file.flush()
  if typeof(flushed) == "error" then return _fail(state, "Modelldatei konnte nicht gesichert werden.") end if
  _cleanup(state)
  moved = files.atomicMove(state.partialPath, target, false)
  if typeof(moved) == "error" then return _fail(state, "Modelldatei konnte nicht fertiggestellt werden.") end if
  return target
end function
