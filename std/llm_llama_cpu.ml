// SPDX-License-Identifier: Apache-2.0
package std.llm_llama_cpu

import std.llm_gguf as gguf
import std.llm_tensor as tensor
import std.llm_tokenizer as tokenizer
import std.math as math
import std.time as clock

const CPU_ERROR = 1793

struct MistralRope
  frequencies
  concentration
  originalContext
  temperature
end struct

struct Layer
  attentionNorm
  query
  key
  value
  attentionOut
  feedForwardNorm
  gate
  up
  down
  rope

  function projections()
    return [this.query, this.key, this.value, this.attentionOut, this.gate, this.up, this.down]
  end function
end struct

struct LlamaModel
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

  function upload(compute, gpuLayers, progress = void)
    start = len(this.layers) - gpuLayers
    if gpuLayers < 0 or start < 0 then start = 0 end if
    total = len(this.layers) - start + 1
    if progress is not void then progress.upload(0, total) end if
    for i = start to len(this.layers) - 1
      layer = this.layers[i]
      for each weights in layer.projections()
        uploaded = weights.upload(compute, false)
      end for
      if progress is not void then progress.upload(i - start + 1, total) end if
    end for
    if start == 0 then
      // The output matrix can be tied to the embedding table. The CPU still
      // needs the corresponding row to look up each input token.
      uploaded = this.output.upload(compute, true)
    end if
    if progress is not void then progress.upload(total, total) end if
    return true
  end function

  function newSession(context)
    if typeof(context) != "int" or context < 1 or context > this.contextLimit then
      return error(CPU_ERROR, "invalid Llama context size")
    end if
    states = array(len(this.layers))
    for i = 0 to len(states) - 1
      layer = this.layers[i]
      projection = layer.query.accelerator
      if layer.rope is MistralRope then projection = void end if
      state = try(newLayerCache(this, projection, context))
      if typeof(state) == "error" then
        for each previous in states
          if previous is not void then previous.close() end if
        end for
        return state
      end if
      states[i] = state
    end for
    return LlamaSession(this, states, context, 0, void)
  end function
end struct

struct LayerCache
  keys
  values
  accelerator

  function close()
    if this.accelerator is not void then this.accelerator.close() end if
  end function
end struct

function newLayerCache(model, projection, context)
  if projection is not void then
    scale = tensor.packFloat32([1.0 / math.sqrt(model.headWidth)])
    gpu = projection.compute.prepareAttention(model.headWidth, model.headCount, model.kvHeadCount, context, scale)
    if gpu is not void then return LayerCache(void, void, gpu) end if
  end if
  return LayerCache(array(context), array(context), void)
end function

struct LlamaSession
  model
  states
  capacity
  position
  pool

  function forward(token, wantLogits)
    if this.position >= this.capacity then return error(CPU_ERROR, "Llama context is full") end if
    model = this.model
    hidden = model.embedding.row(token)
    for i = 0 to len(model.layers) - 1
      layer = model.layers[i]
      state = this.states[i]
      normalized = tensor.rmsNorm(hidden, layer.attentionNorm, model.epsilon)
      query = layer.query.multiplyWithPool(normalized, this.pool)
      key = layer.key.multiplyWithPool(normalized, this.pool)
      value = layer.value.multiplyWithPool(normalized, this.pool)
      attended = _positionedAttention(model, layer.rope, state, this.position, query, key, value)
      projected = layer.attentionOut.multiplyWithPool(attended, this.pool)
      addResidual(hidden, projected)
      feedForward(layer, hidden, model.epsilon, this.pool)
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
      if prefillInterrupted(deadline) then return false end if
      layer = model.layers[i]
      normalized = normBatch(hidden, layer.attentionNorm, model.epsilon)
      queries = layer.query.multiplyBatch(normalized, this.pool)
      keys = layer.key.multiplyBatch(normalized, this.pool)
      values = layer.value.multiplyBatch(normalized, this.pool)
      attended = array(count)
      for j = 0 to count - 1
        attended[j] = _positionedAttention(model, layer.rope, this.states[i], this.position + j, queries[j], keys[j], values[j])
      end for
      projected = layer.attentionOut.multiplyBatch(attended, this.pool)
      for j = 0 to count - 1
        addResidual(hidden[j], projected[j])
      end for
      feedForwardBatch(layer, hidden, model.epsilon, this.pool)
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

function prefillInterrupted(deadline)
  return threadStopRequested() or (deadline != 0 and clock.ticks() >= deadline)
end function

function _positionedAttention(model, rope, state, position, query, key, value)
  if rope is MistralRope then
    rotate(query, model.headCount, model.headWidth, rope.frequencies, position, false)
    rotate(key, model.kvHeadCount, model.headWidth, rope.frequencies, position, false)
    state.keys[position] = key
    state.values[position] = value
    adjustment = 1.0 + rope.temperature * math.ln(1.0 + (position div rope.originalContext))
    return attention(model, query, state, position + 1, void, 0, rope.concentration * math.sqrt(adjustment))
  end if
  rotate(query, model.headCount, model.headWidth, rope, position, false)
  rotate(key, model.kvHeadCount, model.headWidth, rope, position, false)
  return attend(model, query, key, value, state, position)
end function

function addResidual(output, value)
  for i = 0 to len(output) - 1
    output[i] = output[i] + value[i]
  end for
end function

function silu(value)
  if value < -80.0 then return 0.0 end if
  return value / (1.0 + math.exp(-value))
end function

function _gate(gate, up)
  for j = 0 to len(gate) - 1
    gate[j] = silu(gate[j]) * up[j]
  end for
end function

function feedForward(layer, hidden, epsilon, pool)
  normalized = tensor.rmsNorm(hidden, layer.feedForwardNorm, epsilon)
  gate = layer.gate.multiplyWithPool(normalized, pool)
  up = layer.up.multiplyWithPool(normalized, pool)
  _gate(gate, up)
  projected = layer.down.multiplyWithPool(gate, pool)
  addResidual(hidden, projected)
end function

function normBatch(hidden, weights, epsilon)
  output = array(len(hidden))
  for i = 0 to len(hidden) - 1
    output[i] = tensor.rmsNorm(hidden[i], weights, epsilon)
  end for
  return output
end function

function feedForwardBatch(layer, hidden, epsilon, pool)
  normalized = normBatch(hidden, layer.feedForwardNorm, epsilon)
  gates = layer.gate.multiplyBatch(normalized, pool)
  ups = layer.up.multiplyBatch(normalized, pool)
  for i = 0 to len(hidden) - 1
    _gate(gates[i], ups[i])
  end for
  projected = layer.down.multiplyBatch(gates, pool)
  for i = 0 to len(hidden) - 1
    addResidual(hidden[i], projected[i])
  end for
end function

function rotate(values, heads, width, frequencies, position, splitPairs)
  for pair = 0 to len(frequencies) - 1
    angle = position * frequencies[pair]
    c = math.cos(angle)
    s = math.sin(angle)
    for head = 0 to heads - 1
      left = head * width + pair * 2
      right = left + 1
      if splitPairs then
        left = head * width + pair
        right = left + len(frequencies)
      end if
      first = values[left]
      second = values[right]
      values[left] = first * c - second * s
      values[right] = first * s + second * c
    end for
  end for
end function

function attend(model, query, key, value, state, position)
  if state.accelerator is not void then
    raw = state.accelerator.attend(position, tensor.packFloat32(query), tensor.packFloat32(key), tensor.packFloat32(value))
    return tensor.unpackFloat32(raw)
  end if
  state.keys[position] = key
  state.values[position] = value
  return attention(model, query, state, position + 1)
end function

function attention(model, query, state, tokenCount, sinks = void, window = 0, concentration = 1.0, chunk = 0)
  width = model.headWidth
  output = array(model.headCount * width, 0.0)
  first = 0
  if window > 0 then first = math.max(0, tokenCount - window) end if
  if chunk > 0 then first = ((tokenCount - 1) div chunk) * chunk end if
  scores = array(tokenCount - first)
  scale = concentration * concentration / math.sqrt(width)
  groupSize = model.headCount div model.kvHeadCount
  for head = 0 to model.headCount - 1
    qOffset = head * width
    kvOffset = (head div groupSize) * width
    maximum = void
    if sinks is not void then maximum = sinks[head] end if
    for token = first to tokenCount - 1
      key = state.keys[token]
      score = 0.0
      for i = 0 to width - 1
        score = score + query[qOffset + i] * key[kvOffset + i]
      end for
      score = score * scale
      scores[token - first] = score
      if maximum is void or score > maximum then maximum = score end if
    end for
    denominator = 0.0
    if sinks is not void then denominator = math.exp(sinks[head] - maximum) end if
    for token = 0 to len(scores) - 1
      score = math.exp(scores[token] - maximum)
      scores[token] = score
      denominator = denominator + score
    end for
    for token = 0 to len(scores) - 1
      value = state.values[first + token]
      probability = scores[token] / denominator
      for i = 0 to width - 1
        output[qOffset + i] = output[qOffset + i] + probability * value[kvOffset + i]
      end for
    end for
  end for
  return output
end function

function positiveInteger(model, name, maximum, fallback)
  value = model.scalar(name, fallback)
  if typeof(value) != "int" or value < 1 or value > maximum then
    return error(CPU_ERROR, "invalid Llama metadata: " + name)
  end if
  return value
end function

function _loadLayer(file, index, width, ffn, queryWidth, kvWidth, baseRope)
  prefix = "blk." + str(index) + "."
  attentionNorm = tensor.vector(file, prefix + "attn_norm.weight", width)
  query = tensor.load(file, prefix + "attn_q.weight", width, queryWidth)
  key = tensor.load(file, prefix + "attn_k.weight", width, kvWidth)
  value = tensor.load(file, prefix + "attn_v.weight", width, kvWidth)
  attentionOut = tensor.load(file, prefix + "attn_output.weight", queryWidth, width)
  feedForwardNorm = tensor.vector(file, prefix + "ffn_norm.weight", width)
  gate = tensor.load(file, prefix + "ffn_gate.weight", width, ffn)
  up = tensor.load(file, prefix + "ffn_up.weight", width, ffn)
  down = tensor.load(file, prefix + "ffn_down.weight", ffn, width)
  factorName = prefix + "rope_freqs.weight"
  if not file.tensors.has(factorName) then factorName = "rope_freqs.weight" end if
  rope = baseRope
  if file.tensors.has(factorName) then
    if baseRope is MistralRope then return error(CPU_ERROR, "Mistral YaRN with per-layer frequency factors is unsupported") end if
    factor = tensor.vector(file, factorName, len(baseRope))
    rope = array(len(baseRope))
    for i = 0 to len(rope) - 1
      if factor[i] <= 0 then return error(CPU_ERROR, "invalid Llama rotary frequency factor") end if
      rope[i] = baseRope[i] / factor[i]
    end for
  end if
  return Layer(attentionNorm, query, key, value, attentionOut, feedForwardNorm, gate, up, down, rope)
end function

function _mistralRope(file, width, base)
  prefix = "mistral3.rope.scaling."
  mode = file.scalar(prefix + "type", "none")
  original = positiveInteger(file, prefix + "original_context_length", 1048576, 8192)
  factor = file.scalar(prefix + "factor", 1.0)
  fast = file.scalar(prefix + "yarn_beta_fast", 32.0)
  slow = file.scalar(prefix + "yarn_beta_slow", 1.0)
  logMultiplier = file.scalar(prefix + "yarn_log_multiplier", 0.0)
  temperature = file.scalar("mistral3.attention.temperature_scale", 0.0)
  if (mode != "yarn" and mode != "none") or factor < 1.0 or fast <= slow or slow <= 0.0 or base <= 1.0 or temperature < 0.0 or logMultiplier < 0.0 then
    return error(CPU_ERROR, "invalid Mistral rotary or attention scaling")
  end if
  if mode == "none" then factor = 1.0 end if
  pairs = width div 2
  frequencies = array(pairs)
  low = math.max(0.0, math.floor(pairs * math.ln(original / (fast * 6.283185307179586)) / math.ln(base)))
  high = math.min(width - 1, math.ceil(pairs * math.ln(original / (slow * 6.283185307179586)) / math.ln(base)))
  for i = 0 to pairs - 1
    blend = math.max(0.0, math.min(1.0, (i - low) / math.max(0.001, high - low)))
    frequencies[i] = math.pow(base, -(i * 1.0) / pairs) * ((1.0 - blend) + blend / factor)
  end for
  logarithm = 0.1 * math.ln(factor)
  concentration = (1.0 + logarithm) * (1.0 + logarithm) / (1.0 + logarithm * logMultiplier)
  return MistralRope(frequencies, concentration, original, temperature)
end function

function readModel(file, architecture = "llama")
  vocab = tokenizer.load(file)
  template = file.scalar("tokenizer.chat_template", "")
  key = architecture + "."
  width = positiveInteger(file, key + "embedding_length", 16384, 0)
  headCount = positiveInteger(file, key + "attention.head_count", 256, 0)
  kvHeads = positiveInteger(file, key + "attention.head_count_kv", headCount, headCount)
  if width % headCount != 0 or headCount % kvHeads != 0 then return error(CPU_ERROR, "invalid Llama head grouping") end if
  headWidth = positiveInteger(file, key + "attention.key_length", 512, width div headCount)
  if file.scalar(key + "attention.value_length", headWidth) != headWidth then
    return error(CPU_ERROR, "Llama key and value head widths must match")
  end if
  ffn = positiveInteger(file, key + "feed_forward_length", 131072, 0)
  layerCount = positiveInteger(file, key + "block_count", 256, 0)
  contextLimit = positiveInteger(file, key + "context_length", 1048576, 0)
  rotaryWidth = positiveInteger(file, key + "rope.dimension_count", headWidth, headWidth)
  base = file.scalar(key + "rope.freq_base", 10000.0)
  epsilon = file.scalar(key + "attention.layer_norm_rms_epsilon", 0.00001)
  if rotaryWidth % 2 != 0 or base <= 0 or epsilon <= 0 then return error(CPU_ERROR, "invalid Llama normalization or rotary metadata") end if
  rope = void
  if architecture == "mistral3" then
    if rotaryWidth != headWidth then return error(CPU_ERROR, "Mistral decoder requires full-head rotary embeddings") end if
    rope = _mistralRope(file, rotaryWidth, base)
  else
    rope = array(rotaryWidth div 2)
    for i = 0 to len(rope) - 1
      rope[i] = math.pow(base, -(i * 2.0) / rotaryWidth)
    end for
  end if
  vocabSize = len(vocab.tokens)
  embedding = tensor.load(file, "token_embd.weight", width, vocabSize)
  output = embedding
  if file.tensors.has("output.weight") then output = tensor.load(file, "output.weight", width, vocabSize) end if
  finalNorm = tensor.vector(file, "output_norm.weight", width)
  layers = array(layerCount)
  for i = 0 to layerCount - 1
    layer = _loadLayer(file, i, width, ffn, headWidth * headCount, headWidth * kvHeads, rope)
    layers[i] = layer
  end for
  return LlamaModel(vocab, template, width, headWidth, headCount, kvHeads, contextLimit, epsilon, layers, embedding, finalNorm, output)
end function

function greedy(logits)
  best = 0
  for i = 1 to len(logits) - 1
    if logits[i] > logits[best] then best = i end if
  end for
  return best
end function
