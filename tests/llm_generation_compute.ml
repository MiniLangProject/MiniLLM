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

// Odd row counts exercise the final partial tile. Distinct nonuniform
// inputs catch incorrect head/row strides that a uniform average misses.
function checkMixed(g, d)
  mark = g.top
  // Two complete 128-key blocks and a masked tail.
  n = 259
  size = n * d * 2
  q = g.alloc(size)
  k = g.alloc(size)
  v = g.alloc(size)
  w = g.alloc(d * d)
  b = g.alloc(d)
  op.eachOp(g, "noise", [size * 3 + d * d + d, q, 7])
  dst = g.alloc(n * d)
  g.mma = false
  op.product(g, dst, v, w, n, d, d, b)
  exact = g.read(dst, n * d * 4)
  ref = g.read(op.attention(g, q, k, v, n, d, 2, 2), size * 4)
  g.mma = true
  op.product(g, dst, v, w, n, d, d, b)
  mixed = g.read(dst, n * d * 4)
  result = g.read(op.attention(g, q, k, v, n, d, 2, 2), size * 4)
  for i = 0 to size - 1
    expected = gguf.float32(raw.readU32LE(ref, i * 4))
    actual = gguf.float32(raw.readU32LE(result, i * 4))
    if not (math.abs(expected - actual) < 0.003) then return error(1802, "mixed attention mismatch at " + str(i)) end if
    if i < n * d then
      expected = gguf.float32(raw.readU32LE(exact, i * 4))
      actual = gguf.float32(raw.readU32LE(mixed, i * 4))
      if not (math.abs(expected - actual) < 0.03) then return error(1802, "mixed product mismatch at " + str(i)) end if
    end if
  end for
  g.top = mark
end function

// The fused SD projection splits a strided matrix. Compare every head
// with separate copies and RMS normalization, including the second row.
function checkQkv(g)
  mark = g.top
  size = 2 * 1536
  source = g.alloc(3 * size)
  weights = g.alloc(128)
  op.eachOp(g, "noise", [size * 3 + 128, source, 13])
  dst = g.alloc(3 * size)
  op.run(g, "splitQkv", [source, dst, dst + size, dst + 2 * size, weights, weights + 64], 48, 1, 1, 32)
  values = g.alloc(size)
  ref = g.alloc(size)
  for j = 0 to 2
    op.move(g, values, source + j * 1536, 1536, 2, 1536, 4608)
    if j < 2 then
      op.run(g, "norm", [64, values, weights + j * 64, 0, 1, op.bits(0.000001), 1, 1, ref, 0], 48)
    else
      op.move(g, ref, values, size)
    end if
    original = g.read(ref, size * 4)
    split = g.read(dst + j * size, size * 4)
    for i = 0 to size - 1
      diff = gguf.float32(raw.readU32LE(original, i * 4)) - gguf.float32(raw.readU32LE(split, i * 4))
      if not (math.abs(diff) < 0.00001) then return error(1802, "split QKV mismatch at " + str(i)) end if
    end for
  end for
  g.top = mark
end function

// A deliberately small ring exercises hits, partial replacement and wrap.
// Check each routed projection directly against the checkpoint.
function checkExpertCache(g)
  cache = drama._cache(g.driver.allocate(16 * 3 * drama.EXPERT_BYTES), 16)
  g.resident.set("expert-transfer", cache.handle)
  base = drama.LM + "layers.0.mlp.experts."
  offsets = drama._offsets(g, base)
  routes = bytes(32)
  expected = bytes(128)
  actual = bytes(128)
  for each start in [0, 0, 4, 9, 0, 248]
    for i = 0 to 7
      raw.writeU32LE(routes, i * 4, start + i)
    end for
    locations = drama._stageExperts(g, cache, 0, offsets, routes)
    if start == 4 and cache.uploads != 12 then return error(1802, "expert cache missed resident rows") end if
    part = 0
    for each name in ["gate_proj.weight", "up_proj.weight", "down_proj.weight"]
      offset = g.model.tensorOffset(g.model.tensor(base + name))
      for i = 0 to 7
        g.model.file.readExactAt(offset + (start + i) * drama.EXPERT_BYTES, expected, 0, len(expected))
        g.driver.read(cache.handle, (locations[i] + part) * drama.EXPERT_BYTES, actual, len(actual))
        if actual != expected then return error(1802, "wrong expert after cache rotation") end if
      end for
      part = part + 1
    end for
  end for
  raw.writeU32LE(routes, 4, 256)
  bad = try(drama._stageExperts(g, cache, 0, offsets, routes))
  if typeof(bad) != "error" then return error(1802, "out-of-range expert accepted") end if
  g.flush()
end function

// Pass the installed Drama 3 checkpoint to exercise the longest decode
// including a full block of output with the left convolution history.
function checkCodec(path)
  g = op.open(0, 128000000)
  g.load(path)
  tokenizerData = drama.prepare(g.model)
  // Reference from the original full JSON table reader.
  ids = drama.promptIds(tokenizerData, "Grüße, Öl! \"Käse\" \\ [laughs] 中文 42")
  expected = [248045, 8678, 198, 13761, 279, 3766, 1414, 310, 8540, 248046, 198, 248045, 846, 198, 248083, 196321, 11, 184852, 0, 328, 42, 2230, 323, 1, 1088, 498, 69997, 60, 220, 99986, 220, 19, 17, 248046, 198, 248045, 74455, 198, 248081]
  if len(ids) != len(expected) then return error(1802, "wrong speech prompt length") end if
  for i = 0 to len(ids) - 1
    if ids[i] != expected[i] then return error(1802, "wrong speech token at " + str(i)) end if
  end for
  checkExpertCache(g)
  frames = array(960)
  for i = 0 to 959
    frames[i] = [i, 1, 2, 3, 4, 5, 6, 7, 8, 9]
  end for
  data = dac.decode(g, frames)
  // Emulate the space used by the speech model. Check boundaries far
  // beyond the attention window, including a one-frame final block.
  g.top = 41000000
  for each count in [1, 8, 16, 24]
    part = dac.decodeChunk(g, frames, 960 - count)
    if part != slice(data, 44 + (960 - count) * 4096, count * 4096) then return error(1802, "live PCM differs from full decode") end if
    if g.top != 41000000 then return error(1802, "live DAC leaked activation space") end if
  end for
  g.close()
  if len(data) != 960 * 4096 + 44 then return error(1802, "wrong decoded audio length") end if
end function

function main(args)
  g = op.open(0, 1000000, true)
  if g.mma then
    checkMixed(g, 64)
    checkMixed(g, 128)
    checkQkv(g)
    print "mixed image kernels ok"
  end if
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
