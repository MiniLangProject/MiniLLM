// SPDX-License-Identifier: Apache-2.0
package std.llm_asset_download

import std.llm_hub as hub
import std.bytes as raw
import std.fs as fs
import std.io.file as files
import std.path as paths
import std.string as strings
import std.encoding.hex as hex

extern function BCryptOpenAlgorithmProvider(provider as bytes, name as wstr, implementation as ptr, flags as u32) from "bcrypt.dll" returns i32
extern function BCryptCloseAlgorithmProvider(provider as ptr, flags as u32) from "bcrypt.dll" returns i32
extern function BCryptCreateHash(provider as ptr, handle as bytes, object as ptr, objectLength as u32, secret as ptr, secretLength as u32, flags as u32) from "bcrypt.dll" returns i32
extern function BCryptHashData(handle as ptr, input as bytes, count as u32, flags as u32) from "bcrypt.dll" returns i32
extern function BCryptFinishHash(handle as ptr, output as bytes, count as u32, flags as u32) from "bcrypt.dll" returns i32
extern function BCryptDestroyHash(handle as ptr) from "bcrypt.dll" returns i32

const CHUNK = 1048576

function _bad(message)
  return error(1807, message)
end function

function cancelled(stop)
  return threadStopRequested() or (stop is not void and stop.tryWait())
end function

function _pointer(value)
  return raw.readU32LE(value, 0) | (raw.readU32LE(value, 4) << 32)
end function

function ensureDirectory(folder)
  if fs.isDir(folder) then return true end if
  parent = paths.directoryName(folder)
  if parent == "" or parent == folder then return _bad("Zielordner ist nicht erreichbar: " + folder) end if
  ready = try(ensureDirectory(parent))
  if typeof(ready) == "error" then return ready end if
  created = try(files.createDirectory(folder))
  if typeof(created) == "error" and not fs.isDir(folder) then return created end if
  return true
end function

function _checksum(file, label, events, stop)
  slot = bytes(8, 0)
  if BCryptOpenAlgorithmProvider(slot, "SHA256", 0, 0) != 0 then return _bad("SHA-256 konnte nicht geöffnet werden.") end if
  provider = _pointer(slot)
  defer BCryptCloseAlgorithmProvider(provider, 0)
  if BCryptCreateHash(provider, slot, 0, 0, 0, 0, 0) != 0 then return _bad("SHA-256 konnte nicht gestartet werden.") end if
  hash = _pointer(slot)
  defer BCryptDestroyHash(hash)
  chunk = bytes(CHUNK, 0)
  size = file.size()
  offset = 0
  nextReport = 0
  while offset < size
    if cancelled(stop) then return _bad("Einrichtung abgebrochen.") end if
    count = try(file.readAt(offset, chunk, 0, CHUNK))
    if typeof(count) == "error" then return count end if
    if count <= 0 or BCryptHashData(hash, chunk, count, 0) != 0 then return _bad("Datei konnte nicht vollständig geprüft werden: " + label) end if
    offset += count
    if events is not void and offset >= nextReport then
      events.Send(hub.HubEvent("verify", label, offset, size, ""))
      nextReport = offset + 67108864
    end if
  end while
  digest = bytes(32, 0)
  if BCryptFinishHash(hash, digest, len(digest), 0) != 0 then return _bad("SHA-256-Prüfung fehlgeschlagen.") end if
  return hex.encode(digest)
end function

function _sameDigest(file, asset, events, stop)
  digest = try(_checksum(file, asset.filename, events, stop))
  if typeof(digest) == "error" then return digest end if
  return digest == strings.toLowerAscii(asset.sha256)
end function

function _receive(partial, asset, base, resource, offset, events, stop)
  state = hub.DownloadState(0, 0, 0, void, "")
  defer hub._cleanup(state)
  headers = "Accept-Encoding: identity"
  if offset > 0 then headers += "\r\nRange: bytes=" + str(offset) + "-" end if
  status = try(hub.getHttps(state, base, resource, headers, 15000))
  if typeof(status) == "error" then return status end if
  if status == 416 and offset > 0 then return offset end if
  length = hub._contentLength(state.request)
  total = length
  if status == 200 and offset > 0 then
    // The server ignored Range. Retry from zero without mixing responses.
    reset = try(partial.truncate(0))
    if typeof(reset) == "error" then return reset end if
    offset = 0
  else if status == 206 and offset > 0 then
    range = hub._header(state.request, hub.WINHTTP_QUERY_CONTENT_RANGE)
    prefix = "bytes " + str(offset) + "-"
    sections = strings.split(range, "/")
    if len(sections) != 2 or not strings.startsWith(sections[0], prefix) then return _bad("Downloadquelle lieferte einen falschen Dateioffset.") end if
    total = toNumber(sections[1])
    if typeof(total) != "int" or total <= offset or sections[0] != prefix + str(total - 1) or (length > 0 and length != total - offset) then return _bad("Downloadquelle lieferte eine ungültige Dateilänge.") end if
  else if status != 200 then
    return _bad("Download für " + asset.filename + " fehlgeschlagen (HTTP " + str(status) + ").")
  end if
  size = bytes(4, 0)
  chunk = bytes(CHUNK, 0)
  report = offset
  while true
    if cancelled(stop) then return _bad("Einrichtung abgebrochen.") end if
    if not hub.WinHttpReadData(state.request, chunk, len(chunk), size) then return _bad("Download unterbrochen: " + asset.filename) end if
    count = raw.readU32LE(size, 0)
    if count == 0 then break end if
    if total > 0 and offset + count > total then return _bad("Download ist größer als angekündigt.") end if
    written = try(partial.writeAt(offset, chunk, 0, count))
    if typeof(written) == "error" then return written end if
    offset += count
    if events is not void and offset >= report then
      events.Send(hub.HubEvent("progress", asset.filename, offset, total, ""))
      report = offset + 4194304
    end if
  end while
  if offset == 0 or (total > 0 and offset != total) then return _bad("Download ist unvollständig: " + asset.filename) end if
  return offset
end function

function download(asset, folder, events = void, stop = void)
  if not hub._safeSegment(asset.filename) or not strings.startsWith(asset.url, "https://") or len(asset.sha256) != 64 then return _bad("Ungültige Downloadangaben im Modell-Plugin.") end if
  split = strings.indexOf(asset.url, "/", 8)
  if split < 9 then return _bad("Ungültige Download-Adresse.") end if
  host = strings.substr(asset.url, 8, split - 8)
  if not hub._safeSegment(host) then return _bad("Ungültiger Download-Host.") end if
  resource = strings.substr(asset.url, split, len(asset.url) - split)
  destination = paths.join(folder, asset.filename)
  prepared = try(ensureDirectory(folder))
  if typeof(prepared) == "error" then return prepared end if
  lock = try(files.openReadWrite(destination + ".setup.lock", true))
  if typeof(lock) == "error" then return lock end if
  defer lock.close()
  locked = try(lock.lock("exclusive", false))
  if typeof(locked) == "error" then return _bad("Datei wird bereits eingerichtet: " + asset.filename) end if
  if cancelled(stop) then return _bad("Einrichtung abgebrochen.") end if
  if fs.isFile(destination) then
    existing = files.openRead(destination)
    defer existing.close()
    valid = try(_sameDigest(existing, asset, events, stop))
    if typeof(valid) == "error" then return valid end if
    if not valid then return _bad("Vorhandene Datei hat eine andere Prüfsumme: " + destination) end if
    return destination
  end if
  temporary = destination + "." + strings.substr(asset.sha256, 0, 12) + ".part"
  partial = files.openReadWrite(temporary, true)
  defer partial.close()
  received = try(_receive(partial, asset, host, resource, partial.size(), events, stop))
  if typeof(received) == "error" then return received end if
  valid = try(_sameDigest(partial, asset, events, stop))
  if typeof(valid) == "error" then return valid end if
  if not valid then
    closed = partial.close()
    aside = temporary + ".invalid"
    if not fs.exists(aside) then preserved = try(files.atomicMove(temporary, aside, false)) end if
    return _bad("Falsche Prüfsumme: " + asset.filename + ". Temporäre Datei wurde getrennt, falls möglich.")
  end if
  synced = partial.flush()
  closed = partial.close()
  published = try(files.atomicMove(temporary, destination, false))
  if typeof(published) == "error" then return published end if
  return destination
end function
