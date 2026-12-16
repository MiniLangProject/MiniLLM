// SPDX-License-Identifier: Apache-2.0
package std.llm_gpt_oss

import std.llm_llama_cpu as cpu
import std.llm_gguf as gguf
import std.llm_tensor as tensor
import std.llm_tokenizer as tokenizer
import std.math as math

const MODEL_ERROR = 1793
const SWIGLU_LIMIT = 7.0
const SWIGLU_ALPHA = 1.702

struct Layer
  attentionNorm
  query
  queryBias
  key
  keyBias
  value
  valueBias
  attentionOut
  attentionBias
  sinks
  window
  feedForwardNorm
  router
  routerBias
  gate
  gateBias
  up
  upBias
  down
  downBias

  function projections()
    return [this.query, this.key, this.value, this.attentionOut, this.router, this.gate, this.up, this.down]
  end function
end struct

struct Model
  vocabulary
  template
  width
  headWidth
  headCount
  kvHeadCount
  contextLimit
  epsilon
  layers
  embedding
  finalNorm
  output
  rope
  concentration
  expertCount
  activeExperts
  ffn

  function upload(compute, gpuLayers, progress = void)
    if gpuLayers > 0 and gpuLayers < len(this.layers) then
      return error(MODEL_ERROR, "gpt-oss currently requires full GPU offload or the CPU backend")
    end if
    total = len(this.layers) + 1
    if progress is not void then progress.upload(0, total) end if
    for i = 0 to len(this.layers) - 1
      layer = this.layers[i]
      for each weights in layer.projections()
        uploaded = weights.upload(compute, false)
      end for
      if progress is not void then progress.upload(i + 1, total) end if
    end for
    result = this.output.upload(compute, false)
    if progress is not void then progress.upload(total, total) end if
    return result
  end function

  function newSession(context)
    if this.output.accelerator is not void then return error(MODEL_ERROR, "gpt-oss GPU decoder could not be initialized") end if
    if context < 1 or context > this.contextLimit then return error(MODEL_ERROR, "invalid gpt-oss context size") end if
    states = array(len(this.layers))
    for i = 0 to len(states) - 1
      states[i] = cpu.LayerCache(array(context), array(context), void)
    end for
    return Session(this, states, context, 0, void)
  end function
end struct

struct Session
  model
  states
  capacity
  position
  pool

  function forward(token, wantLogits)
    if this.position >= this.capacity then return error(MODEL_ERROR, "gpt-oss context is full") end if
    model = this.model
    hidden = model.embedding.row(token)
    for i = 0 to len(model.layers) - 1
      layer = model.layers[i]
      state = this.states[i]
      normalized = tensor.rmsNorm(hidden, layer.attentionNorm, model.epsilon)
      q = layer.query.multiplyWithPool(normalized, this.pool)
      k = layer.key.multiplyWithPool(normalized, this.pool)
      v = layer.value.multiplyWithPool(normalized, this.pool)
      cpu.addResidual(q, layer.queryBias)
      cpu.addResidual(k, layer.keyBias)
      cpu.addResidual(v, layer.valueBias)
      cpu.rotate(q, model.headCount, model.headWidth, model.rope, this.position, true)
      cpu.rotate(k, model.kvHeadCount, model.headWidth, model.rope, this.position, true)
      state.keys[this.position] = k
      state.values[this.position] = v
      attended = cpu.attention(model, q, state, this.position + 1, layer.sinks, layer.window, model.concentration)
      projection = layer.attentionOut.multiplyWithPool(attended, this.pool)
      cpu.addResidual(projection, layer.attentionBias)
      cpu.addResidual(hidden, projection)
      _feedForward(model, layer, hidden, this.pool)
    end for
    this.position = this.position + 1
    if wantLogits then return model.output.multiplyWithPool(tensor.rmsNorm(hidden, model.finalNorm, model.epsilon), this.pool) end if
  end function

  function prefill(tokens, start, count, deadline)
    for i = 0 to count - 1
      if cpu.prefillInterrupted(deadline) then return false end if
      result = this.forward(tokens[start + i], false)
    end for
    return true
  end function

  function canRewind() return true end function
  function reset() this.position = 0 return true end function
  function rewind(position, checkpoint) this.position = position return true end function
  function close() this.states = [] end function
end struct

function _feedForward(model, layer, hidden, pool)
  normalized = tensor.rmsNorm(hidden, layer.feedForwardNorm, model.epsilon)
  scores = layer.router.multiply(normalized)
  cpu.addResidual(scores, layer.routerBias)
  experts = array(model.activeExperts)
  weights = array(model.activeExperts)
  maximum = scores[cpu.greedy(scores)]
  total = 0.0
  for j = 0 to len(experts) - 1
    id = cpu.greedy(scores)
    experts[j] = id
    weights[j] = math.exp(scores[id] - maximum)
    total += weights[j]
    scores[id] = -1000000000.0
  end for
  for j = 0 to len(experts) - 1
    expert = experts[j]
    first = expert * model.ffn
    gated = layer.gate.multiplyRows(normalized, pool, first, model.ffn)
    linear = layer.up.multiplyRows(normalized, pool, first, model.ffn)
    for i = 0 to model.ffn - 1
      address = first + i
      g = math.min(SWIGLU_LIMIT, gated[i] + layer.gateBias[address])
      u = math.max(-SWIGLU_LIMIT, math.min(SWIGLU_LIMIT, linear[i] + layer.upBias[address]))
      gated[i] = g * (1.0 + u) / (1.0 + math.exp(-SWIGLU_ALPHA * g))
    end for
    result = layer.down.multiplyRows(gated, pool, expert * model.width, model.width)
    probability = weights[j] / total
    for i = 0 to model.width - 1
      hidden[i] = hidden[i] + probability * (result[i] + layer.downBias[expert * model.width + i])
    end for
  end for
end function

function _integer(file, name, maximum, fallback = 0)
  value = file.scalar("gpt-oss." + name, fallback)
  if typeof(value) != "int" or value < 1 or value > maximum then return error(MODEL_ERROR, "invalid gpt-oss metadata: " + name) end if
  return value
end function

function _expertBias(file, name, width, count)
  info = file.tensor(name)
  if info.kind != gguf.TYPE_F32 or len(info.dimensions) != 2 or info.dimensions[0] != width or info.dimensions[1] != count then
    return error(MODEL_ERROR, "unexpected expert bias shape: " + name)
  end if
  return tensor.unpackFloat32(file.readTensor(info))
end function

function _loadLayer(file, index, width, heads, kvHeads, headWidth, ffn, experts, window)
  prefix = "blk." + str(index) + "."
  qWidth = heads * headWidth
  kvWidth = kvHeads * headWidth
  gate = tensor.experts(file, prefix + "ffn_gate_exps.weight", width, ffn, experts)
  up = tensor.experts(file, prefix + "ffn_up_exps.weight", width, ffn, experts)
  down = tensor.experts(file, prefix + "ffn_down_exps.weight", ffn, width, experts)
  if gate.kind != gguf.TYPE_MXFP4 or up.kind != gguf.TYPE_MXFP4 or down.kind != gguf.TYPE_MXFP4 then
    return error(MODEL_ERROR, "gpt-oss expert weights must use MXFP4")
  end if
  return Layer(tensor.vector(file, prefix + "attn_norm.weight", width),
    tensor.load(file, prefix + "attn_q.weight", width, qWidth), tensor.vector(file, prefix + "attn_q.bias", qWidth),
    tensor.load(file, prefix + "attn_k.weight", width, kvWidth), tensor.vector(file, prefix + "attn_k.bias", kvWidth),
    tensor.load(file, prefix + "attn_v.weight", width, kvWidth), tensor.vector(file, prefix + "attn_v.bias", kvWidth),
    tensor.load(file, prefix + "attn_output.weight", qWidth, width), tensor.vector(file, prefix + "attn_output.bias", width),
    tensor.vector(file, prefix + "attn_sinks.weight", heads), window,
    tensor.vector(file, prefix + "post_attention_norm.weight", width),
    tensor.load(file, prefix + "ffn_gate_inp.weight", width, experts), tensor.vector(file, prefix + "ffn_gate_inp.bias", experts),
    gate, _expertBias(file, prefix + "ffn_gate_exps.bias", ffn, experts),
    up, _expertBias(file, prefix + "ffn_up_exps.bias", ffn, experts),
    down, _expertBias(file, prefix + "ffn_down_exps.bias", width, experts))
end function

function readModel(file)
  vocab = tokenizer.load(file)
  width = _integer(file, "embedding_length", 16384)
  headCount = _integer(file, "attention.head_count", 256)
  kvHeads = _integer(file, "attention.head_count_kv", headCount)
  headWidth = _integer(file, "attention.key_length", 512)
  context = _integer(file, "context_length", 1048576)
  window = _integer(file, "attention.sliding_window", context)
  blocks = _integer(file, "block_count", 256)
  experts = _integer(file, "expert_count", 128)
  active = _integer(file, "expert_used_count", experts)
  ffn = _integer(file, "expert_feed_forward_length", 32768)
  epsilon = file.scalar("gpt-oss.attention.layer_norm_rms_epsilon", 0.00001)
  base = file.scalar("gpt-oss.rope.freq_base", 150000.0)
  factor = file.scalar("gpt-oss.rope.scaling.factor", 32.0)
  original = _integer(file, "rope.scaling.original_context_length", context, 4096)
  fast = file.scalar("gpt-oss.rope.scaling.yarn_beta_fast", 32.0)
  slow = file.scalar("gpt-oss.rope.scaling.yarn_beta_slow", 1.0)
  if headCount % kvHeads != 0 or headWidth % 2 != 0 or headWidth != file.scalar("gpt-oss.attention.value_length", headWidth) or
      base <= 1 or factor < 1 or slow <= 0 or fast <= slow or epsilon <= 0 then return error(MODEL_ERROR, "incompatible gpt-oss attention metadata") end if
  pairs = headWidth div 2
  rope = array(pairs)
  low = pairs * math.ln(original / (fast * 6.283185307179586)) / math.ln(base)
  high = pairs * math.ln(original / (slow * 6.283185307179586)) / math.ln(base)
  for i = 0 to pairs - 1
    blend = math.max(0.0, math.min(1.0, (i - low) / (high - low)))
    rope[i] = math.pow(base, -(i * 1.0) / pairs) * ((1.0 - blend) + blend / factor)
  end for
  embedding = tensor.load(file, "token_embd.weight", width, len(vocab.tokens))
  output = tensor.load(file, "output.weight", width, len(vocab.tokens))
  norm = tensor.vector(file, "output_norm.weight", width)
  layers = array(blocks)
  for i = 0 to blocks - 1
    layerWindow = 0
    if i % 2 == 0 then layerWindow = window end if
    layers[i] = _loadLayer(file, i, width, headCount, kvHeads, headWidth, ffn, experts, layerWindow)
  end for
  return Model(vocab, file.scalar("tokenizer.chat_template", ""), width, headWidth, headCount, kvHeads, context,
    epsilon, layers, embedding, norm, output, rope, 1.0 + 0.1 * math.ln(factor), experts, active, ffn)
end function
