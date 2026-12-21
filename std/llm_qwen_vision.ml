// SPDX-License-Identifier: Apache-2.0
package std.llm_qwen_vision

import std.array as arrays
import std.llm_gguf as gguf
#if TARGET_OS == "windows"
import std.llm_image_windows as images
#else
import std.llm_image_linux as images
#endif
import std.llm_llama_cpu as cpu
import std.llm_tensor as tensor
import std.math as math

const VISION_ERROR = 1796

struct Projection
  states
  columns
  rows
end struct

struct Linear
  weights
  bias

  function apply(input)
    values = this.weights.multiply(input)
    for i = 0 to len(values) - 1
      values[i] = values[i] + this.bias[i]
    end for
    return values
  end function
end struct

struct Norm
  weight
  bias
  epsilon

  function apply(input)
    n = len(input)
    mean = 0.0
    for i = 0 to n - 1
      mean = mean + input[i]
    end for
    mean = mean / n
    variance = 0.0
    for i = 0 to n - 1
      centered = input[i] - mean
      variance = variance + centered * centered
    end for
    scale = 1.0 / math.sqrt(variance / n + this.epsilon)
    result = array(n)
    for i = 0 to n - 1
      result[i] = (input[i] - mean) * scale * this.weight[i] + this.bias[i]
    end for
    return result
  end function
end struct

struct Block
  norm1
  norm2
  qkv
  outProjection
  up
  down
end struct

struct Projector
  patchSize
  width
  heads
  patch0
  patch1
  patchBias
  positions
  positionGrid
  mean
  deviations
  blocks
  post
  projectUp
  projectDown
  maximum

  function encode(path)
    return this.encodeForPrompt(path, 0)
  end function

  function encodeForPrompt(path, deadline)
    image = images.load(path, this.maximum, this.patchSize * 2)
    cols = image.width div this.patchSize
    rows = image.height div this.patchSize
    patches = cols * rows
    states = array(patches)
    position = array(patches)
    index = 0
    for groupY = 0 to (rows div 2) - 1
      if cpu.prefillInterrupted(deadline) then return end if
      for groupX = 0 to (cols div 2) - 1
        for dy = 0 to 1
          for dx = 0 to 1
            x = 2 * groupX + dx
            y = 2 * groupY + dy
            vector = _patch(image, this.patchSize, x, y, this.mean, this.deviations)
            a = this.patch0.multiply(vector)
            b = this.patch1.multiply(vector)
            pos = _positionEmbedding(this, x, y, cols, rows)
            for i = 0 to this.width - 1
              a[i] = a[i] + b[i] + this.patchBias[i] + pos[i]
            end for
            states[index] = a
            position[index] = [y, x]
            index = index + 1
          end for
        end for
      end for
    end for
    headWidth = this.width div this.heads
    phase = _rotations(position, headWidth)
    for each layer in this.blocks
      if cpu.prefillInterrupted(deadline) then return end if
      evaluated = _block(layer, states, phase, this.heads, headWidth, this.width)
    end for
    projected = array(patches div 4)
    for group = 0 to len(projected) - 1
      if cpu.prefillInterrupted(deadline) then return end if
      joined = array(this.width * 4)
      for j = 0 to 3
        normalized = this.post.apply(states[group * 4 + j])
        copyArray(joined, j * this.width, normalized, 0, this.width)
      end for
      hidden = this.projectUp.apply(joined)
      _gelu(hidden)
      projected[group] = this.projectDown.apply(hidden)
    end for
    return Projection(projected, cols div 2, rows div 2)
  end function
end struct

function _gelu(values)
  for i = 0 to len(values) - 1
    x = values[i]
    if x < -10.0 then
      values[i] = 0.0
    else if x < 10.0 then
      values[i] = 0.5 * x * (1.0 + math.tanh(0.7978845608028654 * x * (1.0 + 0.044715 * x * x)))
    end if
  end for
end function

function _patch(image, patchSize, x, y, mean, deviations)
  size = patchSize * patchSize
  data = array(size * 3)
  pixels = image.bgra
  for channel = 0 to 2
    for row = 0 to patchSize - 1
      offset = ((y * patchSize + row) * image.width + x * patchSize) * 4
      for col = 0 to patchSize - 1
        value = pixels[offset + col * 4 + 2 - channel] / 255.0
        data[channel * size + row * patchSize + col] = (value - mean[channel]) / deviations[channel]
      end for
    end for
  end for
  return data
end function

function _positionEmbedding(projector, x, y, cols, rows)
  grid = projector.positionGrid
  fx = x * (grid - 1.0) / (cols - 1.0)
  fy = y * (grid - 1.0) / (rows - 1.0)
  x0 = math.floorInt(fx)
  y0 = math.floorInt(fy)
  x1 = math.min(x0 + 1, grid - 1)
  y1 = math.min(y0 + 1, grid - 1)
  leftTop = projector.positions.row(y0 * grid + x0)
  rightTop = projector.positions.row(y0 * grid + x1)
  leftBottom = projector.positions.row(y1 * grid + x0)
  rightBottom = projector.positions.row(y1 * grid + x1)
  dx = fx - x0
  dy = fy - y0
  for i = 0 to projector.width - 1
    top = leftTop[i] * (1.0 - dx) + rightTop[i] * dx
    bottom = leftBottom[i] * (1.0 - dx) + rightBottom[i] * dx
    leftTop[i] = top * (1.0 - dy) + bottom * dy
  end for
  return leftTop
end function

function _rotations(positions, headWidth)
  half = headWidth div 2
  quarter = headWidth div 4
  frequencies = array(quarter)
  for i = 0 to quarter - 1
    frequencies[i] = math.pow(10000.0, -2.0 * i / half)
  end for
  phase = array(len(positions))
  for i = 0 to len(positions) - 1
    sine = array(half)
    cosine = array(half)
    for j = 0 to half - 1
      coordinate = positions[i][j div quarter]
      angle = coordinate * frequencies[j % quarter]
      sine[j] = math.sin(angle)
      cosine[j] = math.cos(angle)
    end for
    phase[i] = [sine, cosine]
  end for
  return phase
end function

function _rotate(qkv, phase, heads, headWidth, width)
  half = headWidth div 2
  for layer = 0 to 1
    for head = 0 to heads - 1
      offset = layer * width + head * headWidth
      for j = 0 to half - 1
        a = qkv[offset + j]
        b = qkv[offset + j + half]
        qkv[offset + j] = a * phase[1][j] - b * phase[0][j]
        qkv[offset + j + half] = a * phase[0][j] + b * phase[1][j]
      end for
    end for
  end for
end function

function _attend(vectors, query, heads, headWidth, width)
  output = array(width, 0.0)
  count = len(vectors)
  scores = array(count)
  scale = 1.0 / math.sqrt(headWidth)
  for head = 0 to heads - 1
    start = head * headWidth
    peak = void
    for key = 0 to count - 1
      vector = vectors[key]
      dot = 0.0
      for i = start to start + headWidth - 1
        dot = dot + query[i] * vector[width + i]
      end for
      dot = dot * scale
      scores[key] = dot
      if peak is void or dot > peak then peak = dot end if
    end for
    denominator = 0.0
    for key = 0 to count - 1
      scores[key] = math.exp(scores[key] - peak)
      denominator = denominator + scores[key]
    end for
    for key = 0 to count - 1
      probability = scores[key] / denominator
      vector = vectors[key]
      for i = start to start + headWidth - 1
        output[i] = output[i] + probability * vector[width * 2 + i]
      end for
    end for
  end for
  return output
end function

function _block(layer, states, phase, heads, headWidth, width)
  count = len(states)
  vectors = array(count)
  for i = 0 to count - 1
    input = layer.norm1.apply(states[i])
    qkv = layer.qkv.apply(input)
    _rotate(qkv, phase[i], heads, headWidth, width)
    vectors[i] = qkv
  end for
  for i = 0 to count - 1
    attended = _attend(vectors, vectors[i], heads, headWidth, width)
    projected = layer.outProjection.apply(attended)
    cpu.addResidual(states[i], projected)
    input = layer.norm2.apply(states[i])
    expanded = layer.up.apply(input)
    _gelu(expanded)
    projected = layer.down.apply(expanded)
    cpu.addResidual(states[i], projected)
  end for
  return true
end function

function _linear(file, compute, name, input, output)
  weights = tensor.load(file, name + ".weight", input, output)
  bias = tensor.vector(file, name + ".bias", output)
  uploaded = weights.upload(compute, false)
  return Linear(weights, bias)
end function

function _norm(file, name, width, epsilon)
  weight = tensor.vector(file, name + ".weight", width)
  bias = tensor.vector(file, name + ".bias", width)
  return Norm(weight, bias, epsilon)
end function

function _patchWeights(file, compute, name, patch, width)
  weight = file.tensor(name)
  dims = weight.dimensions
  kind = weight.kind
  if len(dims) != 4 or dims[0] != patch or dims[1] != patch or dims[2] != 3 or dims[3] != width or (kind != gguf.TYPE_F32 and kind != gguf.TYPE_F16 and kind != gguf.TYPE_BF16) then
    return error(VISION_ERROR, "unsupported Qwen patch tensor")
  end if
  data = file.readTensor(weight)
  matrix = tensor.Matrix(patch * patch * 3, width, weight.kind, len(data) div width, data, void)
  uploaded = matrix.upload(compute, false)
  return matrix
end function

function _read(file, compute, decoderWidth)
  if file.scalar("clip.projector_type", "") != "qwen3vl_merger" or not file.scalar("clip.has_vision_encoder", false) then
    return error(VISION_ERROR, "expected a Qwen3.5 image projector GGUF")
  end if
  width = cpu.positiveInteger(file, "clip.vision.embedding_length", 4096, 0)
  count = cpu.positiveInteger(file, "clip.vision.block_count", 64, 0)
  heads = cpu.positiveInteger(file, "clip.vision.attention.head_count", 64, 0)
  patch = cpu.positiveInteger(file, "clip.vision.patch_size", 32, 0)
  trained = cpu.positiveInteger(file, "clip.vision.image_size", 4096, 0)
  ffn = cpu.positiveInteger(file, "clip.vision.feed_forward_length", 32768, 0)
  epsilon = file.scalar("clip.vision.attention.layer_norm_epsilon", 0.000001)
  if file.scalar("clip.vision.spatial_merge_size", 2) != 2 or file.scalar("clip.vision.projection_dim", 0) != decoderWidth or width % (heads * 4) != 0 or trained % patch != 0 or epsilon <= 0 then
    return error(VISION_ERROR, "incompatible Qwen image projector dimensions")
  end if
  mean = file.values("clip.vision.image_mean")
  deviations = file.values("clip.vision.image_std")
  if len(mean) != 3 or len(deviations) != 3 or deviations[0] <= 0 or deviations[1] <= 0 or deviations[2] <= 0 then
    return error(VISION_ERROR, "invalid image normalization")
  end if
  grid = trained div patch
  a = _patchWeights(file, compute, "v.patch_embd.weight", patch, width)
  b = _patchWeights(file, compute, "v.patch_embd.weight.1", patch, width)
  patchBias = tensor.vector(file, "v.patch_embd.bias", width)
  positions = tensor.load(file, "v.position_embd.weight", width, grid * grid)
  blocks = array(count)
  for i = 0 to count - 1
    prefix = "v.blk." + str(i) + "."
    norm1 = _norm(file, prefix + "ln1", width, epsilon)
    norm2 = _norm(file, prefix + "ln2", width, epsilon)
    qkv = _linear(file, compute, prefix + "attn_qkv", width, 3 * width)
    outProjection = _linear(file, compute, prefix + "attn_out", width, width)
    up = _linear(file, compute, prefix + "ffn_up", width, ffn)
    down = _linear(file, compute, prefix + "ffn_down", ffn, width)
    blocks[i] = Block(norm1, norm2, qkv, outProjection, up, down)
  end for
  post = _norm(file, "v.post_ln", width, epsilon)
  projectUp = _linear(file, compute, "mm.0", width * 4, width * 4)
  projectDown = _linear(file, compute, "mm.2", width * 4, decoderWidth)
  // The reference project uses larger images. Bound the scalar attention in
  // this build until vision attention has a batched Vulkan implementation.
  maximum = math.max(patch * 2, (192 div (patch * 2)) * (patch * 2))
  return Projector(patch, width, heads, a, b, patchBias, positions, grid, mean, deviations, blocks, post, projectUp, projectDown, maximum)
end function

function open(path, compute, decoderWidth)
  file = gguf.open(path)
  loaded = try(_read(file, compute, decoderWidth))
  closed = try(file.close())
  if typeof(loaded) == "error" then return loaded end if
  if typeof(closed) == "error" then return closed end if
  return loaded
end function
