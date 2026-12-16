// SPDX-License-Identifier: Apache-2.0
// Bounded PCM16 capture from the default Windows input device.
package std.llm_capture_windows

import std.bytes as raw

extern function waveInOpen(device as bytes, id as u32, format as bytes, callback as ptr, instance as ptr, flags as u32) from "winmm.dll" returns u32
extern function waveInPrepareHeader(device as ptr, header as ptr, size as u32) from "winmm.dll" returns u32
extern function waveInAddBuffer(device as ptr, header as ptr, size as u32) from "winmm.dll" returns u32
extern function waveInStart(device as ptr) from "winmm.dll" returns u32
extern function waveInStop(device as ptr) from "winmm.dll" returns u32
extern function waveInReset(device as ptr) from "winmm.dll" returns u32
extern function waveInUnprepareHeader(device as ptr, header as ptr, size as u32) from "winmm.dll" returns u32
extern function waveInClose(device as ptr) from "winmm.dll" returns u32

const CAPTURE_ERROR = 1797
const SAMPLE_RATE = 16000
const MAX_SECONDS = 30
const HEADER_SIZE = 48
const LIVE_BLOCKS = MAX_SECONDS * 5

struct Recorder
  device
  headers
  pcm
  blockCount
  blockBytes
  prepared
  consumed

  static function start(live)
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
    blocks = 1
    if live then blocks = LIVE_BLOCKS end if
    capacity = SAMPLE_RATE * MAX_SECONDS * 2
    recorder = Recorder(device, bytes(HEADER_SIZE * blocks), bytes(capacity), blocks, capacity div blocks, 0, 0)
    result = try(recorder._begin())
    if typeof(result) == "error" then
      recorder.finish(false)
      return result
    end if
    return recorder
  end function

  function _begin()
    // Queue the full bounded recording up front so WinMM can capture while the GUI or ASR is busy.
    data = nativeBytesPtr(this.pcm)
    headers = nativeBytesPtr(this.headers)
    for i = 0 to this.blockCount - 1
      offset = i * HEADER_SIZE
      address = data + i * this.blockBytes
      raw.writeU32LE(this.headers, offset, address & 0xFFFFFFFF)
      raw.writeU32LE(this.headers, offset + 4, (address >> 32) & 0xFFFFFFFF)
      raw.writeU32LE(this.headers, offset + 8, this.blockBytes)
      code = waveInPrepareHeader(this.device, headers + offset, HEADER_SIZE)
      if code != 0 then return error(CAPTURE_ERROR, "Mikrofonpuffer konnte nicht vorbereitet werden (WinMM " + str(code) + ").") end if
      this.prepared = this.prepared + 1
      code = waveInAddBuffer(this.device, headers + offset, HEADER_SIZE)
      if code != 0 then return error(CAPTURE_ERROR, "Mikrofonpuffer konnte nicht eingereiht werden (WinMM " + str(code) + ").") end if
    end for
    code = waveInStart(this.device)
    if code != 0 then return error(CAPTURE_ERROR, "Mikrofonaufnahme konnte nicht starten (WinMM " + str(code) + ").") end if
    return true
  end function

  function full()
    return (raw.readU32LE(this.headers, (this.blockCount - 1) * HEADER_SIZE + 24) & 1) != 0
  end function

  function read()
    // Only read buffers WinMM has returned. A short block can occur on stop.
    start = this.consumed * this.blockBytes
    size = 0
    while this.consumed < this.blockCount and (raw.readU32LE(this.headers, this.consumed * HEADER_SIZE + 24) & 1) != 0
      count = raw.readU32LE(this.headers, this.consumed * HEADER_SIZE + 12)
      if count > this.blockBytes or count % 2 != 0 then return error(CAPTURE_ERROR, "Ungültige Mikrofonaufnahme.") end if
      this.consumed = this.consumed + 1
      size += count
      if count < this.blockBytes then break end if
    end while
    if size == 0 then return bytes() end if
    return slice(this.pcm, start, size)
  end function

  function finish(keep)
    stopped = 0
    if keep then stopped = waveInStop(this.device) end if
    reset = waveInReset(this.device)
    pcm = void
    if keep then pcm = try(this.read()) end if
    unprepared = 0
    headers = nativeBytesPtr(this.headers)
    if this.prepared > 0 then
      for i = 0 to this.prepared - 1
        code = waveInUnprepareHeader(this.device, headers + i * HEADER_SIZE, HEADER_SIZE)
        if code != 0 then unprepared = code end if
      end for
    end if
    closed = waveInClose(this.device)
    this.device = 0
    if stopped != 0 or reset != 0 or unprepared != 0 or closed != 0 then return error(CAPTURE_ERROR, "Mikrofonaufnahme konnte nicht beendet werden.") end if
    return pcm
  end function
end struct

function samples(pcm)
  count = len(pcm) div 2
  if count < SAMPLE_RATE div 4 then return error(CAPTURE_ERROR, "Die Aufnahme war zu kurz.") end if
  result = pcmSamples(pcm)
  for each value in result
    if value > 0.00390625 or value < -0.00390625 then return result end if
  end for
  return error(CAPTURE_ERROR, "Die Aufnahme ist zu leise. Prüfe das Windows-Standardmikrofon.")
end function

function pcmSamples(pcm)
  count = len(pcm) div 2
  if count == 0 then return [] end if
  result = array(count)
  for i = 0 to count - 1
    value = raw.readU16LE(pcm, i * 2)
    if value >= 32768 then value -= 65536 end if
    result[i] = value / 32768.0
  end for
  return result
end function
