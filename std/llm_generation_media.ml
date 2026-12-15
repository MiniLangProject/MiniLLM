// SPDX-License-Identifier: Apache-2.0
package std.llm_generation_media

import std.bytes as raw
import std.checksum.crc32 as crc
import std.io.file as files
import std.math as math

function save(path, data)
  f = files.createNew(path)
  result = try(f.writeAt(0, data, 0, len(data)))
  f.close()
  if typeof(result) == "error" then return result end if
  return true
end function

function _chunk(data, at, name, size)
  raw.writeU32BE(data, at, size)
  copyBytes(data, at + 4, bytes(name), 0, 4)
  raw.writeU32BE(data, at + 8 + size, crc.computeRange(data, at + 4, size + 4))
end function

// Filter zero, 8-bit RGB. Store DEFLATE blocks so PNG export needs no codec.
function png(width, height, pixels)
  n = len(pixels)
  if n != (width * 3 + 1) * height then return error(1802, "Bad RGB length") end if
  size = 6 + n + 5 * ((n + 65534) div 65535)
  data = bytes(57 + size)
  copyBytes(data, 0, raw.fromHex("89504e470d0a1a0a"), 0, 8)
  raw.writeU32BE(data, 16, width)
  raw.writeU32BE(data, 20, height)
  data[24] = 8
  data[25] = 2
  _chunk(data, 8, "IHDR", 13)
  data[41] = 120
  data[42] = 1
  pos = 43
  index = 0
  a = 1
  b = 0
  while index < n
    count = math.min(n - index, 65535)
    if index + count == n then data[pos] = 1 end if
    raw.writeU16LE(data, pos + 1, count)
    raw.writeU16LE(data, pos + 3, 65535 - count)
    copyBytes(data, pos + 5, pixels, index, count)
    for j = index to index + count - 1
      a = a + pixels[j]
      b = b + a
    end for
    a = a % 65521
    b = b % 65521
    index = index + count
    pos = pos + 5 + count
  end while
  raw.writeU32BE(data, pos, b * 65536 + a)
  _chunk(data, 33, "IDAT", size)
  _chunk(data, 45 + size, "IEND", 0)
  return data
end function

function wav(rate, pcm)
  data = bytes(44 + len(pcm))
  copyBytes(data, 0, bytes("RIFF"), 0, 4)
  raw.writeU32LE(data, 4, len(data) - 8)
  copyBytes(data, 8, bytes("WAVEfmt "), 0, 8)
  raw.writeU32LE(data, 16, 16)
  raw.writeU16LE(data, 20, 1)
  raw.writeU16LE(data, 22, 1)
  raw.writeU32LE(data, 24, rate)
  raw.writeU32LE(data, 28, rate * 2)
  raw.writeU16LE(data, 32, 2)
  raw.writeU16LE(data, 34, 16)
  copyBytes(data, 36, bytes("data"), 0, 4)
  raw.writeU32LE(data, 40, len(pcm))
  copyBytes(data, 44, pcm, 0, len(pcm))
  return data
end function
