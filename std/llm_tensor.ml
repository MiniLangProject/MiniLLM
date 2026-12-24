// SPDX-License-Identifier: Apache-2.0
package std.llm_tensor

import std.bytes as raw
import std.llm_gguf as gguf
import std.llm_iq as iq
import std.llm_iq2 as iq2
import std.io.file as files
import std.math as math

const TENSOR_ERROR = 1791
const CPU_TILE_VALUES = 1048576
const CPU_GC_HEADROOM = 268435456

#if TARGET_OS == "windows"
extern function _copyFloatBytes(destination as ptr, source as ptr, count as u64) from "kernel32.dll" symbol "RtlMoveMemory" returns void
#else
extern function _copyFloatBytes(destination as ptr, source as ptr, count as u64) from "libc.so.6" symbol "memmove" returns ptr
#endif

binary struct Float32Lane
  a as f32
  b as f32
  c as f32
  d as f32
end struct

binary struct Float64Slot
  value as f64
end struct

// GGUF stores dimension 0 contiguously, followed by dimension 1. Each row
// starts on a quantization block boundary.
struct Matrix
  width
  rows
  kind
  rowBytes
  data
  accelerator
  source = void
  rowCompute = void

  function upload(compute, keepHostCopy)
    if this.accelerator is not void then return true end if
    if this.source is not void then
#if defined(MLLM_MINILANG_VULKAN)
      if compute.backend != "vulkan" then return error(TENSOR_ERROR, "Mapped tensor offload requires Vulkan. Use Vulkan or CPU for this model.") end if
      this.rowCompute = compute
#else
      return error(TENSOR_ERROR, "Mapped tensor offload requires Vulkan. Use CPU for this model.")
#endif
      return true
    end if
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
    output = _singleTile(this, [input])
    return output[0]
  end function

  function multiplyWithPool(input, pool)
    if pool is void or this.accelerator is not void then return this.multiply(input) end if
    output = this.multiplyBatch([input], pool)
    return output[0]
  end function

  function multiplyRows(input, pool, first, count)
    if this.accelerator is not void or typeof(input) != "array" or len(input) != this.width or first < 0 or count < 1 or first + count > this.rows then
      return error(TENSOR_ERROR, "invalid CPU projection slice")
    end if
    if this.source is not void then
      weights = this.source.read(first * this.rowBytes, count * this.rowBytes)
      if this.rowCompute is not void then
        packed = packFloat32(input)
        projection = this.rowCompute.multiplyStreamed(weights, packed, this.width, count, this.kind)
        return unpackFloat32(projection)
      end if
      resident = Matrix(this.width, count, this.kind, this.rowBytes, weights, void)
      return resident.multiplyWithPool(input, pool)
    end if
    parts = 1
    if pool is not void then parts = math.min(pool.workerCount(), (count + 63) div 64) end if
    output = void
    if parts == 1 then output = _singleTile(this, [input], first, count)
    else output = _parallelRows(this, [input], pool, parts, first, count) end if
    return output[0]
  end function

  function multiplyBatch(inputs, pool)
    if typeof(inputs) != "array" or len(inputs) == 0 then return error(TENSOR_ERROR, "empty matrix batch") end if
    for each input in inputs
      if typeof(input) != "array" or len(input) != this.width then return error(TENSOR_ERROR, "invalid vector width") end if
    end for
    if this.accelerator is not void then
      output = array(len(inputs))
      for i = 0 to len(inputs) - 1
        output[i] = this.multiply(inputs[i])
      end for
      return output
    end if
    parts = 1
    if pool is not void then parts = math.min(pool.workerCount(), (this.rows + 63) div 64) end if
    if parts == 1 then return _singleTile(this, inputs) end if
    return _parallelRows(this, inputs, pool, parts)
  end function
end struct

struct TensorSource
  path
  offset
  size

  function read(start, length)
    if start < 0 or length < 1 or start > this.size - length or length > gguf.MAX_TENSOR_BYTES then return error(TENSOR_ERROR, "invalid expert data slice") end if
    file = files.openRead(this.path)
    defer file.close()
    data = bytes(length, 0)
    read = files.readExactAt(file, this.offset + start, data, 0, length)
    return data
  end function
end struct

struct RowWork
  matrix
  inputs
  start
  endRow
end struct

function _multiplyRows(work)
  matrix = work.matrix
  width = matrix.width
  data = matrix.data
  kind = matrix.kind
  rowBytes = matrix.rowBytes
  inputs = work.inputs
  output = array(len(inputs))
  pointers = array(len(inputs))
  for i = 0 to len(inputs) - 1
    output[i] = bytes((work.endRow - work.start) * 8)
    pointers[i] = nativeBytesPtr(output[i])
  end for
  // Persist the results as raw doubles so temporary boxed floats can be
  // reclaimed as contiguous regions, even when projections use many workers.
  slot = Float64Slot(0.0)
  pointer = nativeBinaryPtr(slot)
  scratch = array(width)
  for row = work.start to work.endRow - 1
    decoded = _decodeRow(data, kind, row * rowBytes, width, scratch)
    for token = 0 to len(inputs) - 1
      input = inputs[token]
      sum = 0.0
      for col = 0 to width - 1
        sum = sum + scratch[col] * input[col]
      end for
      slot.value = sum
      _copyFloatBytes(pointers[token] + (row - work.start) * 8, pointer, 8)
    end for
  end for
  return output
end function

function _writeRows(output, payloads, offset)
  slot = Float64Slot(0.0)
  pointer = nativeBinaryPtr(slot)
  for token = 0 to len(payloads) - 1
    data = payloads[token]
    input = nativeBytesPtr(data)
    rowCount = len(data) div 8
    values = output[token]
    for row = 0 to rowCount - 1
      _copyFloatBytes(pointer, input + row * 8, 8)
      values[offset + row] = slot.value
    end for
  end for
end function

function _singleTile(matrix, inputs, first = 0, rows = void)
  if rows is void then rows = matrix.rows end if
  output = array(len(inputs))
  for i = 0 to len(inputs) - 1
    output[i] = array(rows)
  end for
  payloads = _multiplyRows(RowWork(matrix, inputs, first, first + rows))
  _writeRows(output, payloads, 0)
  return output
end function

function _parallelRows(matrix, inputs, pool, parts, first = 0, rows = void)
  if rows is void then rows = matrix.rows end if
  output = array(len(inputs))
  for i = 0 to len(inputs) - 1
    output[i] = array(rows)
  end for
  // Keep the live row jobs bounded. The caller collects between tiles when
  // idle workers no longer own transient activation and dequantization data.
  tileRows = math.max(1, CPU_TILE_VALUES div (matrix.width * (len(inputs) + 1)))
  position = 0
  ceiling = heap_bytes_reserved() - CPU_GC_HEADROOM
  collectAt = math.min(ceiling, heap_bytes_used() + CPU_GC_HEADROOM)
  while position < rows
    count = math.min(tileRows, rows - position)
    completed = _runRowTile(matrix, inputs, pool, output, first, position, count, math.min(parts, count))
    position = position + count
    if heap_bytes_used() >= collectAt then
      gc_collect()
      collectAt = math.min(ceiling, heap_bytes_used() + CPU_GC_HEADROOM)
    end if
  end while
  return output
end function

function _runRowTile(matrix, inputs, pool, output, baseRow, position, count, parts)
  first = baseRow + position
  jobs = array(parts)
  work = array(parts)
  for i = 0 to parts - 1
    work[i] = RowWork(matrix, inputs, first + (i * count) div parts, first + ((i + 1) * count) div parts)
    jobs[i] = try(pool.submit(_multiplyRows, work[i]))
  end for
  failure = void
  for i = 0 to parts - 1
    job = jobs[i]
    rows = void
    if job is void then
      rows = try(_multiplyRows(work[i]))
    else if typeof(job) == "error" then
      rows = job
    else
      if job.wait() then rows = try(job.getResult())
      else rows = error(TENSOR_ERROR, "CPU projection worker did not finish") end if
      closed = job.close()
    end if
    if typeof(rows) == "error" then failure = rows
    else if rows is void then failure = error(TENSOR_ERROR, "CPU projection worker returned no rows")
    else _writeRows(output, rows, work[i].start - baseRow) end if
  end for
  if failure is not void then return failure end if
  return true
end function

function _matrix(model, name, width, rows, groups)
  tensor = model.tensor(name)
  dimensions = tensor.dimensions
  if dimensions[0] != width then
    return error(TENSOR_ERROR, "unexpected tensor shape: " + name)
  end if
  if groups > 0 then
    if len(dimensions) != 3 or dimensions[1] != rows or dimensions[2] != groups then return error(TENSOR_ERROR, "unexpected expert tensor shape: " + name) end if
    rows = rows * groups
  else
    tensorRows = 1
    if len(dimensions) == 2 then tensorRows = dimensions[1] end if
    if len(dimensions) > 2 or tensorRows != rows then return error(TENSOR_ERROR, "unexpected tensor shape: " + name) end if
  end if
  if groups > 0 and model.pageExperts then
    offset = model.tensorLocation(tensor)
    if tensor.byteCount % rows != 0 then return error(TENSOR_ERROR, "unaligned expert data: " + name) end if
    return Matrix(width, rows, tensor.kind, tensor.byteCount div rows, void, void,
      TensorSource(model.file.path, offset, tensor.byteCount))
  end if
  data = model.readTensor(tensor)
  return Matrix(width, rows, tensor.kind, len(data) div rows, data, void)
end function

function load(model, name, width, rows)
  return _matrix(model, name, width, rows, 0)
end function

function experts(model, name, width, rows, groups)
  return _matrix(model, name, width, rows, groups)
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
  complete = (len(values) div 4) * 4
  if complete > 0 then
    output = nativeBytesPtr(packed)
    lane = Float32Lane(0, 0, 0, 0)
    pointer = nativeBinaryPtr(lane)
    i = 0
    while i < complete
      lane.a = values[i]
      lane.b = values[i + 1]
      lane.c = values[i + 2]
      lane.d = values[i + 3]
      _copyFloatBytes(output + i * 4, pointer, 16)
      i = i + 4
    end while
  end if
  i = complete
  while i < len(values)
    bits = _f32Bits(values[i])
    raw.writeU32LE(packed, i * 4, bits)
    i = i + 1
  end while
  return packed
end function

function unpackFloat32(data)
  values = array(len(data) div 4)
  complete = (len(values) div 4) * 4
  if complete > 0 then
    input = nativeBytesPtr(data)
    lane = Float32Lane(0, 0, 0, 0)
    pointer = nativeBinaryPtr(lane)
    i = 0
    while i < complete
      _copyFloatBytes(pointer, input + i * 4, 16)
      values[i] = lane.a
      values[i + 1] = lane.b
      values[i + 2] = lane.c
      values[i + 3] = lane.d
      i = i + 4
    end while
  end if
  i = complete
  while i < len(values)
    values[i] = gguf.float32(raw.readU32LE(data, i * 4))
    i = i + 1
  end while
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

function _decodeLegacy(data, kind, offset, output, start)
  scale = gguf.float16(raw.readU16LE(data, offset))
  if kind == gguf.TYPE_Q8_0 then
    for i = 0 to 31
      output[start + i] = scale * _i8(data[offset + 2 + i])
    end for
    return true
  end if
  fiveBits = kind == gguf.TYPE_Q5_0 or kind == gguf.TYPE_Q5_1
  affine = kind == gguf.TYPE_Q4_1 or kind == gguf.TYPE_Q5_1
  center = 8
  if fiveBits then center = 16 end if
  minimum = 0.0
  payload = offset + 2
  if affine then
    center = 0
    minimum = gguf.float16(raw.readU16LE(data, payload))
    payload = payload + 2
  end if
  high = 0
  if fiveBits then
    high = raw.readU32LE(data, payload)
    payload = payload + 4
  end if
  for i = 0 to 15
    packed = data[payload + i]
    left = (packed & 15) | (((high >> i) & 1) << 4)
    right = (packed >> 4) | (((high >> (i + 16)) & 1) << 4)
    output[start + i] = scale * (left - center) + minimum
    output[start + i + 16] = scale * (right - center) + minimum
  end for
  return true
end function

function _decodeQ3K(data, offset, output, start)
  scale = gguf.float16(raw.readU16LE(data, offset + 108))
  for group = 0 to 15
    low = (data[offset + 96 + group % 8] >> ((group div 8) * 4)) & 15
    high = (data[offset + 104 + group % 4] >> ((group div 4) * 2)) & 3
    gain = scale * ((low | (high << 4)) - 32)
    window = group div 2
    half = window div 4
    shift = (window % 4) * 2
    for i = 0 to 15
      lane = (group % 2) * 16 + i
      quant = (data[offset + 32 + half * 32 + lane] >> shift) & 3
      top = (data[offset + lane] >> window) & 1
      output[start + group * 16 + i] = gain * (quant - 4 + 4 * top)
    end for
  end for
end function

function _decodeIQ3(data, offset, output, start, grid)
  scale = gguf.float16(raw.readU16LE(data, offset))
  for group = 0 to 7
    meta = raw.readU32LE(data, offset + 66 + group * 4)
    gain = scale * (0.25 + 0.5 * (meta >> 28))
    for pair = 0 to 3
      signs = (meta >> (pair * 7)) & 127
      parity = signs ^ (signs >> 4)
      parity = parity ^ (parity >> 2)
      signs = signs | (((parity ^ (parity >> 1)) & 1) << 7)
      for half = 0 to 1
        code = grid[data[offset + 2 + group * 8 + pair * 2 + half]]
        for i = 0 to 3
          lane = half * 4 + i
          value = gain * ((code >> (i * 8)) & 255)
          if ((signs >> lane) & 1) != 0 then value = -value end if
          output[start + group * 32 + pair * 8 + lane] = value
        end for
      end for
    end for
  end for
end function

function _decodeIQ4(data, offset, output, start, levels)
  scale = gguf.float16(raw.readU16LE(data, offset))
  high = raw.readU16LE(data, offset + 2)
  for group = 0 to 7
    l = (data[offset + 4 + group div 2] >> ((group % 2) * 4)) & 15
    h = (high >> (group * 2)) & 3
    gain = scale * ((l | (h << 4)) - 32)
    for i = 0 to 15
      packed = data[offset + 8 + group * 16 + i]
      output[start + group * 32 + i] = gain * (levels[packed & 15] - 128)
      output[start + group * 32 + i + 16] = gain * (levels[packed >> 4] - 128)
    end for
  end for
end function

function _decodeQ2(data, offset, output, start)
  d = gguf.float16(raw.readU16LE(data, offset + 80))
  minimum = gguf.float16(raw.readU16LE(data, offset + 82))
  for group = 0 to 15
    scale = data[offset + group]
    gain = d * (scale & 15)
    bias = minimum * (scale >> 4)
    position = offset + 16 + (group div 8) * 32 + (group & 1) * 16
    shift = ((group div 2) & 3) * 2
    for lane = 0 to 15
      value = (data[position + lane] >> shift) & 3
      output[start + group * 16 + lane] = gain * value - bias
    end for
  end for
end function

function _iq2Signs(signs)
  parity = signs ^ (signs >> 4)
  parity = parity ^ (parity >> 2)
  parity = (parity ^ (parity >> 1)) & 1
  return signs | (parity << 7)
end function

function _decodeIQ2(data, offset, output, start, grid, extraScale)
  blockScale = gguf.float16(raw.readU16LE(data, offset))
  for group = 0 to 7
    codes = offset + 2 + group * 8
    packed = raw.readU32LE(data, codes + 4)
    for part = 0 to 3
      index = data[codes + part]
      signs = (packed >> (7 * part)) & 127
      scale = packed >> 28
      if extraScale then
        value = raw.readU16LE(data, codes + part * 2)
        index = value & 511
        signs = value >> 9
        scale = (data[offset + 66 + group] >> (4 * (part div 2))) & 15
      end if
      pattern = _iq2Signs(signs)
      gain = blockScale * (0.5 + scale) * 0.25
      for lane = 0 to 7
        code = grid[index * 2 + lane div 4]
        magnitude = (code >> ((lane & 3) * 8)) & 255
        if ((pattern >> lane) & 1) != 0 then magnitude = -magnitude end if
        output[start + group * 32 + part * 8 + lane] = gain * magnitude
      end for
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
  else if kind == gguf.TYPE_MXFP4 then
    for block = 0 to (width div 32) - 1
      scale = math.pow(2.0, data[offset] - 128)
      start = block * 32
      for i = 0 to 15
        packed = data[offset + 1 + i]
        low = packed & 15
        high = packed >> 4
        output[start + i] = scale * _mxValue(low)
        output[start + i + 16] = scale * _mxValue(high)
      end for
      offset += 17
    end for
  else if kind == gguf.TYPE_Q4_0 or kind == gguf.TYPE_Q4_1 or kind == gguf.TYPE_Q5_0 or kind == gguf.TYPE_Q5_1 or kind == gguf.TYPE_Q8_0 then
    layout = gguf.tensorLayout(kind)
    for block = 0 to (width div 32) - 1
      read = _decodeLegacy(data, kind, offset, output, block * 32)
      offset = offset + layout[1]
    end for
  else
    grid = void
    if kind == gguf.TYPE_IQ3_XXS then grid = iq.grid3()
    else if kind == gguf.TYPE_IQ2_XXS then grid = iq2.gridXXS()
    else if kind == gguf.TYPE_IQ2_XS then grid = iq2.gridXS()
    else if kind == gguf.TYPE_IQ4_XS then grid = iq.levels4() end if
    for block = 0 to (width div 256) - 1
      start = block * 256
      if kind == gguf.TYPE_Q2_K then
        _decodeQ2(data, offset, output, start)
        offset += 84
      else if kind == gguf.TYPE_IQ2_XXS or kind == gguf.TYPE_IQ2_XS then
        extraScale = kind == gguf.TYPE_IQ2_XS
        _decodeIQ2(data, offset, output, start, grid, extraScale)
        offset += 66
        if extraScale then offset += 8 end if
      else if kind == gguf.TYPE_Q3_K then
        _decodeQ3K(data, offset, output, start)
        offset += 110
      else if kind == gguf.TYPE_IQ3_XXS then
        _decodeIQ3(data, offset, output, start, grid)
        offset += 98
      else if kind == gguf.TYPE_IQ4_XS then
        _decodeIQ4(data, offset, output, start, grid)
        offset += 136
      else if kind == gguf.TYPE_Q4_K then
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

function _mxValue(code)
  value = (0xC8643210 >> ((code & 7) * 4)) & 15
  if code < 8 then return value end if
  return -value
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
