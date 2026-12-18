// SPDX-License-Identifier: Apache-2.0
package std.llm_flux3

import std.llm_generation_compute as op
import std.llm_image_int8 as i8
import std.llm_tokenizer as tokenizer
import std.ds.hashmap as map
import std.path as paths

// Qwen3-VL text-only pass. Padding participates in the diffusion attention,
// but is masked as a key inside Qwen. The pad position id is one.
function _encode(g, text)
  bpe = tokenizer.load(g.model)
  ids = [151644] + bpe.tokenize("user\n" + text, false) + [151645] + bpe.tokenize("\n", false) + [151644] + bpe.tokenize("assistant\n", false)
  valid = len(ids)
  if valid > 1024 then return op.fail("FLUX prompt exceeds 1024 tokens") end if
  while len(ids) % 80 != 0
    ids = ids + [151643]
  end while
  n = len(ids)
  context = g.alloc(n * 20480)
  x = op.embed(g, "token_embd.weight", ids, 2560)
  mark = g.top
  for i = 0 to 31
    base = "blk." + str(i) + "."
    z = op.norm(g, x, n, 2560, base + "attn_norm.weight")
    q = op.linear(g, z, n, base + "attn_q", 2560, 4096)
    k = op.linear(g, z, n, base + "attn_k", 2560, 1024)
    v = op.linear(g, z, n, base + "attn_v", 2560, 1024)
    q = op.norm(g, q, n * 32, 128, base + "attn_q_norm.weight")
    k = op.norm(g, k, n * 8, 128, base + "attn_k_norm.weight")
    op.eachOp(g, "rope", [n * 2048, q, 64, 32, 0, valid])
    op.eachOp(g, "rope", [n * 512, k, 64, 8, 0, valid])
    h = op.attention(g, q, k, v, n, 128, 32, 8, valid)
    op.point(g, op.ADD, x, n * 2560, op.linear(g, h, n, base + "attn_output", 4096, 2560))
    z = op.norm(g, x, n, 2560, base + "ffn_norm.weight")
    gate = op.linear(g, z, n, base + "ffn_gate", 2560, 9728)
    up = op.linear(g, z, n, base + "ffn_up", 2560, 9728)
    op.point(g, op.SWIGLU, gate, n * 9728, up)
    op.point(g, op.ADD, x, n * 2560, op.linear(g, gate, n, base + "ffn_down", 9728, 2560))
    if i % 4 == 3 then op.move(g, context + (i div 4) * 2560, x, 2560, n, 20480) end if
    g.top = mark
  end for
  g.top = context + n * 20480
  return [context, n]
end function

function _blocks(g, prefix, count, x, n, textRows, width, textMod, imageMod)
  mark = g.top
  split = textRows * 3072
  total = n * 3072
  for i = 0 to count - 1
    base = prefix + str(i) + "."
    z = op.norm(g, x, n, 3072, "", 0)
    if split > 0 then op.point(g, op.MODULATE, z, split, 0, textMod + 3072, 3072, textMod) end if
    if split < total then op.point(g, op.MODULATE, z + split, total - split, 0, imageMod + 3072, 3072, imageMod) end if
    // The four projections that consume z share exactly one quantization.
    packed = 0
    if g.useInt8 then packed = i8.pack(g, z, n, 3072) end if
    attn = g.alloc(total)
    scratch = g.top
    if g.useInt8 then
      q = i8.project(g, packed, n, base + "q_proj", 3072, 3072)
      k = i8.project(g, packed, n, base + "k_proj", 3072, 3072)
      v = i8.project(g, packed, n, base + "v_proj", 3072, 3072)
      h = i8.fluxAttention(g, q, k, v, n, base, width, textRows)
      i8.project(g, i8.pack(g, h, n, 3072), n, base + "attn_out", 3072, 3072, false, attn)
      g.top = scratch
      gate = i8.project(g, packed, n, base + "mlp_in", 3072, 9216, true)
      op.point(g, op.ADD, attn, total, i8.project(g, i8.pack(g, gate, n, 9216), n, base + "mlp_out", 9216, 3072))
    else
      q = op.linear(g, z, n, base + "q_proj", 3072, 3072)
      k = op.linear(g, z, n, base + "k_proj", 3072, 3072)
      v = op.linear(g, z, n, base + "v_proj", 3072, 3072)
      q = op.norm(g, q, n * 24, 128, base + "norm.query_norm.scale")
      k = op.norm(g, k, n * 24, 128, base + "norm.key_norm.scale")
      op.eachOp(g, "rope", [total div 2, q, 64, 24, width, textRows])
      op.eachOp(g, "rope", [total div 2, k, 64, 24, width, textRows])
      h = op.attention(g, q, k, v, n, 128, 24, 24)
      op.move(g, attn, op.linear(g, h, n, base + "attn_out", 3072, 3072), total)
      g.top = scratch
      both = op.linear(g, z, n, base + "mlp_in", 3072, 18432)
      gate = g.alloc(n * 9216)
      op.eachOp(g, "swiglu", [n * 9216, gate, both, 9216])
      op.point(g, op.ADD, attn, total, op.linear(g, gate, n, base + "mlp_out", 9216, 3072))
    end if
    if split > 0 then op.point(g, op.GATED_ADD, x, split, attn, textMod + 6144, 3072) end if
    if split < total then op.point(g, op.GATED_ADD, x + split, total - split, attn + split, imageMod + 6144, 3072) end if
    g.top = mark
    if i % 4 == 3 then g.driver.finish() end if
  end for
end function

function _step(g, context, latents, n, width, t, target)
  ref = op.timeVector(g, target, "ref_time_in.in_layer", "ref_time_in.out_layer", 3072)
  txt = op.timeVector(g, 0, "time_in.in_layer", "time_in.out_layer", 3072)
  img = op.timeVector(g, t, "time_in.in_layer", "time_in.out_layer", 3072)
  for each vec in [txt, img]
    op.point(g, op.ADD, vec, 3072, ref)
    op.point(g, op.SILU, vec, 3072)
  end for
  m = context[1]
  textMod = op.linear(g, txt, 1, "early_stream_modulations.txt.lin", 3072, 9216)
  imageMod = op.linear(g, img, 1, "early_stream_modulations.image.lin", 3072, 9216)
  x = op.linear(g, context[0], m, "txt_in", 20480, 3072)
  image = op.linear(g, latents, n, "emb_in.image", 128, 3072)
  // The text and image results are contiguous, so the joint blocks use x.
  _blocks(g, "txt_mode_blocks.", 5, x, m, m, width, textMod, 0)
  _blocks(g, "content_mode_blocks.image.", 5, image, n, 0, width, 0, imageMod)
  textMod = op.linear(g, txt, 1, "single_stream_modulations.txt.lin", 3072, 9216)
  imageMod = op.linear(g, img, 1, "single_stream_modulations.image.lin", 3072, 9216)
  _blocks(g, "single_blocks.", 28, x, n + m, m, width, textMod, imageMod)
  z = op.norm(g, image, n, 3072, "", 0)
  modulation = op.linear(g, img, 1, "final_layer.image.adaLN_modulation.1", 3072, 6144)
  // The original BFL projection stores shift before scale.
  op.point(g, op.MODULATE, z, n * 3072, 0, modulation + 3072, 3072, modulation)
  velocity = op.linear(g, z, n, "final_layer.image.linear", 3072, 128)
  op.point(g, op.AXPY, latents, n * 128, velocity, 0, 1, op.bits(target - t))
end function

function _condition(g, path, prompt)
  denoiser = g.model
  weights = g.resident
  mixed = g.mma
  g.model = op.openWeights(path)
  g.resident = map.HashMap.new()
  g.mma = false
  result = try(_encode(g, prompt))
  flushed = try(g.flush())
  closed = try(g.model.close())
  g.model = denoiser
  g.resident = weights
  g.mma = mixed
  if typeof(flushed) == "error" then return flushed end if
  if typeof(closed) == "error" then return closed end if
  return result
end function

function sample(g, job, root, seed, progress = void)
  names = job.model.weights
  n = job.width * job.height div 256
  latents = g.alloc(n * 128)
  op.eachOp(g, "noise", [n * 128, latents, seed])
  context = void
  if g.cache is not void and g.cache.conditioning is not void then
    context = g.cache.conditioning
    g.top = g.cache.top
  else
    if progress is not void then progress.update(8, "Textencoder laden") end if
    context = _condition(g, paths.join(root, names[1]), job.prompt)
    if g.model is void then
      if progress is not void then progress.update(16, "Bildmodell laden") end if
      g.load(paths.join(root, names[0]))
    end if
    if g.cache is not void then
      g.cache.conditioning = context
      g.cache.top = g.top
    end if
  end if
  t = 1.0
  mark = g.top
  if progress is not void then progress.update(20, "Bild · Schritt 0/" + str(job.steps)) end if
  for i = 1 to job.steps
    u = (job.steps - i) / job.steps
    target = 6.93 * u / (1.0 + 5.93 * u)
    _step(g, context, latents, n, job.width div 16, t, target)
    if progress is not void then
      g.driver.finish()
      progress.update(20 + i * 70 div job.steps, "Bild · Schritt " + str(i) + "/" + str(job.steps))
    end if
    g.top = mark
    t = target
  end for
  if g.cache is void then
    g.load(paths.join(root, names[2]))
    g.top = latents + n * 128
  else
    if g.cache.otherModel is void then g.cache.otherModel = op.openWeights(paths.join(root, names[2])) end if
    g.swapModel()
  end if
  op.point(g, op.UNNORMALIZE, latents, n * 128, 0, op.weight(g, "bn.running_var", 128), 128, op.weight(g, "bn.running_mean", 128))
  return latents
end function
