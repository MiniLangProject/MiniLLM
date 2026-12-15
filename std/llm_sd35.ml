// SPDX-License-Identifier: Apache-2.0
package std.llm_sd35

import std.llm_generation_compute as op
import std.llm_sd_text as encoder
import std.path as paths

const BASE = "model.diffusion_model."
const D = 1536

function _modulate(g, x, n, modulation)
  z = op.norm(g, x, n, D, "", 0)
  return op.point(g, op.MODULATE, z, n * D, 0, modulation + D, D, modulation)
end function

function _qkv(g, x, n, base, q, k, v)
  mark = g.top
  both = op.linear(g, x, n, base + "qkv", D, 3 * D)
  op.move(g, q, both, D, n, D, 3 * D)
  op.move(g, k, both + D, D, n, D, 3 * D)
  op.move(g, v, both + 2 * D, D, n, D, 3 * D)
  op.move(g, q, op.norm(g, q, n * 24, 64, base + "ln_q.weight"), n * D)
  op.move(g, k, op.norm(g, k, n * 24, 64, base + "ln_k.weight"), n * D)
  g.top = mark
end function

function _finishBlock(g, x, n, base, modulation, h, extra)
  mark = g.top
  proj = op.linear(g, h, n, base + "attn.proj", D, D)
  op.point(g, op.GATED_ADD, x, n * D, proj, modulation + 2 * D, D)
  if extra != 0 then
    proj = op.linear(g, extra, n, base + "attn2.proj", D, D)
    op.point(g, op.GATED_ADD, x, n * D, proj, modulation + 8 * D, D)
  end if
  z = _modulate(g, x, n, modulation + 3 * D)
  h = op.linear(g, z, n, base + "mlp.fc1", D, 4 * D)
  op.point(g, op.GELU_TANH, h, n * 4 * D)
  h = op.linear(g, h, n, base + "mlp.fc2", 4 * D, D)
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
  q = g.alloc((m + n) * D)
  k = g.alloc((m + n) * D)
  v = g.alloc((m + n) * D)
  split = m * D
  _qkv(g, _modulate(g, txt, m, tm), m, text + "attn.", q, k, v)
  _qkv(g, _modulate(g, x, n, im), n, image + "attn.", q + split, k + split, v + split)
  h = op.attention(g, q, k, v, n + m, 64, 24, 24)
  extra = 0
  if i < 13 then
    _qkv(g, _modulate(g, x, n, im + 6 * D), n, image + "attn2.", q, k, v)
    extra = op.attention(g, q, k, v, n, 64, 24, 24)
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

function sample(g, job, root, seed)
  names = job.model.weights
  g.load(paths.join(root, names[0]))
  merges = paths.join(root, names[1])
  tokenizer = paths.join(root, names[2])
  n = job.width * job.height div 256
  latents = g.alloc(n * 64)
  op.eachOp(g, "noise", [n * 64, latents, seed])
  positive = encoder.encode(g, merges, tokenizer, job.prompt)
  negative = encoder.encode(g, merges, tokenizer, "")
  g.flush()
  mark = g.top
  t = 1.0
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
    t = target
    g.top = mark
  end for
  g.flush()
  g.top = latents + n * 64
  op.point(g, op.AFFINE, latents, n * 64, 0, 0, 1, op.bits(1.0 / 1.5305), op.bits(0.0609))
  return latents
end function
