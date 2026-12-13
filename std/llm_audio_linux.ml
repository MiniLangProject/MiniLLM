// SPDX-License-Identifier: Apache-2.0
package std.llm_audio_linux

import std.bytes as raw
import std.llm_media as media
import std.llm_tensor as tensor
import std.math as math

extern function _open(path as cstr, mode as i32, info as bytes) from "libsndfile.so.1" symbol "sf_open" returns ptr
extern function _read(file as ptr, data as bytes, frames as i64) from "libsndfile.so.1" symbol "sf_readf_float" returns i64
extern function _close(file as ptr) from "libsndfile.so.1" symbol "sf_close" returns i32

function _decode(file, info)
  frames = raw.readU32LE(info, 0)
  rate = raw.readU32LE(info, 8)
  channels = raw.readU32LE(info, 12)
  if rate < 8000 or rate > 192000 or channels < 1 or channels > 8 then return error(1797, "unsupported audio sample rate or channel count") end if
  if raw.readU32LE(info, 4) != 0 or frames < 1 or frames > rate * 30 then return error(1797, "audio must contain up to 30 seconds of samples") end if
  mono = array(frames)
  block = bytes(4096 * channels * 4)
  position = 0
  while position < frames
    count = math.min(4096, frames - position)
    received = _read(file, block, count)
    if received != count then return error(1797, "truncated Linux audio samples") end if
    samples = tensor.unpackFloat32(slice(block, 0, received * channels * 4))
    for i = 0 to received - 1
      sum = 0.0
      for channel = 0 to channels - 1
        sum = sum + samples[i * channels + channel]
      end for
      mono[position + i] = math.max(-1.0, math.min(1.0, sum / channels))
    end for
    position = position + received
  end while
  return media.resampleMono16k(mono, rate)
end function

function load(path)
  info = bytes(32) // SF_INFO, 64-bit ABI
  file = _open(path, 0x10, info) // SFM_READ
  if file == 0 then return error(1797, "Linux could not open this audio file") end if
  result = try(_decode(file, info))
  status = _close(file)
  return result
end function
