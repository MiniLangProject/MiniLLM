// SPDX-License-Identifier: Apache-2.0
package std.llm_sd35

import std.llm_generation_compute as op
import std.llm_image_int8 as i8
import std.llm_sd_text as encoder
import std.ds.hashmap as map
import std.path as paths

const BASE = "model.diffusion_model."
const D = 1536

// Only the joint transformer's dense projections are quantized. Leave
// text encoders, per-step modulation vectors and prediction head unchanged.
function _linear(g, x, rows, name, features, outputs, gelu = false)
  if g.useInt8 then return i8.sdLinear(g, x, rows, name, features, outputs, gelu) end if
  y = op.linear(g, x, rows, name, features, outputs)
  if gelu then op.point(g, op.GELU_TANH, y, rows * outputs) end if
  return y
end function

function _modulate(g, x, n, modulation)
  z = op.norm(g, x, n, D, "", 0)
  return op.point(g, op.MODULATE, z, n * D, 0, modulation + D, D, modulation)
end function

function _qkv(g, x, n, base, q, k, v)
  mark = g.top
  both = op.linear(g, x, n, base + "qkv", D, 3 * D)
  if g.mma and not g.model.tensors.has(base + "ln_q.bias") and not g.model.tensors.has(base + "ln_k.bias") then
    qw = op.weight(g, base + "ln_q.weight", 64)
    kw = op.weight(g, base + "ln_k.weight", 64)
    op.run(g, "splitQkv", [both, q, k, v, qw, kw], n * 24, 1, 1, 32)
    g.top = mark
    return
  end if
  op.move(g, q, both, D, n, D, 3 * D)
  op.move(g, k, both + D, D, n, D, 3 * D)
  op.move(g, v, both + 2 * D, D, n, D, 3 * D)
  op.move(g, q, op.norm(g, q, n * 24, 64, base + "ln_q.weight"), n * D)
  op.move(g, k, op.norm(g, k, n * 24, 64, base + "ln_k.weight"), n * D)
  g.top = mark
end function

function _finishBlock(g, x, n, base, modulation, h, extra)
  mark = g.top
  proj = _linear(g, h, n, base + "attn.proj", D, D)
  op.point(g, op.GATED_ADD, x, n * D, proj, modulation + 2 * D, D)
  if extra != 0 then
    proj = _linear(g, extra, n, base + "attn2.proj", D, D)
    op.point(g, op.GATED_ADD, x, n * D, proj, modulation + 8 * D, D)
  end if
  z = _modulate(g, x, n, modulation + 3 * D)
  h = _linear(g, z, n, base + "mlp.fc1", D, 4 * D, true)
  h = _linear(g, h, n, base + "mlp.fc2", 4 * D, D)
  op.point(g, op.GATED_ADD, x, n * D, h, modulation + 5 * D, D)
  g.top = mark
end function

function _block(g, x, n, txt, m, vec, i)
  layer = BASE + "joint_blocks." + str(i) + "."
  image = layer + "x_block."
  text = layer + "context_block."
  chunks = 6
  if i < 13 then chunks = 9 end if
  im = op.linear(g, vec, 1, image + "adaLN_modulation.1", D, chunks * D)
  chunks = 6
  if i == 23 then chunks = 2 end if
  tm = op.linear(g, vec, 1, text + "adaLN_modulation.1", D, chunks * D)
  split = m * D
  h = 0
  extra = 0
  if g.useInt8 then
    tx = _modulate(g, txt, m, tm)
    img = _modulate(g, x, n, im)
    h = i8.sdAttention(g, img, n, image + "attn.", tx, m, text + "attn.")
    if i < 13 then extra = i8.sdAttention(g, _modulate(g, x, n, im + 6 * D), n, image + "attn2.") end if
  else
    q = g.alloc((m + n) * D)
    k = g.alloc((m + n) * D)
    v = g.alloc((m + n) * D)
    _qkv(g, _modulate(g, txt, m, tm), m, text + "attn.", q, k, v)
    _qkv(g, _modulate(g, x, n, im), n, image + "attn.", q + split, k + split, v + split)
    h = op.attention(g, q, k, v, n + m, 64, 24, 24)
    if i < 13 then
      _qkv(g, _modulate(g, x, n, im + 6 * D), n, image + "attn2.", q, k, v)
      extra = op.attention(g, q, k, v, n, 64, 24, 24)
    end if
  end if
  if i < 23 then _finishBlock(g, txt, m, text, tm, h, 0) end if
  _finishBlock(g, x, n, image, im, h + split, extra)
end function

function _predict(g, patches, n, encoding, t)
  mark = g.top
  m = encoding[2]
  x = op.move(g, g.alloc(n * D), patches, n * D)
  txt = op.linear(g, encoding[0], m, BASE + "context_embedder", 4096, D)
  vec = op.timeVector(g, t, BASE + "t_embedder.mlp.0", BASE + "t_embedder.mlp.2", D)
  pool = op.linear(g, encoding[1], 1, BASE + "y_embedder.mlp.0", 2048, D)
  op.point(g, op.SILU, pool, D)
  op.point(g, op.ADD, vec, D, op.linear(g, pool, 1, BASE + "y_embedder.mlp.2", D, D))
  op.point(g, op.SILU, vec, D)
  level = g.top
  for i = 0 to 23
    _block(g, x, n, txt, m, vec, i)
    g.top = level
    if i % 4 == 3 then g.driver.finish() end if
  end for
  modulation = op.linear(g, vec, 1, BASE + "final_layer.adaLN_modulation.1", D, 2 * D)
  z = _modulate(g, x, n, modulation)
  result = op.linear(g, z, n, BASE + "final_layer.linear", D, 64)
  op.move(g, mark, result, n * 64)
  g.top = mark + n * 64
  return mark
end function

function _encodePrompts(g, merges, tokenizer, prompt)
  positive = encoder.encode(g, merges, tokenizer, prompt)
  negative = encoder.encode(g, merges, tokenizer, "")
  return [positive, negative]
end function

function _condition(g, merges, tokenizer, prompt)
  weights = g.resident
  mixed = g.mma
  g.resident = map.HashMap.new()
  g.mma = false
  result = try(_encodePrompts(g, merges, tokenizer, prompt))
  flushed = try(g.flush())
  g.resident = weights
  g.mma = mixed
  if typeof(flushed) == "error" then return flushed end if
  return result
end function

function sample(g, job, root, seed, progress = void)
  names = job.model.weights
  n = job.width * job.height div 256
  latents = g.alloc(n * 64)
  op.eachOp(g, "noise", [n * 64, latents, seed])
  positive = void
  negative = void
  if g.cache is not void and g.cache.conditioning is not void then
    positive = g.cache.conditioning[0]
    negative = g.cache.conditioning[1]
    g.top = g.cache.top
  else
    if progress is not void then progress.update(8, "Textencoder laden") end if
    if g.model is void then g.load(paths.join(root, names[0])) end if
    merges = paths.join(root, names[1])
    tokenizer = paths.join(root, names[2])
    conditioning = _condition(g, merges, tokenizer, job.prompt)
    positive = conditioning[0]
    negative = conditioning[1]
    if g.cache is not void then
      g.cache.conditioning = conditioning
      g.cache.top = g.top
    end if
  end if
  mark = g.top
  t = 1.0
  if progress is not void then progress.update(20, "Bild · Schritt 0/" + str(job.steps)) end if
  for i = 1 to job.steps
    u = (job.steps - i) / job.steps
    target = 3.0 * u / (1.0 + 2.0 * u)
    packed = g.alloc(n * 64)
    op.eachOp(g, "patchInput", [n * 64, packed, latents])
    x = op.linear(g, packed, n, BASE + "x_embedder.proj", 64, D)
    op.eachOp(g, "position", [n * D, x, 0, job.width div 16, job.height div 16], op.packedBuffer(g, BASE + "pos_embed", 1, 384 * 384 * D * 2))
    cond = _predict(g, x, n, positive, t)
    uncond = _predict(g, x, n, negative, t)
    // Euler flow matching with classifier-free guidance 4.5.
    op.point(g, op.AXPY, latents, n * 64, cond, 0, 1, op.bits(4.5 * (target - t)))
    op.point(g, op.AXPY, latents, n * 64, uncond, 0, 1, op.bits(-3.5 * (target - t)))
    if progress is not void then
      g.driver.finish()
      progress.update(20 + i * 70 div job.steps, "Bild · Schritt " + str(i) + "/" + str(job.steps))
    end if
    t = target
    g.top = mark
  end for
  if g.cache is void then
    g.flush()
    g.top = latents + n * 64
  end if
  op.point(g, op.AFFINE, latents, n * 64, 0, 0, 1, op.bits(1.0 / 1.5305), op.bits(0.0609))
  return latents
end function
