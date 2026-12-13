// SPDX-License-Identifier: Apache-2.0
import std.bytes as raw
import std.llm_gguf as gguf
import std.llm_tensor as tensor
import std.llm_vulkan as vk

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
  gpu.close()
  if first[0] != 3.0 or first[1] != 5.0 or second[0] != 2.5 or second[1] != 4.5 then
    print "incorrect Vulkan recurrent state update"
    return 1
  end if
  print "Vulkan compute [OK]"
  return 0
end function
