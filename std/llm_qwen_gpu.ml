// SPDX-License-Identifier: Apache-2.0
// GPU decoder graph for Qwen3.5, Qwen3, Qwen3-ASR and Llama.
package std.llm_qwen_gpu

import std.bytes as raw
import std.ds.list as lists
import std.llm_llama_cpu as reference
import std.llm_gpt_oss as oss
import std.llm_gguf as gguf
import std.llm_iq as iq
import std.llm_spirv_graph as shaders
import std.llm_tensor as tensor
import std.llm_gpu_plan as gpuPlan
import std.math as math

const MAX_BATCH = 32
const MAX_ATTENTION_SCRATCH_BYTES = 67108864

#if defined(MLLM_MINILANG_VULKAN)
function prepareSplitWeights(model, compute)
  capacity = compute.systemMemoryCapacity()
  if capacity == 0 then return false end if
  matrices = lists.List.new()
  total = 0
  for each layer in model.layers
    for each matrix in layer.projections()
      if matrix.accelerator is not void then continue end if
      matrices.add(matrix)
      total = total + len(matrix.data)
    end for
  end for
  if matrices.len() == 0 then return false end if
  // Keep the output last so the CPU can still read a tied embedding table.
  matrices.add(model.output)
  if total + len(model.output.data) > capacity then return false end if
  weights = matrices.toArray()
  prepared = lists.List.new()
  for each matrix in weights
    resident = try(compute.prepareSystem(matrix.data, matrix.width, matrix.rows, matrix.kind))
    if typeof(resident) == "error" then
      for each previous in prepared.toArray()
        closed = try(previous.close())
      end for
      return false
    end if
    prepared.add(resident)
  end for
  for i = 0 to len(weights) - 1
    matrix = weights[i]
    matrix.accelerator = prepared.get(i)
    if i < len(weights) - 1 then matrix.data = void end if
  end for
  return true
end function
#endif

struct Arena
  nextWord
  batch
  states
  constants
  body
  head
  packed
  packedSource
  packedWidth
  grid3
  levels4
  packedQ8

  function space(words)
    offset = this.nextWord
    this.nextWord = offset + words
    return offset
  end function

  function vector(width) return this.space(width * this.batch) end function

  function constant(values)
    offset = this.space(len(values))
    this.constants.add([offset, tensor.packFloat32(values)])
    return offset
  end function

  function codebook(kind)
    if kind == gguf.TYPE_IQ3_XXS then
      if this.grid3 == 0 then this.grid3 = this.words(iq.grid3()) end if
      return this.grid3
    end if
    if kind == gguf.TYPE_IQ4_XS then
      if this.levels4 == 0 then this.levels4 = this.words(iq.levels4()) end if
      return this.levels4
    end if
    return 0
  end function

  function words(values)
    data = bytes(len(values) * 4)
    for i = 0 to len(values) - 1
      raw.writeU32LE(data, i * 4, values[i])
    end for
    offset = this.space(len(values))
    this.constants.add([offset, data])
    return offset
  end function

  function state(words, recurrent)
    index = this.states.len()
    this.states.add(gpuPlan.GraphState(words, recurrent))
    return index
  end function

  function dispatch(operation, backing, args, x, y, tokens, finalPass, waitBefore)
    if operation >= shaders.RMS and operation < shaders.BATCH_PROJECT then this.packedSource = -1 end if
    payload = bytes(shaders.PUSH_WORDS * 4)
    for i = 0 to len(args) - 1
      raw.writeU32LE(payload, i * 4, args[i])
    end for
    step = gpuPlan.GraphDispatch(operation, backing, payload, x, y, tokens, waitBefore)
    if finalPass then this.head.add(step) else this.body.add(step) end if
  end function

  function project(matrix, input, output, finalPass, waitBefore)
    return this.projectBias(matrix, input, output, finalPass, waitBefore, void)
  end function

  function projectBias(matrix, input, output, finalPass, waitBefore, biases)
    operation = shaders.PROJECT + matrix.kind
    packedStride = 0
    biasOffset = 0
    supported = this.packedQ8 and matrix.kind == gguf.TYPE_Q8_0
#if defined(MLLM_MINILANG_VULKAN)
    supported = supported or shaders.packedKind(matrix.kind)
#endif
    if this.packed > 0 and supported then
      operation = shaders.DOT_PROJECT + matrix.kind
      if biases is not void and matrix.kind == gguf.TYPE_Q8_0 then biasOffset = this.constant(biases) end if
      groups = matrix.width div 32
      packedStride = groups * 10
      if this.packedSource != input or this.packedWidth != matrix.width then
        this.quantize(input, matrix.width, not finalPass, finalPass)
        this.packedSource = input
        this.packedWidth = matrix.width
        waitBefore = true // The projection reads the result of quantization.
      end if
    end if
    offset = output
    table = this.codebook(matrix.kind)
    for each part in matrix.accelerator.graphParts
      rows = part.rows
      partBias = 0
      if biasOffset != 0 then partBias = biasOffset + offset - output end if
      this.dispatch(operation, part.buffer, [input, offset, matrix.width, rows, matrix.rows, matrix.width, this.packed, packedStride, table, partBias], 1, (rows + 3) div 4, not finalPass, finalPass, waitBefore)
      offset = offset + rows
      waitBefore = false // Parts write disjoint output rows.
    end for
    if biases is not void and biasOffset == 0 then this.bias(output, matrix.rows, biases) end if
    return true
  end function

  function quantize(input, width, perToken, finalPass)
    groups = width div 32
    this.dispatch(shaders.QUANT_INPUT, void, [input, width, this.packed, groups * 10], 1, groups, perToken, finalPass, true)
  end function

  function norm(source, output, width, heads, rowStride, inputStride, outputStride, weights, epsilon, isL2, finalPass, waitBefore)
    operation = shaders.RMS
    if isL2 then operation = shaders.L2 end if
    this.dispatch(operation, void, [source, output, width, rowStride, inputStride, outputStride, weights, epsilon], 1, heads, not finalPass, finalPass, waitBefore)
  end function

  function vectorOp(operation, left, right, width, output)
    this.dispatch(operation, void, [left, right, width, output], _groups(width), 1, true, false, true)
  end function

  function bias(values, width, weights)
    bias = this.constant(weights)
    this.dispatch(shaders.BIAS, void, [values, bias, width], _groups(width), 1, true, false, true)
  end function

  function experts(matrix, input, output, rows, routes, picks, inputStride)
    first = 0
    operation = shaders.EXPERT_PROJECT
    packedStride = 0
    packedSlot = 0
    if this.packed > 0 then
      operation = shaders.EXPERT_DOT
      packedStride = (matrix.width + inputStride * (picks - 1)) div 32 * 10
      packedSlot = inputStride div 32 * 10
    end if
    for each part in matrix.accelerator.graphParts
      args = [input, output, matrix.width, part.rows, rows * picks, matrix.width + inputStride * (picks - 1), this.packed, packedStride,
        picks, routes, rows, first, inputStride, packedSlot]
      this.dispatch(operation, part.buffer, args, picks, (rows + 3) div 4, true, false, first == 0)
      first += part.rows
    end for
  end function

  function expertGate(layer, output, rows, routes, picks)
#if defined(MLLM_MINILANG_CUDA)
    if this.packed == 0 then return false end if
    gate = layer.gate.accelerator.graphParts
    up = layer.up.accelerator.graphParts
    if len(gate) != len(up) then return false end if
    for i = 0 to len(gate) - 1
      if gate[i].rows != up[i].rows then return false end if
    end for
    gateBias = this.constant(layer.gateBias)
    upBias = this.constant(layer.upBias)
    width = layer.gate.width
    packedStride = (width div 32) * 10
    first = 0
    for i = 0 to len(gate) - 1
      part = gate[i]
      address = up[i].buffer.handle
      args = [gateBias, output, width, part.rows, rows * picks, upBias, this.packed, packedStride,
        picks, routes, rows, first, address & 0xFFFFFFFF, (address >> 32) & 0xFFFFFFFF, _bits(oss.SWIGLU_LIMIT), _bits(oss.SWIGLU_ALPHA)]
      this.dispatch(shaders.EXPERT_GATE_DOT, part.buffer, args, picks, (rows + 3) div 4, true, false, first == 0)
      first += part.rows
    end for
    return true
#else
    return false
#endif
  end function
end struct

struct Scratch
  hidden
  norm
  mixed
  key
  value
  gate
  alpha
  beta
  convolution
  query
  normalizedKey
  attended
  normalizedAttention
  residual
  ffGate
  ffUp
  scores
end struct

function _groups(width) return (width + 63) div 64 end function

function _bits(value)
  return raw.readU32LE(tensor.packFloat32([value]), 0)
end function

function open(model, compute, context, requestedBatch)
  if context < 1 or context > model.contextLimit then return error(1794, "invalid decoder context size") end if
  scoreBytes = model.headCount * (context + 1) * 4
  batch = math.min(math.min(MAX_BATCH, requestedBatch), math.max(1, MAX_ATTENTION_SCRATCH_BYTES div scoreBytes))
  kvWords = context * model.headWidth * model.kvHeadCount * 2
  if kvWords * 4 > compute.storageRange then return end if
  llama = model is reference.LlamaModel
  gptOss = model is oss.Model
  arena = Arena(8, batch, lists.List.new(), lists.List.new(), lists.List.new(), lists.List.new(), 0, -1, 0, 0, 0, gptOss)
  recurrent = not llama and not gptOss and model.recurrent
  input = arena.space(shaders.INPUT_WORDS * batch)
  hidden = arena.vector(model.width)
  deviceEmbedding = model.embedding.accelerator is not void
  packedDot = gptOss and compute.packedDot
#if defined(MLLM_MINILANG_VULKAN)
  packedDot = compute.packedDot
#endif
  scratch = _scratch(arena, model, context, packedDot, llama or gptOss, hidden)
  experts = void
  if gptOss then
    picks = model.activeExperts
    experts = [arena.vector(model.expertCount), arena.vector(2 * picks), arena.vector(model.ffn * picks),
      arena.vector(model.ffn * picks), arena.vector(model.width * picks)]
  end if
  if deviceEmbedding then _embedding(arena, model.embedding, input, scratch.hidden) end if
  sharedRope = void
  sections = [0, 0, 0]
  if not llama then
    sharedRope = arena.constant(model.rope)
    if not gptOss and len(model.ropeSections) >= 3 then sections = model.ropeSections end if
  end if
  epsilon = _bits(model.epsilon)
  for each layer in model.layers
    attentionNorm = arena.constant(layer.attentionNorm)
    arena.norm(scratch.hidden, scratch.norm, model.width, 1, model.width, model.width, model.width, attentionNorm, epsilon, false, false, true)
    output = void
    if gptOss then
      arena.projectBias(layer.query, scratch.norm, scratch.query, false, true, layer.queryBias)
      arena.projectBias(layer.key, scratch.norm, scratch.normalizedKey, false, false, layer.keyBias)
      arena.projectBias(layer.value, scratch.norm, scratch.value, false, false, layer.valueBias)
      _attention(arena, scratch, model, context, kvWords, sharedRope, len(model.rope), 1, input, sections, 0,
        layer.window, arena.constant(layer.sinks), model.concentration)
      output = layer.attentionOut
    else if llama then
      rotary = layer.rope
      concentration = 1.0
      original = 0
      temperature = 0.0
      if rotary is reference.MistralRope then
        concentration = rotary.concentration
        original = rotary.originalContext
        temperature = rotary.temperature
        rotary = rotary.frequencies
      end if
      rope = arena.constant(rotary)
      arena.project(layer.query, scratch.norm, scratch.query, false, true)
      arena.project(layer.key, scratch.norm, scratch.normalizedKey, false, false)
      arena.project(layer.value, scratch.norm, scratch.value, false, false)
      _attention(arena, scratch, model, context, kvWords, rope, len(rotary), 2, input, sections, 0, 0, 0,
        concentration, original, temperature)
      output = layer.attentionOut
    else
      if layer.linear then
        _linear(arena, scratch, layer.attention, epsilon)
      else
        gate = _qwenProjections(arena, scratch, model, layer.attention, epsilon)
        _attention(arena, scratch, model, context, kvWords, sharedRope, len(model.rope), 1, input, sections, gate)
      end if
      output = layer.attention.output
    end if
    attentionBias = void
    if gptOss then attentionBias = layer.attentionBias end if
    arena.projectBias(output, scratch.attended, scratch.residual, false, true, attentionBias)
    arena.vectorOp(shaders.RESIDUAL, scratch.hidden, scratch.residual, model.width, scratch.hidden)

    norm = arena.constant(layer.feedForwardNorm)
    arena.norm(scratch.hidden, scratch.norm, model.width, 1, model.width, model.width, model.width, norm, epsilon, false, false, true)
    if gptOss then
      _mixture(arena, scratch, model, layer, experts)
    else
      arena.project(layer.gate, scratch.norm, scratch.ffGate, false, true)
      arena.project(layer.up, scratch.norm, scratch.ffUp, false, false)
      arena.vectorOp(shaders.FEED_GATE, scratch.ffGate, scratch.ffUp, layer.gate.rows, scratch.ffGate)
      arena.project(layer.down, scratch.ffGate, scratch.residual, false, true)
      arena.vectorOp(shaders.RESIDUAL, scratch.hidden, scratch.residual, model.width, scratch.hidden)
    end if
  end for
  norm = arena.constant(model.finalNorm)
  logits = arena.space(model.output.rows)
  best = arena.space(1)
  groups = (model.output.rows + shaders.LOGITS_TILE - 1) div shaders.LOGITS_TILE
  partial = arena.space(groups)
  arena.norm(scratch.hidden, scratch.norm, model.width, 1, model.width, model.width, model.width, norm, epsilon, false, true, true)
  arena.project(model.output, scratch.norm, logits, true, true)
  arena.dispatch(shaders.BEST_TOKEN_PART, void, [logits, model.output.rows, partial], groups, 1, false, true, true)
  arena.dispatch(shaders.BEST_TOKEN, void, [logits, groups, best, partial], 1, 1, false, true, true)
  if arena.nextWord * 4 > compute.storageRange then return end if
  states = arena.states.toArray()
  for each state in states
    size = state.words * 4
    if state.recurrent then size = size * (gpuPlan.CHECKPOINTS + 1) end if
    if size > compute.storageRange then return end if
  end for
  plan = gpuPlan.GraphPlan(arena.nextWord, states, arena.constants.toArray(), arena.body.toArray(), arena.head.toArray(), model.headCount, batch, input, hidden, logits, model.output.rows, best)
  execution = compute.prepareGraph(plan)
  return Session(model, execution, context, 0, batch, false, deviceEmbedding, recurrent)
end function

function _embedding(arena, matrix, input, hidden)
  first = 0
  for each part in matrix.accelerator.graphParts
    rows = part.rows
    arena.dispatch(shaders.EMBEDDING + matrix.kind, part.buffer, [input, hidden, matrix.width, first, rows, arena.codebook(matrix.kind)], _groups(matrix.width), 1, true, false, false)
    first = first + rows
  end for
end function

function _mixture(arena, scratch, model, layer, offsets)
  scores = offsets[0]
  routes = offsets[1]
  gate = offsets[2]
  up = offsets[3]
  down = offsets[4]
  picks = model.activeExperts
  arena.project(layer.router, scratch.norm, scores, false, true)
  arena.bias(scores, model.expertCount, layer.routerBias)
  arena.dispatch(shaders.ROUTE, void, [scores, routes, model.expertCount, picks], 1, 1, true, false, true)
  if arena.packed > 0 then arena.quantize(scratch.norm, model.width, true, false) end if
  if not arena.expertGate(layer, gate, model.ffn, routes, picks) then
    arena.experts(layer.gate, scratch.norm, gate, model.ffn, routes, picks, 0)
    arena.experts(layer.up, scratch.norm, up, model.ffn, routes, picks, 0)
    gateBias = arena.constant(layer.gateBias)
    upBias = arena.constant(layer.upBias)
    args = [gate, up, model.ffn, gateBias, upBias, picks, routes, _bits(oss.SWIGLU_LIMIT), _bits(oss.SWIGLU_ALPHA)]
    arena.dispatch(shaders.EXPERT_GATE, void, args, _groups(model.ffn), picks, true, false, true)
  end if
  if arena.packed > 0 then arena.quantize(gate, model.ffn * picks, true, false) end if
  arena.experts(layer.down, gate, down, model.width, routes, picks, model.ffn)
  downBias = arena.constant(layer.downBias)
  arena.dispatch(shaders.EXPERT_MIX, void, [down, scratch.hidden, model.width, downBias, 0, picks, routes], _groups(model.width), 1, true, false, true)
end function

function _scratch(arena, model, context, packedDot, dense, hidden)
  query = model.headWidth * model.headCount
  kv = model.headWidth * model.kvHeadCount
  maxMixed = query * 2
  maxQuery = query
  maxState = query
  maxHeads = 1
  maxFfn = 1
  for each layer in model.layers
    if not (model is oss.Model) then maxFfn = math.max(maxFfn, layer.gate.rows) end if
    if dense or not layer.linear then continue end if
    attention = layer.attention
    maxMixed = math.max(maxMixed, attention.qkv.rows)
    maxQuery = math.max(maxQuery, attention.headWidth * attention.keyHeads * 2)
    maxState = math.max(maxState, attention.headWidth * attention.valueHeads)
    maxHeads = math.max(maxHeads, attention.valueHeads)
  end for
  if packedDot then
    widest = math.max(model.width, math.max(maxFfn, maxState))
    if model is oss.Model then widest = math.max(widest, model.ffn * model.activeExperts) end if
    arena.packed = arena.vector(((widest + 31) div 32) * 10)
  end if
  return Scratch(hidden, arena.vector(model.width), arena.vector(maxMixed), arena.vector(kv), arena.vector(kv), arena.vector(maxState), arena.vector(maxHeads), arena.vector(maxHeads), arena.vector(maxMixed), arena.vector(maxQuery), arena.vector(kv), arena.vector(maxState), arena.vector(maxState), arena.vector(model.width), arena.vector(maxFfn), arena.vector(maxFfn), arena.vector(model.headCount * (context + 1)))
end function

function _linear(arena, scratch, layer, epsilon)
  width = layer.headWidth
  valueSize = width * layer.valueHeads
  keySize = width * layer.keyHeads
  channels = layer.qkv.rows
  ring = (layer.convWidth - 1) * channels
  state = arena.state(ring + valueSize * width, true)
  convolution = arena.constant(layer.convolution)
  decay = arena.constant(layer.decay)
  dt = arena.constant(layer.dt)
  norm = arena.constant(layer.norm)
  arena.project(layer.qkv, scratch.norm, scratch.mixed, false, true)
  arena.project(layer.gate, scratch.norm, scratch.gate, false, false)
  arena.project(layer.alpha, scratch.norm, scratch.alpha, false, false)
  arena.project(layer.beta, scratch.norm, scratch.beta, false, false)
  arena.dispatch(shaders.CONVOLUTION, state, [scratch.mixed, scratch.convolution, channels, layer.convWidth, convolution], _groups(channels), 1, false, false, true)
  arena.norm(scratch.convolution, scratch.query, width, layer.keyHeads * 2, width, channels, keySize * 2, 0, epsilon, true, false, true)
  scale = _bits(1.0 / math.sqrt(width))
  arena.dispatch(shaders.DELTA, state, [scratch.query, scratch.convolution, scratch.alpha, scratch.beta, scratch.attended, width, layer.keyHeads, valueSize, ring, decay, dt, channels, scale, _bits(20.0)], _groups(valueSize), 1, false, false, true)
  arena.norm(scratch.attended, scratch.normalizedAttention, width, layer.valueHeads, width, valueSize, valueSize, norm, epsilon, false, false, true)
  arena.vectorOp(shaders.DELTA_GATE, scratch.normalizedAttention, scratch.gate, valueSize, scratch.attended)
end function

function _qwenProjections(arena, scratch, model, layer, epsilon)
  width = model.headWidth
  heads = model.headCount
  kvHeads = model.kvHeadCount
  query = width * heads
  kv = width * kvHeads
  queryNorm = arena.constant(layer.queryNorm)
  keyNorm = arena.constant(layer.keyNorm)
  stride = 1
  if layer.gated then stride = 2 end if
  arena.project(layer.queryGate, scratch.norm, scratch.mixed, false, true)
  arena.project(layer.key, scratch.norm, scratch.key, false, false)
  arena.project(layer.value, scratch.norm, scratch.value, false, false)
  arena.norm(scratch.mixed, scratch.query, width, heads, width * stride, query * stride, query, queryNorm, epsilon, false, false, true)
  arena.norm(scratch.key, scratch.normalizedKey, width, kvHeads, width, kv, kv, keyNorm, epsilon, false, false, false)
  if layer.gated then return scratch.mixed end if
  return 0
end function

function _attention(arena, scratch, model, context, kvWords, rope, pairs, pairStep, input, sections, gate, window = 0, sinks = 0,
    concentration = 1.0, original = 0, temperature = 0.0)
  width = model.headWidth
  heads = model.headCount
  kvHeads = model.kvHeadCount
  query = width * heads
  kv = width * kvHeads
  state = arena.state(kvWords, false)
  axes = [sections[0], sections[1], sections[2]]
  arena.dispatch(shaders.ROTARY, void, [scratch.query, rope, pairs, heads * pairs, width, query, pairStep, input] + axes, _groups(heads * pairs), 1, true, false, true)
  arena.dispatch(shaders.ROTARY, void, [scratch.normalizedKey, rope, pairs, kvHeads * pairs, width, kv, pairStep, input] + axes, _groups(kvHeads * pairs), 1, true, false, false)
  scale = _bits(concentration * concentration / math.sqrt(width))
  args = [scratch.query, scratch.normalizedKey, scratch.value, scratch.scores, scratch.attended, gate, width, heads, kvHeads, context,
    scale, window, sinks, original, _bits(temperature)]
  arena.dispatch(shaders.KV_APPEND, state, args, _groups(kv), 1, true, false, true)
  arena.dispatch(shaders.SCORES, state, args, 0, heads, true, false, true)
  arena.dispatch(shaders.SOFTMAX, state, args, _groups(heads), 1, true, false, true)
  arena.dispatch(shaders.VALUES, state, args, _groups(query), 1, true, false, true)
end function

struct Session
  model
  graph
  capacity
  position
  batch
  greedy
  deviceEmbedding
  recurrent

  function forward(token, wantLogits)
    return this.forwardAt(token, this.position, wantLogits)
  end function

  function forwardAt(token, rotary, wantLogits)
    return this._run([token], [rotary], 0, 1, 0, wantLogits)
  end function

  function prefill(tokens, start, count, deadline)
    return this.prefillAt(tokens, [], start, count, deadline)
  end function

  function prefillAt(tokens, rotary, start, count, deadline)
    return this._run(tokens, rotary, start, count, deadline, false)
  end function

  function _run(tokens, rotary, start, count, deadline, wantLogits)
    if count < 1 or count > this.batch or this.position + count > this.capacity then
      return error(1794, "decoder batch exceeds its capacity")
    end if
    rowSize = this.model.width * 4
    input = bytes(shaders.INPUT_WORDS * 4 * count)
    hidden = void
    for i = 0 to count - 1
      if count > 1 and reference.prefillInterrupted(deadline) then return false end if
      token = tokens[start + i]
      offset = i * shaders.INPUT_WORDS * 4
      embedding = void
      tokenId = 0xFFFFFFFF
      if typeof(token) == "array" then
        if len(token) != this.model.width then return error(1794, "invalid media embedding width") end if
        embedding = token
      else if this.deviceEmbedding then
        if token < 0 or token >= this.model.embedding.rows then return error(1794, "invalid token ID") end if
        tokenId = token
      else
        embedding = this.model.embedding.row(token)
      end if
      raw.writeU32LE(input, offset, tokenId)
      if embedding is not void then
        if hidden is void then hidden = bytes(rowSize * count) end if
        packed = tensor.packFloat32(embedding)
        copyBytes(hidden, i * rowSize, packed, 0, rowSize)
      end if
      coordinate = this.position + i
      if len(rotary) != 0 then coordinate = rotary[start + i] end if
      if typeof(coordinate) == "array" then
        for axis = 0 to 2
          raw.writeU32LE(input, offset + (axis + 1) * 4, coordinate[axis])
        end for
        raw.writeU32LE(input, offset + 16, 1)
      else
        raw.writeU32LE(input, offset + 4, coordinate)
      end if
    end for
    result = this.graph.run(this.position, count, input, hidden, wantLogits, this.greedy)
    this.position = this.position + count
    if wantLogits and not this.greedy then return tensor.unpackFloat32(result) end if
    return result
  end function

  function reset() this.position = 0 return true end function
  function canRewind() return not this.recurrent end function
  function checkpoint()
    if this.recurrent then return this.graph.snapshot(this.position) end if
  end function

  function rewind(position, checkpoint)
    if this.recurrent then restored = this.graph.restore(checkpoint) end if
    this.position = position
    return true
  end function

  function close() this.graph.close() end function
end struct
