// SPDX-License-Identifier: Apache-2.0
import std.bytes as raw
import std.llm_gguf as gguf
import std.llm_tensor as tensor
import std.llm_vulkan as vk
import std.llm_llama_cpu as cpu
import std.math as math

struct AttentionShape
  headWidth
  headCount
  kvHeadCount
end struct

function checkAttention(gpu)
  shape = AttentionShape(3, 4, 2)
  capacity = 72
  state = gpu.prepareAttention(3, 4, 2, capacity, tensor.packFloat32([1.0 / math.sqrt(3)]))
  reference = cpu.LayerCache(array(capacity), array(capacity), void)
  query = [0.2, -0.5, 0.3, -0.4, 0.2, 0.9, 0.5, 1.0, -0.2, 0.4, 1.2, 0.1]
  passed = true
  // Cross a dispatch boundary, then overwrite a past slot to test rewind.
  for step = 0 to 70
    position = step
    if step == 70 then position = 12 end if
    shift = (step % 11) * 0.1
    key = [shift, 0.5, 1.0, -0.5, shift, 0.3]
    value = [shift, -1.0, 0.4, -shift, 0.2, 0.9]
    expected = cpu.attend(shape, query, key, value, reference, position)
    actual = tensor.unpackFloat32(state.attend(position, tensor.packFloat32(query), tensor.packFloat32(key), tensor.packFloat32(value)))
    for i = 0 to len(expected) - 1
      if math.abs(actual[i] - expected[i]) > 0.00002 then passed = false end if
    end for
  end for
  state.close()
  if not passed then return error(1795, "Vulkan cached attention differs from the CPU reference") end if
  return true
end function

function checkLegacyQuantization(gpu)
  for each kind in [gguf.TYPE_Q4_1, gguf.TYPE_Q5_0, gguf.TYPE_Q5_1]
    size = gguf.tensorLayout(kind)[1]
    weights = bytes(size * 2)
    affine = kind != gguf.TYPE_Q5_0
    for row = 0 to 1
      base = row * size
      raw.writeU16LE(weights, base, 0x3c00) // scale 1.0
      if affine then raw.writeU16LE(weights, base + 2, 0x3800) end if // minimum 0.5
      for i = size - 16 to size - 1
        weights[base + i] = (i * 73 + row * 101) & 255
      end for
      if kind != gguf.TYPE_Q4_1 then
        for i = size - 20 to size - 17
          weights[base + i] = (i * 53 + row * 107) & 255
        end for
      end if
    end for
    input = array(32)
    for i = 0 to 31
      input[i] = (i - 11) * 0.125
    end for
    matrix = tensor.Matrix(32, 2, kind, size, weights, void)
    expected = matrix.multiply(input)
    actual = tensor.unpackFloat32(gpu.matrixVector(weights, tensor.packFloat32(input), 32, 2, kind))
    if expected != actual then return error(1795, "CPU/Vulkan quantization mismatch for type " + str(kind)) end if
  end for
  return true
end function

function checkMxfp4(gpu)
  // The repeated blocks exercise both nibbles, sign and scale independently.
  weights = bytes(34)
  weights[0] = 128
  weights[17] = 129
  for i = 1 to 16
    pattern = (i * 37 + 41) & 255
    weights[i] = pattern
    weights[17 + i] = pattern
  end for
  input = tensor.packFloat32(array(32, 1.0))
  actual = tensor.unpackFloat32(gpu.matrixVector(weights, input, 32, 2, gguf.TYPE_MXFP4))
  expected = tensor.Matrix(32, 2, gguf.TYPE_MXFP4, 17, weights, void).multiply(array(32, 1.0))
  if expected != actual or actual[1] != 2 * actual[0] then
    return error(1795, "CPU/Vulkan MXFP4 quantization mismatch")
  end if
  return true
end function

function checkLowBit(gpu)
  input = array(256)
  for i = 0 to 255
    input[i] = (i % 23 - 11) * 0.125
  end for
  packed = tensor.packFloat32(input)
  for each kind in [gguf.TYPE_Q2_K, gguf.TYPE_Q3_K, gguf.TYPE_IQ2_XXS, gguf.TYPE_IQ2_XS, gguf.TYPE_IQ3_XXS, gguf.TYPE_IQ4_XS]
    stride = gguf.tensorLayout(kind)[1]
    weights = bytes(stride * 2)
    for row = 0 to 1
      first = row * stride
      for i = 0 to stride - 1
        weights[first + i] = (i * 13 + row * 71) & 255
      end for
      scale = first
      if kind == gguf.TYPE_Q2_K then
        scale += 80
        raw.writeU16LE(weights, scale + 2, 0x3800)
      end if
      if kind == gguf.TYPE_Q3_K then scale += 108 end if
      raw.writeU16LE(weights, scale, 0x3c00)
    end for
    matrix = tensor.Matrix(256, 2, kind, stride, weights, void)
    expected = matrix.multiply(input)
    actual = tensor.unpackFloat32(gpu.matrixVector(weights, packed, 256, 2, kind))
    if expected != actual then return error(1795, "CPU/Vulkan quantization mismatch for " + gguf.tensorTypeName(kind)) end if
    if kind == gguf.TYPE_Q2_K or kind == gguf.TYPE_IQ2_XXS or kind == gguf.TYPE_IQ2_XS then
      // Reusing the same job with new input and weights must overwrite both buffers.
      streamed = tensor.unpackFloat32(gpu.multiplyStreamed(weights, packed, 256, 2, kind))
      if expected != streamed then return error(1795, "Vulkan streamed quantization mismatch for " + gguf.tensorTypeName(kind)) end if
      weights[stride div 2] = weights[stride div 2] ^ 127
      changedInput = array(256, 0.25)
      expected = matrix.multiply(changedInput)
      streamed = tensor.unpackFloat32(gpu.multiplyStreamed(weights, tensor.packFloat32(changedInput), 256, 2, kind))
      if expected != streamed then return error(1795, "Vulkan streamed weight update mismatch for " + gguf.tensorTypeName(kind)) end if
    end if
  end for
  return true
end function

function main(args)
  gpu = try(vk.open())
  if typeof(gpu) == "error" then
    print gpu.message
    return 1
  end if
  print "GPU: " + gpu.name
  weights = bytes(24)
  input = bytes(12)
  // [1, 2, 3; 4, 5, 6] * [2, -1, 3] = [9, 21].
  words = [0x3f800000, 0x40000000, 0x40400000, 0x40800000, 0x40a00000, 0x40c00000]
  for i = 0 to 5
    raw.writeU32LE(weights, i * 4, words[i])
  end for
  raw.writeU32LE(input, 0, 0x40000000)
  raw.writeU32LE(input, 4, 0xbf800000)
  raw.writeU32LE(input, 8, 0x40400000)
  result = try(gpu.matrixVector(weights, input, 3, 2, gguf.TYPE_F32))
  if typeof(result) == "error" then
    gpu.close()
    print result.message
    return 1
  end if
  if raw.readU32LE(result, 0) != 0x41100000 or raw.readU32LE(result, 4) != 0x41a80000 then
    gpu.close()
    print "incorrect Vulkan matrix/vector product"
    return 1
  end if
  state = gpu.prepareDelta(2, 1)
  first = tensor.unpackFloat32(state.multiplyBytes(tensor.packFloat32([1, 0, 1, 0, 3, 5, 0, 1])))
  second = tensor.unpackFloat32(state.multiplyBytes(tensor.packFloat32([1, 1, 0, 1, 2, 4, 0.5, 0.5])))
  state.close()
  attention = try(checkAttention(gpu))
  quantization = try(checkLegacyQuantization(gpu))
  mxfp4 = try(checkMxfp4(gpu))
  lowBit = try(checkLowBit(gpu))
  gpu.close()
  if typeof(attention) == "error" then return attention end if
  if typeof(quantization) == "error" then return quantization end if
  if typeof(mxfp4) == "error" then return mxfp4 end if
  if typeof(lowBit) == "error" then return lowBit end if
  if first[0] != 3.0 or first[1] != 5.0 or second[0] != 2.5 or second[1] != 4.5 then
    print "incorrect Vulkan recurrent state update"
    return 1
  end if
  print "Vulkan compute [OK]"
  return 0
end function
