// SPDX-License-Identifier: Apache-2.0
// Full-offload text inference for the Qwen3.5 hybrid decoder.
package std.llm_qwen_gpu

import std.bytes as raw
import std.ds.list as lists
import std.llm_llama_cpu as reference
import std.llm_spirv_graph as shaders
import std.llm_tensor as tensor
import std.llm_vulkan as vk
import std.math as math

const MAX_BATCH = 32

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
    this.states.add(vk.GraphState(words, recurrent))
    return index
  end function

  function dispatch(operation, backing, args, x, y, tokens, finalPass, waitBefore)
    if operation >= shaders.RMS and operation < shaders.BATCH_PROJECT then this.packedSource = -1 end if
    payload = bytes(shaders.PUSH_WORDS * 4)
    for i = 0 to len(args) - 1
      raw.writeU32LE(payload, i * 4, args[i])
    end for
    step = vk.GraphDispatch(operation, backing, payload, x, y, tokens, waitBefore)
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
    for each part in matrix.accelerator.parts
      rows = part.buffers[2].size div 4
      this.dispatch(operation, part.buffers[0], [input, offset, matrix.width, rows, matrix.rows, matrix.width, this.packed, packedStride], 1, (rows + 3) div 4, not finalPass, finalPass, waitBefore)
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
  batch = math.min(MAX_BATCH, requestedBatch)
  if context < 1 or context > model.contextLimit then return error(1794, "invalid Qwen context size") end if
  kvWords = context * model.headWidth * model.kvHeadCount * 2
  if kvWords * 4 > vk.MAX_STORAGE_BYTES then return end if
  arena = Arena(8, batch, lists.List.new(), lists.List.new(), lists.List.new(), lists.List.new(), 0, -1, 0)
  scratch = _scratch(arena, model, context, compute.packedDot)
  input = scratch.hidden
  deviceEmbedding = model.embedding.accelerator is not void
  if deviceEmbedding then
    input = arena.space(batch)
    _embedding(arena, model.embedding, input, scratch.hidden)
  end if
  rope = arena.constant(model.rope)
  epsilon = _bits(model.epsilon)
  for each layer in model.layers
    attentionNorm = arena.constant(layer.attentionNorm)
    arena.norm(scratch.hidden, scratch.norm, model.width, 1, model.width, model.width, model.width, attentionNorm, epsilon, false, false, true)
    if layer.linear then _linear(arena, scratch, layer.attention, epsilon)
    else _dense(arena, scratch, model, layer.attention, context, kvWords, rope, epsilon) end if
    arena.project(layer.attention.output, scratch.attended, scratch.residual, false, true)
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
  if arena.nextWord * 4 > vk.MAX_STORAGE_BYTES then return end if
  states = arena.states.toArray()
  for each state in states
    size = state.words * 4
    if state.recurrent then size = size * (vk.GRAPH_CHECKPOINTS + 1) end if
    if size > vk.MAX_STORAGE_BYTES then return end if
  end for
  plan = vk.GraphPlan(arena.nextWord, states, arena.constants.toArray(), arena.body.toArray(), arena.head.toArray(), model.headCount, batch, input, logits, model.output.rows, best)
  execution = compute.prepareGraph(plan)
  return Session(model, execution, context, 0, batch, false, deviceEmbedding)
end function

function _embedding(arena, matrix, input, hidden)
  first = 0
  for each part in matrix.accelerator.parts
    rows = part.buffers[2].size div 4
    arena.dispatch(shaders.EMBEDDING + matrix.kind, part.buffers[0], [input, hidden, matrix.width, first, rows], _groups(matrix.width), 1, true, false, false)
    first = first + rows
  end for
end function

function _scratch(arena, model, context, packedDot)
  query = model.headWidth * model.headCount
  kv = model.headWidth * model.kvHeadCount
  maxMixed = query * 2
  maxQuery = query
  maxState = query
  maxHeads = 1
  maxFfn = 1
  for each layer in model.layers
    maxFfn = math.max(maxFfn, layer.gate.rows)
    if not layer.linear then continue end if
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

function _dense(arena, scratch, model, layer, context, kvWords, rope, epsilon)
  width = model.headWidth
  heads = model.headCount
  kvHeads = model.kvHeadCount
  query = width * heads
  kv = width * kvHeads
  pairs = len(model.rope)
  state = arena.state(kvWords, false)
  queryNorm = arena.constant(layer.queryNorm)
  keyNorm = arena.constant(layer.keyNorm)
  arena.project(layer.queryGate, scratch.norm, scratch.mixed, false, true)
  arena.project(layer.key, scratch.norm, scratch.key, false, false)
  arena.project(layer.value, scratch.norm, scratch.value, false, false)
  arena.norm(scratch.mixed, scratch.query, width, heads, width * 2, query * 2, query, queryNorm, epsilon, false, false, true)
  arena.norm(scratch.key, scratch.normalizedKey, width, kvHeads, width, kv, kv, keyNorm, epsilon, false, false, false)
  arena.dispatch(shaders.ROTARY, void, [scratch.query, rope, pairs, heads * pairs, width, query], _groups(heads * pairs), 1, true, false, true)
  arena.dispatch(shaders.ROTARY, void, [scratch.normalizedKey, rope, pairs, kvHeads * pairs, width, kv], _groups(kvHeads * pairs), 1, true, false, false)
  scale = _bits(1.0 / math.sqrt(width))
  args = [scratch.query, scratch.normalizedKey, scratch.value, scratch.scores, scratch.attended, scratch.mixed, width, heads, kvHeads, context, scale]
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

  function forward(token, wantLogits)
    if this.position >= this.capacity then return error(1794, "Qwen context is full") end if
    input = bytes(4)
    if this.deviceEmbedding then raw.writeU32LE(input, 0, token)
    else input = tensor.packFloat32(this.model.embedding.row(token)) end if
    result = this.graph.run(this.position, 1, input, wantLogits, this.greedy)
    this.position = this.position + 1
    if wantLogits and not this.greedy then return tensor.unpackFloat32(result) end if
    return result
  end function

  function prefill(tokens, start, count, deadline)
    if count > this.batch or this.position + count > this.capacity then return error(1794, "invalid Qwen prompt batch") end if
    rowSize = this.model.width * 4
    if this.deviceEmbedding then rowSize = 4 end if
    input = bytes(rowSize * count)
    for i = 0 to count - 1
      if reference.prefillInterrupted(deadline) then return false end if
      token = tokens[start + i]
      if this.deviceEmbedding then raw.writeU32LE(input, i * rowSize, token)
      else
        hidden = tensor.packFloat32(this.model.embedding.row(token))
        copyBytes(input, i * rowSize, hidden, 0, rowSize)
      end if
    end for
    prepared = this.graph.run(this.position, count, input, false, false)
    this.position = this.position + count
    return true
  end function

  function reset() this.position = 0 return true end function
  function canRewind() return false end function
  function checkpoint() return this.graph.snapshot(this.position) end function

  function rewind(position, checkpoint)
    restored = this.graph.restore(checkpoint)
    this.position = position
    return true
  end function

  function close() this.graph.close() end function
end struct
