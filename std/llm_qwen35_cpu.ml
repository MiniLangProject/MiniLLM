// SPDX-License-Identifier: Apache-2.0
package std.llm_qwen35_cpu

import std.array as arrays
import std.llm_gguf as gguf
import std.llm_tensor as tensor
import std.llm_tokenizer as tokenizer
import std.llm_llama_cpu as cpu
import std.math as math

const QWEN_ERROR = 1794

struct DenseAttention
  gated
  queryGate
  key
  value
  queryNorm
  keyNorm
  output
end struct

struct DeltaAttention
  convWidth
  keyHeads
  valueHeads
  headWidth
  qkv
  gate
  alpha
  beta
  dt
  decay
  convolution
  norm
  output
  compute
  fusedBA
  tiled
end struct

struct Layer
  linear
  attentionNorm
  attention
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
  sharedGateVector

  function projections()
    common = []
    if this.router is void then
      common = common + [this.gate, this.up, this.down]
    else
      common = common + [this.router, this.expertGate, this.expertUp, this.expertDown]
    end if
    if this.sharedGate is not void then common = common + [this.sharedGate, this.sharedUp, this.sharedDown] end if
    common = common + [this.attention.output]
    attention = this.attention
    if this.linear then
      common = common + [attention.qkv]
      if attention.gate is not void then common = common + [attention.gate] end if
      if attention.alpha is not void then common = common + [attention.alpha] end if
      if attention.beta is not void then common = common + [attention.beta] end if
      if attention.fusedBA is not void then common = common + [attention.fusedBA] end if
      return common
    end if
    return common + [attention.queryGate, attention.key, attention.value]
  end function
end struct

struct DeltaCache
  history
  weights
  accelerator
end struct

struct DeltaCheckpoint
  history
  recurrent
end struct

struct QwenModel
  audioDecoder
  recurrent
  vocabulary
  template
  width
  headWidth
  headCount
  kvHeadCount
  contextLimit
  epsilon
  rope
  ropeSections
  layers
  embedding
  finalNorm
  output
  moe
  expertCount
  activeExperts
  expertFfn

  function upload(compute, gpuLayers, progress = void)
    if this.moe then
      for each layer in this.layers
        if layer.expertGate is void then continue end if
        if layer.expertGate.source is void then return true end if
        uploaded = layer.expertGate.upload(compute, false)
        uploaded = layer.expertUp.upload(compute, false)
        uploaded = layer.expertDown.upload(compute, false)
      end for
    end if
    start = len(this.layers) - gpuLayers
    if gpuLayers < 0 or start < 0 then start = 0 end if
    total = len(this.layers) - start + 1
    if progress is not void then progress.upload(0, total) end if
    for i = start to len(this.layers) - 1
      layer = this.layers[i]
      if layer.linear then
        attention = layer.attention
        attention.compute = compute
      end if
      for each weights in layer.projections()
        uploaded = weights.upload(compute, false)
      end for
      if progress is not void then progress.upload(i - start + 1, total) end if
    end for
    if start == 0 then
      uploaded = this.output.upload(compute, true)
    end if
    if progress is not void then progress.upload(total, total) end if
    return true
  end function

  function newSession(context)
    if typeof(context) != "int" or context < 1 or context > this.contextLimit then
      return error(QWEN_ERROR, "invalid Qwen context size")
    end if
    states = array(len(this.layers))
    for i = 0 to len(states) - 1
      layer = this.layers[i]
      if layer.linear then
        delta = layer.attention
        accelerator = void
        weights = void
        if delta.compute is not void then
          accelerator = try(delta.compute.prepareDelta(delta.headWidth, delta.valueHeads))
          if typeof(accelerator) == "error" then
            _closeState(states)
            return accelerator
          end if
        end if
        if accelerator is void then
          weights = array(delta.valueHeads * delta.headWidth * delta.headWidth, 0.0)
        end if
        states[i] = DeltaCache(array(delta.convWidth - 1), weights, accelerator)
      else
        state = try(cpu.newLayerCache(this, layer.attention.queryGate.accelerator, context))
        if typeof(state) == "error" then
          _closeState(states)
          return state
        end if
        states[i] = state
      end if
    end for
    return QwenSession(this, states, context, 0, void)
  end function
end struct

struct QwenSession
  model
  states
  capacity
  position
  pool

  function forward(token, wantLogits)
    return this.forwardAt(token, this.position, wantLogits)
  end function

  function forwardAt(input, rotary, wantLogits)
    if this.position >= this.capacity then return error(QWEN_ERROR, "Qwen context is full") end if
    model = this.model
    hidden = void
    if typeof(input) == "array" then
      if len(input) != model.width then return error(QWEN_ERROR, "invalid image embedding width") end if
      hidden = arrays.slice(input, 0, len(input))
    else
      hidden = model.embedding.row(input)
    end if
    for i = 0 to len(model.layers) - 1
      layer = model.layers[i]
      input = tensor.rmsNorm(hidden, layer.attentionNorm, model.epsilon)
      attention = layer.attention
      attended = void
      if layer.linear then
        mixed = attention.qkv.multiplyWithPool(input, this.pool)
        gate = void
        if attention.gate is void then
          qkvz = _splitLegacyQkvz(attention, mixed)
          mixed = qkvz[0]
          gate = qkvz[1]
        else gate = attention.gate.multiplyWithPool(input, this.pool) end if
        alpha = void
        beta = void
        if attention.fusedBA is void then
          alpha = attention.alpha.multiplyWithPool(input, this.pool)
          beta = attention.beta.multiplyWithPool(input, this.pool)
        else
          parts = _scatterBA(attention, attention.fusedBA.multiplyWithPool(input, this.pool))
          alpha = parts[0]
          beta = parts[1]
        end if
        attended = _delta(attention, this.states[i], mixed, gate, alpha, beta, this.position, model.epsilon)
      else
        queryGate = attention.queryGate.multiplyWithPool(input, this.pool)
        key = attention.key.multiplyWithPool(input, this.pool)
        value = attention.value.multiplyWithPool(input, this.pool)
        attended = _dense(model, attention, this.states[i], queryGate, key, value, this.position, rotary)
      end if
      projected = attention.output.multiplyWithPool(attended, this.pool)
      cpu.addResidual(hidden, projected)
      if layer.router is void then
        cpu.feedForward(layer, hidden, model.epsilon, this.pool)
      else
        _moeForward(layer, model, hidden, model.epsilon, this.pool)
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
      attention = layer.attention
      normalized = cpu.normBatch(hidden, layer.attentionNorm, model.epsilon)
      attended = array(count)
      if layer.linear then
        mixed = attention.qkv.multiplyBatch(normalized, this.pool)
        gates = void
        if attention.gate is void then
          gates = array(count)
          for j = 0 to count - 1
            qkvz = _splitLegacyQkvz(attention, mixed[j])
            mixed[j] = qkvz[0]
            gates[j] = qkvz[1]
          end for
        else gates = attention.gate.multiplyBatch(normalized, this.pool) end if
        alphas = void
        betas = void
        if attention.fusedBA is void then
          alphas = attention.alpha.multiplyBatch(normalized, this.pool)
          betas = attention.beta.multiplyBatch(normalized, this.pool)
        else
          bas = attention.fusedBA.multiplyBatch(normalized, this.pool)
          alphas = array(count)
          betas = array(count)
          for j = 0 to count - 1
            parts = _scatterBA(attention, bas[j])
            alphas[j] = parts[0]
            betas[j] = parts[1]
          end for
        end if
        for j = 0 to count - 1
          if cpu.prefillInterrupted(deadline) then return false end if
          attended[j] = _delta(attention, this.states[i], mixed[j], gates[j], alphas[j], betas[j], this.position + j, model.epsilon)
        end for
      else
        queries = attention.queryGate.multiplyBatch(normalized, this.pool)
        keys = attention.key.multiplyBatch(normalized, this.pool)
        values = attention.value.multiplyBatch(normalized, this.pool)
        for j = 0 to count - 1
          position = this.position + j
          attended[j] = _dense(model, attention, this.states[i], queries[j], keys[j], values[j], position, position)
        end for
      end if
      projected = attention.output.multiplyBatch(attended, this.pool)
      for j = 0 to count - 1
        cpu.addResidual(hidden[j], projected[j])
      end for
      if layer.router is void then
        cpu.feedForwardBatch(layer, hidden, model.epsilon, this.pool)
      else
        _moeForwardBatch(layer, model, hidden, model.epsilon, this.pool)
      end if
    end for
    this.position = this.position + count
    return true
  end function

  function reset()
    // At position zero the causal convolution and recurrent matrix start empty.
    this.position = 0
    return true
  end function

  function canRewind()
    return not this.model.recurrent
  end function

  function checkpoint()
    copied = array(len(this.states))
    for i = 0 to len(this.states) - 1
      if this.model.layers[i].linear then
        state = this.states[i]
        if state.accelerator is void then return end if
        history = arrays.slice(state.history, 0, len(state.history))
        copied[i] = DeltaCheckpoint(history, state.accelerator.snapshot())
      end if
    end for
    return copied
  end function

  function rewind(position, checkpoint)
    if not this.canRewind() then
      for i = 0 to len(this.states) - 1
        if this.model.layers[i].linear then
          state = this.states[i]
          saved = checkpoint[i]
          restored = state.accelerator.restore(saved.recurrent)
          state.history = arrays.slice(saved.history, 0, len(saved.history))
        end if
      end for
    end if
    this.position = position
    return true
  end function

  function close()
    _closeState(this.states)
    this.states = []
  end function
end struct

function _closeState(states)
  for each state in states
    if state is not void and state.accelerator is not void then state.accelerator.close() end if
  end for
end function

function _sigmoid(value)
  if value < -80.0 then return 0.0 end if
  return 1.0 / (1.0 + math.exp(-value))
end function

function _softplus(value)
  if value > 20.0 then return value end if
  return math.ln1p(math.exp(value))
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

function _rope2d(values, heads, width, frequencies, sections, coordinates)
  half = len(frequencies)
  for i = 0 to half - 1
    axis = i % 3
    coordinate = 0
    if i < 3 * sections[axis] then coordinate = coordinates[axis] end if
    angle = coordinate * frequencies[i]
    c = math.cos(angle)
    s = math.sin(angle)
    for head = 0 to heads - 1
      start = head * width + i
      a = values[start]
      b = values[start + half]
      values[start] = a * c - b * s
      values[start + half] = a * s + b * c
    end for
  end for
end function

function _dense(model, layer, cache, queryGate, key, value, position, rotary)
  width = model.headWidth
  query = queryGate
  gate = void
  if layer.gated then
    query = array(width * model.headCount)
    gate = array(len(query))
    for head = 0 to model.headCount - 1
      for i = 0 to width - 1
        query[head * width + i] = queryGate[head * width * 2 + i]
        gate[head * width + i] = queryGate[head * width * 2 + width + i]
      end for
    end for
  end if
  _normHeads(query, model.headCount, width, layer.queryNorm, model.epsilon)
  _normHeads(key, model.kvHeadCount, width, layer.keyNorm, model.epsilon)
  if typeof(rotary) == "array" then
    _rope2d(query, model.headCount, width, model.rope, model.ropeSections, rotary)
    _rope2d(key, model.kvHeadCount, width, model.rope, model.ropeSections, rotary)
  else
    cpu.rotate(query, model.headCount, width, model.rope, rotary, true)
    cpu.rotate(key, model.kvHeadCount, width, model.rope, rotary, true)
  end if
  attended = cpu.attend(model, query, key, value, cache, position)
  if layer.gated then
    for i = 0 to len(attended) - 1
      attended[i] = attended[i] * _sigmoid(gate[i])
    end for
  end if
  return attended
end function

function _convolve(layer, cache, mixed, position)
  channels = len(mixed)
  result = array(channels)
  lag = layer.convWidth - 1
  stored = cache.history
  kernel = layer.convolution
  for i = 0 to channels - 1
    offset = i * layer.convWidth
    sum = mixed[i] * kernel[offset + lag]
    for tap = 0 to lag - 1
      time = position - lag + tap
      if time >= 0 then sum = sum + stored[time % lag][i] * kernel[offset + tap] end if
    end for
    result[i] = cpu.silu(sum)
  end for
  stored[position % lag] = mixed
  return result
end function

function _l2(data, offset, width, epsilon)
  squares = 0.0
  for i = 0 to width - 1
    squares = squares + data[offset + i] * data[offset + i]
  end for
  scale = 1.0 / math.sqrt(squares + epsilon)
  for i = 0 to width - 1
    data[offset + i] = data[offset + i] * scale
  end for
end function

function _delta(layer, cache, mixed, gate, alpha, beta, position, epsilon)
  data = _convolve(layer, cache, mixed, position)
  width = layer.headWidth
  keySize = layer.keyHeads * width
  for head = 0 to layer.keyHeads - 1
    _l2(data, head * width, width, epsilon)
    _l2(data, keySize + head * width, width, epsilon)
  end for
  attended = void
  if cache.accelerator is not void then
    attended = _gpuDelta(layer, cache.accelerator, data, alpha, beta, position)
  else
    attended = _cpuDelta(layer, cache.weights, data, alpha, beta, position)
  end if
  _normHeads(attended, layer.valueHeads, width, layer.norm, epsilon)
  for i = 0 to len(attended) - 1
    attended[i] = attended[i] * cpu.silu(gate[i])
  end for
  return attended
end function

function _cpuDelta(layer, weights, data, alpha, beta, position)
  width = layer.headWidth
  keySize = layer.keyHeads * width
  ratio = layer.valueHeads div layer.keyHeads
  attended = array(layer.valueHeads * width)
  scale = 1.0 / math.sqrt(width)
  for head = 0 to layer.valueHeads - 1
    paired = head
    if layer.tiled then paired = head % layer.keyHeads else paired = head div ratio end if
    qOffset = paired * width
    kOffset = qOffset + keySize
    vOffset = head * width
    decay = math.exp(layer.decay[head] * _softplus(alpha[head] + layer.dt[head]))
    rate = _sigmoid(beta[head])
    for channel = 0 to width - 1
      row = (vOffset + channel) * width
      predicted = 0.0
      if position != 0 then
        for i = 0 to width - 1
          weights[row + i] = decay * weights[row + i]
          predicted = predicted + data[kOffset + i] * weights[row + i]
        end for
      end if
      residual = rate * (data[keySize * 2 + vOffset + channel] - predicted)
      response = 0.0
      for i = 0 to width - 1
        updated = residual * data[kOffset + i]
        if position != 0 then updated = updated + weights[row + i] end if
        weights[row + i] = updated
        response = response + updated * data[qOffset + i]
      end for
      attended[vOffset + channel] = response * scale
    end for
  end for
  return attended
end function

function _gpuDelta(layer, accelerator, data, alpha, beta, position)
  width = layer.headWidth
  valueSize = width * layer.valueHeads
  keySize = width * layer.keyHeads
  ratio = layer.valueHeads div layer.keyHeads
  input = array(valueSize * 3 + layer.valueHeads * 2)
  for head = 0 to layer.valueHeads - 1
    paired = head
    if layer.tiled then paired = head % layer.keyHeads else paired = head div ratio end if
    source = paired * width
    target = head * width
    for i = 0 to width - 1
      input[target + i] = data[source + i]
      input[valueSize + target + i] = data[keySize + source + i]
      input[valueSize * 2 + target + i] = data[keySize * 2 + target + i]
    end for
    decay = 0.0
    if position != 0 then decay = math.exp(layer.decay[head] * _softplus(alpha[head] + layer.dt[head])) end if
    input[3 * valueSize + head] = decay
    input[3 * valueSize + layer.valueHeads + head] = _sigmoid(beta[head])
  end for
  bytesIn = tensor.packFloat32(input)
  result = accelerator.multiplyBytes(bytesIn)
  attended = tensor.unpackFloat32(result)
  scale = 1.0 / math.sqrt(width)
  for i = 0 to len(attended) - 1
    attended[i] = attended[i] * scale
  end for
  return attended
end function

function _convTaps(file, prefix, convWidth, channels)
  convolution = tensor.load(file, prefix + "ssm_conv1d.weight", convWidth, channels)
  taps = array(convWidth * channels)
  for i = 0 to channels - 1
    row = convolution.row(i)
    for j = 0 to convWidth - 1
      taps[i * convWidth + j] = row[j]
    end for
  end for
  return taps
end function

// Qwen3.8 keeps separate per-head alpha/beta projections and tiles the value
// heads across key heads; Qwen3-Next stores one interleaved ssm_ba projection
// with value heads grouped by key head, as published by the model author.
function _scatterBA(attention, ba)
  ratio = attention.valueHeads div attention.keyHeads
  alpha = array(attention.valueHeads)
  beta = array(attention.valueHeads)
  for head = 0 to attention.valueHeads - 1
    column = (head div ratio) * 2 * ratio + (head - (head div ratio) * ratio)
    beta[head] = ba[column]
    alpha[head] = ba[column + ratio]
  end for
  return [alpha, beta]
end function

// Legacy Qwen3-Next GGUF files store one [Q, K, V, Z] group per key head.
// The convolution consumes contiguous Q, K and V ranges and does not use Z.
function _splitLegacyQkvz(attention, packed)
  width = attention.headWidth
  keySize = attention.keyHeads * width
  valueSize = attention.valueHeads * width
  groupValueSize = valueSize div attention.keyHeads
  mixed = array(2 * keySize + valueSize)
  gate = array(valueSize)
  for group = 0 to attention.keyHeads - 1
    at = group * 2 * (width + groupValueSize)
    keyOffset = group * width
    valueOffset = group * groupValueSize
    for i = 0 to width - 1
      mixed[keyOffset + i] = packed[at + i]
      mixed[keySize + keyOffset + i] = packed[at + width + i]
    end for
    for i = 0 to groupValueSize - 1
      mixed[2 * keySize + valueOffset + i] = packed[at + 2 * width + i]
      gate[valueOffset + i] = packed[at + 2 * width + groupValueSize + i]
    end for
  end for
  return [mixed, gate]
end function

function _loadDelta(file, prefix, width, dimensions)
  convWidth = dimensions[0]
  keyHeads = dimensions[1]
  valueHeads = dimensions[2]
  stateWidth = dimensions[3]
  valueWidth = stateWidth * valueHeads
  channels = stateWidth * keyHeads * 2 + valueWidth
  taps = _convTaps(file, prefix, convWidth, channels)
  qkv = tensor.load(file, prefix + "attn_qkv.weight", width, channels)
  gate = tensor.load(file, prefix + "attn_gate.weight", width, valueWidth)
  alpha = tensor.load(file, prefix + "ssm_alpha.weight", width, valueHeads)
  beta = tensor.load(file, prefix + "ssm_beta.weight", width, valueHeads)
  dt = tensor.vector(file, prefix + "ssm_dt.bias", valueHeads)
  decay = tensor.vector(file, prefix + "ssm_a", valueHeads)
  norm = tensor.vector(file, prefix + "ssm_norm.weight", stateWidth)
  deltaOutput = tensor.load(file, prefix + "ssm_out.weight", valueWidth, width)
  return DeltaAttention(convWidth, keyHeads, valueHeads, stateWidth, qkv, gate, alpha, beta, dt, decay, taps, norm, deltaOutput, void, void, true)
end function

function _loadDeltaNext(file, prefix, width, dimensions)
  convWidth = dimensions[0]
  keyHeads = dimensions[1]
  valueHeads = dimensions[2]
  stateWidth = dimensions[3]
  valueWidth = stateWidth * valueHeads
  channels = stateWidth * keyHeads * 2 + valueWidth
  taps = _convTaps(file, prefix, convWidth, channels)
  qkv = void
  gate = void
  if file.tensors.has(prefix + "attn_qkv.weight") then
    qkv = tensor.load(file, prefix + "attn_qkv.weight", width, channels)
    gate = tensor.load(file, prefix + "attn_gate.weight", width, valueWidth)
  else qkv = tensor.load(file, prefix + "ssm_in.weight", width, channels + valueWidth) end if
  fusedBA = tensor.load(file, prefix + "ssm_ba.weight", width, valueHeads * 2)
  dt = tensor.vector(file, prefix + "ssm_dt.bias", valueHeads)
  decay = tensor.vector(file, prefix + "ssm_a", valueHeads)
  norm = tensor.vector(file, prefix + "ssm_norm.weight", stateWidth)
  deltaOutput = tensor.load(file, prefix + "ssm_out.weight", valueWidth, width)
  return DeltaAttention(convWidth, keyHeads, valueHeads, stateWidth, qkv, gate, void, void, dt, decay, taps, norm, deltaOutput, void, fusedBA, false)
end function

function _loadDense(file, prefix, width, headWidth, heads, kvHeads, gated)
  queryWidth = headWidth * heads
  if gated then queryWidth = queryWidth * 2 end if
  query = tensor.load(file, prefix + "attn_q.weight", width, queryWidth)
  key = tensor.load(file, prefix + "attn_k.weight", width, headWidth * kvHeads)
  value = tensor.load(file, prefix + "attn_v.weight", width, headWidth * kvHeads)
  queryNorm = tensor.vector(file, prefix + "attn_q_norm.weight", headWidth)
  keyNorm = tensor.vector(file, prefix + "attn_k_norm.weight", headWidth)
  denseOutput = tensor.load(file, prefix + "attn_output.weight", headWidth * heads, width)
  return DenseAttention(gated, query, key, value, queryNorm, keyNorm, denseOutput)
end function

// Mixture-of-experts feed-forward: top-k router scores, weighted expert
// SwiGLU projections and an optional always-on shared expert. The routing
// mirrors the gpt-oss decoder: softmax weights over the selected experts.
function _moeExpert(layer, model, normalized, hidden, pool)
  scores = layer.router.multiply(normalized)
  picked = array(model.activeExperts)
  weights = array(model.activeExperts)
  maximum = scores[cpu.greedy(scores)]
  total = 0.0
  for j = 0 to model.activeExperts - 1
    id = cpu.greedy(scores)
    picked[j] = id
    weights[j] = math.exp(scores[id] - maximum)
    total += weights[j]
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
    probability = weights[j] / total
    for i = 0 to model.width - 1
      hidden[i] = hidden[i] + probability * result[i]
    end for
  end for
  if layer.sharedGate is not void then
    gated = layer.sharedGate.multiplyWithPool(normalized, pool)
    up = layer.sharedUp.multiplyWithPool(normalized, pool)
    for i = 0 to len(gated) - 1
      gated[i] = cpu.silu(gated[i]) * up[i]
    end for
    result = layer.sharedDown.multiplyWithPool(gated, pool)
    scale = 1.0
    if layer.sharedGateVector is not void then
      score = 0.0
      for i = 0 to len(layer.sharedGateVector) - 1
        score = score + layer.sharedGateVector[i] * normalized[i]
      end for
      scale = _sigmoid(score)
    end if
    for i = 0 to model.width - 1
      hidden[i] = hidden[i] + scale * result[i]
    end for
  end if
end function

function _moeForward(layer, model, hidden, epsilon, pool)
  normalized = tensor.rmsNorm(hidden, layer.feedForwardNorm, epsilon)
  _moeExpert(layer, model, normalized, hidden, pool)
end function

function _moeForwardBatch(layer, model, hidden, epsilon, pool)
  normalized = cpu.normBatch(hidden, layer.feedForwardNorm, epsilon)
  for j = 0 to len(hidden) - 1
    _moeExpert(layer, model, normalized[j], hidden[j], pool)
  end for
end function

function readModel(file, architecture = "qwen35")
  file.pageExperts = architecture == "qwen3next"
  key = architecture + "."
  vocab = tokenizer.load(file)
  template = file.scalar("tokenizer.chat_template", "")
  width = cpu.positiveInteger(file, key + "embedding_length", 16384, 0)
  heads = cpu.positiveInteger(file, key + "attention.head_count", 256, 0)
  kvHeads = cpu.positiveInteger(file, key + "attention.head_count_kv", heads, 0)
  headWidth = cpu.positiveInteger(file, key + "attention.key_length", 512, 0)
  if heads % kvHeads != 0 or file.scalar(key + "attention.value_length", headWidth) != headWidth then
    return error(QWEN_ERROR, "unsupported Qwen attention head shape")
  end if
  ffn = cpu.positiveInteger(file, key + "feed_forward_length", 131072, 0)
  blocks = cpu.positiveInteger(file, key + "block_count", 256, 0)
  draftLayers = file.scalar(key + "nextn_predict_layers", 0)
  if typeof(draftLayers) != "int" or draftLayers < 0 or draftLayers >= blocks then
    return error(QWEN_ERROR, "invalid Qwen draft layer count")
  end if
  interval = cpu.positiveInteger(file, key + "full_attention_interval", blocks, 4)
  context = cpu.positiveInteger(file, key + "context_length", 1048576, 0)
  rotaryWidth = cpu.positiveInteger(file, key + "rope.dimension_count", headWidth, 0)
  base = file.scalar(key + "rope.freq_base", 10000000.0)
  epsilon = file.scalar(key + "attention.layer_norm_rms_epsilon", 0.000001)
  if rotaryWidth % 2 != 0 or base <= 0 or epsilon <= 0 then return error(QWEN_ERROR, "invalid Qwen rotary or normalization metadata") end if
  rope = array(rotaryWidth div 2)
  for i = 0 to len(rope) - 1
    rope[i] = math.pow(base, -(i * 2.0) / rotaryWidth)
  end for
  sections = []
  if file.metadata.has(key + "rope.dimension_sections") then
    sections = file.values(key + "rope.dimension_sections")
  end if
  convWidth = cpu.positiveInteger(file, key + "ssm.conv_kernel", 32, 0)
  keyHeads = cpu.positiveInteger(file, key + "ssm.group_count", 128, 0)
  valueHeads = cpu.positiveInteger(file, key + "ssm.time_step_rank", 128, 0)
  stateWidth = cpu.positiveInteger(file, key + "ssm.state_size", 256, 0)
  inner = cpu.positiveInteger(file, key + "ssm.inner_size", 32768, 0)
  if convWidth < 2 or valueHeads % keyHeads != 0 or inner != stateWidth * valueHeads then
    return error(QWEN_ERROR, "unsupported Qwen recurrent head shape")
  end if
  dimensions = [convWidth, keyHeads, valueHeads, stateWidth]
  embedding = tensor.load(file, "token_embd.weight", width, len(vocab.tokens))
  output = embedding
  if file.tensors.has("output.weight") then output = tensor.load(file, "output.weight", width, len(vocab.tokens)) end if
  finalNorm = tensor.vector(file, "output_norm.weight", width)
  layers = array(blocks - draftLayers)
  hasExperts = file.metadata.has(key + "expert_count")
  expertCount = 0
  activeExperts = 0
  expertFfn = 0
  if hasExperts then
    expertCount = cpu.positiveInteger(file, key + "expert_count", 4096, 0)
    activeExperts = cpu.positiveInteger(file, key + "expert_used_count", expertCount, expertCount)
    expertFfn = cpu.positiveInteger(file, key + "expert_feed_forward_length", ffn, 0)
    if expertCount < 2 or activeExperts < 1 or activeExperts > expertCount or expertFfn < 1 then
      return error(QWEN_ERROR, "unsupported Qwen MoE expert metadata")
    end if
  end if
  for i = 0 to len(layers) - 1
    prefix = "blk." + str(i) + "."
    linear = (i + 1) % interval != 0
    implementation = void
    if linear then
      if file.tensors.has(prefix + "ssm_alpha.weight") then
        implementation = _loadDelta(file, prefix, width, dimensions)
      else
        implementation = _loadDeltaNext(file, prefix, width, dimensions)
      end if
    else
      implementation = _loadDense(file, prefix, width, headWidth, heads, kvHeads, true)
    end if
    norm = tensor.vector(file, prefix + "attn_norm.weight", width)
    ffnNorm = tensor.vector(file, prefix + "post_attention_norm.weight", width)
    if hasExperts then
      router = tensor.load(file, prefix + "ffn_gate_inp.weight", width, expertCount)
      expertGate = tensor.experts(file, prefix + "ffn_gate_exps.weight", width, expertFfn, expertCount)
      expertUp = tensor.experts(file, prefix + "ffn_up_exps.weight", width, expertFfn, expertCount)
      expertDown = tensor.experts(file, prefix + "ffn_down_exps.weight", expertFfn, width, expertCount)
      sharedGate = void
      sharedUp = void
      sharedDown = void
      sharedGateVector = void
      if file.tensors.has(prefix + "ffn_gate_shexp.weight") then
        sharedGate = tensor.load(file, prefix + "ffn_gate_shexp.weight", width, expertFfn)
        sharedUp = tensor.load(file, prefix + "ffn_up_shexp.weight", width, expertFfn)
        sharedDown = tensor.load(file, prefix + "ffn_down_shexp.weight", expertFfn, width)
        sharedGateVector = tensor.vector(file, prefix + "ffn_gate_inp_shexp.weight", width)
      end if
      layers[i] = Layer(linear, norm, implementation, ffnNorm, void, void, void, router, expertGate, expertUp, expertDown, sharedGate, sharedUp, sharedDown, sharedGateVector)
    else
      gate = tensor.load(file, prefix + "ffn_gate.weight", width, ffn)
      up = tensor.load(file, prefix + "ffn_up.weight", width, ffn)
      down = tensor.load(file, prefix + "ffn_down.weight", ffn, width)
      layers[i] = Layer(linear, norm, implementation, ffnNorm, gate, up, down, void, void, void, void, void, void, void, void)
    end if
  end for
  return QwenModel(false, true, vocab, template, width, headWidth, heads, kvHeads, context, epsilon, rope, sections, layers, embedding, finalNorm, output, hasExperts, expertCount, activeExperts, expertFfn)
end function

function readDenseModel(file, architecture, audioDecoder)
  file.pageExperts = architecture == "qwen3vlmoe"
  if audioDecoder and file.scalar("qwen3vl.n_deepstack_layers", 0) != 0 then return error(QWEN_ERROR, "unsupported Qwen ASR decoder architecture") end if
  key = architecture + "."
  vocab = tokenizer.load(file)
  template = file.scalar("tokenizer.chat_template", "")
  width = cpu.positiveInteger(file, key + "embedding_length", 16384, 0)
  heads = cpu.positiveInteger(file, key + "attention.head_count", 256, 0)
  kvHeads = cpu.positiveInteger(file, key + "attention.head_count_kv", heads, 0)
  headWidth = cpu.positiveInteger(file, key + "attention.key_length", 512, width div heads)
  if heads % kvHeads != 0 or file.scalar(key + "attention.value_length", headWidth) != headWidth then
    return error(QWEN_ERROR, "unsupported Qwen attention head shape")
  end if
  ffn = cpu.positiveInteger(file, key + "feed_forward_length", 131072, 0)
  blocks = cpu.positiveInteger(file, key + "block_count", 256, 0)
  context = cpu.positiveInteger(file, key + "context_length", 1048576, 0)
  rotaryWidth = cpu.positiveInteger(file, key + "rope.dimension_count", headWidth, headWidth)
  base = file.scalar(key + "rope.freq_base", 1000000.0)
  epsilon = file.scalar(key + "attention.layer_norm_rms_epsilon", 0.000001)
  if rotaryWidth % 2 != 0 or base <= 0 or epsilon <= 0 then return error(QWEN_ERROR, "invalid Qwen rotary or normalization metadata") end if
  rope = array(rotaryWidth div 2)
  for i = 0 to len(rope) - 1
    rope[i] = math.pow(base, -(i * 2.0) / rotaryWidth)
  end for
  embedding = tensor.load(file, "token_embd.weight", width, len(vocab.tokens))
  output = embedding
  if file.tensors.has("output.weight") then
    output = tensor.load(file, "output.weight", width, len(vocab.tokens))
  end if
  finalNorm = tensor.vector(file, "output_norm.weight", width)
  layers = array(blocks)
  hasExperts = file.metadata.has(key + "expert_count")
  expertCount = 0
  activeExperts = 0
  expertFfn = 0
  if hasExperts then
    expertCount = cpu.positiveInteger(file, key + "expert_count", 4096, 0)
    activeExperts = cpu.positiveInteger(file, key + "expert_used_count", expertCount, expertCount)
    expertFfn = cpu.positiveInteger(file, key + "expert_feed_forward_length", ffn, 0)
    if expertCount < 2 or activeExperts < 1 or activeExperts > expertCount or expertFfn < 1 then
      return error(QWEN_ERROR, "unsupported Qwen MoE expert metadata")
    end if
  end if
  for i = 0 to blocks - 1
    prefix = "blk." + str(i) + "."
    attention = _loadDense(file, prefix, width, headWidth, heads, kvHeads, false)
    norm = tensor.vector(file, prefix + "attn_norm.weight", width)
    ffnNorm = tensor.vector(file, prefix + "ffn_norm.weight", width)
    if hasExperts then
      router = tensor.load(file, prefix + "ffn_gate_inp.weight", width, expertCount)
      expertGate = tensor.experts(file, prefix + "ffn_gate_exps.weight", width, expertFfn, expertCount)
      expertUp = tensor.experts(file, prefix + "ffn_up_exps.weight", width, expertFfn, expertCount)
      expertDown = tensor.experts(file, prefix + "ffn_down_exps.weight", expertFfn, width, expertCount)
      layers[i] = Layer(false, norm, attention, ffnNorm, void, void, void, router, expertGate, expertUp, expertDown, void, void, void, void)
    else
      gate = tensor.load(file, prefix + "ffn_gate.weight", width, ffn)
      up = tensor.load(file, prefix + "ffn_up.weight", width, ffn)
      down = tensor.load(file, prefix + "ffn_down.weight", ffn, width)
      layers[i] = Layer(false, norm, attention, ffnNorm, gate, up, down, void, void, void, void, void, void, void, void)
    end if
  end for
  return QwenModel(audioDecoder, false, vocab, template, width, headWidth, heads, kvHeads, context, epsilon, rope, [], layers, embedding, finalNorm, output, hasExperts, expertCount, activeExperts, expertFfn)
end function
