// SPDX-License-Identifier: Apache-2.0
// GPU decoder graph for Qwen3.5, Qwen3, Qwen3-ASR and Llama.
package std.llm_qwen_gpu

import std.bytes as raw
import std.ds.list as lists
import std.llm_llama_cpu as reference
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
    operation = shaders.PROJECT + matrix.kind
    packedStride = 0
    if this.packed > 0 and shaders.packedKind(matrix.kind) then
      operation = shaders.DOT_PROJECT + matrix.kind
      groups = matrix.width div 32
      packedStride = groups * 10
      if this.packedSource != input or this.packedWidth != matrix.width then
        this.dispatch(shaders.QUANT_INPUT, void, [input, matrix.width, this.packed, packedStride], 1, groups, not finalPass, finalPass, true)
        this.packedSource = input
        this.packedWidth = matrix.width
        waitBefore = true // The projection reads the result of quantization.
      end if
    end if
    offset = output
    for each part in matrix.accelerator.graphParts
      rows = part.rows
      this.dispatch(operation, part.buffer, [input, offset, matrix.width, rows, matrix.rows, matrix.width, this.packed, packedStride], 1, (rows + 3) div 4, not finalPass, finalPass, waitBefore)
      offset = offset + rows
      waitBefore = false // Parts write disjoint output rows.
    end for
  end function

  function norm(source, output, width, heads, rowStride, inputStride, outputStride, weights, epsilon, isL2, finalPass, waitBefore)
    operation = shaders.RMS
    if isL2 then operation = shaders.L2 end if
    this.dispatch(operation, void, [source, output, width, rowStride, inputStride, outputStride, weights, epsilon], 1, heads, not finalPass, finalPass, waitBefore)
  end function

  function vectorOp(operation, left, right, width, output)
    this.dispatch(operation, void, [left, right, width, output], _groups(width), 1, true, false, true)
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
  arena = Arena(8, batch, lists.List.new(), lists.List.new(), lists.List.new(), lists.List.new(), 0, -1, 0)
  llama = model is reference.LlamaModel
  recurrent = not llama and model.recurrent
  scratch = _scratch(arena, model, context, compute.packedDot, llama)
  input = arena.space(shaders.INPUT_WORDS * batch)
  deviceEmbedding = model.embedding.accelerator is not void
  if deviceEmbedding then _embedding(arena, model.embedding, input, scratch.hidden) end if
  sharedRope = void
  sections = [0, 0, 0]
  if not llama then
    sharedRope = arena.constant(model.rope)
    if len(model.ropeSections) >= 3 then sections = model.ropeSections end if
  end if
  epsilon = _bits(model.epsilon)
  for each layer in model.layers
    attentionNorm = arena.constant(layer.attentionNorm)
    arena.norm(scratch.hidden, scratch.norm, model.width, 1, model.width, model.width, model.width, attentionNorm, epsilon, false, false, true)
    output = void
    if llama then
      rope = arena.constant(layer.rope)
      arena.project(layer.query, scratch.norm, scratch.query, false, true)
      arena.project(layer.key, scratch.norm, scratch.normalizedKey, false, false)
      arena.project(layer.value, scratch.norm, scratch.value, false, false)
      _attention(arena, scratch, model, context, kvWords, rope, len(layer.rope), 2, input, sections, 0)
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
    arena.project(output, scratch.attended, scratch.residual, false, true)
    arena.vectorOp(shaders.RESIDUAL, scratch.hidden, scratch.residual, model.width, scratch.hidden)

    norm = arena.constant(layer.feedForwardNorm)
    arena.norm(scratch.hidden, scratch.norm, model.width, 1, model.width, model.width, model.width, norm, epsilon, false, false, true)
    arena.project(layer.gate, scratch.norm, scratch.ffGate, false, true)
    arena.project(layer.up, scratch.norm, scratch.ffUp, false, false)
    arena.vectorOp(shaders.FEED_GATE, scratch.ffGate, scratch.ffUp, layer.gate.rows, scratch.ffGate)
    arena.project(layer.down, scratch.ffGate, scratch.residual, false, true)
    arena.vectorOp(shaders.RESIDUAL, scratch.hidden, scratch.residual, model.width, scratch.hidden)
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
  plan = gpuPlan.GraphPlan(arena.nextWord, states, arena.constants.toArray(), arena.body.toArray(), arena.head.toArray(), model.headCount, batch, input, scratch.hidden, logits, model.output.rows, best)
  execution = compute.prepareGraph(plan)
  return Session(model, execution, context, 0, batch, false, deviceEmbedding, recurrent)
end function

function _embedding(arena, matrix, input, hidden)
  first = 0
  for each part in matrix.accelerator.graphParts
    rows = part.rows
    arena.dispatch(shaders.EMBEDDING + matrix.kind, part.buffer, [input, hidden, matrix.width, first, rows], _groups(matrix.width), 1, true, false, false)
    first = first + rows
  end for
end function

function _scratch(arena, model, context, packedDot, llama)
  query = model.headWidth * model.headCount
  kv = model.headWidth * model.kvHeadCount
  maxMixed = query * 2
  maxQuery = query
  maxState = query
  maxHeads = 1
  maxFfn = 1
  for each layer in model.layers
    maxFfn = math.max(maxFfn, layer.gate.rows)
    if llama or not layer.linear then continue end if
    attention = layer.attention
    maxMixed = math.max(maxMixed, attention.qkv.rows)
    maxQuery = math.max(maxQuery, attention.headWidth * attention.keyHeads * 2)
    maxState = math.max(maxState, attention.headWidth * attention.valueHeads)
    maxHeads = math.max(maxHeads, attention.valueHeads)
  end for
  if packedDot then
    widest = math.max(model.width, math.max(maxFfn, maxState))
    arena.packed = arena.vector(((widest + 31) div 32) * 10)
  end if
  return Scratch(arena.vector(model.width), arena.vector(model.width), arena.vector(maxMixed), arena.vector(kv), arena.vector(kv), arena.vector(maxState), arena.vector(maxHeads), arena.vector(maxHeads), arena.vector(maxMixed), arena.vector(maxQuery), arena.vector(kv), arena.vector(maxState), arena.vector(maxState), arena.vector(model.width), arena.vector(maxFfn), arena.vector(maxFfn), arena.vector(model.headCount * (context + 1)))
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

function _attention(arena, scratch, model, context, kvWords, rope, pairs, pairStep, input, sections, gate)
  width = model.headWidth
  heads = model.headCount
  kvHeads = model.kvHeadCount
  query = width * heads
  kv = width * kvHeads
  state = arena.state(kvWords, false)
  axes = [sections[0], sections[1], sections[2]]
  arena.dispatch(shaders.ROTARY, void, [scratch.query, rope, pairs, heads * pairs, width, query, pairStep, input] + axes, _groups(heads * pairs), 1, true, false, true)
  arena.dispatch(shaders.ROTARY, void, [scratch.normalizedKey, rope, pairs, kvHeads * pairs, width, kv, pairStep, input] + axes, _groups(kvHeads * pairs), 1, true, false, false)
  scale = _bits(1.0 / math.sqrt(width))
  args = [scratch.query, scratch.normalizedKey, scratch.value, scratch.scores, scratch.attended, gate, width, heads, kvHeads, context, scale]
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
