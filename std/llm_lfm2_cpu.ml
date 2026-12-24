// SPDX-License-Identifier: Apache-2.0
// Liquid AI LFM2 decoder: blocks alternate between depthwise causal
// short-convolutions (B*x -> conv -> C*conv -> out_proj, without activation)
// and grouped-query attention with per-head RMS norms on queries and keys.
// The convolution ring buffer makes the decoder recurrent, so the engine
// checkpoints it. Matrix projections can be offloaded to the selected GPU.
package std.llm_lfm2_cpu

import std.array as arrays
import std.llm_tensor as tensor
import std.llm_tokenizer as tokenizer
import std.llm_llama_cpu as cpu
import std.math as math

const LFM2_ERROR = 1798

struct ConvBlock
  convWidth
  inProj
  taps
  outProj
end struct

struct DenseAttention
  query
  key
  value
  queryNorm
  keyNorm
  output
end struct

struct Layer
  recurrent
  attentionNorm
  convolution
  attention
  feedForwardNorm
  gate
  up
  down

  function projections()
    common = [this.gate, this.up, this.down]
    if this.recurrent then
      convolution = this.convolution
      return common + [convolution.inProj, convolution.outProj]
    end if
    attention = this.attention
    return common + [attention.query, attention.key, attention.value, attention.output]
  end function
end struct

struct Lfm2Model
  vocabulary
  template
  width
  headWidth
  headCount
  kvHeadCount
  contextLimit
  epsilon
  rope
  layers
  embedding
  finalNorm
  output

  function upload(compute, gpuLayers, progress = void)
    start = math.max(0, len(this.layers) - gpuLayers)
    if gpuLayers < 0 then start = 0 end if
    total = len(this.layers) - start + 1
    for i = start to len(this.layers) - 1
      for each weights in this.layers[i].projections()
        uploaded = weights.upload(compute, false)
      end for
      if progress is not void then progress.upload(i - start + 1, total) end if
    end for
    if start == 0 then uploaded = this.output.upload(compute, true) end if
    if progress is not void then progress.upload(total, total) end if
    return true
  end function

  function newSession(context)
    if typeof(context) != "int" or context < 1 or context > this.contextLimit then
      return error(LFM2_ERROR, "invalid LFM2 context size")
    end if
    states = array(len(this.layers))
    for i = 0 to len(states) - 1
      layer = this.layers[i]
      if layer.recurrent then
        states[i] = array(layer.convolution.convWidth - 1)
      else
        state = try(cpu.newLayerCache(this, void, context))
        if typeof(state) == "error" then return state end if
        states[i] = state
      end if
    end for
    return Lfm2Session(this, states, context, 0, void)
  end function
end struct

struct Lfm2Session
  model
  states
  capacity
  position
  pool

  function forward(token, wantLogits)
    return this.forwardAt(token, this.position, wantLogits)
  end function

  function forwardAt(input, rotary, wantLogits)
    if this.position >= this.capacity then return error(LFM2_ERROR, "LFM2 context is full") end if
    model = this.model
    hidden = model.embedding.row(input)
    for i = 0 to len(model.layers) - 1
      layer = model.layers[i]
      normalized = tensor.rmsNorm(hidden, layer.attentionNorm, model.epsilon)
      projected = void
      if layer.recurrent then
        projected = layer.convolution.inProj.multiplyWithPool(normalized, this.pool)
        projected = _convStep(layer, this.states[i], this.pool, projected, this.position)
      else
        projected = _attend(model, layer, this.states[i], this.pool, normalized, this.position)
      end if
      cpu.addResidual(hidden, projected)
      cpu.feedForward(layer, hidden, model.epsilon, this.pool)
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
      if layer.recurrent then
        projected = layer.convolution.inProj.multiplyBatch(normalized, this.pool)
        for j = 0 to count - 1
          stepped = _convStep(layer, this.states[i], this.pool, projected[j], this.position + j)
          cpu.addResidual(hidden[j], stepped)
        end for
      else
        queries = layer.attention.query.multiplyBatch(normalized, this.pool)
        keys = layer.attention.key.multiplyBatch(normalized, this.pool)
        values = layer.attention.value.multiplyBatch(normalized, this.pool)
        for j = 0 to count - 1
          position = this.position + j
          _normHeads(queries[j], model.headCount, model.headWidth, layer.attention.queryNorm, model.epsilon)
          _normHeads(keys[j], model.kvHeadCount, model.headWidth, layer.attention.keyNorm, model.epsilon)
          cpu.rotate(queries[j], model.headCount, model.headWidth, model.rope, position, true)
          cpu.rotate(keys[j], model.kvHeadCount, model.headWidth, model.rope, position, true)
          attended = cpu.attend(model, queries[j], keys[j], values[j], this.states[i], position)
          projected = layer.attention.output.multiplyWithPool(attended, this.pool)
          cpu.addResidual(hidden[j], projected)
        end for
      end if
      cpu.feedForwardBatch(layer, hidden, model.epsilon, this.pool)
    end for
    this.position = this.position + count
    return true
  end function

  function reset()
    // The ring buffer only reads rows written since the reset position, so
    // moving the counter back is enough to start from empty convolutions.
    this.position = 0
    return true
  end function

  function canRewind()
    return false
  end function

  function checkpoint()
    copied = array(len(this.states))
    for i = 0 to len(this.states) - 1
      if this.model.layers[i].recurrent then
        history = this.states[i]
        copied[i] = arrays.slice(history, 0, len(history))
      end if
    end for
    return copied
  end function

  function rewind(position, checkpoint)
    for i = 0 to len(this.states) - 1
      if this.model.layers[i].recurrent then
        saved = checkpoint[i]
        this.states[i] = arrays.slice(saved, 0, len(saved))
      end if
    end for
    this.position = position
    return true
  end function

  function close()
    this.states = []
    return true
  end function
end struct

// Depthwise causal convolution over B*x, gated by C and projected back.
// Qwen3.5 applies a SiLU inside the convolution; LFM2 must not.
function _convStep(layer, history, pool, projected, position)
  block = layer.convolution
  width = len(projected) div 3
  input = array(width)
  for i = 0 to width - 1
    input[i] = projected[i] * projected[2 * width + i]
  end for
  lag = block.convWidth - 1
  result = array(width)
  for i = 0 to width - 1
    offset = i * block.convWidth
    sum = input[i] * block.taps[offset + lag]
    for tap = 0 to lag - 1
      time = position - lag + tap
      if time >= 0 then sum = sum + history[time % lag][i] * block.taps[offset + tap] end if
    end for
    result[i] = sum
  end for
  history[position % lag] = input
  gated = array(width)
  for i = 0 to width - 1
    gated[i] = projected[width + i] * result[i]
  end for
  return block.outProj.multiplyWithPool(gated, pool)
end function

function _attend(model, layer, state, pool, normalized, position)
  attention = layer.attention
  query = attention.query.multiplyWithPool(normalized, pool)
  key = attention.key.multiplyWithPool(normalized, pool)
  value = attention.value.multiplyWithPool(normalized, pool)
  _normHeads(query, model.headCount, model.headWidth, attention.queryNorm, model.epsilon)
  _normHeads(key, model.kvHeadCount, model.headWidth, attention.keyNorm, model.epsilon)
  cpu.rotate(query, model.headCount, model.headWidth, model.rope, position, true)
  cpu.rotate(key, model.kvHeadCount, model.headWidth, model.rope, position, true)
  attended = cpu.attend(model, query, key, value, state, position)
  return attention.output.multiplyWithPool(attended, pool)
end function

function _normHeads(data, heads, width, weight, epsilon)
  for head = 0 to heads - 1
    offset = head * width
    row = arrays.slice(data, offset, width)
    normalized = tensor.rmsNorm(row, weight, epsilon)
    for i = 0 to width - 1
      data[offset + i] = normalized[i]
    end for
  end for
end function

function _convTaps(file, prefix, convWidth, channels)
  convolution = tensor.load(file, prefix + "shortconv.conv.weight", convWidth, channels)
  taps = array(convWidth * channels)
  for i = 0 to channels - 1
    row = convolution.row(i)
    for j = 0 to convWidth - 1
      taps[i * convWidth + j] = row[j]
    end for
  end for
  return taps
end function

function readModel(file)
  vocab = tokenizer.load(file)
  template = file.scalar("tokenizer.chat_template", "")
  width = cpu.positiveInteger(file, "lfm2.embedding_length", 16384, 0)
  heads = cpu.positiveInteger(file, "lfm2.attention.head_count", 256, 0)
  blocks = cpu.positiveInteger(file, "lfm2.block_count", 256, 0)
  ffn = cpu.positiveInteger(file, "lfm2.feed_forward_length", 131072, 0)
  context = cpu.positiveInteger(file, "lfm2.context_length", 1048576, 0)
  convWidth = cpu.positiveInteger(file, "lfm2.shortconv.l_cache", 32, 0)
  epsilon = file.scalar("lfm2.attention.layer_norm_rms_epsilon", 0.000001)
  base = file.scalar("lfm2.rope.freq_base", 1000000.0)
  if not file.metadata.has("lfm2.attention.head_count_kv") then
    return error(LFM2_ERROR, "LFM2 lacks per-layer key/value head metadata")
  end if
  kvHeads = file.values("lfm2.attention.head_count_kv")
  if len(kvHeads) != blocks or convWidth < 2 or base <= 0 or epsilon <= 0 then
    return error(LFM2_ERROR, "invalid LFM2 metadata")
  end if
  headWidth = width div heads
  if headWidth * heads != width or headWidth % 2 != 0 then
    return error(LFM2_ERROR, "unsupported LFM2 head shape")
  end if
  rope = array(headWidth div 2)
  for i = 0 to len(rope) - 1
    rope[i] = math.pow(base, -(i * 2.0) / headWidth)
  end for
  layers = array(blocks)
  kvCount = -1
  for i = 0 to blocks - 1
    prefix = "blk." + str(i) + "."
    attentionNorm = tensor.vector(file, prefix + "attn_norm.weight", width)
    feedForwardNorm = tensor.vector(file, prefix + "ffn_norm.weight", width)
    gate = tensor.load(file, prefix + "ffn_gate.weight", width, ffn)
    up = tensor.load(file, prefix + "ffn_up.weight", width, ffn)
    down = tensor.load(file, prefix + "ffn_down.weight", ffn, width)
    if kvHeads[i] == 0 then
      convolution = ConvBlock(convWidth, tensor.load(file, prefix + "shortconv.in_proj.weight", width, 3 * width), _convTaps(file, prefix, convWidth, width), tensor.load(file, prefix + "shortconv.out_proj.weight", width, width))
      layers[i] = Layer(true, attentionNorm, convolution, void, feedForwardNorm, gate, up, down)
    else
      if kvCount < 0 then kvCount = kvHeads[i] end if
      if kvHeads[i] != kvCount or heads % kvHeads[i] != 0 then
        return error(LFM2_ERROR, "mixed LFM2 key/value head counts are unsupported")
      end if
      attention = DenseAttention(tensor.load(file, prefix + "attn_q.weight", width, headWidth * heads), tensor.load(file, prefix + "attn_k.weight", width, headWidth * kvHeads[i]), tensor.load(file, prefix + "attn_v.weight", width, headWidth * kvHeads[i]), tensor.vector(file, prefix + "attn_q_norm.weight", headWidth), tensor.vector(file, prefix + "attn_k_norm.weight", headWidth), tensor.load(file, prefix + "attn_output.weight", headWidth * heads, width))
      layers[i] = Layer(false, attentionNorm, void, attention, feedForwardNorm, gate, up, down)
    end if
  end for
  if kvCount < 1 then return error(LFM2_ERROR, "LFM2 has no attention layers") end if
  vocabSize = len(vocab.tokens)
  embedding = tensor.load(file, "token_embd.weight", width, vocabSize)
  output = embedding
  if file.tensors.has("output.weight") then output = tensor.load(file, "output.weight", width, vocabSize) end if
  finalNorm = tensor.vector(file, "token_embd_norm.weight", width)
  return Lfm2Model(vocab, template, width, headWidth, heads, kvCount, context, epsilon, rope, layers, embedding, finalNorm, output)
end function
