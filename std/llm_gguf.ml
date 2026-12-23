// SPDX-License-Identifier: Apache-2.0
package std.llm_gguf

import std.bytes as raw
import std.ds.hashmap as map
import std.io.file as files

const GGUF_ERROR = 1790
const MAX_INDEX_BYTES = 67108864
// Qwen3.5-9B and Qwen3-14B have vocabulary matrices larger than 512 MiB.
// Qwen3.8-27B has a 248320-token embedding; its Q8_0 matrix is about 1.35 GiB.
const MAX_TENSOR_BYTES = 4294967296
const INCOMPLETE_INDEX = "truncated GGUF index or index exceeds 64 MiB"

const TYPE_F32 = 0
const TYPE_F16 = 1
const TYPE_Q4_0 = 2
const TYPE_Q4_1 = 3
const TYPE_Q5_0 = 6
const TYPE_Q5_1 = 7
const TYPE_Q8_0 = 8
const TYPE_Q2_K = 10
const TYPE_Q3_K = 11
const TYPE_Q4_K = 12
const TYPE_Q5_K = 13
const TYPE_Q6_K = 14
const TYPE_IQ2_XXS = 16
const TYPE_IQ2_XS = 17
const TYPE_IQ3_XXS = 18
const TYPE_IQ4_XS = 23
const TYPE_BF16 = 30
const TYPE_MXFP4 = 39

function _bad(message)
  return error(GGUF_ERROR, message)
end function

// Decode IEEE floats from an integer significand. Reject NaNs and infinities
// in model metadata and weights, where inference expects finite values.
function binaryFloat(sign, exponent, fraction, exponentLimit, bias, fractionBits)
  if exponent == exponentLimit then return _bad("non-finite model value") end if
  if exponent == 0 then
    exponent = 1
  else
    fraction = fraction + (1 << fractionBits)
  end if
  power = exponent - bias - fractionBits
  value = fraction * 1.0
  factor = 2.0
  if power < 0 then
    factor = 0.5
    power = -power
  end if
  while power > 0
    if (power & 1) != 0 then value = value * factor end if
    power = power >> 1
    if power > 0 then factor = factor * factor end if
  end while
  if sign != 0 then return -value end if
  return value
end function

function float32(bits)
  return binaryFloat(bits >> 31, (bits >> 23) & 255, bits & 8388607, 255, 127, 23)
end function

// Powers are exact in binary. The same normal and subnormal scales are
// reused by every quantized CPU matrix instead of recomputing them per block.
gHalfScales = [
  0.000000059604644775390625, 0.00000011920928955078125, 0.0000002384185791015625, 0.000000476837158203125, 0.00000095367431640625,
  0.0000019073486328125, 0.000003814697265625, 0.00000762939453125, 0.0000152587890625, 0.000030517578125,
  0.00006103515625, 0.0001220703125, 0.000244140625, 0.00048828125, 0.0009765625,
  0.001953125, 0.00390625, 0.0078125, 0.015625, 0.03125,
  0.0625, 0.125, 0.25, 0.5, 1.0,
  2.0, 4.0, 8.0, 16.0, 32.0
]

function float16(bits)
  global gHalfScales
  exponent = (bits >> 10) & 31
  fraction = bits & 1023
  if exponent == 31 then return _bad("non-finite model value") end if
  scale = gHalfScales[0]
  if exponent != 0 then
    fraction = fraction + 1024
    scale = gHalfScales[exponent - 1]
  end if
  value = fraction * scale
  if (bits & 32768) != 0 then return -value end if
  return value
end function

function _metadataWidth(kind)
  if kind == 0 or kind == 1 or kind == 7 then return 1 end if
  if kind == 2 or kind == 3 then return 2 end if
  if kind == 4 or kind == 5 or kind == 6 then return 4 end if
  if kind == 10 or kind == 11 or kind == 12 then return 8 end if
  return 0
end function

struct Cursor
  data
  position

  function advance(count)
    if count < 0 or count > len(this.data) - this.position then
      return _bad(INCOMPLETE_INDEX)
    end if
    offset = this.position
    this.position = offset + count
    return offset
  end function

  function unsigned(width)
    offset = this.advance(width)
    if width == 1 then return this.data[offset] end if
    if width == 2 then return raw.readU16LE(this.data, offset) end if
    low = raw.readU32LE(this.data, offset)
    if width == 4 then return low end if
    high = raw.readU32LE(this.data, offset + 4)
    if high >= 0x100000 then return _bad("GGUF size or offset exceeds 52 bits") end if
    return low + (high << 32)
  end function

  function string()
    length = this.unsigned(8)
    offset = this.advance(length)
    if length == 0 then return "" end if
    value = decode(slice(this.data, offset, length))
    if typeof(value) != "string" then return _bad("invalid UTF-8 in GGUF string") end if
    return value
  end function

  function skipValues(kind, count)
    width = _metadataWidth(kind)
    if width != 0 then return this.advance(width * count) end if
    if kind != 8 then return _bad("unsupported GGUF metadata value type " + str(kind)) end if
    if count == 0 then return this.position end if
    for i = 1 to count
      length = this.unsigned(8)
      this.advance(length)
    end for
    return this.position
  end function

  function scalar(kind)
    if kind == 8 then return this.string() end if
    if kind == 6 then return float32(this.unsigned(4)) end if
    if kind == 7 then
      value = this.unsigned(1)
      if value > 1 then return _bad("invalid GGUF Boolean") end if
      return value == 1
    end if
    if kind == 0 or kind == 2 or kind == 4 or kind == 10 then
      return this.unsigned(_metadataWidth(kind))
    end if
    if kind == 1 or kind == 3 or kind == 5 then
      width = _metadataWidth(kind)
      value = this.unsigned(width)
      sign = 1 << (width * 8 - 1)
      if value >= sign then value = value - sign * 2 end if
      return value
    end if
    return _bad("unsupported GGUF scalar type " + str(kind))
  end function
end struct

struct Metadata
  kind
  count
  offset
  isArray
end struct

// [values per encoded block, bytes per encoded block].
function tensorLayout(kind)
  if kind == TYPE_F32 then return [1, 4] end if
  if kind == TYPE_F16 or kind == TYPE_BF16 then return [1, 2] end if
  if kind == TYPE_Q4_0 then return [32, 18] end if
  if kind == TYPE_Q4_1 then return [32, 20] end if
  if kind == TYPE_Q5_0 then return [32, 22] end if
  if kind == TYPE_Q5_1 then return [32, 24] end if
  if kind == TYPE_Q8_0 then return [32, 34] end if
  if kind == TYPE_Q2_K then return [256, 84] end if
  if kind == TYPE_MXFP4 then return [32, 17] end if
  if kind == TYPE_Q3_K then return [256, 110] end if
  if kind == TYPE_Q4_K then return [256, 144] end if
  if kind == TYPE_Q5_K then return [256, 176] end if
  if kind == TYPE_Q6_K then return [256, 210] end if
  if kind == TYPE_IQ2_XXS then return [256, 66] end if
  if kind == TYPE_IQ2_XS then return [256, 74] end if
  if kind == TYPE_IQ3_XXS then return [256, 98] end if
  if kind == TYPE_IQ4_XS then return [256, 136] end if
  return
end function

function tensorTypeName(kind)
  if kind == TYPE_F32 then return "F32" end if
  if kind == TYPE_F16 then return "F16" end if
  if kind == TYPE_BF16 then return "BF16" end if
  if kind == TYPE_Q4_0 then return "Q4_0" end if
  if kind == TYPE_Q4_1 then return "Q4_1" end if
  if kind == TYPE_Q5_0 then return "Q5_0" end if
  if kind == TYPE_Q5_1 then return "Q5_1" end if
  if kind == TYPE_Q8_0 then return "Q8_0" end if
  if kind == TYPE_MXFP4 then return "MXFP4" end if
  if kind == 10 then return "Q2_K" end if
  if kind == TYPE_Q3_K then return "Q3_K" end if
  if kind == TYPE_Q4_K then return "Q4_K" end if
  if kind == TYPE_Q5_K then return "Q5_K" end if
  if kind == TYPE_Q6_K then return "Q6_K" end if
  if kind == TYPE_IQ2_XXS then return "IQ2_XXS" end if
  if kind == TYPE_IQ2_XS then return "IQ2_XS" end if
  if kind == TYPE_IQ3_XXS then return "IQ3_XXS" end if
  if kind == TYPE_IQ4_XS then return "IQ4_XS" end if
  return "GGML #" + str(kind)
end function

struct Tensor
  name
  dimensions
  kind
  offset
  byteCount
end struct

struct ModelFile
  file
  index
  metadata
  tensors
  dataOffset
  fileSize
  progress
  readBytes
  readTotal
  pageExperts = false

  function scalar(key, fallback = void)
    entry = this.metadata.get(key)
    if entry is void then return fallback end if
    if entry.isArray then return _bad("GGUF scalar expected for " + key) end if
    cursor = Cursor(this.index, entry.offset)
    return cursor.scalar(entry.kind)
  end function

  function values(key)
    entry = this.metadata.get(key)
    if entry is void or not entry.isArray then return _bad("GGUF array expected for " + key) end if
    if entry.count > 2000000 then return _bad("Use a byte slice for large embedded GGUF data") end if
    cursor = Cursor(this.index, entry.offset)
    values = array(entry.count)
    if entry.count == 0 then return values end if
    for i = 1 to entry.count
      value = cursor.scalar(entry.kind)
      values[i - 1] = value
    end for
    return values
  end function

  function tensor(name)
    value = this.tensors.get(name)
    if value is void then return _bad("GGUF tensor missing: " + name) end if
    return value
  end function

  function tensorOffset(tensor)
    if tensor.byteCount > MAX_TENSOR_BYTES then return _bad("tensor exceeds the resident tensor size limit: " + tensor.name) end if
    return this.tensorLocation(tensor)
  end function

  function tensorLocation(tensor)
    if this.file is void then return _bad("GGUF file is closed") end if
    if tensor.byteCount <= 0 then return _bad("unsupported tensor encoding: " + tensor.name) end if
    offset = this.dataOffset + tensor.offset
    if offset < this.dataOffset or offset > this.fileSize or tensor.byteCount > this.fileSize - offset then
      return _bad("GGUF tensor data outside file: " + tensor.name)
    end if
    return offset
  end function

  function readTensor(tensor)
    offset = this.tensorOffset(tensor)
    data = bytes(tensor.byteCount)
    files.readExactAt(this.file, offset, data, 0, tensor.byteCount)
    this.readBytes = this.readBytes + tensor.byteCount
    if this.progress is not void then this.progress.read(this.readBytes, this.readTotal) end if
    return data
  end function

  function close()
    if this.file is void then return true end if
    file = this.file
    this.file = void
    return files.close(file)
  end function
end struct

function _readIndex(file)
  size = files.size(file)
  if size < 24 then return _bad("GGUF file is too short") end if
  sizeToRead = size
  if sizeToRead > MAX_INDEX_BYTES then sizeToRead = MAX_INDEX_BYTES end if
  index = bytes(sizeToRead)
  files.readExactAt(file, 0, index, 0, sizeToRead)
  return inspectIndex(index, size, file)
end function

// Reads metadata and tensor descriptors from a prefix. A zero size means the
// transport did not provide a complete file length.
function inspectIndex(index, size, file = void)
  cursor = Cursor(index, 0)
  if cursor.unsigned(4) != 0x46554747 or cursor.unsigned(4) != 3 then
    return _bad("expected a little-endian GGUF v3 file")
  end if
  tensorCount = cursor.unsigned(8)
  metadataCount = cursor.unsigned(8)
  if tensorCount > 131072 or metadataCount > 16384 then return _bad("invalid GGUF index sizes") end if
  metadata = map.HashMap.new()
  alignment = 32
  i = 0
  while i < metadataCount
    key = cursor.string()
    kind = cursor.unsigned(4)
    count = 1
    isArray = kind == 9
    if isArray then
      kind = cursor.unsigned(4)
      count = cursor.unsigned(8)
    end if
    // Audio checkpoints embed tokenizer files as a byte blob. Skip in place.
    if key == "" or metadata.has(key) or (count > 2000000 and (kind != 0 or count > MAX_INDEX_BYTES)) then return _bad("invalid GGUF metadata entry") end if
    offset = cursor.position
    cursor.skipValues(kind, count)
    metadata.set(key, Metadata(kind, count, offset, isArray))
    if key == "general.alignment" then
      if isArray or kind != 4 then return _bad("invalid GGUF alignment type") end if
      alignment = raw.readU32LE(index, offset)
      if alignment < 1 or alignment > 4096 or (alignment & (alignment - 1)) != 0 then
        return _bad("invalid GGUF alignment")
      end if
    end if
    i = i + 1
  end while

  tensors = map.HashMap.new()
  locations = array(tensorCount)
  i = 0
  while i < tensorCount
    name = cursor.string()
    dimensionCount = cursor.unsigned(4)
    if name == "" or tensors.has(name) or dimensionCount < 1 or dimensionCount > 4 then
      return _bad("invalid GGUF tensor descriptor")
    end if
    dimensions = array(dimensionCount)
    elements = 1
    for j = 1 to dimensionCount
      dimension = cursor.unsigned(8)
      if dimension < 1 or dimension > (1099511627776 div elements) then return _bad("invalid GGUF tensor dimensions") end if
      dimensions[j - 1] = dimension
      elements = elements * dimension
    end for
    kind = cursor.unsigned(4)
    offset = cursor.unsigned(8)
    if (offset & (alignment - 1)) != 0 then return _bad("unaligned GGUF tensor: " + name) end if
    layout = tensorLayout(kind)
    byteCount = 0
    if layout is not void then
      if dimensions[0] % layout[0] != 0 then return _bad("invalid GGUF block width: " + name) end if
      byteCount = (elements div layout[0]) * layout[1]
    end if
    tensor = Tensor(name, dimensions, kind, offset, byteCount)
    tensors.set(name, tensor)
    locations[i] = tensor
    i = i + 1
  end while
  dataOffset = ((cursor.position + alignment - 1) div alignment) * alignment
  if size > 0 then
    if dataOffset > size and tensorCount != 0 then return _bad("truncated GGUF tensor data") end if
    for each tensor in locations
      if tensor.offset >= size - dataOffset or tensor.byteCount > size - dataOffset - tensor.offset then
        return _bad("GGUF tensor data outside file: " + tensor.name)
      end if
    end for
  end if
  return ModelFile(file, slice(index, 0, cursor.position), metadata, tensors, dataOffset, size, void, 0, 0)
end function

function open(path, progress = void)
  file = files.openRead(path)
  model = try(_readIndex(file))
  if typeof(model) == "error" then
    files.close(file)
    return model
  end if
  model.progress = progress
  if progress is not void then
    for each name in model.tensors.keysArray()
      model.readTotal = model.readTotal + model.tensors.get(name).byteCount
    end for
    progress.read(0, model.readTotal)
  end if
  return model
end function
