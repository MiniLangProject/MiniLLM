// SPDX-License-Identifier: Apache-2.0
// Uses an OpenCL device, no checkpoints. Compare grouped attention with
// uniform weights to the exact average for both decoder and tiled paths.
import std.bytes as raw
import std.llm_dac as dac
import std.llm_drama3 as drama
import std.llm_generation_compute as op
import std.llm_gguf as gguf
import std.math as math

function checkAttention(g, n)
  mark = g.top
  q = g.alloc(n * 128)
  k = g.alloc(67 * 64)
  op.point(g, op.ZERO, q, n * 128)
  op.point(g, op.ZERO, k, 67 * 64)
  data = array(67 * 64)
  for i = 0 to len(data) - 1
    data[i] = i div 64
  end for
  v = g.upload(data)
  result = op.attention(g, q, k, v, n, 64, 2, 1, 67, 0, 67)
  output = g.read(result, n * 128 * 4)
  for i = 0 to n - 1
    for each c in [0, 63, 64, 127]
      value = gguf.float32(raw.readU32LE(output, 4 * (128 * i + c)))
      if math.abs(value - (67 - n + i) / 2.0) > 0.0001 then return error(1802, "wrong attention value on row " + str(i)) end if
    end for
  end for
  g.top = mark
end function

// Pass the installed Drama 3 checkpoint to exercise the longest decode
// including a full block of output with the left convolution history.
function checkCodec(path)
  g = op.open(0, 128000000)
  g.load(path)
  tokenizerData = drama.prepare(g.model)
  frames = array(960)
  for i = 0 to 959
    frames[i] = [i, 1, 2, 3, 4, 5, 6, 7, 8, 9]
  end for
  data = dac.decode(g, frames)
  g.close()
  if len(data) != 960 * 4096 + 44 then return error(1802, "wrong decoded audio length") end if
end function

function main(args)
  g = op.open(0, 1000000)
  checkAttention(g, 1)
  checkAttention(g, 67)
  x = g.upload([1, 2, 3, 4])
  w = g.upload([2, 0, 1, 1])
  dst = g.alloc(4)
  op.product(g, dst, x, w, 2, 2, 2)
  if raw.toHex(g.read(dst, 16)) != "00000040000040400000c0400000e040" then return error(1802, "incorrect linear projection") end if
  g.started = g.started - 100
  g.timeout = 1
  expired = try(op.point(g, op.SILU, dst, 4))
  g.close()
  if typeof(expired) != "error" or expired.message != "Generator timeout" then return error(1802, "timeout ignored") end if
  if len(args) == 1 then checkCodec(args[0]) end if
  print "generation compute ok"
  return 0
end function
