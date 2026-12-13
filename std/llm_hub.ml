// SPDX-License-Identifier: Apache-2.0
// Windows Hugging Face GGUF downloader. No external runtime or process.
package std.llm_hub

import std.process as process
import std.path as path
import std.fs as fs
import std.io.file as files
import std.string as strings
import std.bytes as rawbytes

extern function WinHttpOpen(agent as wstr, accessType as u32, proxy as ptr, bypass as ptr, flags as u32) from "winhttp.dll" returns ptr
extern function WinHttpConnect(session as ptr, server as wstr, port as u32, reserved as u32) from "winhttp.dll" returns ptr
extern function WinHttpOpenRequest(connection as ptr, verb as wstr, objectName as wstr, version as ptr, referrer as ptr, acceptTypes as ptr, flags as u32) from "winhttp.dll" returns ptr
extern function WinHttpSetTimeouts(handle as ptr, resolveMs as i32, connectMs as i32, sendMs as i32, receiveMs as i32) from "winhttp.dll" returns bool
extern function WinHttpSendRequest(request as ptr, headers as ptr, headerLength as u32, optional as ptr, optionalLength as u32, totalLength as u32, context as u64) from "winhttp.dll" returns bool
extern function WinHttpReceiveResponse(request as ptr, reserved as ptr) from "winhttp.dll" returns bool
extern function WinHttpQueryHeaders(request as ptr, level as u32, name as ptr, buffer as bytes, length as bytes, index as ptr) from "winhttp.dll" returns bool
extern function WinHttpReadData(request as ptr, buffer as bytes, capacity as u32, received as bytes) from "winhttp.dll" returns bool
extern function WinHttpCloseHandle(handle as ptr) from "winhttp.dll" returns bool

const HUB_ERROR = 1786
const WINHTTP_FLAG_SECURE = 0x00800000
const WINHTTP_QUERY_STATUS_CODE_NUMBER = 0x20000013
const WINHTTP_QUERY_CONTENT_LENGTH = 5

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

function download(repo, filename, revision, events)
  valid = try(_validate(repo, filename, revision))
  if typeof(valid) == "error" then return valid end if
  target = try(modelPath(repo, filename))
  if typeof(target) == "error" then return target end if
  if fs.isFile(target) then return target end if
  models = try(ensureDirectories())
  if typeof(models) == "error" then return models end if
  folder = path.directoryName(target)
  created = try(files.createDirectory(folder))
  if typeof(created) == "error" then return created end if
  state = DownloadState(0, 0, 0, void, target + ".part")
  if fs.exists(state.partialPath) then fs.delete(state.partialPath) end if
  state.session = WinHttpOpen("MiniLLM/1.0", 0, 0, 0, 0)
  if state.session == 0 then return _fail(state, "WinHTTP konnte nicht gestartet werden.") end if
  WinHttpSetTimeouts(state.session, 15000, 15000, 15000, 30000)
  state.connection = WinHttpConnect(state.session, "huggingface.co", 443, 0)
  if state.connection == 0 then return _fail(state, "Hugging Face ist nicht erreichbar.") end if
  resource = "/" + repo + "/resolve/" + revision + "/" + filename + "?download=true"
  state.request = WinHttpOpenRequest(state.connection, "GET", resource, 0, 0, 0, WINHTTP_FLAG_SECURE)
  if state.request == 0 then return _fail(state, "Hugging-Face-Anfrage konnte nicht erstellt werden.") end if
  if not WinHttpSendRequest(state.request, 0, 0, 0, 0, 0, 0) or not WinHttpReceiveResponse(state.request, 0) then return _fail(state, "Hugging-Face-Download konnte nicht gestartet werden.") end if
  status = bytes(4, 0)
  statusLength = bytes(4, 0)
  rawbytes.writeU32LE(statusLength, 0, 4)
  if not WinHttpQueryHeaders(state.request, WINHTTP_QUERY_STATUS_CODE_NUMBER, 0, status, statusLength, 0) then return _fail(state, "HTTP-Status konnte nicht gelesen werden.") end if
  code = rawbytes.readU32LE(status, 0)
  if code != 200 then return _fail(state, "Hugging Face antwortete mit HTTP " + str(code) + ". Bei geschützten Modellen ist eine Freigabe nötig.") end if
  total = 0
  lengthText = bytes(64, 0)
  lengthSize = bytes(4, 0)
  rawbytes.writeU32LE(lengthSize, 0, 128)
  if WinHttpQueryHeaders(state.request, WINHTTP_QUERY_CONTENT_LENGTH, 0, lengthText, lengthSize, 0) then
    parsed = toNumber(decode16Z(lengthText))
    if typeof(parsed) == "int" and parsed > 0 then total = parsed end if
  end if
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
