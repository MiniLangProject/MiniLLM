// System memory snapshot for the Windows desktop resource page.
package std.llm_resources_windows

import std.bytes as raw

extern function _memory(status as bytes) from "kernel32.dll" symbol "GlobalMemoryStatusEx" returns bool
extern function _currentProcess() from "kernel32.dll" symbol "GetCurrentProcess" returns ptr
extern function _processMemory(process as ptr, counters as bytes, size as u32) from "psapi.dll" symbol "GetProcessMemoryInfo" returns bool
extern function _load(name as wstr) from "kernel32.dll" symbol "LoadLibraryW" returns ptr
extern function _symbol(module as ptr, name as cstr) from "kernel32.dll" symbol "GetProcAddress" returns ptr
extern function _invoke(instance as ptr, address as u64, convention as i32, returnType as u32, count as u32, types as bytes, arguments as bytes, result as bytes) from "oleaut32.dll" symbol "DispCallFunc" returns i32

const VT_I4 = 3
const VT_UI4 = 19
const VT_UI8 = 21

gNvml = 0

struct Snapshot
  totalRam
  freeRam
  processRam
  totalGpu
  freeGpu
end struct

function _u64(data, offset)
  return raw.readU32LE(data, offset) | (raw.readU32LE(data, offset + 4) << 32)
end function

function _put(data, offset, value)
  raw.writeU32LE(data, offset, value & 0xFFFFFFFF)
  raw.writeU32LE(data, offset + 4, (value >> 32) & 0xFFFFFFFF)
end function

function _call(address, types, values)
  count = len(types)
  signature = bytes(count * 2)
  references = bytes(count * 8)
  variants = bytes(count * 24)
  if count > 0 then
    for i = 0 to count - 1
      raw.writeU16LE(signature, i * 2, types[i])
      raw.writeU16LE(variants, i * 24, types[i])
      _put(variants, i * 24 + 8, values[i])
      _put(references, i * 8, nativeBytesPtr(variants) + i * 24)
    end for
  end if
  result = bytes(24)
  if _invoke(0, address, 4, VT_I4, count, signature, references, result) < 0 then return -1 end if
  return raw.readU32LE(result, 8)
end function

function _gpuMemory()
  global gNvml
  if gNvml == 0 then gNvml = _load("nvml.dll") end if
  if gNvml == 0 then return [0, 0] end if
  init = _symbol(gNvml, "nvmlInit_v2")
  handleAt = _symbol(gNvml, "nvmlDeviceGetHandleByIndex_v2")
  memoryAt = _symbol(gNvml, "nvmlDeviceGetMemoryInfo")
  shutdown = _symbol(gNvml, "nvmlShutdown")
  if init == 0 or handleAt == 0 or memoryAt == 0 or shutdown == 0 then return [0, 0] end if
  if _call(init, [], []) != 0 then return [0, 0] end if
  handle = bytes(8)
  result = [0, 0]
  if _call(handleAt, [VT_UI4, VT_UI8], [0, nativeBytesPtr(handle)]) == 0 then
    info = bytes(24)
    if _call(memoryAt, [VT_UI8, VT_UI8], [_u64(handle, 0), nativeBytesPtr(info)]) == 0 then
      result = [_u64(info, 0), _u64(info, 8)]
    end if
  end if
  stopped = _call(shutdown, [], [])
  return result
end function

function snapshot()
  status = bytes(64)
  raw.writeU32LE(status, 0, 64)
  if not _memory(status) then return error(1785, "RAM-Status nicht verfügbar") end if
  processRam = processBytes()
  gpu = _gpuMemory()
  return Snapshot(_u64(status, 8), _u64(status, 16), processRam, gpu[0], gpu[1])
end function

function processBytes()
  counters = bytes(80)
  raw.writeU32LE(counters, 0, 80)
  processRam = 0
  if _processMemory(_currentProcess(), counters, 80) then processRam = _u64(counters, 16) end if
  return processRam
end function
