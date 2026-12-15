// SPDX-License-Identifier: Apache-2.0
package std.llm_vae

import std.llm_generation_compute as op
import std.llm_generation_media as generatedMedia
import std.math as math

function _conv(g, name, dst, x, width, height, scale = 1)
  shape = g.model.tensor(name + ".weight").dimensions
  k = shape[0]
  channels = shape[2]
  outputs = shape[3]
  depth = k * k * channels
  mark = g.top
  w = op.weight(g, name + ".weight", depth * outputs)
  b = op.weight(g, name + ".bias", outputs)
  rows = width * height
  chunk = math.min(rows, 8192)
  columns = g.alloc(chunk * depth)
  pos = 0
  while pos < rows
    n = math.min(chunk, rows - pos)
    op.eachOp(g, "columns", [n * depth, columns, x, k, channels, width, height, scale, pos])
    op.product(g, dst + pos * outputs, columns, w, n, depth, outputs, b)
    pos = pos + n
  end while
  g.top = mark
end function

function _group(g, name, dst, src, rows, channels, activate = true)
  mark = g.top
  w = op.weight(g, name + ".weight", channels)
  b = op.weight(g, name + ".bias", channels)
  op.run(g, "norm", [channels div 32, src, w, b, 0, op.bits(0.000001), 32, rows, dst, 0], 32)
  if activate then op.point(g, op.SILU, dst, rows * channels) end if
  g.top = mark
end function

function _block(g, base, x, y, shortcut, width, height, channels, outputs, flux)
  rows = width * height
  if channels != outputs then
    key = "nin_shortcut"
    if flux then key = "conv_shortcut" end if
    _conv(g, base + key, shortcut, x, width, height)
  else
    op.move(g, shortcut, x, rows * channels)
  end if
  _group(g, base + "norm1", x, x, rows, channels)
  _conv(g, base + "conv1", y, x, width, height)
  _group(g, base + "norm2", y, y, rows, outputs)
  _conv(g, base + "conv2", x, y, width, height)
  op.point(g, op.ADD, x, rows * outputs, shortcut)
end function

function _attention(g, x, y, n, flux)
  mark = g.top
  base = "first_stage_model.decoder.mid.attn_1."
  names = ["norm", "q", "k", "v", "proj_out"]
  if flux then
    base = "decoder.mid_block.attentions.0."
    names = ["group_norm", "to_q", "to_k", "to_v", "to_out.0"]
  end if
  _group(g, base + names[0], y, x, n, 512, false)
  q = op.linear(g, y, n, base + names[1], 512, 512)
  k = op.linear(g, y, n, base + names[2], 512, 512)
  v = op.linear(g, y, n, base + names[3], 512, 512)
  h = op.attention(g, q, k, v, n, 512, 1, 1)
  op.point(g, op.ADD, x, n * 512, op.linear(g, h, n, base + names[4], 512, 512))
  g.top = mark
end function

function _pixels(g, w, h, latents, flux)
  width = w div 8
  height = h div 8
  size = w * h
  base = "first_stage_model.decoder."
  mid = ["mid.block_1.", "mid.block_2."]
  last = "norm_out"
  channels = 16
  packed = 0
  if flux then
    base = "decoder."
    mid = ["mid_block.resnets.0.", "mid_block.resnets.1."]
    last = "conv_norm_out"
    channels = 32
    packed = 1
  end if
  // Two ping-pong buffers plus a narrower skip connection at full resolution.
  x = g.alloc(size * 256)
  y = g.alloc(size * 256)
  skip = g.alloc(size * 128)
  op.eachOp(g, "unpatch", [width * height * channels, y, latents, channels, width, packed])
  if flux then
    _conv(g, "post_quant_conv", skip, y, width, height)
    _conv(g, base + "conv_in", x, skip, width, height)
  else
    _conv(g, base + "conv_in", x, y, width, height)
  end if
  _block(g, base + mid[0], x, y, skip, width, height, 512, 512, flux)
  _attention(g, x, y, width * height, flux)
  _block(g, base + mid[1], x, y, skip, width, height, 512, 512, flux)
  channels = 512
  widths = [512, 512, 256, 128]
  for stage = 0 to 3
    prefix = base + "up." + str(3 - stage) + "."
    block = prefix + "block."
    up = prefix + "upsample.conv"
    if flux then
      prefix = base + "up_blocks." + str(stage) + "."
      block = prefix + "resnets."
      up = prefix + "upsamplers.0.conv"
    end if
    for i = 0 to 2
      _block(g, block + str(i) + ".", x, y, skip, width, height, channels, widths[stage], flux)
      channels = widths[stage]
      g.driver.finish()
    end for
    if stage < 3 then
      width = width * 2
      height = height * 2
      _conv(g, up, y, x, width, height, 2)
      temp = x
      x = y
      y = temp
    end if
  end for
  _group(g, base + last, x, x, size, 128)
  _conv(g, base + "conv_out", y, x, width, height)
  op.eachOp(g, "rgb", [size * 3, x, y, width])
  return g.read(x, size * 3 + height)
end function

function decode(g, job, latents)
  width = job.width
  height = job.height
  flux = job.model.key == "flux3"
  if width * height <= 1048576 then
    return generatedMedia.png(width, height, _pixels(g, width, height, latents, flux))
  end if
  // Decode larger canvases in overlapping tiles. Discard a 128-pixel
  // border at interior edges so convolutions see the neighbouring patches.
  stride = width * 3 + 1
  pixels = bytes(stride * height)
  d = 64
  if flux then d = 128 end if
  mark = g.top
  y = 0
  while y < height
    x = 0
    while x < width
      left = math.max(0, x - 128)
      top = math.max(0, y - 128)
      w = math.min(width, x + 896) - left
      h = math.min(height, y + 896) - top
      src = latents + ((top div 16) * (width div 16) + left div 16) * d
      tile = g.alloc(w * h * d div 256)
      op.move(g, tile, src, (w div 16) * d, h div 16, 0, (width div 16) * d)
      data = _pixels(g, w, h, tile, flux)
      for row = y to math.min(height, y + 768) - 1
        offset = (row - top) * (3 * w + 1) + (x - left) * 3 + 1
        copyBytes(pixels, row * stride + x * 3 + 1, data, offset, 3 * math.min(width - x, 768))
      end for
      g.top = mark
      x = x + 768
    end while
    y = y + 768
  end while
  return generatedMedia.png(width, height, pixels)
end function
