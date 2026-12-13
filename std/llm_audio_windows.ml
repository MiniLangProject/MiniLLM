// SPDX-License-Identifier: Apache-2.0
package std.llm_audio_windows

import std.bytes as raw
import std.ds.list as lists
import std.fs as fs
import std.math as math

extern function _comStart(reserved as ptr, mode as u32) from "ole32.dll" symbol "CoInitializeEx" returns i32
extern function _comStop() from "ole32.dll" symbol "CoUninitialize" returns void
extern function _mfStart(version as u32, mode as u32) from "mfplat.dll" symbol "MFStartup" returns i32
extern function _mfStop() from "mfplat.dll" symbol "MFShutdown" returns i32
extern function _mediaType(result as bytes) from "mfplat.dll" symbol "MFCreateMediaType" returns i32
extern function _reader(path as wstr, attributes as ptr, result as bytes) from "mfreadwrite.dll" symbol "MFCreateSourceReaderFromURL" returns i32
extern function _invoke(instance as ptr, offset as u64, convention as i32, returnType as u32, count as u32, types as bytes, arguments as bytes, result as bytes) from "oleaut32.dll" symbol "DispCallFunc" returns i32
extern function _copy(destination as bytes, source as ptr, count as u64) from "kernel32.dll" symbol "RtlMoveMemory" returns ptr

const AUDIO_ERROR = 1797
const VT_I4 = 3
const VT_UI4 = 19
const VT_UI8 = 21
const AUDIO_STREAM = 0xfffffffd
const MAX_PCM_BYTES = 33554432

function _ptr(data, offset)
  return raw.readU32LE(data, offset) | (raw.readU32LE(data, offset + 4) << 32)
end function

function _put(data, offset, value)
  raw.writeU32LE(data, offset, value & 0xFFFFFFFF)
  raw.writeU32LE(data, offset + 4, (value >> 32) & 0xFFFFFFFF)
end function

// Invoke a Media Foundation interface vtable slot with plain Win64 ABI
// arguments. UI8 values carry pointers to caller-owned native buffers.
function _call(object, slot, signature, values, operation)
  count = len(signature)
  types = bytes(count * 2)
  refs = bytes(count * 8)
  variants = bytes(count * 24)
  i = 0
  for each value in values
    type = signature[i]
    raw.writeU16LE(types, i * 2, type)
    raw.writeU16LE(variants, i * 24, type)
    _put(variants, i * 24 + 8, value)
    _put(refs, i * 8, nativeBytesPtr(variants) + i * 24)
    i = i + 1
  end for
  result = bytes(24)
  status = _invoke(object, slot * 8, 4, VT_I4, count, types, refs, result)
  if status < 0 then return error(AUDIO_ERROR, operation + " could not be invoked") end if
  value = raw.readU32LE(result, 8)
  if slot != 2 and value >= 0x80000000 then return error(AUDIO_ERROR, operation + " failed: " + str(value)) end if
  return value
end function

function _release(object)
  if object != 0 then status = try(_call(object, 2, [], [], "Release")) end if
end function

function _setGuid(mediaType, key, value)
  a = fromHex(key)
  b = fromHex(value)
  return _call(mediaType, 24, [VT_UI8, VT_UI8], [nativeBytesPtr(a), nativeBytesPtr(b)], "SetGUID")
end function

function _getUInt(mediaType, key)
  id = fromHex(key)
  slot = bytes(4)
  status = _call(mediaType, 7, [VT_UI8, VT_UI8], [nativeBytesPtr(id), nativeBytesPtr(slot)], "GetUINT32")
  return raw.readU32LE(slot, 0)
end function

function _typeRequest(reader, mediaType)
  status = _setGuid(mediaType, "8ea1eb48c9f88746bf110a74c9f96a8f", "6175647300001000800000aa00389b71") // MF_MT_MAJOR_TYPE / audio
  status = _setGuid(mediaType, "9a4ce3f7e8421447b74bcb29d72c35e5", "0100000000001000800000aa00389b71") // MF_MT_SUBTYPE / PCM
  return _call(reader, 7, [VT_UI4, VT_UI8, VT_UI8], [AUDIO_STREAM, 0, mediaType], "SetCurrentMediaType")
end function

function _format(mediaType)
  channels = _getUInt(mediaType, "f58be4375e645b4c89deada9e29b696a")
  rate = _getUInt(mediaType, "e7eaae5f9002314c9e8ac534f68d9dba")
  bits = _getUInt(mediaType, "7fb5def2fa406447aa33ed4f2d1ff669")
  if channels < 1 or channels > 8 or rate < 8000 or rate > 192000 or (bits != 16 and bits != 24 and bits != 32) then
    return error(AUDIO_ERROR, "unsupported decoded PCM format")
  end if
  return [channels, rate, bits]
end function

function _configure(reader)
  selected = _call(reader, 4, [VT_UI4, VT_I4], [0xfffffffe, 0], "disable streams")
  selected = _call(reader, 4, [VT_UI4, VT_I4], [AUDIO_STREAM, 1], "select audio stream")
  slot = bytes(8)
  if _mediaType(slot) < 0 then return error(AUDIO_ERROR, "could not allocate audio media type") end if
  requested = _ptr(slot, 0)
  configured = try(_typeRequest(reader, requested))
  _release(requested)
  if typeof(configured) == "error" then return configured end if
  status = _call(reader, 6, [VT_UI4, VT_UI8], [AUDIO_STREAM, nativeBytesPtr(slot)], "GetCurrentMediaType")
  actual = _ptr(slot, 0)
  format = try(_format(actual))
  _release(actual)
  return format
end function

function _bufferData(buffer, limit)
  pointer = bytes(8)
  length = bytes(4)
  status = _call(buffer, 3, [VT_UI8, VT_UI8, VT_UI8], [nativeBytesPtr(pointer), 0, nativeBytesPtr(length)], "Lock PCM")
  count = raw.readU32LE(length, 0)
  result = void
  if count <= limit then
    result = bytes(count)
    if count > 0 then _copy(result, _ptr(pointer, 0), count) end if
  end if
  status = _call(buffer, 4, [], [], "Unlock PCM")
  if result is void then return error(AUDIO_ERROR, "audio exceeds the supported duration") end if
  return result
end function

function _sampleData(sample, limit)
  slot = bytes(8)
  status = _call(sample, 41, [VT_UI8], [nativeBytesPtr(slot)], "ConvertToContiguousBuffer")
  buffer = _ptr(slot, 0)
  result = try(_bufferData(buffer, limit))
  _release(buffer)
  return result
end function

function _pcm(reader, limit)
  parts = lists.List.new()
  total = 0
  while true
    flags = bytes(4)
    sampleSlot = bytes(8)
    status = _call(reader, 9, [VT_UI4, VT_UI4, VT_UI8, VT_UI8, VT_UI8, VT_UI8], [AUDIO_STREAM, 0, 0, nativeBytesPtr(flags), 0, nativeBytesPtr(sampleSlot)], "ReadSample")
    event = raw.readU32LE(flags, 0)
    sample = _ptr(sampleSlot, 0)
    if (event & 33) != 0 then
      _release(sample)
      return error(AUDIO_ERROR, "audio decoding failed or format changed")
    end if
    if sample != 0 then
      chunk = try(_sampleData(sample, limit - total))
      _release(sample)
      if typeof(chunk) == "error" then return chunk end if
      total = total + len(chunk)
      parts.add(chunk)
    end if
    if (event & 2) != 0 then break end if
  end while
  result = bytes(total)
  offset = 0
  for each chunk in parts.toArray()
    copyBytes(result, offset, chunk, 0, len(chunk))
    offset = offset + len(chunk)
  end for
  return result
end function

function _samples(reader)
  format = _configure(reader)
  channels = format[0]
  rate = format[1]
  bits = format[2]
  stride = bits div 8
  limit = math.min(MAX_PCM_BYTES, rate * 30 * channels * stride)
  pcm = _pcm(reader, limit)
  frames = len(pcm) div (stride * channels)
  if frames < 1 or len(pcm) % (stride * channels) != 0 then return error(AUDIO_ERROR, "empty or misaligned audio samples") end if
  scale = 1 << (bits - 1)
  mono = array(frames)
  for i = 0 to frames - 1
    sum = 0.0
    for channel = 0 to channels - 1
      offset = (i * channels + channel) * stride
      value = raw.readU16LE(pcm, offset)
      if stride > 2 then value = value | (pcm[offset + 2] << 16) end if
      if stride > 3 then value = value | (pcm[offset + 3] << 24) end if
      if value >= scale then value = value - (scale * 2) end if
      sum = sum + value
    end for
    mono[i] = sum / (scale * channels)
  end for
  if rate == 16000 then return mono end if
  count = math.max(1, (frames * 16000) div rate)
  resampled = array(count)
  for i = 0 to count - 1
    position = (i * rate) / 16000.0
    base = math.floorInt(position)
    next = math.min(base + 1, frames - 1)
    fraction = position - base
    resampled[i] = mono[base] * (1.0 - fraction) + mono[next] * fraction
  end for
  return resampled
end function

function _decode(path)
  slot = bytes(8)
  if _reader(path, 0, slot) < 0 then return error(AUDIO_ERROR, "Windows could not open this audio file") end if
  reader = _ptr(slot, 0)
  result = try(_samples(reader))
  _release(reader)
  return result
end function

function load(path)
  if not fs.isFile(path) then return error(AUDIO_ERROR, "audio file not found") end if
  com = _comStart(0, 0)
  if com < 0 and com != -2147417850 then return error(AUDIO_ERROR, "COM initialization failed") end if
  if _mfStart(0x00020070, 0) < 0 then
    if com >= 0 then _comStop() end if
    return error(AUDIO_ERROR, "Media Foundation initialization failed")
  end if
  result = try(_decode(path))
  status = _mfStop()
  if com >= 0 then _comStop() end if
  return result
end function
