// SPDX-License-Identifier: Apache-2.0
// Meta Llama 4 decoder: grouped-query attention blocks and mixture-of-experts
// feed-forwards with sigmoid routing and an always-on shared expert.
package std.llm_llama4_cpu

import std.llm_tensor as tensor
import std.llm_tokenizer as tokenizer
import std.llm_llama_cpu as cpu
import std.math as math

const LLAMA4_ERROR = 1799

struct Layer
  chunk
  attentionNorm
  query
  key
  value
  attentionOut
  feedForwardNorm
  gate
  up
  down
  router
  expertGate
  expertUp
  expertDown
  sharedGate
  sharedUp
  sharedDown

  function projections()
    common = []
    if this.router is void then
      common = common + [this.gate, this.up, this.down]
    else
      common = common + [this.router, this.expertGate, this.expertUp, this.expertDown]
      common = common + [this.sharedGate, this.sharedUp, this.sharedDown]
    end if
    return common + [this.attentionOut, this.query, this.key, this.value]
  end function
end struct

struct Llama4Model
  vocabulary
  template
  width
  headWidth
  headCount
  kvHeadCount
  contextLimit
  epsilon
  rope
  window
  expertCount
  activeExperts
  expertFfn
  layers
  embedding
  finalNorm
  output

  function upload(compute, gpuLayers, progress = void)
    start = math.max(0, len(this.layers) - gpuLayers)
    if gpuLayers < 0 then start = 0 end if
    total = len(this.layers) - start + 1
    for i = 0 to len(this.layers) - 1
      for each weights in this.layers[i].projections()
        if weights.source is not void or i >= start then uploaded = weights.upload(compute, false) end if
      end for
      if progress is not void and i >= start then progress.upload(i - start + 1, total) end if
    end for
    if start == 0 then uploaded = this.output.upload(compute, true) end if
    if progress is not void then progress.upload(total, total) end if
    return true
  end function

  function newSession(context)
    if typeof(context) != "int" or context < 1 or context > this.contextLimit then
      return error(LLAMA4_ERROR, "invalid Llama 4 context size")
    end if
    states = array(len(this.layers))
    for i = 0 to len(states) - 1
      state = try(cpu.newLayerCache(this, void, context))
      if typeof(state) == "error" then
        for each previous in states
          if previous is not void then previous.close() end if
        end for
        return state
      end if
      states[i] = state
    end for
    return Llama4Session(this, states, context, 0, void)
  end function
end struct

struct Llama4Session
  model
  states
  capacity
  position
  pool

  function forward(token, wantLogits)
    return this.forwardAt(token, this.position, wantLogits)
  end function

  function forwardAt(input, rotary, wantLogits)
    if this.position >= this.capacity then return error(LLAMA4_ERROR, "Llama 4 context is full") end if
    model = this.model
    hidden = model.embedding.row(input)
    for i = 0 to len(model.layers) - 1
      layer = model.layers[i]
      normalized = tensor.rmsNorm(hidden, layer.attentionNorm, model.epsilon)
      query = layer.query.multiplyWithPool(normalized, this.pool)
      key = layer.key.multiplyWithPool(normalized, this.pool)
      value = layer.value.multiplyWithPool(normalized, this.pool)
      attended = _attend(model, layer, query, key, value, this.states[i], this.position)
      projected = layer.attentionOut.multiplyWithPool(attended, this.pool)
      cpu.addResidual(hidden, projected)
      if layer.router is void then
        cpu.feedForward(layer, hidden, model.epsilon, this.pool)
      else
        normalized = tensor.rmsNorm(hidden, layer.feedForwardNorm, model.epsilon)
        _moe(layer, model, normalized, hidden, this.pool)
      end if
    end for
    if wantLogits then
      normalized = tensor.rmsNorm(hidden, model.finalNorm, model.epsilon)
      logits = model.output.multiplyWithPool(normalized, this.pool)
      this.position = this.position + 1
      return logits
    end if
    this.position = this.position + 1
    return true
  end function

  function prefill(tokens, start, count, deadline)
    model = this.model
    hidden = array(count)
    for i = 0 to count - 1
      hidden[i] = model.embedding.row(tokens[start + i])
    end for
    for i = 0 to len(model.layers) - 1
      if cpu.prefillInterrupted(deadline) then return false end if
      layer = model.layers[i]
      normalized = cpu.normBatch(hidden, layer.attentionNorm, model.epsilon)
      queries = layer.query.multiplyBatch(normalized, this.pool)
      keys = layer.key.multiplyBatch(normalized, this.pool)
      values = layer.value.multiplyBatch(normalized, this.pool)
      attended = array(count)
      for j = 0 to count - 1
        position = this.position + j
        attended[j] = _attend(model, layer, queries[j], keys[j], values[j], this.states[i], position)
      end for
      projected = layer.attentionOut.multiplyBatch(attended, this.pool)
      for j = 0 to count - 1
        cpu.addResidual(hidden[j], projected[j])
      end for
      if layer.router is void then
        cpu.feedForwardBatch(layer, hidden, model.epsilon, this.pool)
      else
        normalized = cpu.normBatch(hidden, layer.feedForwardNorm, model.epsilon)
        for j = 0 to count - 1
          _moe(layer, model, normalized[j], hidden[j], this.pool)
        end for
      end if
    end for
    this.position = this.position + count
    return true
  end function

  function reset()
    // The next prompt overwrites each cache row before it can be attended to.
    this.position = 0
    return true
  end function

  function canRewind()
    return true
  end function

  function rewind(position, checkpoint)
    this.position = position
    return true
  end function

  function close()
    for each state in this.states
      state.close()
    end for
    this.states = []
  end function
end struct

function _sigmoid(value)
  if value < -80.0 then return 0.0 end if
  return 1.0 / (1.0 + math.exp(-value))
end function

function _rmsHeads(values, heads, width, epsilon)
  for head = 0 to heads - 1
    offset = head * width
    squares = 0.0
    for i = offset to offset + width - 1
      squares = squares + values[i] * values[i]
    end for
    factor = 1.0 / math.sqrt(squares / width + epsilon)
    for i = offset to offset + width - 1
      values[i] = values[i] * factor
    end for
  end for
end function

function _attend(model, layer, query, key, value, cache, position)
  if layer.chunk > 0 or model.window == 0 then
    cpu.rotate(query, model.headCount, model.headWidth, model.rope, position, false)
    cpu.rotate(key, model.kvHeadCount, model.headWidth, model.rope, position, false)
    if model.expertCount != 128 then
      _rmsHeads(query, model.headCount, model.headWidth, model.epsilon)
      _rmsHeads(key, model.kvHeadCount, model.headWidth, model.epsilon)
    end if
  else
    temperature = 1.0 + 0.1 * math.ln(1.0 + ((position + 1) div 8192))
    for i = 0 to len(query) - 1
      query[i] = query[i] * temperature
    end for
  end if
  cache.keys[position] = key
  cache.values[position] = value
  return cpu.attention(model, query, cache, position + 1, void, 0, 1.0, layer.chunk)
end function

// Llama 4 routing selects the top-k raw router logits and converts each into
// a sigmoid weight; unselected experts contribute nothing and the shared
// expert always contributes with weight one.
function _moe(layer, model, normalized, hidden, pool)
  scores = layer.router.multiply(normalized)
  picked = array(model.activeExperts)
  weights = array(model.activeExperts)
  for j = 0 to model.activeExperts - 1
    id = cpu.greedy(scores)
    picked[j] = id
    weights[j] = _sigmoid(scores[id])
    scores[id] = -1000000000.0
  end for
  for j = 0 to model.activeExperts - 1
    id = picked[j]
    first = id * model.expertFfn
    gated = layer.expertGate.multiplyRows(normalized, pool, first, model.expertFfn)
    up = layer.expertUp.multiplyRows(normalized, pool, first, model.expertFfn)
    for i = 0 to model.expertFfn - 1
      gated[i] = cpu.silu(gated[i]) * up[i]
    end for
    result = layer.expertDown.multiplyRows(gated, pool, id * model.width, model.width)
    weight = weights[j]
    for i = 0 to model.width - 1
      hidden[i] = hidden[i] + weight * result[i]
    end for
  end for
  gated = layer.sharedGate.multiplyWithPool(normalized, pool)
  up = layer.sharedUp.multiplyWithPool(normalized, pool)
  for i = 0 to len(gated) - 1
    gated[i] = cpu.silu(gated[i]) * up[i]
  end for
  shared = layer.sharedDown.multiplyWithPool(gated, pool)
  for i = 0 to model.width - 1
    hidden[i] = hidden[i] + shared[i]
  end for
end function

function readModel(file)
  file.pageExperts = true
  vocab = tokenizer.load(file)
  template = file.scalar("tokenizer.chat_template", "")
  width = cpu.positiveInteger(file, "llama4.embedding_length", 16384, 0)
  heads = cpu.positiveInteger(file, "llama4.attention.head_count", 256, 0)
  kvHeads = cpu.positiveInteger(file, "llama4.attention.head_count_kv", heads, 0)
  headWidth = cpu.positiveInteger(file, "llama4.attention.key_length", 512, 0)
  if heads % kvHeads != 0 or file.scalar("llama4.attention.value_length", headWidth) != headWidth then
    return error(LLAMA4_ERROR, "unsupported Llama 4 attention head shape")
  end if
  blocks = cpu.positiveInteger(file, "llama4.block_count", 256, 0)
  expertCount = cpu.positiveInteger(file, "llama4.expert_count", 4096, 0)
  activeExperts = cpu.positiveInteger(file, "llama4.expert_used_count", expertCount, expertCount)
  expertFfn = cpu.positiveInteger(file, "llama4.expert_feed_forward_length", 131072, 0)
  context = cpu.positiveInteger(file, "llama4.context_length", 100000000, 0)
  rotaryWidth = cpu.positiveInteger(file, "llama4.rope.dimension_count", headWidth, 0)
  base = file.scalar("llama4.rope.freq_base", 500000.0)
  epsilon = file.scalar("llama4.attention.layer_norm_rms_epsilon", 0.000001)
  if activeExperts < 1 or activeExperts > expertCount or expertFfn < 1 or rotaryWidth % 2 != 0 or base <= 0 or epsilon <= 0 then
    return error(LLAMA4_ERROR, "invalid Llama 4 metadata")
  end if
  rope = array(rotaryWidth div 2)
  for i = 0 to len(rope) - 1
    rope[i] = math.pow(base, -(i * 2.0) / rotaryWidth)
  end for
  chunk = file.scalar("llama4.attention.sliding_window", 8192)
  if typeof(chunk) != "int" or chunk < 0 then return error(LLAMA4_ERROR, "invalid Llama 4 attention window") end if
  interval = cpu.positiveInteger(file, "llama4.attention.sliding_window_pattern", 256, 4)
  layers = array(blocks)
  for i = 0 to blocks - 1
    prefix = "blk." + str(i) + "."
    localChunk = chunk
    if (i + 1) % interval == 0 then localChunk = 0 end if
    attentionNorm = tensor.vector(file, prefix + "attn_norm.weight", width)
    feedForwardNorm = tensor.vector(file, prefix + "ffn_norm.weight", width)
    query = tensor.load(file, prefix + "attn_q.weight", width, headWidth * heads)
    key = tensor.load(file, prefix + "attn_k.weight", width, headWidth * kvHeads)
    value = tensor.load(file, prefix + "attn_v.weight", width, headWidth * kvHeads)
    attentionOut = tensor.load(file, prefix + "attn_output.weight", headWidth * heads, width)
    if file.tensors.has(prefix + "ffn_gate_inp.weight") then
      router = tensor.load(file, prefix + "ffn_gate_inp.weight", width, expertCount)
      expertGate = tensor.experts(file, prefix + "ffn_gate_exps.weight", width, expertFfn, expertCount)
      expertUp = tensor.experts(file, prefix + "ffn_up_exps.weight", width, expertFfn, expertCount)
      expertDown = tensor.experts(file, prefix + "ffn_down_exps.weight", expertFfn, width, expertCount)
      sharedGate = tensor.load(file, prefix + "ffn_gate_shexp.weight", width, expertFfn)
      sharedUp = tensor.load(file, prefix + "ffn_up_shexp.weight", width, expertFfn)
      sharedDown = tensor.load(file, prefix + "ffn_down_shexp.weight", expertFfn, width)
      layers[i] = Layer(localChunk, attentionNorm, query, key, value, attentionOut, feedForwardNorm, void, void, void, router, expertGate, expertUp, expertDown, sharedGate, sharedUp, sharedDown)
    else
      ffn = cpu.positiveInteger(file, "llama4.feed_forward_length", 131072, 0)
      gate = tensor.load(file, prefix + "ffn_gate.weight", width, ffn)
      up = tensor.load(file, prefix + "ffn_up.weight", width, ffn)
      down = tensor.load(file, prefix + "ffn_down.weight", ffn, width)
      layers[i] = Layer(localChunk, attentionNorm, query, key, value, attentionOut, feedForwardNorm, gate, up, down, void, void, void, void, void, void, void)
    end if
  end for
  vocabSize = len(vocab.tokens)
  embedding = tensor.load(file, "token_embd.weight", width, vocabSize)
  output = embedding
  if file.tensors.has("output.weight") then output = tensor.load(file, "output.weight", width, vocabSize) end if
  finalNorm = tensor.vector(file, "output_norm.weight", width)
  return Llama4Model(vocab, template, width, headWidth, heads, kvHeads, context, epsilon, rope, chunk, expertCount, activeExperts, expertFfn, layers, embedding, finalNorm, output)
end function
