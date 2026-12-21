// SPDX-License-Identifier: Apache-2.0
// Windows GGUF catalog and downloader for Hugging Face and ModelScope.
package std.llm_hub

import std.process as process
import std.path as path
import std.fs as fs
import std.io.file as files
import std.string as strings
import std.bytes as rawbytes
import std.llm_gguf as gguf
import std.llm_loaders as loaders
import std.llm_json as json
import std.ds.list as lists
import std.math as math
import std.crypto as crypto
import std.encoding.hex as hex
import std.uuid as uuid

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
const MAX_CATALOG_BYTES = 2097152
const FILE_CHANGED = "Die Datei hat sich seit der Prüfung geändert. Bitte erneut prüfen."
const HUGGING_FACE = "huggingface"
const MODEL_SCOPE = "modelscope"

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

function asrPreset()
  return Preset("Qwen3 ASR 0.6B · Q8_0 (Audio)", "ggml-org/Qwen3-ASR-0.6B-GGUF", "Qwen3-ASR-0.6B-Q8_0.gguf", "mmproj-Qwen3-ASR-0.6B-Q8_0.gguf", "b98bf43", "", "Transkription")
end function

function presets()
  return [
    Preset("Qwen3.5 2B · Q4_K_M (Chat + Bild)", "bartowski/Qwen_Qwen3.5-2B-GGUF", "Qwen_Qwen3.5-2B-Q4_K_M.gguf", "mmproj-Qwen_Qwen3.5-2B-bf16.gguf", "7d26695454df6de5fbcce2e58681e62dae06ce43", "Chat, Tool Calls", "Bildfragen"),
    Preset("OpenAI gpt-oss-20b · MXFP4", "ggml-org/gpt-oss-20b-GGUF", "gpt-oss-20b-MXFP4.gguf", "", "main", "Chat, Reasoning, Tool Calls", ""),
    Preset("Qwen3.8 27B · IQ3_XXS", "bartowski/Qwen3.8-27B-GGUF", "Qwen3.8-27B-IQ3_XXS.gguf", "", "87410e7b9a5c21e6ca70c0c9cc5237de909fe621", "Chat", ""),
    Preset("Qwen3.8 27B · Q3_K_M", "bartowski/Qwen3.8-27B-GGUF", "Qwen3.8-27B-Q3_K_M.gguf", "", "87410e7b9a5c21e6ca70c0c9cc5237de909fe621", "Chat", ""),
    Preset("Qwen3 14B · Q6_K", "Qwen/Qwen3-14B-GGUF", "Qwen3-14B-Q6_K.gguf", "", "530227a7d994db8eca5ab5ced2fb692b614357fd", "Chat", ""),
    Preset("Devstral Small 2 24B · Q4_K_M", "bartowski/mistralai_Devstral-Small-2-24B-Instruct-2512-GGUF", "mistralai_Devstral-Small-2-24B-Instruct-2512-Q4_K_M.gguf", "", "027695770ae1de77c2f6fb19f8e1ba9d65fcd15d", "Chat, Tool Calls", ""),
    Preset("Llama 3.2 1B · Q4_K_M (Chat)", "bartowski/Llama-3.2-1B-Instruct-GGUF", "Llama-3.2-1B-Instruct-Q4_K_M.gguf", "", "main", "", ""),
    asrPreset(),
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

struct CatalogModel
  repo
  revision
  task
  downloads
  license
  source
end struct

struct CatalogFile
  name
  size
  projector
  revision
end struct

function _bad(message)
  return error(HUB_ERROR, message)
end function

function sourceLabel(source)
  if source == MODEL_SCOPE then return "ModelScope" end if
  return "Hugging Face"
end function

function _validSource(source)
  return source == HUGGING_FACE or source == MODEL_SCOPE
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

function _validRepo(repo)
  if typeof(repo) != "string" then return false end if
  parts = strings.split(repo, "/")
  return len(parts) == 2 and _safeSegment(parts[0]) and _safeSegment(parts[1])
end function

function _validate(repo, filename, revision)
  if not _validRepo(repo) then return _bad("Repository als Autor/Name angeben.") end if
  if not _safeSegment(filename) or not strings.endsWith(strings.toLowerAscii(filename), ".gguf") then return _bad("Dateiname muss eine GGUF-Datei ohne Unterordner sein.") end if
  if not _safeSegment(revision) then return _bad("Ungültige Modellrevision.") end if
  return true
end function

function modelPath(repo, filename, source = HUGGING_FACE, revision = "")
  if not _validSource(source) then return _bad("Unbekannte Modellquelle.") end if
  valid = try(_validate(repo, filename, "main"))
  if revision != "" and not _safeSegment(revision) then return _bad("Ungültige Modellrevision.") end if
  if typeof(valid) == "error" then return valid end if
  models = try(modelsDirectory())
  if typeof(models) == "error" then return models end if
  if source == MODEL_SCOPE then models = path.join(models, "ModelScope") end if
  parts = strings.split(repo, "/")
  folder = path.join(models, parts[0] + "--" + parts[1])
  if revision == "" then return path.join(folder, filename) end if
  // Hex preserves case-sensitive remote revisions on a case-insensitive filesystem.
  key = hex.encode(crypto.sha256(bytes(repo + "/" + revision)))
  return path.join(path.join(folder, "rev-" + key), filename)
end function

function installed()
  models = try(ensureDirectories())
  if typeof(models) == "error" then return models end if
  local = try(_installedIn(models))
  if typeof(local) == "error" then return local end if
  modelScope = path.join(models, "ModelScope")
  if not fs.isDir(modelScope) then return local end if
  more = try(_installedIn(modelScope))
  if typeof(more) == "error" then return more end if
  return local + more
end function

function isProjector(filename)
  lower = strings.toLowerAscii(filename)
  return strings.startsWith(lower, "mmproj") or strings.contains(lower, "-mmproj") or strings.contains(lower, "_mmproj")
end function

function _installedIn(models)
  folders = fs.listDir(models)
  result = lists.List.new()
  for each name in folders
    folder = path.join(models, name)
    if fs.isDir(folder) then _listModelFiles(folder, result, true) end if
  end for
  return result.toArray()
end function

function _listModelFiles(folder, result, includeRevisions)
  names = try(fs.listDir(folder))
  if typeof(names) == "error" then return end if
  for each name in names
    lower = strings.toLowerAscii(name)
    candidate = path.join(folder, name)
    if strings.endsWith(lower, ".gguf") and not isProjector(lower) and fs.isFile(candidate) then result.add(candidate)
    else if includeRevisions and strings.startsWith(lower, "rev-") and fs.isDir(candidate) then _listModelFiles(candidate, result, false) end if
  end for
end function

function linkProjector(model, projector)
  // Older caches put a model and its projector side by side. Keep the
  // association explicit when the files come from different revisions.
  directory = path.directoryName(model)
  marker = model + ".projector"
  temporary = path.join(directory, uuid.v4() + ".tmp")
  written = try(fs.writeAllText(temporary, projector))
  if typeof(written) == "error" then
    if fs.exists(temporary) then fs.delete(temporary) end if
    return written
  end if
  moved = try(files.atomicMove(temporary, marker, true))
  if typeof(moved) == "error" then fs.delete(temporary) end if
  return moved
end function

function installedProjector(model)
  marker = model + ".projector"
  if fs.isFile(marker) then
    linked = try(files.readAllText(marker, 32768))
    if typeof(linked) == "string" and fs.isFile(linked) then return linked end if
  end if
  folder = path.directoryName(model)
  names = try(fs.listDir(folder))
  if typeof(names) == "error" then return "" end if
  projector = ""
  for each name in names
    candidate = path.join(folder, name)
    if isProjector(name) and strings.endsWith(strings.toLowerAscii(name), ".gguf") and fs.isFile(candidate) then
      if projector != "" then return "" end if
      projector = candidate
    end if
  end for
  return projector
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

function _request(state, repo, filename, revision, range, source)
  resource = "/" + repo + "/resolve/" + revision + "/" + filename + "?download=true"
  if source == MODEL_SCOPE then
    resource = "/api/v1/models/" + repo + "/repo?Revision=" + revision + "&FilePath=" + filename
  end if
  return _get(state, resource, range, 30000, source)
end function

function _get(state, resource, range, receiveTimeout, source)
  hostname = "huggingface.co"
  if source == MODEL_SCOPE then hostname = "www.modelscope.ai" end if
  label = sourceLabel(source)
  state.session = WinHttpOpen("MiniLLM/1.0", 0, 0, 0, 0)
  if state.session == 0 then return _bad("WinHTTP konnte nicht gestartet werden.") end if
  WinHttpSetTimeouts(state.session, 15000, 15000, 15000, receiveTimeout)
  state.connection = WinHttpConnect(state.session, hostname, 443, 0)
  if state.connection == 0 then return _bad(label + " ist nicht erreichbar.") end if
  state.request = WinHttpOpenRequest(state.connection, "GET", resource, 0, 0, 0, WINHTTP_FLAG_SECURE)
  if state.request == 0 then return _bad("Anfrage an " + label + " konnte nicht erstellt werden.") end if
  if range then
    header = "Range: bytes=0-" + str(gguf.MAX_INDEX_BYTES - 1) + "\r\nAccept-Encoding: identity"
    if not WinHttpAddRequestHeaders(state.request, header, 0xFFFFFFFF, 0x20000000) then
      return _bad("GGUF-Header-Anfrage konnte nicht vorbereitet werden.")
    end if
  end if
  if not WinHttpSendRequest(state.request, 0, 0, 0, 0, 0, 0) or not WinHttpReceiveResponse(state.request, 0) then
    return _bad("Anfrage an " + label + " konnte nicht gestartet werden.")
  end if
  status = bytes(4)
  size = bytes(4)
  rawbytes.writeU32LE(size, 0, 4)
  if not WinHttpQueryHeaders(state.request, WINHTTP_QUERY_STATUS_CODE_NUMBER, 0, status, size, 0) then
    return _bad("HTTP-Status konnte nicht gelesen werden.")
  end if
  code = rawbytes.readU32LE(status, 0)
  if code == 200 or (range and code == 206) then return code end if
  if code == 401 or code == 403 then return _bad(label + " antwortete mit HTTP " + str(code) + ". Geschützte Modelle benötigen eine Freigabe.") end if
  if code == 429 then return _bad(label + " begrenzt gerade die Anzahl der Anfragen. Versuche es in Kürze erneut.") end if
  return _bad(label + " antwortete mit HTTP " + str(code) + ".")
end function

function _queryValue(value)
  data = bytes(value)
  if len(data) == 0 then return "" end if
  hex = "0123456789ABCDEF"
  encoded = ""
  for i = 0 to len(data) - 1
    byte = data[i]
    if (byte >= 48 and byte <= 57) or (byte >= 65 and byte <= 90) or (byte >= 97 and byte <= 122) or byte == 45 or byte == 46 or byte == 95 or byte == 126 then
      encoded = encoded + rawbytes.decodeUtf8(slice(data, i, 1))
    else encoded = encoded + "%" + hex[byte >> 4] + hex[byte & 15] end if
  end for
  return encoded
end function

function _catalogJson(resource, source)
  state = DownloadState(0, 0, 0, void, "")
  status = try(_get(state, resource, false, 12000, source))
  if typeof(status) == "error" then _cleanup(state) return status end if
  body = bytes(0)
  chunk = bytes(16384)
  received = bytes(4)
  while true
    if threadStopRequested() then return _fail(state, "Kataloganfrage abgebrochen.") end if
    if not WinHttpReadData(state.request, chunk, len(chunk), received) then return _fail(state, "Katalogantwort konnte nicht gelesen werden.") end if
    count = rawbytes.readU32LE(received, 0)
    if count == 0 then break end if
    if len(body) + count > MAX_CATALOG_BYTES then return _fail(state, "Katalogantwort ist zu groß. Suche eingrenzen.") end if
    body = rawbytes.concat(body, slice(chunk, 0, count))
  end while
  _cleanup(state)
  text = try(rawbytes.decodeUtf8OrError(body))
  if typeof(text) == "error" then return _bad("Ungültige Kodierung der Katalogantwort.") end if
  parsed = try(json.parse(text))
  if typeof(parsed) == "error" then return _bad("Ungültige Katalogantwort von " + sourceLabel(source) + ".") end if
  return parsed
end function

function searchModels(query, sort = "downloads", limit = 40, source = HUGGING_FACE)
  if not _validSource(source) then return _bad("Unbekannte Modellquelle.") end if
  if typeof(query) != "string" or len(query) > 160 then return _bad("Suche auf 160 UTF-8-Bytes begrenzen.") end if
  if sort != "downloads" and sort != "lastModified" then return _bad("Ungültige Katalogsortierung.") end if
  if typeof(limit) != "int" or limit < 1 or limit > 50 then return _bad("Ungültige Trefferzahl.") end if
  if source == MODEL_SCOPE then return _searchModelScope(query, sort, limit) end if
  resource = "/api/models?filter=gguf&gated=false&sort=" + sort + "&direction=-1&limit=" + str(limit) + "&expand=downloads&expand=pipeline_tag&expand=sha&expand=gated&expand=tags"
  if query != "" then resource = resource + "&search=" + _queryValue(query) end if
  document = try(_catalogJson(resource, source))
  if typeof(document) == "error" then return document end if
  if document.kind != "array" then return _bad("Ungültige Katalogantwort von Hugging Face.") end if
  results = lists.List.new()
  for each entry in document.arrayItems
    repo = json.asString(json.get(entry, "id"), "")
    revision = json.asString(json.get(entry, "sha"), "")
    if not _validRepo(repo) or not _safeSegment(revision) then continue end if
    gated = json.get(entry, "gated")
    if gated is not void and (gated.kind != "bool" or gated.boolValue) then continue end if
    tags = json.get(entry, "tags")
    license = ""
    if tags is not void and tags.kind == "array" then
      for each tag in tags.arrayItems
        if tag.kind == "string" and strings.startsWith(tag.stringValue, "license:") then
          license = strings.substr(tag.stringValue, 8, len(tag.stringValue) - 8)
          break
        end if
      end for
    end if
    downloads = json.asNumber(json.get(entry, "downloads"), 0)
    task = json.asString(json.get(entry, "pipeline_tag"), "")
    results.add(CatalogModel(repo, revision, task, downloads, license, source))
  end for
  return results.toArray()
end function

function _searchModelScope(query, sort, limit)
  if sort == "lastModified" then sort = "last_modified" end if
  owner = ""
  if _validRepo(query) then
    parts = strings.split(query, "/")
    owner = "&owner=" + _queryValue(parts[0])
    query = parts[1]
  end if
  if query == "" then query = "GGUF" end if
  resource = "/openapi/v1/models?library=gguf&page_size=50&sort=" + sort + "&search=" + _queryValue(query) + owner
  results = lists.List.new()
  // The public API can return unfiltered entries, so check the model tags as well.
  for pageIndex = 1 to 3
    document = try(_catalogJson(resource + "&page_number=" + str(pageIndex), MODEL_SCOPE))
    if typeof(document) == "error" then return document end if
    data = json.get(document, "data")
    entries = json.get(data, "models")
    if entries is void or entries.kind != "array" then return _bad("Ungültige Suchantwort von ModelScope.") end if
    for each entry in entries.arrayItems
      repo = json.asString(json.get(entry, "id"), "")
      if not _validRepo(repo) or json.asBool(json.get(entry, "private"), false) or json.asBool(json.get(entry, "gated"), false) then continue end if
      gguf = strings.contains(strings.toLowerAscii(repo), "gguf")
      tags = json.get(entry, "tags")
      if not gguf and tags is not void and tags.kind == "array" then
        for each tag in tags.arrayItems
          name = json.asString(tag, "")
          if name == "library:gguf" or name == "custom_tag:gguf" then gguf = true break end if
        end for
      end if
      if not gguf then continue end if
      task = ""
      tasks = json.get(entry, "tasks")
      if tasks is not void and tasks.kind == "array" and len(tasks.arrayItems) > 0 then task = json.asString(tasks.arrayItems[0], "") end if
      results.add(CatalogModel(repo, "master", task, json.asNumber(json.get(entry, "downloads"), 0), json.asString(json.get(entry, "license"), ""), MODEL_SCOPE))
      if results.len() == limit then return results.toArray() end if
    end for
    if len(entries.arrayItems) < 50 then break end if
  end for
  return results.toArray()
end function

function _splitGguf(name)
  start = len(name) - 20
  if start < 0 or name[start] != "-" or strings.substr(name, start + 6, 4) != "-of-" then return false end if
  digits = strings.substr(name, start + 1, 5) + strings.substr(name, start + 10, 5)
  for i = 0 to len(digits) - 1
    if not strings.contains("0123456789", digits[i]) then return false end if
  end for
  return true
end function

function catalogFiles(repo, revision, source = HUGGING_FACE)
  if not _validSource(source) or not _validRepo(repo) or not _safeSegment(revision) then return _bad("Ungültiges Modell-Repository.") end if
  resource = "/api/models/" + repo + "/tree/" + revision + "?recursive=false"
  if source == MODEL_SCOPE then resource = "/api/v1/models/" + repo + "/repo/files?Revision=" + revision + "&Recursive=False" end if
  document = try(_catalogJson(resource, source))
  if typeof(document) == "error" then return document end if
  entries = document
  if source == MODEL_SCOPE then entries = json.get(json.get(document, "Data"), "Files") end if
  if entries is void or entries.kind != "array" then return _bad("Ungültige Dateiliste von " + sourceLabel(source) + ".") end if
  results = lists.List.new()
  for each entry in entries.arrayItems
    name = ""
    size = 0
    fileRevision = revision
    if source == MODEL_SCOPE then
      if json.asString(json.get(entry, "Type"), "") != "blob" then continue end if
      name = json.asString(json.get(entry, "Path"), "")
      size = json.asNumber(json.get(entry, "Size"), 0)
      fileRevision = json.asString(json.get(entry, "Revision"), revision)
    else
      if json.asString(json.get(entry, "type"), "") != "file" then continue end if
      name = json.asString(json.get(entry, "path"), "")
      size = json.asNumber(json.get(entry, "size"), 0)
    end if
    lower = strings.toLowerAscii(name)
    if not _safeSegment(name) or not _safeSegment(fileRevision) or not strings.endsWith(lower, ".gguf") or _splitGguf(lower) then continue end if
    results.add(CatalogFile(name, size, isProjector(lower), fileRevision))
  end for
  return results.toArray()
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
    return _bad("Die Downloadquelle lieferte keinen gültigen GGUF-Dateianfang.")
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

function _inspectFile(repo, filename, revision, source)
  valid = _validate(repo, filename, revision)
  target = modelPath(repo, filename, source, revision)
  if fs.isFile(target) then
    header = gguf.open(target)
    closed = header.close()
    return [header, FileStamp(header.fileSize, "")]
  end if
  state = DownloadState(0, 0, 0, void, "")
  status = try(_request(state, repo, filename, revision, true, source))
  result = status
  if typeof(status) != "error" then result = try(_readPrefix(state.request, status)) end if
  etag = ""
  if typeof(result) != "error" then etag = _header(state.request, WINHTTP_QUERY_ETAG) end if
  _cleanup(state)
  if typeof(result) == "error" then return result end if
  return [result, FileStamp(result.fileSize, etag)]
end function

function inspect(repo, filename, revision, projectorName, context, source = HUGGING_FACE, projectorRevision = "")
  if typeof(context) != "int" or context < 64 or context > 131072 then
    return _bad("Kontextgröße zwischen 64 und 131072 wählen.")
  end if
  checkedModel = _inspectFile(repo, filename, revision, source)
  projector = void
  projectorBytes = 0
  projectorStamp = void
  if projectorName != "" then
    if projectorRevision == "" then projectorRevision = revision end if
    checkedProjector = _inspectFile(repo, projectorName, projectorRevision, source)
    projector = checkedProjector[0]
    projectorStamp = checkedProjector[1]
    projectorBytes = projector.fileSize
  end if
  report = loaders.inspect(checkedModel[0], context, projector)
  tested = []
  preset = matchingPreset(repo, filename)
  if source == HUGGING_FACE and preset is not void and revision == preset.revision and revision != "main" then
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

function download(repo, filename, revision, events, expected = void, source = HUGGING_FACE)
  valid = try(_validate(repo, filename, revision))
  if typeof(valid) == "error" then return valid end if
  target = try(modelPath(repo, filename, source, revision))
  if typeof(target) == "error" then return target end if
  if fs.isFile(target) then
    size = fs.fileSize(target)
    if not _matchesStamp(expected, size, "") then return _bad(FILE_CHANGED) end if
    return target
  end if
  models = try(ensureDirectories())
  if typeof(models) == "error" then return models end if
  if source == MODEL_SCOPE then
    prepared = try(files.createDirectory(path.join(models, "ModelScope")))
    if typeof(prepared) == "error" then return prepared end if
  end if
  folder = path.directoryName(target)
  created = try(files.createDirectory(path.directoryName(folder)))
  if typeof(created) == "error" then return created end if
  created = try(files.createDirectory(folder))
  if typeof(created) == "error" then return created end if
  transfer = uuid.v4()
  state = DownloadState(0, 0, 0, void, path.join(folder, transfer + ".part"))
  status = try(_request(state, repo, filename, revision, false, source))
  if typeof(status) == "error" then return _fail(state, status.message) end if
  total = _contentLength(state.request)
  if not _matchesStamp(expected, total, _header(state.request, WINHTTP_QUERY_ETAG)) then return _fail(state, FILE_CHANGED) end if
  state.file = try(files.createNew(state.partialPath))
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
  moved = try(files.atomicMove(state.partialPath, target, false))
  if typeof(moved) == "error" then
    if fs.isFile(target) and fs.fileSize(target) == done then fs.delete(state.partialPath) return target end if
    return _fail(state, "Modelldatei konnte nicht fertiggestellt werden.")
  end if
  return target
end function
