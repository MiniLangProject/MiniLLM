// SPDX-License-Identifier: Apache-2.0
package std.llm_tensor

import std.bytes as raw
import std.llm_gguf as gguf
import std.math as math

const TENSOR_ERROR = 1791

// GGUF stores dimension 0 contiguously, followed by dimension 1. Each row
// starts on a quantization block boundary.
struct Matrix
  width
  rows
  kind
  rowBytes
  data
  accelerator

  function upload(compute, keepHostCopy)
    if this.accelerator is not void then return true end if
    prepared = compute.prepare(this.data, this.width, this.rows, this.kind)
    this.accelerator = prepared
    if not keepHostCopy then this.data = void end if
    return true
  end function

  function row(index)
    if typeof(index) != "int" or index < 0 or index >= this.rows then
      return error(TENSOR_ERROR, "tensor row out of range")
    end if
    result = array(this.width)
    decoded = _decodeRow(this.data, this.kind, index * this.rowBytes, this.width, result)
    return result
  end function

  function multiply(input)
    if typeof(input) != "array" or len(input) != this.width then
      return error(TENSOR_ERROR, "invalid vector width")
    end if
    if this.accelerator is not void then
      packed = packFloat32(input)
      result = this.accelerator.multiplyBytes(packed)
      return unpackFloat32(result)
    end if
    output = array(this.rows)
    scratch = array(this.width)
    data = this.data
    kind = this.kind
    rowBytes = this.rowBytes
    width = this.width
    for row = 0 to this.rows - 1
      decoded = _decodeRow(data, kind, row * rowBytes, width, scratch)
      total = 0.0
      for i = 0 to width - 1
        total = total + scratch[i] * input[i]
      end for
      output[row] = total
    end for
    return output
  end function
end struct

function load(model, name, width, rows)
  tensor = model.tensor(name)
  dimensions = tensor.dimensions
  if len(dimensions) > 2 or dimensions[0] != width then
    return error(TENSOR_ERROR, "unexpected tensor shape: " + name)
  end if
  tensorRows = 1
  if len(dimensions) == 2 then tensorRows = dimensions[1] end if
  if tensorRows != rows then return error(TENSOR_ERROR, "unexpected tensor shape: " + name) end if
  data = model.readTensor(tensor)
  return Matrix(width, rows, tensor.kind, len(data) div rows, data, void)
end function

function vector(model, name, width)
  matrix = load(model, name, width, 1)
  return matrix.row(0)
end function

function _i8(value)
  if value < 128 then return value end if
  return value - 256
end function

function _f32Bits(value)
  if typeof(value) != "int" and typeof(value) != "float" then
    return error(TENSOR_ERROR, "activation is not a finite number")
  end if
  if value == 0 then return 0 end if
  sign = 0
  if value < 0 then
    sign = 0x80000000
    value = -value
  end if
  exponent = 0
  while value >= 65536.0 and exponent <= 111
    value = value / 65536.0
    exponent = exponent + 16
  end while
  while value >= 2.0 and exponent <= 127
    value = value * 0.5
    exponent = exponent + 1
  end while
  while value < 0.0000152587890625 and exponent >= -110
    value = value * 65536.0
    exponent = exponent - 16
  end while
  while value < 1.0 and exponent > -126
    value = value * 2.0
    exponent = exponent - 1
  end while
  if exponent > 127 then return error(TENSOR_ERROR, "activation exceeds the Float32 range") end if
  mantissa = math.roundInt(value * 8388608.0)
  if value < 1.0 then return sign | mantissa end if
  biased = exponent + 127
  bits = (biased << 23) + mantissa - 8388608
  if bits >= 0x7f800000 then return error(TENSOR_ERROR, "activation exceeds the Float32 range") end if
  return sign | bits
end function

function packFloat32(values)
  packed = bytes(len(values) * 4)
  for i = 0 to len(values) - 1
    bits = _f32Bits(values[i])
    raw.writeU32LE(packed, i * 4, bits)
  end for
  return packed
end function

function unpackFloat32(data)
  values = array(len(data) div 4)
  for i = 0 to len(values) - 1
    values[i] = gguf.float32(raw.readU32LE(data, i * 4))
  end for
  return values
end function

function _unsignedK(data, offset, output, start, fiveBit)
  scaleBase = gguf.float16(raw.readU16LE(data, offset))
  minBase = gguf.float16(raw.readU16LE(data, offset + 2))
  scales = offset + 4
  low = offset + 16
  if fiveBit then low = low + 32 end if
  for group = 0 to 7
    scale = 0
    minimum = 0
    if group < 4 then
      scale = data[scales + group] & 63
      minimum = data[scales + group + 4] & 63
    else
      packed = data[scales + group + 4]
      scale = (packed & 15) | ((data[scales + group - 4] >> 6) << 4)
      minimum = (packed >> 4) | ((data[scales + group] >> 6) << 4)
    end if
    rowScale = scaleBase * scale
    rowMin = minBase * minimum
    nibbleShift = (group & 1) * 4
    blockOffset = low + (group div 2) * 32
    target = start + group * 32
    for col = 0 to 31
      quant = (data[blockOffset + col] >> nibbleShift) & 15
      if fiveBit then quant = quant | (((data[offset + 16 + col] >> group) & 1) << 4) end if
      output[target + col] = rowScale * quant - rowMin
    end for
  end for
end function

function _signedK(data, offset, output, start)
  base = gguf.float16(raw.readU16LE(data, offset + 208))
  for group = 0 to 15
    index = group * 16
    low = offset + (index div 128) * 64 + ((index div 32) & 1) * 32 + (index & 16)
    high = offset + 128 + (index div 128) * 32 + (index & 16)
    lowShift = ((index div 64) & 1) * 4
    highShift = ((index div 32) & 3) * 2
    scale = base * _i8(data[offset + 192 + group])
    for col = 0 to 15
      quant = ((data[low + col] >> lowShift) & 15) | (((data[high + col] >> highShift) & 3) << 4)
      output[start + index + col] = scale * (quant - 32)
    end for
  end for
end function

function _decodeRow(data, kind, offset, width, output)
  if kind == gguf.TYPE_F32 then
    for i = 0 to width - 1
      output[i] = gguf.float32(raw.readU32LE(data, offset + i * 4))
    end for
  else if kind == gguf.TYPE_F16 or kind == gguf.TYPE_BF16 then
    for i = 0 to width - 1
      bits = raw.readU16LE(data, offset + i * 2)
      if kind == gguf.TYPE_F16 then
        output[i] = gguf.float16(bits)
      else
        output[i] = gguf.float32(bits << 16)
      end if
    end for
  else if kind == gguf.TYPE_Q4_0 or kind == gguf.TYPE_Q8_0 then
    for block = 0 to (width div 32) - 1
      scale = gguf.float16(raw.readU16LE(data, offset))
      start = block * 32
      if kind == gguf.TYPE_Q4_0 then
        for i = 0 to 15
          packed = data[offset + 2 + i]
          output[start + i] = scale * ((packed & 15) - 8)
          output[start + i + 16] = scale * ((packed >> 4) - 8)
        end for
        offset = offset + 18
      else
        for i = 0 to 31
          output[start + i] = scale * _i8(data[offset + 2 + i])
        end for
        offset = offset + 34
      end if
    end for
  else
    for block = 0 to (width div 256) - 1
      start = block * 256
      if kind == gguf.TYPE_Q4_K then
        _unsignedK(data, offset, output, start, false)
        offset = offset + 144
      else if kind == gguf.TYPE_Q5_K then
        _unsignedK(data, offset, output, start, true)
        offset = offset + 176
      else if kind == gguf.TYPE_Q6_K then
        _signedK(data, offset, output, start)
        offset = offset + 210
      else
        return error(TENSOR_ERROR, "unsupported tensor type " + str(kind))
      end if
    end for
  end if
  return true
end function

function rmsNorm(input, weight, epsilon)
  size = len(input)
  squareSum = 0.0
  for i = 0 to size - 1
    squareSum = squareSum + input[i] * input[i]
  end for
  scale = 1.0 / math.sqrt(squareSum / size + epsilon)
  result = array(size)
  for i = 0 to size - 1
    result[i] = scale * input[i] * weight[i]
  end for
  return result
end function
