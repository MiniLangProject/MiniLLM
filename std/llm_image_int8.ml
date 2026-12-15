// SPDX-License-Identifier: Apache-2.0
// Image transformer projections. The activation and weight matrices use
// signed bytes, one FP32 scale per row and INT32 accumulation.
package std.llm_image_int8

import std.llm_generation_compute as op
import std.math as math

function pack(g, x, rows, features)
  if features <= 0 or features % 32 != 0 or features > 9216 then return op.fail("Invalid INT8 input width") end if
  padded = (rows + 63) div 64 * 64
  g.top = g.top + g.top % 2
  dst = g.alloc(padded * features div 4 + padded)
  op.run(g, "packInt8", [rows, features, padded, x, dst, 0], padded)
  return dst
end function

// Convert a FLUX Q8_0 or SD FP16 matrix only on its first use. Cache one
// FP32 scale per output channel and, for SD, its full precision bias.
function weights(g, name, features, outputs, sd = false)
  key = name + ".weight"
  cacheKey = key + "#int8"
  handle = g.resident.get(cacheKey)
  if handle is not void then return handle end if
  t = g.model.tensor(key)
  kind = 8
  metadata = 1
  if sd then kind = 1 metadata = 2 end if
  if t.kind != kind or len(t.dimensions) != 2 or t.dimensions[0] != features or t.dimensions[1] != outputs or g.model.tensors.has(name + ".bias") != sd then
    return op.fail("Unexpected matrix or bias for INT8 projection: " + name)
  end if
  mark = g.top
  bias = 0
  if sd then bias = op.weight(g, name + ".bias", outputs) end if
  src = op.weight(g, key, features * outputs)
  handle = g.driver.allocate((features + 4 * metadata) * outputs)
  g.resident.set(cacheKey, handle)
  op.run(g, "packInt8", [outputs, features, outputs, src, 0, metadata, bias], outputs, 1, 1, 128, 1, handle)
  // OpenCL keeps the queued decode's buffer alive until it completes.
  g.driver.release(g.resident.get(key))
  g.resident.remove(key)
  if sd then
    g.driver.release(g.resident.get(name + ".bias"))
    g.resident.remove(name + ".bias")
  end if
  g.top = mark
  return handle
end function

function sdLinear(g, x, rows, name, features, outputs, gelu = false)
  if outputs <= 0 or outputs % 64 != 0 then return op.fail("Invalid SD INT8 output width") end if
  handle = weights(g, name, features, outputs, true)
  dst = g.alloc(rows * outputs)
  mark = g.top
  packed = pack(g, x, rows, features)
  kernel = "biasInt8"
  if gelu then kernel = "geluInt8" end if
  op.run(g, kernel, [rows, outputs, features, packed, dst], (rows + 63) div 64, outputs div 64, 1, 32, 1, handle)
  g.top = mark
  return dst
end function

// For the second image-only attention the text length is zero.
function sdAttention(g, image, n, base, text = 0, m = 0, context = "")
  rows = m + n
  dst = g.alloc(rows * 1536)
  mark = g.top
  tx = 0
  tq = 0
  tk = 0
  if m > 0 then
    tx = sdLinear(g, text, m, context + "qkv", 1536, 4608)
    tq = op.weight(g, context + "ln_q.weight", 64)
    tk = op.weight(g, context + "ln_k.weight", 64)
  end if
  img = sdLinear(g, image, n, base + "qkv", 1536, 4608)
  iq = op.weight(g, base + "ln_q.weight", 64)
  ik = op.weight(g, base + "ln_k.weight", 64)
  pad = (rows + 127) div 128 * 128
  g.top = g.top + g.top % 2
  pq = g.alloc(pad * 768)
  pk = g.alloc(pad * 768)
  pv = g.alloc(pad * 768)
  op.run(g, "sdAttentionInput", [rows, pad, m, tx, img, tq, tk, iq, ik, pq, pk, pv], pad div 8, 24, 1, 256)
  op.run(g, "imageAttention64", [rows, pad, 24, pq, pk, pv, dst, op.bits(1.4426950408889634 / 8.0)], (rows + 15) div 16, 24, 1, 32)
  g.top = mark
  return dst
end function

function fluxAttention(g, q, k, v, n, base, width, textRows)
  dst = g.alloc(n * 3072)
  mark = g.top
  qw = op.weight(g, base + "norm.query_norm.scale", 128)
  kw = op.weight(g, base + "norm.key_norm.scale", 128)
  pad = (n + 127) div 128 * 128
  g.top = g.top + g.top % 2
  pq = g.alloc(pad * 1536)
  pk = g.alloc(pad * 1536)
  pv = g.alloc(pad * 1536)
  op.run(g, "fluxAttentionInput", [n, pad, q, k, v, qw, kw, pq, pk, pv, width, textRows], pad div 8, 24, 1, 256)
  op.run(g, "imageAttention128", [n, pad, 24, pq, pk, pv, dst, op.bits(1.4426950408889634 / math.sqrt(128))], (n + 15) div 16, 24, 1, 32)
  g.top = mark
  return dst
end function

function project(g, packed, rows, name, features, outputs, gate = false, dst = 0)
  if outputs <= 0 or outputs % 64 != 0 then return op.fail("Invalid FLUX INT8 output width") end if
  count = outputs
  kernel = "linearInt8"
  if gate then count = outputs * 2 kernel = "swigluInt8" end if
  handle = weights(g, name, features, count)
  if dst == 0 then dst = g.alloc(rows * outputs) end if
  op.run(g, kernel, [rows, outputs, features, packed, dst], (rows + 63) div 64, count div 64, 1, 32, 1, handle)
  return dst
end function
