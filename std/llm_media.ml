// SPDX-License-Identifier: Apache-2.0
package std.llm_media

import std.math as math

struct Image
  width
  height
  bgra
end struct

function imageSize(width, height, maximum, multiple)
  if width < 1 or height < 1 or width > 20000 or height > 20000 or width * height > 100000000 then
    return error(1796, "unsupported image dimensions")
  end if
  longer = math.max(width, height)
  scale = 1.0
  if longer > maximum then scale = maximum / longer end if
  w = math.max(multiple, math.roundInt(width * scale / multiple) * multiple)
  h = math.max(multiple, math.roundInt(height * scale / multiple) * multiple)
  return [w, h]
end function

function resampleMono16k(mono, rate)
  if rate == 16000 then return mono end if
  frames = len(mono)
  count = math.max(1, (frames * 16000) div rate)
  resampled = array(count)
  for i = 0 to count - 1
    position = i * rate
    base = position div 16000
    next = math.min(base + 1, frames - 1)
    fraction = (position % 16000) / 16000.0
    resampled[i] = mono[base] * (1.0 - fraction) + mono[next] * fraction
  end for
  return resampled
end function
