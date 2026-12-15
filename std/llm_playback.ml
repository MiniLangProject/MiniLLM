// SPDX-License-Identifier: Apache-2.0
// Asynchronous mono PCM16 playback on the default output device.
package std.llm_playback

import std.bytes as raw
import std.time as clock

#if TARGET_OS == "windows"
extern function waveOutOpen(device as bytes, id as u32, format as bytes, cb as ptr, instance as ptr, flags as u32) from "winmm.dll" returns u32
extern function waveOutPrepareHeader(device as ptr, header as bytes, size as u32) from "winmm.dll" returns u32
extern function waveOutWrite(device as ptr, header as bytes, size as u32) from "winmm.dll" returns u32
extern function waveOutReset(device as ptr) from "winmm.dll" returns u32
extern function waveOutUnprepareHeader(device as ptr, header as bytes, size as u32) from "winmm.dll" returns u32
extern function waveOutClose(device as ptr) from "winmm.dll" returns u32
#else
// The Linux runtime resolves these only when playback is requested.
const SDL_INIT_AUDIO = 16
extern function SDL_InitSubSystem(flags as u32) from "libSDL2-2.0.so.0" returns i32
extern function SDL_QuitSubSystem(flags as u32) from "libSDL2-2.0.so.0" returns void
extern function SDL_GetError() from "libSDL2-2.0.so.0" returns cstr
extern function SDL_OpenAudioDevice(name as ptr, capture as i32, desired as bytes, obtained as ptr, changes as i32) from "libSDL2-2.0.so.0" returns u32
extern function SDL_CloseAudioDevice(device as u32) from "libSDL2-2.0.so.0" returns void
extern function SDL_PauseAudioDevice(device as u32, pause as i32) from "libSDL2-2.0.so.0" returns void
extern function SDL_QueueAudio(device as u32, pcm as bytes, size as u32) from "libSDL2-2.0.so.0" returns i32
extern function SDL_GetQueuedAudioSize(device as u32) from "libSDL2-2.0.so.0" returns u32
#endif

struct Player
  device
  buffers
  failure
  first
  gaps
  queued
  required

  static function create()
    return Player(0, [], "", 0, 0, 0, false)
  end function

#if TARGET_OS == "windows"
  function _open()
    format = bytes(18)
    raw.writeU16LE(format, 0, 1)
    raw.writeU16LE(format, 2, 1)
    raw.writeU32LE(format, 4, 44100)
    raw.writeU32LE(format, 8, 88200)
    raw.writeU16LE(format, 12, 2)
    raw.writeU16LE(format, 14, 16)
    result = bytes(8)
    code = waveOutOpen(result, 0xFFFFFFFF, format, 0, 0, 0)
    if code != 0 then this.failure = "waveOutOpen (" + str(code) + ")" return end if
    this.device = raw.readU32LE(result, 0) | (raw.readU32LE(result, 4) << 32)
  end function

  function _done()
    if len(this.buffers) == 0 then return true end if
    // WinMM sets WHDR_DONE in the final WAVEHDR once its samples have played.
    header = this.buffers[len(this.buffers) - 1][0]
    return (raw.readU32LE(header, 24) & 1) != 0
  end function
#else
  function _open()
    initialized = try(SDL_InitSubSystem(SDL_INIT_AUDIO))
    if typeof(initialized) == "error" then this.failure = initialized.message return end if
    if initialized != 0 then this.failure = SDL_GetError() return end if
    // SDL_AudioSpec on x86-64. A null callback selects queued playback.
    format = bytes(32)
    raw.writeU32LE(format, 0, 44100)
    raw.writeU16LE(format, 4, 0x8010)
    format[6] = 1
    raw.writeU16LE(format, 8, 512)
    this.device = SDL_OpenAudioDevice(0, 0, format, 0, 0)
    if this.device == 0 then
      this.failure = SDL_GetError()
      SDL_QuitSubSystem(SDL_INIT_AUDIO)
    end if
  end function

  function _done()
    return SDL_GetQueuedAudioSize(this.device) == 0
  end function
#endif

  function push(pcm)
    this._queue(pcm)
    // Narration has no WAV fallback. Stop synthesis if the device fails.
    if this.required and this.failure != "" then return error(1802, this.failure) end if
  end function

  function _queue(pcm)
    if this.failure != "" then return end if
    if this.device == 0 then this._open() end if
    if this.device == 0 then return end if
#if TARGET_OS == "windows"
    // Retain both buffers for the driver until unprepare. The model limits
    // one clip to 960 frames (less than 4 MiB of sample data).
    header = bytes(48)
    ptrValue = nativeBytesPtr(pcm)
    raw.writeU32LE(header, 0, ptrValue & 0xFFFFFFFF)
    raw.writeU32LE(header, 4, (ptrValue >> 32) & 0xFFFFFFFF)
    raw.writeU32LE(header, 8, len(pcm))
    code = waveOutPrepareHeader(this.device, header, 48)
    if code != 0 then this.failure = "waveOutPrepareHeader (" + str(code) + ")" return end if
    if this.queued > 0 and this._done() then this.gaps = this.gaps + 1 end if
    this.buffers = this.buffers + [[header, pcm]]
    code = waveOutWrite(this.device, header, 48)
    if code != 0 then this.failure = "waveOutWrite (" + str(code) + ")" return end if
#else
    // SDL copies the block, so synthesis can continue immediately.
    if this.queued > 0 and this._done() then this.gaps = this.gaps + 1 end if
    if SDL_QueueAudio(this.device, pcm, len(pcm)) != 0 then this.failure = SDL_GetError() return end if
    if this.queued == 0 then SDL_PauseAudioDevice(this.device, 0) end if
#endif
    if this.queued == 0 then this.first = clock.ticks() end if
    this.queued = this.queued + len(pcm)
  end function

  // Drain on the inference thread, never the UI thread. Stop and window
  // close interrupt both synthesis and any remaining playback.
  function close(cancel, stopSignal)
    if this.device == 0 then return end if
    deadline = clock.ticks() + this.queued * 1000 div 88200 + 2000
    while not cancel and this.failure == "" and not this._done()
      if stopSignal is not void and stopSignal.tryWait() then cancel = true
      else if clock.ticks() >= deadline then this.failure = "Playback timeout"
      else clock.sleep(10) end if
    end while
#if TARGET_OS == "windows"
    if cancel or this.failure != "" then waveOutReset(this.device) end if
    for each entry in this.buffers
      waveOutUnprepareHeader(this.device, entry[0], 48)
    end for
    waveOutClose(this.device)
    this.buffers = []
#else
    // Account for the last frames already copied into the sound driver.
    if not cancel and this.failure == "" then clock.sleep(40) end if
    SDL_CloseAudioDevice(this.device)
    SDL_QuitSubSystem(SDL_INIT_AUDIO)
#endif
    this.device = 0
  end function
end struct
