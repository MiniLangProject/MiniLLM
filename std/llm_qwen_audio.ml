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

  function encode(path)
    samples = audioInput.load(path)
    return this.encodeSamples(samples)
  end function

  function encodeSamples(samples)
    features = _mel(this.dft, this.filters, samples)
    tokens = lists.List.new()
    start = 0
    while start < len(features)
      size = math.min(WINDOW_FRAMES, len(features) - start)
      states = _encodeWindow(this, features, start, size)
      tokens.addAll(states)
      start = start + size
    end while
    return nn.Projection(tokens.toArray(), 0, 0)
  end function
end struct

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

function _mel(dft, filters, samples)
  count = math.max(1, len(samples) div 160)
  features = array(count)
  window = array(FFT_SIZE)
  power = array(SPECTRUM)
  peak = void
  for frame = 0 to count - 1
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
    for i = 0 to MEL_COUNT - 1
      row[i] = (math.max(row[i], peak - 8.0) + 4.0) / 4.0
    end for
  end for
  return features
end function

function _encodeChunk(projector, features, start, size)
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

function _encodeWindow(projector, features, start, size)
  states = []
  offset = 0
  while offset < size
    frames = math.min(CHUNK_FRAMES, size - offset)
    chunk = _encodeChunk(projector, features, start + offset, frames)
    states = states + chunk
    offset = offset + frames
  end while
  count = len(states)
  for each block in projector.blocks
    qkv = array(count)
    for i = 0 to count - 1
      value = block.norm1.apply(states[i])
      query = block.query.apply(value)
      key = block.key.apply(value)
      val = block.value.apply(value)
      qkv[i] = query + key + val
    end for
    for i = 0 to count - 1
      attended = nn._attend(qkv, qkv[i], projector.heads, projector.width div projector.heads, projector.width)
      projected = block.output.apply(attended)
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
  return Projector(dft, _filters(), convolutions, convProjection, positions, blocks, post, up, down, width, heads)
end function

function open(path, compute, decoderWidth)
  file = gguf.open(path)
  loaded = try(_read(file, compute, decoderWidth))
  closed = try(file.close())
  if typeof(loaded) == "error" then return loaded end if
  if typeof(closed) == "error" then return closed end if
  return loaded
end function
