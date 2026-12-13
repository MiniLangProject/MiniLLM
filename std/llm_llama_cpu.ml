// SPDX-License-Identifier: Apache-2.0
package std.llm_llama_cpu

import std.llm_gguf as gguf
import std.llm_tensor as tensor
import std.llm_tokenizer as tokenizer
import std.math as math

const CPU_ERROR = 1793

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

  function upload(compute, gpuLayers)
    start = len(this.layers) - gpuLayers
    if gpuLayers < 0 or start < 0 then start = 0 end if
    for i = start to len(this.layers) - 1
      layer = this.layers[i]
      for each weights in [layer.query, layer.key, layer.value, layer.attentionOut, layer.gate, layer.up, layer.down]
        uploaded = weights.upload(compute, false)
      end for
    end for
    if start == 0 then
      // The output matrix can be tied to the embedding table. The CPU still
      // needs the corresponding row to look up each input token.
      uploaded = this.output.upload(compute, true)
    end if
    return true
  end function

  function newSession(context)
    if typeof(context) != "int" or context < 1 or context > this.contextLimit then
      return error(CPU_ERROR, "invalid Llama context size")
    end if
    states = array(len(this.layers))
    for i = 0 to len(states) - 1
      states[i] = LayerCache(array(context), array(context))
    end for
    return LlamaSession(this, states, context, 0)
  end function
end struct

struct LayerCache
  keys
  values
end struct

struct LlamaSession
  model
  states
  capacity
  position

  function forward(token, wantLogits)
    if this.position >= this.capacity then return error(CPU_ERROR, "Llama context is full") end if
    model = this.model
    hidden = model.embedding.row(token)
    for i = 0 to len(model.layers) - 1
      layer = model.layers[i]
      state = this.states[i]
      normalized = tensor.rmsNorm(hidden, layer.attentionNorm, model.epsilon)
      query = layer.query.multiply(normalized)
      key = layer.key.multiply(normalized)
      value = layer.value.multiply(normalized)
      rotate(query, model.headCount, model.headWidth, layer.rope, this.position, false)
      rotate(key, model.kvHeadCount, model.headWidth, layer.rope, this.position, false)
      state.keys[this.position] = key
      state.values[this.position] = value
      attended = attention(model, query, state, this.position + 1)
      projected = layer.attentionOut.multiply(attended)
      addResidual(hidden, projected)
      feedForward(layer, hidden, model.epsilon)
    end for
    if wantLogits then
      normalized = tensor.rmsNorm(hidden, model.finalNorm, model.epsilon)
      logits = model.output.multiply(normalized)
      this.position = this.position + 1
      return logits
    end if
    this.position = this.position + 1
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
    this.states = []
  end function
end struct

function addResidual(output, value)
  for i = 0 to len(output) - 1
    output[i] = output[i] + value[i]
  end for
end function

function silu(value)
  if value < -80.0 then return 0.0 end if
  return value / (1.0 + math.exp(-value))
end function

function feedForward(layer, hidden, epsilon)
  normalized = tensor.rmsNorm(hidden, layer.feedForwardNorm, epsilon)
  gate = layer.gate.multiply(normalized)
  up = layer.up.multiply(normalized)
  for j = 0 to len(gate) - 1
    gate[j] = silu(gate[j]) * up[j]
  end for
  projected = layer.down.multiply(gate)
  addResidual(hidden, projected)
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

function attention(model, query, state, tokenCount)
  width = model.headWidth
  output = array(model.headCount * width, 0.0)
  scores = array(tokenCount)
  scale = 1.0 / math.sqrt(width)
  groupSize = model.headCount div model.kvHeadCount
  for head = 0 to model.headCount - 1
    qOffset = head * width
    kvOffset = (head div groupSize) * width
    maximum = void
    for token = 0 to tokenCount - 1
      key = state.keys[token]
      score = 0.0
      for i = 0 to width - 1
        score = score + query[qOffset + i] * key[kvOffset + i]
      end for
      score = score * scale
      scores[token] = score
      if maximum is void or score > maximum then maximum = score end if
    end for
    denominator = 0.0
    for token = 0 to tokenCount - 1
      score = math.exp(scores[token] - maximum)
      scores[token] = score
      denominator = denominator + score
    end for
    for token = 0 to tokenCount - 1
      value = state.values[token]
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
    factor = tensor.vector(file, factorName, len(baseRope))
    rope = array(len(baseRope))
    for i = 0 to len(rope) - 1
      if factor[i] <= 0 then return error(CPU_ERROR, "invalid Llama rotary frequency factor") end if
      rope[i] = baseRope[i] / factor[i]
    end for
  end if
  return Layer(attentionNorm, query, key, value, attentionOut, feedForwardNorm, gate, up, down, rope)
end function

function readModel(file)
  vocab = tokenizer.load(file)
  template = file.scalar("tokenizer.chat_template", "")
  width = positiveInteger(file, "llama.embedding_length", 16384, 0)
  headCount = positiveInteger(file, "llama.attention.head_count", 256, 0)
  kvHeads = positiveInteger(file, "llama.attention.head_count_kv", headCount, headCount)
  if width % headCount != 0 or headCount % kvHeads != 0 then return error(CPU_ERROR, "invalid Llama head grouping") end if
  headWidth = positiveInteger(file, "llama.attention.key_length", 512, width div headCount)
  if file.scalar("llama.attention.value_length", headWidth) != headWidth then
    return error(CPU_ERROR, "Llama key and value head widths must match")
  end if
  ffn = positiveInteger(file, "llama.feed_forward_length", 131072, 0)
  layerCount = positiveInteger(file, "llama.block_count", 256, 0)
  contextLimit = positiveInteger(file, "llama.context_length", 1048576, 0)
  rotaryWidth = positiveInteger(file, "llama.rope.dimension_count", headWidth, headWidth)
  base = file.scalar("llama.rope.freq_base", 10000.0)
  epsilon = file.scalar("llama.attention.layer_norm_rms_epsilon", 0.00001)
  if rotaryWidth % 2 != 0 or base <= 0 or epsilon <= 0 then return error(CPU_ERROR, "invalid Llama normalization or rotary metadata") end if
  rope = array(rotaryWidth div 2)
  for i = 0 to len(rope) - 1
    rope[i] = math.pow(base, -(i * 2.0) / rotaryWidth)
  end for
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
