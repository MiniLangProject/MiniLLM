// SPDX-License-Identifier: Apache-2.0
package std.llm_device_compute

import std.bytes as raw
import std.ds.hashmap as map
import std.llm_gguf as gguf
import std.llm_gpu_plan as plan
import std.llm_spirv_graph as ops
import std.math as math
import std.threading as threads

const DEVICE_ERROR = 1797

struct Buffer
  handle
  size
end struct

function readPointer(data, offset = 0)
  return raw.readU32LE(data, offset) | (raw.readU32LE(data, offset + 4) << 32)
end function

function writePointer(data, offset, value)
  raw.writeU32LE(data, offset, value & 0xFFFFFFFF)
  raw.writeU32LE(data, offset + 4, (value >> 32) & 0xFFFFFFFF)
end function

function status(code, operation)
  if code != 0 then return error(DEVICE_ERROR, operation + " failed (" + str(code) + ")") end if
  return true
end function

function open(driver, name, storageRange, packedDot = false, backend = "")
  mutex = try(threads.Lock.new())
  if typeof(mutex) == "error" then driver.close() return mutex end if
  return Compute(driver, name, storageRange, packedDot, 0, mutex, map.HashMap.new(), map.HashMap.new(), void, backend)
end function

struct Compute
  driver
  name
  storageRange
  packedDot
  residentBytes
  mutex
  buffers
  kernels
  scratch
  backend

  function close()
    if this.driver is void then return true end if
    if not this.mutex.acquire() then return error(DEVICE_ERROR, "could not lock GPU") end if
    entered = try(this.driver.enter())
    if typeof(entered) != "error" then
      drained = try(this.driver.finish())
      for each buffer in this.buffers.valuesArray()
        this.driver.release(buffer.handle)
        buffer.handle = 0
      end for
      for each kernel in this.kernels.valuesArray()
        this.driver.releaseKernel(kernel)
      end for
    end if
    this.driver.close()
    this.driver = void
    this.scratch = void
    this.buffers = void
    this.kernels = void
    this.mutex.release()
    this.mutex.close()
    return true
  end function

  function allocate(size)
    if size < 4 or size > this.storageRange then return error(DEVICE_ERROR, "GPU allocation exceeds device storage limit") end if
    handle = this.driver.allocate(size)
    buffer = Buffer(handle, size)
    this.buffers.set(handle, buffer)
    return buffer
  end function

  function release(buffer)
    if buffer.handle != 0 then
      this.driver.release(buffer.handle)
      this.buffers.remove(buffer.handle)
      buffer.handle = 0
    end if
  end function

  function kernel(name)
    handle = this.kernels.get(name)
    if handle is not void then return handle end if
    handle = this.driver.kernel(name)
    this.kernels.set(name, handle)
    return handle
  end function

  function prepare(weights, width, rows, kind)
    if kind == gguf.TYPE_IQ2_XXS or kind == gguf.TYPE_IQ2_XS or kind == gguf.TYPE_Q2_K then
      return error(DEVICE_ERROR, "This quantization requires the CPU or Vulkan backend")
    end if
    layout = gguf.tensorLayout(kind)
    if layout is void or width < 1 or width > 32768 or rows < 1 or rows > 4194240 or width % layout[0] != 0 then return error(DEVICE_ERROR, "invalid GPU tensor shape") end if
    rowBytes = (width div layout[0]) * layout[1]
    if len(weights) != rows * rowBytes or rowBytes > this.storageRange then return error(DEVICE_ERROR, "invalid GPU tensor data") end if
    if not this.mutex.acquire() then return error(DEVICE_ERROR, "could not lock GPU") end if
    matrix = Matrix(this, [], width, rows, kind)
    loaded = try(_upload(matrix, weights, rowBytes))
    if typeof(loaded) == "error" then _releaseMatrix(matrix) end if
    this.mutex.release()
    if typeof(loaded) == "error" then return loaded end if
    return matrix
  end function

  function prepareAttention(width, heads, kvHeads, context, scale) return end function
  function prepareDelta(width, heads) return end function

  function prepareGraph(schedule)
    if not this.mutex.acquire() then return error(DEVICE_ERROR, "could not lock GPU") end if
    graph = Graph(this, schedule, void, [], [], [], [], [], array(plan.CHECKPOINTS, -1), false, 0, 0, -1, [])
    initialized = try(_initialize(graph))
    if typeof(initialized) == "error" then _releaseGraph(graph) end if
    this.mutex.release()
    if typeof(initialized) == "error" then return initialized end if
    return graph
  end function
end struct

struct Matrix
  compute
  graphParts
  width
  rows
  kind

  function multiplyBytes(input)
    if len(input) != this.width * 4 or len(this.graphParts) == 0 then return error(DEVICE_ERROR, "invalid GPU projection input") end if
    if not this.compute.mutex.acquire() then return error(DEVICE_ERROR, "could not lock GPU") end if
    result = try(_multiply(this, input))
    this.compute.mutex.release()
    return result
  end function

  function close()
    if this.compute.driver is void then return true end if
    if not this.compute.mutex.acquire() then return error(DEVICE_ERROR, "could not lock GPU") end if
    entered = try(this.compute.driver.enter())
    if typeof(entered) != "error" then _releaseMatrix(this) end if
    this.compute.mutex.release()
    return entered
  end function
end struct

function _upload(matrix, weights, rowBytes)
  compute = matrix.compute
  driver = compute.driver
  entered = driver.enter()
  // Keep platform allocation and dispatch dimensions within portable limits.
  rowsPerPart = math.min(262140, math.min(536870912, compute.storageRange) div rowBytes)
  first = 0
  while first < matrix.rows
    rows = math.min(rowsPerPart, matrix.rows - first)
    size = rows * rowBytes
    buffer = compute.allocate(math.max(4, size))
    matrix.graphParts = matrix.graphParts + [plan.WeightPart(buffer, rows)]
    compute.residentBytes = compute.residentBytes + buffer.size
    written = driver.write(buffer.handle, 0, nativeBytesPtr(weights) + first * rowBytes, size)
    first = first + rows
  end while
  return true
end function

function _releaseMatrix(matrix)
  for each part in matrix.graphParts
    matrix.compute.residentBytes = matrix.compute.residentBytes - part.buffer.size
    matrix.compute.release(part.buffer)
  end for
  matrix.graphParts = []
end function

function _multiply(matrix, input)
  compute = matrix.compute
  driver = compute.driver
  entered = driver.enter()
  width = matrix.width
  output = matrix.rows
  size = (8 + width + output) * 4
  if compute.scratch is void or compute.scratch.size < size then
    newBuffer = compute.allocate(size)
    if compute.scratch is not void then compute.release(compute.scratch) end if
    compute.scratch = newBuffer
  end if
  arena = compute.scratch.handle
  header = bytes(8)
  raw.writeU32LE(header, 4, 1)
  written = driver.write(arena, 0, nativeBytesPtr(header), 8)
  written = driver.write(arena, 32, nativeBytesPtr(input), len(input))
  kernel = compute.kernel("project" + str(matrix.kind))
  parameters = bytes(64)
  raw.writeU32LE(parameters, 0, 8)
  raw.writeU32LE(parameters, 8, width)
  raw.writeU32LE(parameters, 16, output)
  raw.writeU32LE(parameters, 20, width)
  offset = 8 + width
  for each part in matrix.graphParts
    raw.writeU32LE(parameters, 4, offset)
    raw.writeU32LE(parameters, 12, part.rows)
    launched = driver.launch(kernel, part.buffer.handle, arena, parameters, 1, (part.rows + 3) div 4, 1, 32, 4)
    offset = offset + part.rows
  end for
  result = bytes(output * 4)
  read = driver.read(arena, (8 + width) * 4, result, len(result))
  return result
end function

struct Step
  kernel
  batchKernel
  backing
  parameters
  x
  y
  perToken
  localX
  localY
  maxGroupsX
end struct

struct Graph
  compute
  plan
  arena
  states
  recurrent
  body
  head
  sampling
  savedPositions
  closed
  sequence
  sequenceGroups
  sequenceMode
  ownedKernels

  function run(position, count, input, hidden, wantLogits, selection)
    if this.closed or this.compute.driver is void then return error(DEVICE_ERROR, "GPU decoder is closed") end if
    if not this.compute.mutex.acquire() then return error(DEVICE_ERROR, "could not lock GPU") end if
    result = try(_run(this, position, count, input, hidden, wantLogits, selection))
    this.compute.mutex.release()
    return result
  end function

  function snapshot(position)
    if not this.compute.mutex.acquire() then return error(DEVICE_ERROR, "could not lock GPU") end if
    slot = (position div 32) % plan.CHECKPOINTS
    saved = try(_checkpoint(this, slot, false))
    if typeof(saved) != "error" then this.savedPositions[slot] = position end if
    this.compute.mutex.release()
    if typeof(saved) == "error" then return saved end if
    return position
  end function

  function restore(position)
    slot = (position div 32) % plan.CHECKPOINTS
    if this.savedPositions[slot] != position then return error(DEVICE_ERROR, "expired GPU decoder checkpoint") end if
    if not this.compute.mutex.acquire() then return error(DEVICE_ERROR, "could not lock GPU") end if
    restored = try(_checkpoint(this, slot, true))
    this.compute.mutex.release()
    return restored
  end function

  function close()
    if this.closed or this.compute.driver is void then return true end if
    if not this.compute.mutex.acquire() then return error(DEVICE_ERROR, "could not lock GPU") end if
    entered = try(this.compute.driver.enter())
    if typeof(entered) != "error" then _releaseGraph(this) end if
    this.compute.mutex.release()
    return entered
  end function
end struct

function _initialize(graph)
  compute = graph.compute
  driver = compute.driver
  entered = driver.enter()
  graph.arena = compute.allocate(graph.plan.arenaWords * 4)
  for each spec in graph.plan.states
    size = spec.words * 4
    allocated = size
    if spec.recurrent then allocated = size * (plan.CHECKPOINTS + 1) end if
    state = compute.allocate(allocated)
    graph.states = graph.states + [state]
    if spec.recurrent then
      graph.recurrent = graph.recurrent + [[state, size]]
      filled = driver.zero(state.handle, size)
    end if
  end for
  for each initial in graph.plan.initialization
    chunk = initial[1]
    written = driver.write(graph.arena.handle, initial[0] * 4, nativeBytesPtr(chunk), len(chunk))
  end for
  graph.body = _compileSteps(graph, graph.plan.body)
  graph.head = _compileSteps(graph, graph.plan.head)
  graph.sampling = _compileSteps(graph, graph.plan.sampling)
  return true
end function

function _releaseGraph(graph)
#if defined(MLLM_MINILANG_CUDA)
  if graph.compute.backend == "cuda" and graph.sequence != 0 then graph.compute.driver.releaseSequence(graph.sequence) end if
#endif
  for each kernel in graph.ownedKernels
    graph.compute.driver.releaseKernel(kernel)
  end for
  if graph.arena is not void then graph.compute.release(graph.arena) end if
  for each state in graph.states
    graph.compute.release(state)
  end for
  graph.closed = true
end function

function _compileSteps(graph, dispatches)
  if len(dispatches) == 0 then return [] end if
  steps = array(len(dispatches))
  for i = 0 to len(steps) - 1
    dispatch = dispatches[i]
    operation = dispatch.operation
    buffer = dispatch.backing
    if buffer is void then buffer = graph.arena
    else if typeof(buffer) == "int" then buffer = graph.states[buffer] end if
    localX = 64
    localY = 1
    x = dispatch.groupsX
    y = dispatch.groupsY
    maxGroupsX = 0
    parameters = dispatch.parameters
    batchName = ""
    name = ""
    if operation >= ops.EMBEDDING then
      parameters = bytes(64)
      copyBytes(parameters, 0, dispatch.parameters, 0, 64)
      raw.writeU32LE(parameters, 60, operation - ops.EMBEDDING)
      name = "embedding"
    else if operation == ops.DOT_PROJECT + gguf.TYPE_Q8_0 then
      name = "dot8"
      localX = 32
      localY = 8
      y = (y + 1) div 2
    else if operation < ops.RMS then
      kind = str(operation - ops.PROJECT)
      name = "project" + kind
      if dispatch.perToken and graph.plan.batch > 1 then batchName = "batch" + kind end if
      localX = 32
      localY = 4
    else if operation == ops.AUDIO_CONV_F32 or operation == ops.AUDIO_CONV_F16 then
      name = "audio_conv_f32"
      if operation == ops.AUDIO_CONV_F16 then name = "audio_conv_f16" end if
      localX = 32
      localY = 4
    else if operation == ops.AUDIO_LAYER_NORM then name = "audio_layer_norm"
    else if operation == ops.AUDIO_GELU then name = "audio_gelu"
    else
      names = ["rms_norm", "l2_norm", "rotary", "residual", "feed_gate", "convolution", "recurrent_delta", "delta_gate", "kv_append", "attention_scores", "attention_softmax", "attention_values", "best_token", "quant_input", "best_part", "expert_project", "bias", "expert_route", "expert_gate", "expert_mix", "expert_dot", "expert_gate_dot", "rotary_kv_half", "attention_tile", "attention_merge", "norm_packed", "qkv_dot", "candidate_cutoff", "candidate_gather", "residual_norm"]
      name = names[operation - ops.RMS]
      if operation == ops.SOFTMAX then x = graph.plan.heads end if
      if operation == ops.EXPERT_PROJECT then localX = 32 localY = 4 end if
      if operation == ops.EXPERT_DOT or operation == ops.EXPERT_GATE_DOT or operation == ops.QKV_DOT then
        localX = 32
        localY = 8
        y = (y + 1) div 2
      end if
      if operation == ops.QUANT_INPUT then localX = 32 localY = 4 y = (y + 3) div 4 end if
      if operation == ops.NORM_PACKED then localX = 32 localY = 8 end if
      if operation == ops.ATTENTION_TILE then
        localX = 32
        localY = 4
        window = raw.readU32LE(parameters, 11 * 4)
        maxGroupsX = (window + ops.ATTENTION_TILE_SIZE - 1) div ops.ATTENTION_TILE_SIZE
      end if
    end if
    kernel = _stepKernel(graph, name, buffer, parameters)
    batch = void
    if batchName != "" then batch = _stepKernel(graph, batchName, buffer, parameters) end if
    steps[i] = Step(kernel, batch, buffer.handle, parameters, x, y, dispatch.perToken, localX, localY, maxGroupsX)
  end for
  return steps
end function

function _stepKernel(graph, name, buffer, parameters)
#if defined(MLLM_MINILANG_OPENCL)
  if graph.compute.backend == "opencl" then
    driver = graph.compute.driver
    kernel = driver.kernel(name)
    graph.ownedKernels = graph.ownedKernels + [kernel]
    bound = driver.bind(kernel, buffer.handle, graph.arena.handle, parameters)
    return kernel
  end if
#endif
  return graph.compute.kernel(name)
end function

function _dispatch(compute, arena, steps, position, count, limit)
  if limit <= 0 then return true end if
  driver = compute.driver
  for i = 0 to limit - 1
    step = steps[i]
    x = step.x
    if x == 0 then x = (position + count + 63) div 64 end if
    if step.maxGroupsX > 0 then x = math.min(x, step.maxGroupsX) end if
    z = 1
    kernel = step.kernel
    if step.perToken then
      z = count
      if count > 1 and step.batchKernel is not void then
        kernel = step.batchKernel
        z = (count + 3) div 4
      end if
    end if
#if defined(MLLM_MINILANG_OPENCL)
    if compute.backend == "opencl" then
      launched = driver.launchBound(kernel, x, step.y, z, step.localX, step.localY)
      continue
    end if
#endif
    launched = driver.launch(kernel, step.backing, arena, step.parameters, x, step.y, z, step.localX, step.localY)
  end for
  return true
end function

function _launch(graph, position, count, wantLogits, mode)
#if defined(MLLM_MINILANG_CUDA)
  driver = graph.compute.driver
  if graph.compute.backend == "cuda" and wantLogits and count == 1 and graph.sequenceGroups >= 0 then
    groups = position div 64 + 1
    if groups > graph.sequenceGroups or mode != graph.sequenceMode then
      // Grow the captured launch range geometrically. Attention kernels guard
      // the actual token count so the same sequence also handles rewinds.
      if groups > graph.sequenceGroups then groups = math.max(groups, graph.sequenceGroups * 2) end if
      if graph.sequence != 0 then driver.releaseSequence(graph.sequence) graph.sequence = 0 end if
      begun = try(driver.beginSequence())
      if typeof(begun) != "error" then
        recorded = try(_recordPass(graph, groups * 64 - 1, count, wantLogits, mode))
        captured = try(driver.finishSequence(typeof(recorded) != "error"))
        if typeof(recorded) == "error" then return recorded end if
        if typeof(captured) != "error" then
          graph.sequence = captured
          graph.sequenceGroups = groups
          graph.sequenceMode = mode
        end if
      end if
      if graph.sequence == 0 then graph.sequenceGroups = -1 end if
    end if
    if graph.sequence != 0 then return driver.dispatchSequence(graph.sequence) end if
  end if
#endif
  return _recordPass(graph, position, count, wantLogits, mode)
end function

function _recordPass(graph, position, count, wantLogits, mode)
  driver = graph.compute.driver
  arena = graph.arena.handle
  launched = _dispatch(graph.compute, arena, graph.body, position, count, len(graph.body))
  if not wantLogits then return true end if
  limit = len(graph.head)
  if mode == 0 then limit -= 2 end if
  if mode == 2 then limit -= 1 end if
  launched = _dispatch(graph.compute, arena, graph.head, position, 1, limit)
  if mode == 2 then return _dispatch(graph.compute, arena, graph.sampling, position, 1, len(graph.sampling)) end if
  return launched
end function

function _run(graph, position, count, input, hidden, wantLogits, selection)
  driver = graph.compute.driver
  entered = driver.enter()
  arena = graph.arena.handle
  inputBytes = graph.plan.input * 4
  hiddenBytes = graph.plan.hidden * 4
  mode = 0
  if typeof(selection) == "int" and graph.plan.candidateOutput > 0 then mode = 2
  else if selection then mode = 1 end if
  if graph.plan.input == 8 and graph.plan.hidden == 8 + graph.plan.batch * ops.INPUT_WORDS then
    size = inputBytes + len(input)
    if hidden is not void then size = hiddenBytes + len(hidden) end if
    upload = bytes(size)
    raw.writeU32LE(upload, 0, position)
    raw.writeU32LE(upload, 4, count)
    if mode == 2 then raw.writeU32LE(upload, 8, selection) end if
    copyBytes(upload, inputBytes, input, 0, len(input))
    if hidden is not void then copyBytes(upload, hiddenBytes, hidden, 0, len(hidden)) end if
    written = driver.write(arena, 0, nativeBytesPtr(upload), size)
  else
    header = bytes(8)
    if mode == 2 then header = bytes(12) end if
    raw.writeU32LE(header, 0, position)
    raw.writeU32LE(header, 4, count)
    if mode == 2 then raw.writeU32LE(header, 8, selection) end if
    written = driver.write(arena, 0, nativeBytesPtr(header), len(header))
    written = driver.write(arena, inputBytes, nativeBytesPtr(input), len(input))
    if hidden is not void then written = driver.write(arena, hiddenBytes, nativeBytesPtr(hidden), len(hidden)) end if
  end if
  launched = _launch(graph, position, count, wantLogits, mode)
  if not wantLogits then return driver.finish() end if
  if mode == 1 then
    best = bytes(4)
    read = driver.read(arena, graph.plan.best * 4, best, 4)
    return raw.readU32LE(best, 0)
  end if
  if mode == 2 then
    data = bytes((2 + plan.CANDIDATE_CAPACITY * 2) * 4)
    read = driver.read(arena, graph.plan.candidateOutput * 4, data, len(data))
    retained = raw.readU32LE(data, 0)
    if retained >= selection and retained <= plan.CANDIDATE_CAPACITY then return plan.CandidateLogits(data) end if
  end if
  result = bytes(graph.plan.vocabularySize * 4)
  read = driver.read(arena, graph.plan.logits * 4, result, len(result))
  return result
end function

function _checkpoint(graph, slot, restore)
  driver = graph.compute.driver
  entered = driver.enter()
  for each recurrent in graph.recurrent
    state = recurrent[0]
    size = recurrent[1]
    source = 0
    destination = (slot + 1) * size
    if restore then
      source = destination
      destination = 0
    end if
    copied = driver.copy(state.handle, destination, source, size)
  end for
  return driver.finish()
end function
