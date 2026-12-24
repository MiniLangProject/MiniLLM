// SPDX-License-Identifier: Apache-2.0
package std.llm_qwen_audio

import std.ds.list as lists
#if TARGET_OS == "windows"
import std.llm_audio_windows as audioInput
#else
import std.llm_audio_linux as audioInput
#endif
import std.llm_gguf as gguf
import std.llm_llama_cpu as cpu
import std.llm_qwen_vision as nn
import std.llm_tensor as tensor
import std.concurrent.thread_pool as workers
import std.llm_gpu_plan as gpuPlan
import std.llm_spirv_graph as shaders
import std.llm_qwen_gpu as gpuDecoder
import std.bytes as raw
import std.math as math

const AUDIO_ERROR = 1797
const FFT_SIZE = 400
const SPECTRUM = 201
const MEL_COUNT = 128
const CHUNK_FRAMES = 100
const WINDOW_FRAMES = 800

struct Grid
  frames
  frequencies
  channels
  cells
end struct

struct Conv
  weights
  bias

  function apply(grid)
    frames = (grid.frames + 1) div 2
    frequencies = (grid.frequencies + 1) div 2
    cells = array(frames * frequencies)
    window = array(grid.channels * 9)
    for y = 0 to frequencies - 1
      for x = 0 to frames - 1
        for dy = 0 to 2
          for dx = 0 to 2
            px = x * 2 + dx - 1
            py = y * 2 + dy - 1
            tap = dy * 3 + dx
            if px < 0 or py < 0 or px >= grid.frames or py >= grid.frequencies then
              for c = 0 to grid.channels - 1
                window[c * 9 + tap] = 0.0
              end for
            else
              value = grid.cells[py * grid.frames + px]
              for c = 0 to grid.channels - 1
                window[c * 9 + tap] = value[c]
              end for
            end if
          end for
        end for
        values = this.weights.multiply(window)
        cpu.addResidual(values, this.bias)
        _geluErf(values)
        cells[y * frames + x] = values
      end for
    end for
    return Grid(frames, frequencies, len(this.bias), cells)
  end function
end struct

struct Block
  norm1
  norm2
  query
  key
  value
  output
  up
  down
end struct

struct Projector
  dft
  filters
  convolutions
  convProjection
  positions
  blocks
  post
  up
  down
  width
  heads
  frontend
  encoder

  function encode(path)
    return this.encodeForPrompt(path, 0)
  end function

  function encodeForPrompt(path, deadline)
    samples = audioInput.load(path)
    return this.encodeSamplesForPrompt(samples, deadline)
  end function

  function encodeSamples(samples)
    return this.encodeSamplesForPrompt(samples, 0)
  end function

  function encodeSamplesForPrompt(samples, deadline)
    features = _mel(this.dft, this.filters, samples, deadline)
    if features is void then return end if
    pool = void
#if TARGET_OS == "windows"
    // The Windows build uses concurrent GC while these workers are alive.
    if this.encoder is void and len(features) >= 400 then pool = try(workers.ThreadPool.new(4)) end if
    if typeof(pool) == "error" then pool = void end if
#endif
    encoded = try(_encodeFeatures(this, features, pool, deadline))
    if pool is not void then pool.close() end if
    return encoded
  end function
end struct

function _encodeFeatures(projector, features, pool, deadline)
  tokens = lists.List.new()
  start = 0
  while start < len(features)
    size = math.min(WINDOW_FRAMES, len(features) - start)
    states = _encodeWindow(projector, features, start, size, pool, deadline)
    if states is void then return end if
    tokens.addAll(states)
    start = start + size
  end while
  return nn.Projection(tokens.toArray(), 0, 0)
end function

function _erf(value)
  sign = 1.0
  if value < 0 then sign = -1.0 end if
  x = math.abs(value)
  if x > 8.0 then return sign end if
  t = 1.0 / (1.0 + 0.3275911 * x)
  polynomial = (((((1.061405429 * t - 1.453152027) * t) + 1.421413741) * t - 0.284496736) * t + 0.254829592) * t
  return sign * (1.0 - polynomial * math.exp(-x * x))
end function

function _geluErf(values)
  for i = 0 to len(values) - 1
    x = values[i]
    values[i] = 0.5 * x * (1.0 + _erf(x * 0.7071067811865475))
  end for
end function

function _dft(compute)
  values = array(FFT_SIZE * SPECTRUM * 2)
  window = array(FFT_SIZE)
  for i = 0 to FFT_SIZE - 1
    window[i] = 0.5 * (1.0 - math.cos(6.283185307179586 * i / FFT_SIZE))
  end for
  for frequency = 0 to SPECTRUM - 1
    real = frequency * FFT_SIZE
    imaginary = (frequency + SPECTRUM) * FFT_SIZE
    for i = 0 to FFT_SIZE - 1
      angle = 6.283185307179586 * ((frequency * i) % FFT_SIZE) / FFT_SIZE
      values[real + i] = window[i] * math.cos(angle)
      values[imaginary + i] = window[i] * math.sin(angle)
    end for
  end for
  packed = tensor.packFloat32(values)
  matrix = tensor.Matrix(FFT_SIZE, SPECTRUM * 2, gguf.TYPE_F32, FFT_SIZE * 4, packed, void)
  uploaded = matrix.upload(compute, false)
  return matrix
end function

function _filters()
  step = math.ln(6.4) / 27.0
  maxMel = 15.0 + math.ln(8.0) / step
  edges = array(MEL_COUNT + 2)
  for i = 0 to len(edges) - 1
    mel = maxMel * i / (MEL_COUNT + 1)
    if mel < 15.0 then edges[i] = mel / 0.015
    else edges[i] = 1000.0 * math.exp((mel - 15.0) * step) end if
  end for
  filters = array(MEL_COUNT)
  for i = 0 to MEL_COUNT - 1
    left = edges[i]
    center = edges[i + 1]
    right = edges[i + 2]
    weights = lists.List.new()
    start = math.ceilInt(left / 40.0)
    stop = math.min(SPECTRUM - 1, math.floorInt(right / 40.0))
    k = start
    while k <= stop
      hz = k * 40.0
      rise = (hz - left) / (center - left)
      fall = (right - hz) / (right - center)
      weights.add(math.max(0.0, math.min(rise, fall)) * 2.0 / (right - left))
      k = k + 1
    end while
    filters[i] = [start, weights.toArray()]
  end for
  return filters
end function

function _mel(dft, filters, samples, deadline)
  count = math.max(1, len(samples) div 160)
  features = array(count)
  window = array(FFT_SIZE)
  power = array(SPECTRUM)
  peak = void
  for frame = 0 to count - 1
    if cpu.prefillInterrupted(deadline) then return end if
    for i = 0 to FFT_SIZE - 1
      index = frame * 160 + i - (FFT_SIZE div 2)
      if index < 0 then index = -index end if
      if index >= len(samples) then index = 2 * len(samples) - 2 - index end if
      value = 0.0
      if index >= 0 and index < len(samples) then value = samples[index] end if
      window[i] = value
    end for
    spectrum = dft.multiply(window)
    for i = 0 to SPECTRUM - 1
      power[i] = spectrum[i] * spectrum[i] + spectrum[SPECTRUM + i] * spectrum[SPECTRUM + i]
    end for
    row = array(MEL_COUNT)
    for i = 0 to MEL_COUNT - 1
      sum = 0.0
      offset = filters[i][0]
      for each factor in filters[i][1]
        sum = sum + power[offset] * factor
        offset = offset + 1
      end for
      value = math.log10(math.max(sum, 0.0000000001))
      row[i] = value
      if peak is void or value > peak then peak = value end if
    end for
    features[frame] = row
  end for
  for each row in features
    if cpu.prefillInterrupted(deadline) then return end if
    for i = 0 to MEL_COUNT - 1
      row[i] = (math.max(row[i], peak - 8.0) + 4.0) / 4.0
    end for
  end for
  return features
end function

function _encodeChunk(projector, features, start, size)
  if projector.frontend is not void then return _encodeGpuChunk(projector, features, start, size) end if
  cells = array(CHUNK_FRAMES * MEL_COUNT)
  for y = 0 to MEL_COUNT - 1
    for x = 0 to CHUNK_FRAMES - 1
      value = 0.0
      if x < size then value = features[start + x][y] end if
      cells[y * CHUNK_FRAMES + x] = [value]
    end for
  end for
  grid = Grid(CHUNK_FRAMES, MEL_COUNT, 1, cells)
  for each convolution in projector.convolutions
    grid = convolution.apply(grid)
  end for
  frames = (size + 7) div 8
  states = array(frames)
  flat = array(grid.frequencies * grid.channels)
  for x = 0 to frames - 1
    for y = 0 to grid.frequencies - 1
      values = grid.cells[y * grid.frames + x]
      for c = 0 to grid.channels - 1
        flat[c * grid.frequencies + y] = values[c]
      end for
    end for
    state = projector.convProjection.multiply(flat)
    positional = projector.positions.row(x)
    cpu.addResidual(state, positional)
    states[x] = state
  end for
  return states
end function

function _encodeGpuChunk(projector, features, start, size)
  input = array(CHUNK_FRAMES * MEL_COUNT, 0.0)
  for y = 0 to MEL_COUNT - 1
    for x = 0 to size - 1
      input[y * CHUNK_FRAMES + x] = features[start + x][y]
    end for
  end for
  frames = (size + 7) div 8
  packed = tensor.packFloat32(input)
  result = projector.frontend.run(0, frames, packed, void, true, false)
  states = array(frames)
  stride = projector.width * 4
  for x = 0 to frames - 1
    state = tensor.unpackFloat32(slice(result, x * stride, stride))
    cpu.addResidual(state, projector.positions.row(x))
    states[x] = state
  end for
  return states
end function

function _constants(values)
  packed = bytes(shaders.PUSH_WORDS * 4)
  for i = 0 to len(values) - 1
    raw.writeU32LE(packed, i * 4, values[i])
  end for
  return packed
end function

function _geluWords()
  packed = tensor.packFloat32([0.7071067811865475, 0.5, 0.3275911, 1.061405429, -1.453152027, 1.421413741, -0.284496736, 0.254829592])
  words = array(len(packed) div 4)
  for i = 0 to len(words) - 1
    words[i] = raw.readU32LE(packed, i * 4)
  end for
  return words
end function

function _tapOffsets(input, zero, frames, frequencies, channels, outFrames, outFrequencies)
  table = bytes(outFrames * outFrequencies * 9 * 4)
  offset = 0
  for y = 0 to outFrequencies - 1
    for x = 0 to outFrames - 1
      for dy = 0 to 2
        py = y * 2 + dy - 1
        for dx = 0 to 2
          px = x * 2 + dx - 1
          pixel = zero
          if px >= 0 and px < frames and py >= 0 and py < frequencies then
            pixel = input + (py * frames + px) * channels
          end if
          raw.writeU32LE(table, offset, pixel)
          offset += 4
        end for
      end for
    end for
  end for
  return table
end function

// Keep convolution intermediates on the GPU and project the final frames
// in the same submission. The portable path handles other weight layouts.
function _frontendGraph(compute, convolutions, projection)
  input = 8
  frames = CHUNK_FRAMES
  frequencies = MEL_COUNT
  channels = 1
  source = input
  cursor = source + frames * frequencies
  initial = []
  steps = []
  coefficients = _geluWords()
  for i = 0 to len(convolutions) - 1
    conv = convolutions[i]
    weights = conv.weights
    if len(weights.accelerator.graphParts) != 1 then return end if
    operation = shaders.AUDIO_CONV_F32
    if weights.kind == gguf.TYPE_F16 then operation = shaders.AUDIO_CONV_F16
    else if weights.kind != gguf.TYPE_F32 then return end if
    outFrames = (frames + 1) div 2
    outFrequencies = (frequencies + 1) div 2
    outCells = outFrames * outFrequencies
    zero = cursor
    taps = zero + channels
    bias = taps + outCells * 9
    output = bias + weights.rows
    initial = initial + [[zero, bytes(channels * 4)],
      [taps, _tapOffsets(source, zero, frames, frequencies, channels, outFrames, outFrequencies)],
      [bias, tensor.packFloat32(conv.bias)]]
    layout = 0
    if i == len(convolutions) - 1 then layout = outFrequencies end if
    parameters = _constants([taps, output, weights.width, weights.rows, bias, outFrames, layout] + coefficients)
    part = weights.accelerator.graphParts[0]
    steps = steps + [gpuPlan.GraphDispatch(operation, part.buffer, parameters, outCells, (weights.rows + 3) div 4, false, i > 0)]
    source = output
    frames = outFrames
    frequencies = outFrequencies
    channels = weights.rows
    cursor = output + outCells * channels
  end for
  output = cursor
  for each part in projection.accelerator.graphParts
    parameters = _constants([source, cursor, projection.width, part.rows, projection.rows, projection.width])
    steps = steps + [gpuPlan.GraphDispatch(shaders.PROJECT + projection.kind, part.buffer, parameters, 1, (part.rows + 3) div 4, true, cursor == output)]
    cursor += part.rows
  end for
  values = frames * projection.rows
  capacity = output + values
  if capacity * 4 > compute.storageRange then return end if
  plan = gpuPlan.GraphPlan(capacity, [], initial, steps, [], 0, frames, input, 0, output, values, 0, [], 0)
  return compute.prepareGraph(plan)
end function

function _gpuNorm(arena, norm, input, output, width)
  weights = arena.constant(norm.weight)
  bias = arena.constant(norm.bias)
  arena.dispatch(shaders.AUDIO_LAYER_NORM, void, [input, output, width, weights, bias, gpuDecoder._bits(norm.epsilon)], 1, 1, true, false, true)
end function

function _gpuLinear(arena, layer, input, output)
  arena.projectBias(layer.weights, input, output, false, true, layer.bias)
end function

function _gpuGelu(arena, input, width, coefficients)
  arena.dispatch(shaders.AUDIO_GELU, void, [input, 0, width, 0, 0, 0, 0] + coefficients, gpuDecoder._groups(width), 1, true, false, true)
end function

// The audio encoder uses dense bidirectional attention. Its entire window
// shares one activation arena, with only the input and final output copied.
function _encoderGraph(compute, projector, ffn)
  frames = ((CHUNK_FRAMES + 7) div 8) * (WINDOW_FRAMES div CHUNK_FRAMES)
  width = projector.width
  heads = projector.heads
  arena = gpuDecoder.Arena(8, frames, lists.List.new(), lists.List.new(), lists.List.new(), lists.List.new(), 0, -1, 0, 0, 0, false, compute.backend)
  input = arena.vector(width)
  normalized = arena.vector(width)
  query = arena.vector(width)
  key = arena.vector(width)
  value = arena.vector(width)
  attended = arena.vector(width)
  residual = arena.vector(width)
  scores = arena.space(frames * heads * (frames + 1))
  feed = arena.vector(ffn)
  output = arena.vector(projector.down.weights.rows)
  kv = arena.state(frames * width * 2, false)
  headWidth = width div heads
  scale = gpuDecoder._bits(1.0 / math.sqrt(headWidth))
  attention = [query, key, value, scores, attended, 0, headWidth, heads, heads, frames, scale, 0, 0, 0, 0, 1]
  coefficients = _geluWords()
  for each block in projector.blocks
    _gpuNorm(arena, block.norm1, input, normalized, width)
    _gpuLinear(arena, block.query, normalized, query)
    _gpuLinear(arena, block.key, normalized, key)
    _gpuLinear(arena, block.value, normalized, value)
    arena.dispatch(shaders.KV_APPEND, kv, attention, gpuDecoder._groups(width), 1, true, false, true)
    arena.dispatch(shaders.SCORES, kv, attention, gpuDecoder._groups(frames), heads, true, false, true)
    arena.dispatch(shaders.SOFTMAX, kv, attention, gpuDecoder._groups(heads), 1, true, false, true)
    arena.dispatch(shaders.VALUES, kv, attention, gpuDecoder._groups(width), 1, true, false, true)
    _gpuLinear(arena, block.output, attended, residual)
    arena.vectorOp(shaders.RESIDUAL, input, residual, width, input)
    _gpuNorm(arena, block.norm2, input, normalized, width)
    _gpuLinear(arena, block.up, normalized, feed)
    _gpuGelu(arena, feed, ffn, coefficients)
    _gpuLinear(arena, block.down, feed, residual)
    arena.vectorOp(shaders.RESIDUAL, input, residual, width, input)
  end for
  _gpuNorm(arena, projector.post, input, normalized, width)
  _gpuLinear(arena, projector.up, normalized, residual)
  _gpuGelu(arena, residual, width, coefficients)
  _gpuLinear(arena, projector.down, residual, output)
  if arena.nextWord * 4 > compute.storageRange or frames * width * 8 > compute.storageRange then return end if
  plan = gpuPlan.GraphPlan(arena.nextWord, arena.states.toArray(), arena.constants.toArray(), arena.body.toArray(), [], heads, frames, input, 0, output, frames * projector.down.weights.rows, 0, [], 0)
  return compute.prepareGraph(plan)
end function

function _encodeGpuWindow(projector, states, deadline)
  if cpu.prefillInterrupted(deadline) then return end if
  count = len(states)
  stride = projector.width * 4
  input = bytes(count * stride)
  for i = 0 to count - 1
    packed = tensor.packFloat32(states[i])
    copyBytes(input, i * stride, packed, 0, stride)
  end for
  if cpu.prefillInterrupted(deadline) then return end if
  result = projector.encoder.run(0, count, input, void, true, false)
  if cpu.prefillInterrupted(deadline) then return end if
  output = array(count)
  stride = projector.down.weights.rows * 4
  for i = 0 to count - 1
    output[i] = tensor.unpackFloat32(slice(result, i * stride, stride))
  end for
  return output
end function

struct AttentionWork
  vectors
  heads
  width
  first
  endAt
end struct

function _attentionTile(work)
  output = array(work.endAt - work.first)
  headWidth = work.width div work.heads
  for i = work.first to work.endAt - 1
    output[i - work.first] = nn._attend(work.vectors, work.vectors[i], work.heads, headWidth, work.width)
  end for
  return output
end function

function _attention(vectors, heads, width, pool)
  count = len(vectors)
  parts = pool.workerCount()
  jobs = array(parts)
  for i = 0 to parts - 1
    work = AttentionWork(vectors, heads, width, i * count div parts, (i + 1) * count div parts)
    jobs[i] = try(pool.submit(_attentionTile, work))
  end for
  output = array(count)
  failure = void
  for i = 0 to parts - 1
    job = jobs[i]
    jobResult = job
    if job is void then
      jobResult = try(_attentionTile(AttentionWork(vectors, heads, width, i * count div parts, (i + 1) * count div parts)))
    else if typeof(job) != "error" then
      if job.wait() then jobResult = try(job.getResult())
      else jobResult = error(AUDIO_ERROR, "audio attention worker did not finish") end if
      job.close()
    end if
    if typeof(jobResult) == "error" then failure = jobResult
    else if jobResult is void then failure = error(AUDIO_ERROR, "audio attention worker returned no samples")
    else
      first = i * count div parts
      for j = 0 to len(jobResult) - 1
        output[first + j] = jobResult[j]
      end for
    end if
  end for
  if failure is not void then return failure end if
  return output
end function

function _encodeWindow(projector, features, start, size, pool, deadline)
  states = []
  offset = 0
  while offset < size
    if cpu.prefillInterrupted(deadline) then return end if
    frames = math.min(CHUNK_FRAMES, size - offset)
    chunk = _encodeChunk(projector, features, start + offset, frames)
    states = states + chunk
    offset = offset + frames
  end while
  if cpu.prefillInterrupted(deadline) then return end if
  if projector.encoder is not void then return _encodeGpuWindow(projector, states, deadline) end if
  count = len(states)
  for each block in projector.blocks
    if cpu.prefillInterrupted(deadline) then return end if
    qkv = array(count)
    for i = 0 to count - 1
      value = block.norm1.apply(states[i])
      query = block.query.apply(value)
      key = block.key.apply(value)
      val = block.value.apply(value)
      qkv[i] = query + key + val
    end for
    attended = void
    if pool is not void and count >= 48 then attended = _attention(qkv, projector.heads, projector.width, pool) end if
    for i = 0 to count - 1
      values = void
      if attended is void then values = nn._attend(qkv, qkv[i], projector.heads, projector.width div projector.heads, projector.width)
      else values = attended[i] end if
      projected = block.output.apply(values)
      cpu.addResidual(states[i], projected)
      normalized = block.norm2.apply(states[i])
      feed = block.up.apply(normalized)
      _geluErf(feed)
      feed = block.down.apply(feed)
      cpu.addResidual(states[i], feed)
    end for
  end for
  for i = 0 to count - 1
    value = projector.post.apply(states[i])
    value = projector.up.apply(value)
    _geluErf(value)
    states[i] = projector.down.apply(value)
  end for
  return states
end function

function _convolution(file, compute, prefix, input, channels)
  descriptor = file.tensor(prefix + ".weight")
  dims = descriptor.dimensions
  if len(dims) != 4 or dims[0] != 3 or dims[1] != 3 or dims[2] != input or dims[3] != channels then
    return error(AUDIO_ERROR, "invalid audio convolution tensor")
  end if
  data = file.readTensor(descriptor)
  weights = tensor.Matrix(input * 9, channels, descriptor.kind, len(data) div channels, data, void)
  uploaded = weights.upload(compute, false)
  offset = file.tensor(prefix + ".bias")
  dims = offset.dimensions
  if len(dims) != 3 or dims[0] != 1 or dims[1] != 1 or dims[2] != channels or offset.kind != gguf.TYPE_F32 then
    return error(AUDIO_ERROR, "invalid audio convolution bias")
  end if
  values = file.readTensor(offset)
  return Conv(weights, tensor.unpackFloat32(values))
end function

function _read(file, compute, output)
  if file.scalar("clip.audio.projector_type", "") != "qwen3a" or not file.scalar("clip.has_audio_encoder", false) then
    return error(AUDIO_ERROR, "expected a Qwen3-ASR audio projector GGUF")
  end if
  width = cpu.positiveInteger(file, "clip.audio.embedding_length", 4096, 0)
  count = cpu.positiveInteger(file, "clip.audio.block_count", 64, 0)
  heads = cpu.positiveInteger(file, "clip.audio.attention.head_count", 64, 0)
  ffn = cpu.positiveInteger(file, "clip.audio.feed_forward_length", 32768, 0)
  epsilon = file.scalar("clip.audio.attention.layer_norm_epsilon", 0.00001)
  if width % heads != 0 or epsilon <= 0 or file.scalar("clip.audio.num_mel_bins", 0) != MEL_COUNT or file.scalar("clip.audio.projection_dim", 0) != output then
    return error(AUDIO_ERROR, "incompatible Qwen3-ASR projector dimensions")
  end if
  convolutions = array(3)
  channels = 1
  for i = 0 to 2
    prefix = "a.conv2d." + str(i + 1)
    descriptor = file.tensor(prefix + ".weight")
    if len(descriptor.dimensions) != 4 then return error(AUDIO_ERROR, "invalid audio convolution shape") end if
    newChannels = descriptor.dimensions[3]
    convolutions[i] = _convolution(file, compute, prefix, channels, newChannels)
    channels = newChannels
  end for
  convProjection = tensor.load(file, "a.conv_out.weight", channels * (MEL_COUNT div 8), width)
  uploaded = convProjection.upload(compute, false)
  positionTensor = file.tensor("a.position_embd.weight")
  positions = tensor.load(file, "a.position_embd.weight", width, positionTensor.dimensions[1])
  blocks = array(count)
  for i = 0 to count - 1
    prefix = "a.blk." + str(i) + "."
    norm1 = nn._norm(file, prefix + "ln1", width, epsilon)
    norm2 = nn._norm(file, prefix + "ln2", width, epsilon)
    query = nn._linear(file, compute, prefix + "attn_q", width, width)
    key = nn._linear(file, compute, prefix + "attn_k", width, width)
    value = nn._linear(file, compute, prefix + "attn_v", width, width)
    attentionOut = nn._linear(file, compute, prefix + "attn_out", width, width)
    up = nn._linear(file, compute, prefix + "ffn_up", width, ffn)
    down = nn._linear(file, compute, prefix + "ffn_down", ffn, width)
    blocks[i] = Block(norm1, norm2, query, key, value, attentionOut, up, down)
  end for
  post = nn._norm(file, "a.post_ln", width, epsilon)
  up = nn._linear(file, compute, "mm.a.mlp.1", width, width)
  down = nn._linear(file, compute, "mm.a.mlp.2", width, output)
  dft = _dft(compute)
  frontend = try(_frontendGraph(compute, convolutions, convProjection))
  if typeof(frontend) == "error" then frontend = void end if
  projector = Projector(dft, _filters(), convolutions, convProjection, positions, blocks, post, up, down, width, heads, frontend, void)
  encoder = try(_encoderGraph(compute, projector, ffn))
  if typeof(encoder) != "error" then projector.encoder = encoder end if
  return projector
end function

function open(path, compute, decoderWidth)
  file = gguf.open(path)
  loaded = try(_read(file, compute, decoderWidth))
  closed = try(file.close())
  if typeof(loaded) == "error" then return loaded end if
  if typeof(closed) == "error" then return closed end if
  return loaded
end function
