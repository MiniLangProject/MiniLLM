// SPDX-License-Identifier: Apache-2.0
// Bounded PCM16 capture from the default Windows input device.
package std.llm_capture_windows

import std.bytes as raw

extern function waveInOpen(device as bytes, id as u32, format as bytes, callback as ptr, instance as ptr, flags as u32) from "winmm.dll" returns u32
extern function waveInPrepareHeader(device as ptr, header as bytes, size as u32) from "winmm.dll" returns u32
extern function waveInAddBuffer(device as ptr, header as bytes, size as u32) from "winmm.dll" returns u32
extern function waveInStart(device as ptr) from "winmm.dll" returns u32
extern function waveInStop(device as ptr) from "winmm.dll" returns u32
extern function waveInReset(device as ptr) from "winmm.dll" returns u32
extern function waveInUnprepareHeader(device as ptr, header as bytes, size as u32) from "winmm.dll" returns u32
extern function waveInClose(device as ptr) from "winmm.dll" returns u32

const CAPTURE_ERROR = 1797
const SAMPLE_RATE = 16000
const MAX_SECONDS = 30
const HEADER_SIZE = 48

struct Recorder
  device
  header
  pcm
  prepared

  static function start()
    format = bytes(18)
    raw.writeU16LE(format, 0, 1)
    raw.writeU16LE(format, 2, 1)
    raw.writeU32LE(format, 4, SAMPLE_RATE)
    raw.writeU32LE(format, 8, SAMPLE_RATE * 2)
    raw.writeU16LE(format, 12, 2)
    raw.writeU16LE(format, 14, 16)
    result = bytes(8)
    code = waveInOpen(result, 0xFFFFFFFF, format, 0, 0, 0)
    if code != 0 then return error(CAPTURE_ERROR, "Mikrofon konnte nicht geöffnet werden (WinMM " + str(code) + ").") end if
    device = raw.readU32LE(result, 0) | (raw.readU32LE(result, 4) << 32)
    recorder = Recorder(device, bytes(HEADER_SIZE), bytes(SAMPLE_RATE * MAX_SECONDS * 2), false)
    result = try(recorder._begin())
    if typeof(result) == "error" then
      recorder.finish(false)
      return result
    end if
    return recorder
  end function

  function _begin()
    address = nativeBytesPtr(this.pcm)
    raw.writeU32LE(this.header, 0, address & 0xFFFFFFFF)
    raw.writeU32LE(this.header, 4, (address >> 32) & 0xFFFFFFFF)
    raw.writeU32LE(this.header, 8, len(this.pcm))
    code = waveInPrepareHeader(this.device, this.header, HEADER_SIZE)
    if code == 0 then
      this.prepared = true
      code = waveInAddBuffer(this.device, this.header, HEADER_SIZE)
      if code == 0 then code = waveInStart(this.device) end if
    end if
    if code != 0 then return error(CAPTURE_ERROR, "Mikrofonaufnahme konnte nicht starten (WinMM " + str(code) + ").") end if
    return true
  end function

  function full()
    return (raw.readU32LE(this.header, 24) & 1) != 0
  end function

  function finish(keep)
    stopped = 0
    if keep then stopped = waveInStop(this.device) end if
    reset = waveInReset(this.device)
    count = raw.readU32LE(this.header, 12)
    unprepared = 0
    if this.prepared then unprepared = waveInUnprepareHeader(this.device, this.header, HEADER_SIZE) end if
    closed = waveInClose(this.device)
    this.device = 0
    if stopped != 0 or reset != 0 or unprepared != 0 or closed != 0 then return error(CAPTURE_ERROR, "Mikrofonaufnahme konnte nicht beendet werden.") end if
    if not keep then return end if
    if count > len(this.pcm) or count % 2 != 0 then return error(CAPTURE_ERROR, "Ungültige Mikrofonaufnahme.") end if
    return slice(this.pcm, 0, count)
  end function
end struct

function samples(pcm)
  count = len(pcm) div 2
  if count < SAMPLE_RATE div 4 then return error(CAPTURE_ERROR, "Die Aufnahme war zu kurz.") end if
  result = array(count)
  audible = false
  for i = 0 to count - 1
    value = raw.readU16LE(pcm, i * 2)
    if value >= 32768 then value -= 65536 end if
    if value > 128 or value < -128 then audible = true end if
    result[i] = value / 32768.0
  end for
  if not audible then return error(CAPTURE_ERROR, "Die Aufnahme ist zu leise. Prüfe das Windows-Standardmikrofon.") end if
  return result
end function
