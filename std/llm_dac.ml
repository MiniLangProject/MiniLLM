// SPDX-License-Identifier: Apache-2.0
package std.llm_dac

import std.llm_generation_compute as op
import std.llm_generation_media as generatedMedia
import std.math as math

const QUANT = "codec_weights/quantizer."
const DEC = "codec_weights/decoder.model."

function _codes(g, frames)
  n = len(frames)
  x = g.alloc(n * 1024)
  op.point(g, op.ZERO, x, n * 1024)
  mark = g.top
  for i = 0 to 9
    base = QUANT + "quantizer.quantizers." + str(i - 1) + "."
    if i == 0 then base = QUANT + "semantic_quantizer.quantizers.0." end if
    ids = array(n)
    for j = 0 to n - 1
      ids[j] = frames[j][i]
    end for
    vectors = op.embed(g, base + "codebook.weight", ids, 8)
    op.point(g, op.ADD, x, n * 1024, op.linear(g, vectors, n, base + "out_proj", 8, 1024))
    g.top = mark
  end for
  return x
end function

function _post(g, x, n)
  mark = g.top
  size = n * 1024
  for i = 0 to 7
    base = QUANT + "post_module.layers." + str(i) + "."
    z = op.norm(g, x, n, 1024, base + "attention_norm.weight", 1, 0.00001)
    qkv = op.linear(g, z, n, base + "attention.wqkv", 1024, 3072)
    q = op.move(g, g.alloc(size), qkv, 1024, n, 1024, 3072)
    k = op.move(g, g.alloc(size), qkv + 1024, 1024, n, 1024, 3072)
    v = op.move(g, g.alloc(size), qkv + 2048, 1024, n, 1024, 3072)
    op.eachOp(g, "partialRope", [size div 2, q, 0, 1, 64, 16, op.bits(10000)])
    op.eachOp(g, "partialRope", [size div 2, k, 0, 1, 64, 16, op.bits(10000)])
    h = op.attention(g, q, k, v, n, 64, 16, 16, n, 0, 0, 128)
    h = op.linear(g, h, n, base + "attention.wo", 1024, 1024)
    op.point(g, op.GATED_ADD, x, size, h, op.weight(g, base + "attention_layer_scale.gamma", 1024), 1024)
    z = op.norm(g, x, n, 1024, base + "ffn_norm.weight", 1, 0.00001)
    gate = op.linear(g, z, n, base + "feed_forward.w1", 1024, 3072)
    up = op.linear(g, z, n, base + "feed_forward.w3", 1024, 3072)
    op.point(g, op.SWIGLU, gate, n * 3072, up)
    h = op.linear(g, gate, n, base + "feed_forward.w2", 3072, 1024)
    op.point(g, op.GATED_ADD, x, size, h, op.weight(g, base + "ffn_layer_scale.gamma", 1024), 1024)
    g.top = mark
  end for
  return op.norm(g, x, n, 1024, QUANT + "post_module.norm.weight", 1, 0.00001)
end function

function _conv(g, name, x, n, channels, outputs, k, dilation, stride = 1)
  depth = channels * k
  cols = outputs * stride
  dst = g.alloc(n * cols)
  mark = g.top
  count = depth * cols
  key = name + ".weight"
  if g.model.tensor(key).byteCount != count * 2 then return op.fail("Invalid DAC convolution: " + name) end if
  w = 0
  if stride == 1 then
    w = op.weight(g, key, count)
  else
    w = g.alloc(count)
    op.eachOp(g, "transposeWeights", [count, w, 0, k, channels, outputs, stride], op.packedBuffer(g, key, 1, count * 2))
  end if
  chunk = math.min(n, 2048)
  columns = g.alloc(chunk * depth)
  pos = 0
  while pos < n
    rows = math.min(chunk, n - pos)
    op.eachOp(g, "timeColumns", [rows * depth, columns, x, k, channels, dilation, pos])
    op.product(g, dst + pos * cols, columns, w, rows, depth, cols)
    pos = pos + rows
  end while
  op.point(g, op.ADD, dst, n * cols, 0, op.weight(g, name + ".bias", outputs), outputs)
  g.top = mark
  return dst
end function

function _upsample(g, x, n, base)
  x = _conv(g, base + "0.conv", x, n, 1024, 1024, 1, 1, 2)
  n = n * 2
  mark = g.top
  name = base + "1."
  h = g.alloc(n * 1024)
  b = op.weight(g, name + "dwconv.conv.bias", 1024)
  op.eachOp(g, "depthwise", [n * 1024, h, x, b], op.packedBuffer(g, name + "dwconv.conv.weight", 1, 7 * 1024 * 2))
  z = op.norm(g, h, n, 1024, name + "norm.weight", 0)
  z = op.linear(g, z, n, name + "pwconv1", 1024, 4096)
  op.point(g, op.GELU, z, n * 4096)
  z = op.linear(g, z, n, name + "pwconv2", 4096, 1024)
  op.point(g, op.GATED_ADD, x, n * 1024, z, op.weight(g, name + "gamma", 1024), 1024)
  g.top = mark
  return x
end function

function _snake(g, x, n, channels, name, preserve = false)
  // Only the residual branch needs the original signal after activation.
  dst = x
  if preserve then dst = g.alloc(n * channels) end if
  mark = g.top
  alpha = op.weight(g, name + ".alpha", channels)
  op.eachOp(g, "snake", [n * channels, dst, x, alpha, channels])
  g.top = mark
  return dst
end function

function _wave(g, src, n)
  x = _conv(g, DEC + "0.conv", src, n, 1024, 1536, 7, 1)
  channels = 1536
  strides = [8, 8, 4, 2]
  for stage = 0 to 3
    base = DEC + str(stage + 1) + ".block."
    stride = strides[stage]
    h = _snake(g, x, n, channels, base + "0")
    x = _conv(g, base + "1.conv", h, n, channels, channels div 2, 2, 1, stride)
    n = n * stride
    channels = channels div 2
    mark = g.top
    dilation = 1
    for i = 2 to 4
      block = base + str(i) + ".block."
      z = _snake(g, x, n, channels, block + "0", true)
      z = _conv(g, block + "1.conv", z, n, channels, channels, 7, dilation)
      z = _snake(g, z, n, channels, block + "2")
      z = _conv(g, block + "3.conv", z, n, channels, channels, 1, 1)
      op.point(g, op.ADD, x, n * channels, z)
      dilation = dilation * 3
      g.top = mark
    end for
  end for
  x = _snake(g, x, n, 96, DEC + "5")
  x = _conv(g, DEC + "6.conv", x, n, 96, 1, 7, 1)
  dst = g.alloc(n div 2)
  op.eachOp(g, "pcm", [n, dst, x])
  return g.read(dst, n * 2)
end function

// The transformer and convolutions are causal. Keep the attention prefix,
// but only upsample enough history to cover the two seven-tap filters and
// the same 16-frame overlap as the full decoder. Emit only new PCM.
function decodeChunk(g, frames, first)
  n = len(frames)
  count = n - first
  history = math.min(first, 16)
  start = math.max(0, first - history - 5)
  mark = g.top
  x = _post(g, _codes(g, frames), n)
  x = _upsample(g, x + start * 1024, n - start, QUANT + "upsample.0.")
  x = _upsample(g, x, (n - start) * 2, QUANT + "upsample.1.")
  part = _wave(g, x + (first - history - start) * 4096, (count + history) * 4)
  g.top = mark
  return slice(part, history * 4096, count * 4096)
end function

function decode(g, frames)
  n = len(frames)
  x = _post(g, _codes(g, frames), n)
  x = _upsample(g, x, n, QUANT + "upsample.0.")
  x = _upsample(g, x, n * 2, QUANT + "upsample.1.")
  pcm = bytes(n * 4096)
  mark = g.top
  pos = 0
  while pos < n
    count = math.min(n - pos, 64)
    history = math.min(pos, 16)
    part = _wave(g, x + (pos - history) * 4096, (count + history) * 4)
    copyBytes(pcm, pos * 4096, part, history * 4096, count * 4096)
    pos = pos + count
    g.top = mark
  end while
  return generatedMedia.wav(44100, pcm)
end function
