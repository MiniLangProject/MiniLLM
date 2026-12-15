// SPDX-License-Identifier: Apache-2.0
// GPU numerics for the optional NVIDIA path. Pass the Q8_0 GGUF as the
// first argument to also test the fused attention with real RMS weights.
import std.bytes as raw
import std.llm_image_int8 as i8
import std.llm_generation_compute as op
import std.llm_gguf as gguf
import std.llm_vae as vae
import std.math as math

function compare(g, ref, result, size, limit, label)
  original = g.read(ref, size * 4)
  actual = g.read(result, size * 4)
  peak = 0.0
  for i = 0 to size - 1
    diff = math.abs(gguf.float32(raw.readU32LE(original, 4 * i)) - gguf.float32(raw.readU32LE(actual, 4 * i)))
    if not (diff <= limit) then return error(1802, label + " mismatch at " + str(i) + ": " + str(diff)) end if
    peak = math.max(diff, peak)
  end for
  print label + " max difference " + str(peak)
end function

// Signed test data with exactly representable scales, a zero row, three
// consecutive K fragments, two output blocks and a partial final input tile.
function matrix(rows, k, seed)
  data = array(rows * k)
  for r = 0 to rows - 1
    for j = 0 to k - 1
      value = ((r + seed) * (j + seed) + 19 * j) % 255 - 127
      if j == r % k then value = 127 end if
      if r == 1 then value = 0 end if
      data[r * k + j] = value * (1 + r % 2) / 512.0
    end for
  end for
  return data
end function

function projections(g)
  mark = g.top
  m = 67
  k = 96
  n = 128
  x = g.upload(matrix(m, k, 17))
  w = g.upload(matrix(n, k, 5))
  ref = g.alloc(m * n)
  dst = g.alloc(m * n)
  g.mma = false
  op.product(g, ref, x, w, m, k, n)
  g.mma = true
  handle = g.driver.allocate(n * (k + 8))
  g.resident.set("test-matrix", handle)
  op.run(g, "packInt8", [n, k, n, w, 0, 1], n, 1, 1, 128, 1, handle)
  packed = i8.pack(g, x, m, k)
  op.run(g, "linearInt8", [m, n, k, packed, dst], 2, 2, 1, 32, 1, handle)
  compare(g, ref, dst, m * n, 0.0, "INT8 matrix")
  gate = g.alloc(m * n div 2)
  op.eachOp(g, "swiglu", [m * n div 2, gate, ref, n div 2])
  op.run(g, "swigluInt8", [m, n div 2, k, packed, dst], 2, 2, 1, 32, 1, handle)
  compare(g, gate, dst, m * n div 2, 0.00001, "INT8 SwiGLU")
  // SD keeps FP32 bias after the scales. Check both the plain projection
  // and the fused feed-forward activation with distinct per-column values.
  bias = g.upload(matrix(1, n, 9))
  op.run(g, "packInt8", [n, k, n, w, 0, 2, bias], n, 1, 1, 128, 1, handle)
  g.mma = false
  op.product(g, ref, x, w, m, k, n, bias)
  g.mma = true
  op.run(g, "biasInt8", [m, n, k, packed, dst], 2, 2, 1, 32, 1, handle)
  compare(g, ref, dst, m * n, 0.0, "SD INT8 bias")
  op.point(g, op.GELU_TANH, ref, m * n)
  op.run(g, "geluInt8", [m, n, k, packed, dst], 2, 2, 1, 32, 1, handle)
  compare(g, ref, dst, m * n, 0.00001, "SD INT8 GELU")
  g.top = mark
end function

// Compare all packed half pairs, including padding. m=13 crosses from
// text to image inside a tile. m=0 exercises image-only attention.
function sdAttention(g, m)
  mark = g.top
  rows = 137
  pad = 256
  src = g.alloc(rows * 4608)
  scales = g.alloc(256)
  op.eachOp(g, "noise", [rows * 4608 + 256, src, 31])
  q = g.alloc(rows * 1536)
  k = g.alloc(rows * 1536)
  v = g.alloc(rows * 1536)
  if m > 0 then
    op.run(g, "splitQkv", [src, q, k, v, scales, scales + 64], m * 24, 1, 1, 32)
  end if
  image = src + m * 4608
  off = m * 1536
  op.run(g, "splitQkv", [image, q + off, k + off, v + off, scales + 128, scales + 192], (rows - m) * 24, 1, 1, 32)
  size = pad * 768
  ref = g.alloc(size * 3)
  dst = g.alloc(size * 3)
  op.run(g, "packAttention", [pad * 16, rows, 64, pad, 24, q, k, v, ref, ref + size, ref + size * 2], pad div 8, 24)
  op.eachOp(g, "noise", [size * 3, dst, 1])
  op.run(g, "sdAttentionInput", [rows, pad, m, src, image, scales, scales + 64, scales + 128, scales + 192, dst, dst + size, dst + size * 2], pad div 8, 24, 1, 256)
  original = g.read(ref, size * 12)
  actual = g.read(dst, size * 12)
  for i = 0 to size * 3 - 1
    if raw.readU32LE(original, 4 * i) != raw.readU32LE(actual, 4 * i) then
      return error(1802, "SD attention layout mismatch at " + str(i))
    end if
  end for
  print "SD attention layout OK, text rows " + str(m)
  g.top = mark
end function

function decoder(g)
  mark = g.top
  n = 576
  size = n * 512
  q = g.alloc(size)
  k = g.alloc(size)
  v = g.alloc(size)
  op.eachOp(g, "noise", [size * 3, q, 7])
  ref = op.attention(g, q, k, v, n, 512, 1, 1)
  result = vae._decoderAttention(g, q, k, v, n)
  compare(g, ref, result, size, 0.003, "VAE attention")
  g.top = mark
end function

function transformer(g, path)
  g.load(path)
  base = "single_blocks.0."
  n = 137
  size = n * 3072
  q = g.alloc(size)
  k = g.alloc(size)
  v = g.alloc(size)
  op.eachOp(g, "noise", [size * 3, q, 23])
  result = i8.fluxAttention(g, q, k, v, n, base, 9, 80)
  qn = op.norm(g, q, n * 24, 128, base + "norm.query_norm.scale")
  kn = op.norm(g, k, n * 24, 128, base + "norm.key_norm.scale")
  op.eachOp(g, "rope", [size div 2, qn, 64, 24, 9, 80])
  op.eachOp(g, "rope", [size div 2, kn, 64, 24, 9, 80])
  ref = op.attention(g, qn, kn, v, n, 128, 24, 24)
  compare(g, ref, result, size, 0.003, "FLUX attention")
end function

function main(args)
  g = op.open(0, 8000000, true, true)
  projections(g)
  sdAttention(g, 0)
  sdAttention(g, 13)
  decoder(g)
  if len(args) == 1 then transformer(g, args[0]) end if
  g.close()
  return 0
end function
