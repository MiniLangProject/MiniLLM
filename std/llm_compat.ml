// SPDX-License-Identifier: Apache-2.0
// Text inference for catalog models routed to the packaged llama.cpp runtime.
package std.llm_compat

import std.bytes as raw
import std.fs as fs
import std.path as paths
import std.process as process
import std.time as clock
import std.string as strings
import std.uuid as uuid
import std.llm_settings as cfg
import std.llm_remote as transport

extern function CreateJobObjectW(attributes as ptr, name as ptr) from "kernel32.dll" returns ptr
extern function SetInformationJobObject(job as ptr, kind as i32, info as bytes, size as u32) from "kernel32.dll" returns bool
extern function AssignProcessToJobObject(job as ptr, process as ptr) from "kernel32.dll" returns bool
extern function CreateProcessW(application as wstr, command as wstr, processAttributes as ptr, threadAttributes as ptr, inherit as bool, flags as u32, environment as ptr, directory as wstr, startup as bytes, information as bytes) from "kernel32.dll" returns bool
extern function ResumeThread(thread as ptr) from "kernel32.dll" returns u32
extern function TerminateProcess(process as ptr, exitCode as u32) from "kernel32.dll" returns bool
extern function CloseHandle(handle as ptr) from "kernel32.dll" returns bool
extern function WaitForSingleObject(handle as ptr, timeout as u32) from "kernel32.dll" returns u32

function executable()
  folder = process.environment("LOCALAPPDATA")
  if typeof(folder) != "string" or folder == "" then return "" end if
  return paths.join(folder, "MiniLLM/compat/b12870/llama-server.exe")
end function

function available()
  path = executable()
  return path != "" and fs.isFile(path)
end function

function _bad(message)
  return error(1806, message)
end function

function _pointer(value, offset)
  return raw.readU32LE(value, offset) | (raw.readU32LE(value, offset + 4) << 32)
end function

function _start(command, program)
  job = CreateJobObjectW(0, 0)
  if job == 0 then return _bad("Die lokale Kompatibilitätslaufzeit konnte nicht vorbereitet werden.") end if
  limits = bytes(144, 0)
  raw.writeU32LE(limits, 16, 0x2000) // JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE
  if not SetInformationJobObject(job, 9, limits, len(limits)) then
    CloseHandle(job)
    return _bad("Die Lebensdauer der lokalen Laufzeit konnte nicht abgesichert werden.")
  end if
  startup = bytes(104, 0)
  raw.writeU32LE(startup, 0, len(startup))
  info = bytes(24, 0)
  // Attach before resuming the child so it cannot outlive this application.
  if not CreateProcessW(program, command, 0, 0, false, 0x08000004, 0, paths.directoryName(program), startup, info) then
    CloseHandle(job)
    return _bad("llama-server.exe konnte nicht gestartet werden.")
  end if
  child = _pointer(info, 0)
  thread = _pointer(info, 8)
  attached = AssignProcessToJobObject(job, child)
  resumed = false
  if attached then resumed = (ResumeThread(thread) & 0xFFFFFFFF) != 0xFFFFFFFF end if
  CloseHandle(thread)
  if not resumed then
    TerminateProcess(child, 1)
    CloseHandle(child)
    CloseHandle(job)
    return _bad("Der Start der lokalen Laufzeit konnte nicht abgeschlossen werden.")
  end if
  return [job, child]
end function

struct Session
  job
  child
  client
  baseUrl
  key
  backend

  function close()
    this.client.close()
    if this.job != 0 then CloseHandle(this.job) this.job = 0 end if
    if this.child != 0 then
      WaitForSingleObject(this.child, 5000)
      CloseHandle(this.child)
      this.child = 0
    end if
    return true
  end function

  function configure(timeoutMs, stops)
    if timeoutMs == 0 then timeoutMs = 180000 end if
    return this.client.configure(timeoutMs, stops)
  end function

  function begin(settings, history, summary, tools)
    request = cfg.Settings.fromJson(settings.toJson())
    request.remoteEndpoint = this.baseUrl
    request.remoteModel = "minillm-local"
    request.remoteSampling = true
    request.remoteUsage = true
    return this.client.beginWithKey(request, history, summary, tools, this.key)
  end function

  function cancel() return this.client.cancel() end function
  function nextPiece() return this.client.nextPiece() end function
  function stats() return this.client.stats() end function
  function resultText() return this.client.resultText() end function
  function completedCalls() return this.client.completedCalls() end function
  function callHistory() return this.client.callHistory() end function
  function executionBackend() return this.backend end function
end struct

function open(settings)
  program = executable()
  if not available() then return _bad("Für dieses Modell wird die lokale Kompatibilitätslaufzeit benötigt. Starte scripts/windows/setup-compat.ps1.") end if
  if settings.projectorPath != "" then return _bad("Dieser Katalogeintrag unterstützt in MiniLLM Texteingaben.") end if
  if settings.backend == "cuda" or settings.backend == "opencl" then return _bad("Die lokale Kompatibilitätslaufzeit unterstützt CPU und Vulkan.") end if
  path = paths.join(process.currentDirectory(), settings.modelPath)
  if not fs.isFile(path) or strings.contains(path, "\"") then return _bad("Lokale GGUF-Datei nicht gefunden.") end if
  key = uuid.v4()
  layers = "auto"
  backend = "llama.cpp Vulkan/CPU"
  // The catalog uses mmap on the CPU by default. Explicit Vulkan offload
  // remains available, including a fixed layer count for smaller devices.
  if settings.backend == "cpu" or (settings.backend == "auto" and settings.gpuLayers <= 0) then
    layers = "0"
    backend = "llama.cpp CPU"
  else if settings.gpuLayers > 0 then layers = str(settings.gpuLayers) end if
  for attempt = 0 to 2
    port = 49152 + (clock.ticks() + attempt * 701) % 16384
    base = "http://127.0.0.1:" + str(port) + "/v1"
    command = "\"" + program + "\" --model \"" + path + "\" --host 127.0.0.1 --port " + str(port)
    command = command + " --alias minillm-local --api-key " + key + " --no-ui --no-mmproj --no-warmup --parallel 1"
    command = command + " --ctx-size " + str(settings.contextTokens) + " --batch-size " + str(settings.batchTokens) + " --gpu-layers " + layers
    if settings.threads > 0 then command = command + " --threads " + str(settings.threads) end if
    child = try(_start(command, program))
    if typeof(child) == "error" then return child end if
    session = Session(child[0], child[1], transport.RemoteSession.create(), base, key, backend)
    started = clock.ticks()
    while WaitForSingleObject(session.child, 0) == 258 and clock.ticks() - started < 300000
      if threadStopRequested() then session.close() return _bad("Laden abgebrochen.") end if
      if transport.probeLocal(port, key) then
        session.configure(settings.timeoutMs, settings.stopSequences)
        return session
      end if
      clock.sleep(250)
    end while
    elapsed = clock.ticks() - started
    session.close()
    if elapsed >= 2000 then break end if
  end for
  return _bad("Die lokale Laufzeit konnte das Modell nicht laden. Prüfe Datei, Arbeitsspeicher und GPU-Einstellungen.")
end function
