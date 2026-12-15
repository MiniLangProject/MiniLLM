// SPDX-License-Identifier: Apache-2.0
package std.llm_generation_compute

import std.bytes as raw
import std.ds.hashmap as map
import std.io.file as files
import std.llm_gguf as gguf
import std.llm_json as json
import std.llm_opencl as cl
import std.llm_generation_source as kernels
import std.llm_tensor as tensor
import std.math as math
import std.string as strings
import std.time as clock

// Elementwise operations in kernels/generation.cl. Inputs and outputs are
// arena offsets. The first operand is updated in place.
const ADD = 0
const SILU = 1
const MUL = 2
const GELU = 3
const QUICK_GELU = 4
const GELU_TANH = 5
const GATED_ADD = 6
const MODULATE = 7
const AXPY = 8
const AFFINE = 9
const UNNORMALIZE = 10
const SWIGLU = 11
const ZERO = 12
const SIGMOID_GATE = 13

function fail(message) return error(1802, message) end function
function bits(x) return raw.readU32LE(tensor.packFloat32([x]), 0) end function

function _safeIndex(file)
  size = file.size()
  prefix = bytes(8)
  file.readExactAt(0, prefix, 0, 8)
  n = raw.readU32LE(prefix, 0)
  if raw.readU32LE(prefix, 4) != 0 or n < 2 or n > 16777216 or size < n + 8 then return fail("Invalid safetensors header") end if
  data = bytes(n)
  file.readExactAt(8, data, 0, n)
  header = json.parse(raw.decodeUtf8(data))
  index = map.HashMap.new()
  if header.kind != "object" then return fail("Expected safetensors index") end if
  for i = 0 to len(header.objectKeys) - 1
    key = header.objectKeys[i]
    if key == "__metadata__" then continue end if
    entry = header.objectValues[i]
    dtype = json.get(entry, "dtype").stringValue
    offsets = json.get(entry, "data_offsets").arrayItems
    shape = json.get(entry, "shape").arrayItems
    if len(offsets) != 2 or len(shape) > 5 or index.has(key) then return fail("Invalid tensor: " + key) end if
    start = offsets[0].numberValue
    stop = offsets[1].numberValue
    if typeof(start) != "int" or typeof(stop) != "int" or start < 0 or stop < start or stop > size - n - 8 then return fail("Invalid tensor range: " + key) end if
    if stop == start or dtype == "I64" then continue end if
    kind = 0
    width = 4
    if dtype == "F16" then kind = 1 width = 2
    else if dtype == "BF16" then kind = 30 width = 2
    else if dtype == "F8_E4M3" then kind = 40 width = 1
    else if dtype != "F32" then return fail("Unsupported safetensors dtype: " + dtype)
    end if
    dims = []
    count = width
    for each part in shape
      d = part.numberValue
      if typeof(d) != "int" or d <= 0 or d > 1073741824 div count then return fail("Invalid tensor size: " + key) end if
      dims = [d] + dims
      count = count * d
    end for
    if count != stop - start then return fail("Mismatched tensor length: " + key) end if
    index.set(key, gguf.Tensor(key, dims, kind, start, count))
  end for
  return gguf.ModelFile(file, bytes(0), map.HashMap.new(), index, n + 8, size)
end function

function openWeights(path)
  if strings.endsWith(path, ".gguf") then return gguf.open(path) end if
  file = files.openRead(path)
  model = try(_safeIndex(file))
  if typeof(model) == "error" then file.close() end if
  return model
end function

function open(timeout, capacity)
  device = cl.compileProgram(kernels.source(), 256)
  driver = device[0]
  size = math.min(capacity, device[2] div 4)
  arena = try(driver.allocate(size * 4))
  if typeof(arena) == "error" then driver.close() return arena end if
  return GenerationGraph(driver, arena, size, 16, map.HashMap.new(), map.HashMap.new(), void, clock.ticks(), timeout, bytes(64))
end function

// A call owns its driver, weight cache and activation stack. Stack marks
// may be restored as soon as the consuming ops are in the in-order queue.
struct GenerationGraph
  driver
  arena
  capacity
  top
  programs
  resident
  model
  started
  timeout
  params

  function check()
    if threadStopRequested() then return fail("Generation cancelled") end if
    if this.timeout > 0 and clock.ticks() - this.started >= this.timeout then return fail("Generator timeout") end if
    return true
  end function

  function flush()
    this.driver.finish()
    for each key in this.resident.keysArray()
      this.driver.release(this.resident.get(key))
    end for
    this.resident.clear()
  end function

  function load(path)
    this.flush()
    if this.model is not void then this.model.close() this.model = void end if
    this.model = openWeights(path)
  end function

  function close()
    this.flush()
    if this.model is not void then this.model.close() end if
    for each name in this.programs.keysArray()
      this.driver.releaseKernel(this.programs.get(name))
    end for
    this.driver.release(this.arena)
    this.driver.close()
  end function

  function alloc(count)
    base = this.top
    if count <= 0 or count > this.capacity - base then return fail("GPU activation space exhausted. Reduce the image size or prompt length.") end if
    this.top = base + count
    return base
  end function

  function upload(values)
    data = tensor.packFloat32(values)
    base = this.alloc(len(values))
    this.driver.write(this.arena, base * 4, nativeBytesPtr(data), len(data))
    return base
  end function

  function read(base, size)
    data = bytes(size)
    this.driver.read(this.arena, base * 4, data, size)
    return data
  end function

end struct

function run(g, name, args, x, y = 1, z = 1, lx = 128, ly = 1, weights = 0)
  g.check()
  handle = g.programs.get(name)
  if handle is void then
    handle = g.driver.kernel(name)
    g.programs.set(name, handle)
  end if
  if weights == 0 then weights = g.arena end if
  for i = 0 to len(args) - 1
    raw.writeU32LE(g.params, i * 4, args[i] & 0xFFFFFFFF)
  end for
  return g.driver.launch(handle, weights, g.arena, g.params, x, y, z, lx, ly)
end function

function eachOp(g, name, args, weights = 0)
  return run(g, name, args, (args[0] + 127) div 128, 1, 1, 128, 1, weights)
end function

function buffer(g, key)
  handle = g.resident.get(key)
  if handle is void then
    t = g.model.tensor(key)
    data = g.model.readTensor(t)
    handle = g.driver.allocate(len(data))
    g.resident.set(key, handle)
    g.driver.write(handle, 0, nativeBytesPtr(data), len(data))
  end if
  return handle
end function

// Some kernels read packed data directly. Check its encoding and length
// before dispatching since the device sees only a pointer to the bytes.
function packedBuffer(g, key, kind, size)
  t = g.model.tensor(key)
  if t.kind != kind or t.byteCount != size then return fail("Invalid tensor: " + key) end if
  return buffer(g, key)
end function

function weight(g, key, count, offset = 0, ids = 0, width = 0)
  t = g.model.tensor(key)
  total = 1
  for each d in t.dimensions
    total = total * d
  end for
  if offset < 0 or offset + count > total then return fail("Invalid tensor slice: " + key) end if
  kind = t.kind
  if kind != 0 and kind != 1 and kind != 2 and kind != 8 and kind != 10 and kind != 12 and kind != 14 and kind != 30 and kind != 40 then return fail("Unsupported encoding: " + key) end if
  scale = 1065353216
  if kind == 40 then
    scaleName = strings.substr(key, 0, len(key) - 6) + "scale_weight"
    scale = raw.readU32LE(g.model.readTensor(g.model.tensor(scaleName)), 0)
  end if
  dst = g.alloc(count)
  eachOp(g, "decode", [count, dst, kind, offset, ids, width, scale], buffer(g, key))
  return dst
end function

function embed(g, key, ids, width)
  t = g.model.tensor(key)
  if len(t.dimensions) != 2 or t.dimensions[0] != width then return fail("Invalid embedding: " + key) end if
  for each id in ids
    if id < 0 or id >= t.dimensions[1] then return fail("Token outside embedding: " + str(id)) end if
  end for
  return weight(g, key, len(ids) * width, 0, g.upload(ids), width)
end function

function move(g, dst, src, width, rows = 1, stride = 0, inputStride = 0)
  if stride == 0 then stride = width end if
  if inputStride == 0 then inputStride = width end if
  eachOp(g, "moveRows", [rows * width, dst, src, width, stride, inputStride])
  return dst
end function

function point(g, mode, x, count, y = 0, z = 0, width = 1, extra = 0, other = 0)
  eachOp(g, "point", [count, x, x, y, z, width, mode, extra, other])
  return x
end function

function product(g, dst, x, w, rows, features, outputs, bias = 0)
  return run(g, "product", [rows, outputs, features, x, w, dst, bias, 0], (outputs + 63) div 64, (rows + 63) div 64, 1, 16, 16, 0)
end function

function linear(g, x, rows, base, features, outputs)
  dst = g.alloc(rows * outputs)
  mark = g.top
  bias = 0
  if g.model.tensors.has(base + ".bias") then bias = weight(g, base + ".bias", outputs) end if
  w = weight(g, base + ".weight", features * outputs)
  product(g, dst, x, w, rows, features, outputs, bias)
  g.top = mark
  return dst
end function

function norm(g, x, rows, width, key = "", rms = 1, epsilon = 0.000001, add = 0)
  dst = g.alloc(rows * width)
  mark = g.top
  w = 0
  b = 0
  if key != "" then
    w = weight(g, key, width)
    bias = strings.substr(key, 0, len(key) - 6) + "bias"
    if g.model.tensors.has(bias) then b = weight(g, bias, width) end if
  end if
  run(g, "norm", [width, x, w, b, rms, bits(epsilon), 1, 1, dst, add], rows)
  g.top = mark
  return dst
end function

function attention(g, q, k, v, rows, d, heads, kvHeads, causal = 0, bias = 0, keys = 0, window = 0)
  if keys == 0 then keys = rows end if
  scale = bits(1.0 / math.sqrt(d))
  if bias != 0 then scale = 1065353216 end if
  dst = g.alloc(rows * heads * d)
  mark = g.top
  size = math.min(rows, 128)
  scores = g.alloc(size * heads * keys)
  start = 0
  while start < rows
    n = math.min(size, rows - start)
    if rows == 1 then
      run(g, "scores", [keys, start, d, q, k, scores, heads, kvHeads, causal, scale, keys - rows, bias], (keys + 127) div 128, n, heads)
    else
      run(g, "product", [n, keys, d, q + start * heads * d, k, scores, 0, 1, heads, kvHeads, start, scale, causal, keys - rows, bias, window], (keys + 63) div 64, (n + 63) div 64, heads, 16, 16)
    end if
    run(g, "softmax", [keys, scores], n * heads)
    if rows == 1 then
      run(g, "values", [keys, start, d, dst, v, scores, heads, kvHeads], 1, n, heads, d)
    else
      run(g, "product", [n, d, keys, scores, v, dst + start * heads * d, 0, 2, heads, kvHeads], (d + 63) div 64, (n + 63) div 64, heads, 16, 16)
    end if
    start = start + n
  end while
  g.top = mark
  return dst
end function

function timeVector(g, t, prefix, suffix, dim)
  phase = g.alloc(256)
  run(g, "timeVec", [phase, bits(t)], 1)
  x = linear(g, phase, 1, prefix, 256, dim)
  point(g, SILU, x, dim)
  return linear(g, x, 1, suffix, dim, dim)
end function
