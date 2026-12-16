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
  return gguf.ModelFile(file, bytes(0), map.HashMap.new(), index, n + 8, size, void, 0, 0)
end function

function openWeights(path)
  if strings.endsWith(path, ".gguf") then return gguf.open(path) end if
  file = files.openRead(path)
  model = try(_safeIndex(file))
  if typeof(model) == "error" then file.close() end if
  return model
end function

function _graph(device, timeout, capacity, useInt8 = false)
  driver = device[0]
  size = math.min(capacity, device[2] div 4)
  arena = try(driver.allocate(size * 4))
  if typeof(arena) == "error" then driver.close() return arena end if
  return GenerationGraph(driver, arena, size, 16, map.HashMap.new(), map.HashMap.new(), void, clock.ticks(), timeout, bytes(64), device[3], bytes(33554432), device[4], void, useInt8, void, void, false, void)
end function

function open(timeout, capacity, allowMma = false, requireInt8 = false)
  return _graph(cl.compileProgram(kernels.source(), 256, allowMma, requireInt8), timeout, capacity, requireInt8)
end function

function _probeProduct(g)
  x = g.alloc(64 * 64)
  w = g.alloc(64 * 64)
  dst = g.alloc(64 * 64)
  point(g, ZERO, x, 8192)
  point(g, AFFINE, x, 8192, 0, 0, 1, 0, bits(1.0))
  product(g, dst, x, w, 64, 64, 64)
  data = g.read(dst, 4096 * 4)
  target = bits(64.0)
  for i = 0 to 4095
    if raw.readU32LE(data, i * 4) != target then return fail("OpenCL matrix test failed") end if
  end for
  return true
end function

function probe()
  device = cl.compileProgram(kernels.source(), 256, true)
  g = _graph(device, 0, 32768)
  result = try(_probeProduct(g))
  g.close()
  if typeof(result) == "error" then return result end if
  mode = "portable FP32"
  if device[3] then mode = "NVIDIA Tensor Cores (FP16 / FP32)" end if
  memory = "Device memory"
  if device[5] != 0 then memory = "Shared memory (includes system RAM)" end if
  return "OpenCL GPU: " + device[1] + " (" + device[6] + ")\n" + memory + ": " + str(device[4] div 1048576) + " MiB, max allocation: " + str(device[2] div 1048576) + " MiB\nImage path: " + mode + "\nMatrix test passed. Available memory for full models was not tested."
end function

// The denoiser and decoder for FLUX are separate files. Keep their buffer
// namespaces independent even if a checkpoint uses overlapping tensor names.
struct ImageCache
  conditioning
  top
  otherModel
  otherBuffers
end struct

// A graph owns its driver, weight cache and activation stack. Stack marks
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
  mma
  staging
  memory
  cache
  useInt8
  recording
  speech
  keepSpeech
  stopSignal

  function enableReuse()
    // Keep the original peak-memory policy on smaller GPUs.
    if this.memory >= 12 * 1073741824 then this.cache = ImageCache(void, 0, void, map.HashMap.new()) end if
  end function

  function swapModel()
    model = this.model
    buffers = this.resident
    this.model = this.cache.otherModel
    this.resident = this.cache.otherBuffers
    this.cache.otherModel = model
    this.cache.otherBuffers = buffers
  end function

  function check()
    if threadStopRequested() or (this.stopSignal is not void and this.stopSignal.tryWait()) then return fail("Generation cancelled") end if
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
    if this.cache is not void and this.cache.otherModel is not void then
      this.swapModel()
      this.flush()
      this.model.close()
    end if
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
  if g.recording is not void then
    // Each recorded command owns its argument bindings. Only a few
    // parameters (position, context length, expert offsets) change.
    handle = g.driver.kernel(name)
    g.programs.set("recorded-" + str(handle), handle)
    g.driver.launch(handle, weights, g.arena, g.params, x, y, z, lx, ly)
    g.recording.capture(name, handle, args, g.driver, g.params)
    return true
  end if
  return g.driver.launch(handle, weights, g.arena, g.params, x, y, z, lx, ly)
end function

function eachOp(g, name, args, weights = 0)
  return run(g, name, args, (args[0] + 127) div 128, 1, 1, 128, 1, weights)
end function

function _upload(g, key, t, start, size)
  offset = g.model.tensorOffset(t)
  if start < 0 or size <= 0 or start > t.byteCount - size then return fail("Invalid tensor range: " + t.name) end if
  handle = g.driver.allocate(size)
  g.resident.set(key, handle)
  // Blocking writes allow one bounded staging allocation for all tensors.
  written = 0
  while written < size
    n = math.min(size - written, len(g.staging))
    g.model.file.readExactAt(offset + start + written, g.staging, 0, n)
    g.driver.write(handle, written, nativeBytesPtr(g.staging), n)
    written = written + n
  end while
  return handle
end function

function buffer(g, key)
  handle = g.resident.get(key)
  if handle is not void then return handle end if
  t = g.model.tensor(key)
  return _upload(g, key, t, 0, t.byteCount)
end function

function bufferSlice(g, t, start, size)
  key = t.name + "#" + str(start) + "+" + str(size)
  handle = g.resident.get(key)
  if handle is not void then return handle end if
  return _upload(g, key, t, start, size)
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

// Tensor tiles are temporary. Keep the model in its original compressed
// format and use the normal FP32 path for unsupported shapes and tight arenas.
function _canTile(g, rows, features, outputs)
  if not g.mma or rows < 16 or features % 16 != 0 or outputs % 64 != 0 then return false end if
  padded = (rows + 63) div 64 * 64
  return g.top + g.top % 2 + (padded + outputs) * features div 2 <= g.capacity
end function

function _tiled(g, dst, x, w, rows, features, outputs, bias, kind = -1, handle = 0)
  mark = g.top
  g.top = mark + mark % 2
  padded = (rows + 63) div 64 * 64
  a = g.alloc(padded * features div 2)
  b = g.alloc(outputs * features div 2)
  eachOp(g, "packMatrix", [padded * features div 4, rows, features, x, a, -1])
  eachOp(g, "packMatrix", [outputs * features div 4, outputs, features, w, b, kind], handle)
  run(g, "tensorProduct", [rows, outputs, features, a, b, dst, bias], padded div 64, outputs div 64, 1, 32)
  g.top = mark
  return true
end function

function product(g, dst, x, w, rows, features, outputs, bias = 0)
  if _canTile(g, rows, features, outputs) then return _tiled(g, dst, x, w, rows, features, outputs, bias) end if
  return run(g, "product", [rows, outputs, features, x, w, dst, bias, 0], (outputs + 63) div 64, (rows + 63) div 64, 1, 16, 16, 0)
end function

function linear(g, x, rows, base, features, outputs)
  dst = g.alloc(rows * outputs)
  mark = g.top
  bias = 0
  if g.model.tensors.has(base + ".bias") then bias = weight(g, base + ".bias", outputs) end if
  key = base + ".weight"
  if (rows == 1 and g.mma) or _canTile(g, rows, features, outputs) then
    t = g.model.tensor(key)
    if len(t.dimensions) == 2 and t.dimensions[0] == features and t.dimensions[1] == outputs and (t.kind == 1 or t.kind == 2 or t.kind == 30 or t.kind == 0) then
      if rows == 1 then
        // Time and modulation vectors would waste 63 rows in a matrix tile.
        run(g, "matvec", [x, dst, features, outputs, t.kind, 0, 0, 0], outputs, 1, 1, 128, 1, buffer(g, key))
        if bias != 0 then point(g, ADD, dst, outputs, bias) end if
      else
        _tiled(g, dst, x, 0, rows, features, outputs, bias, t.kind, buffer(g, key))
      end if
      g.top = mark
      return dst
    end if
  end if
  w = weight(g, key, features * outputs)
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
  if g.mma and (d == 64 or d == 128) and heads == kvHeads and rows == keys and causal == 0 and window == 0 and bias == 0 then
    padded = (rows + 127) div 128 * 128
    count = padded * heads * d div 2
    if mark + mark % 2 + 3 * count <= g.capacity then
      g.top = mark + mark % 2
      pq = g.alloc(count)
      pk = g.alloc(count)
      pv = g.alloc(count)
      pairs = padded * d div 4
      run(g, "packAttention", [pairs, rows, d, padded, heads, q, k, v, pq, pk, pv], pairs div 128, heads)
      run(g, "imageAttention" + str(d), [rows, padded, heads, pq, pk, pv, dst, bits(1.4426950408889634 / math.sqrt(d))], (rows + 15) div 16, heads, 1, 32)
      g.top = mark
      return dst
    end if
  end if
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
