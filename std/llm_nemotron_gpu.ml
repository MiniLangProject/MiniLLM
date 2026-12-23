// SPDX-License-Identifier: Apache-2.0
package std.llm_nemotron_gpu

import std.bytes as raw
import std.ds.hashmap as map
import std.llm_generation_source as kernels
import std.llm_nemotron_onnx as onnx
import std.llm_opencl as cl
import std.llm_tensor as tensor
import std.math as math
import std.path as paths
import std.string as strings

const ERR = 1797
const LAYERS = 24
const WIDTH = 1024
const CONTEXT = 56
const POSITIONS = 115
const HIDDEN = 640
const VOCAB = 13088
const WEIGHTS = 704643072
const ARENA = 8388608

struct Matrix
  offset
  scale
  zero
  layout
  input
  output
  bias
end struct

struct Norm
  gain
  bias
end struct

struct Ffn
  norm
  up
  down
end struct

struct Layer
  ffn1
  attentionNorm
  query
  key
  value
  relativePosition
  projectedPositions
  positionU
  positionV
  attentionOutput
  convNorm
  convInput
  depth
  depthNorm
  convOutput
  ffn2
  outputNorm
end struct

struct Encoder
  front
  projection
  layers
  prompt1
  prompt2
  prompt
end struct

struct Lstm
  input
  recurrent
  bias
end struct

struct Decoder
  embedding
  embeddingScale
  embeddingZero
  layers
  encode
  predict
  output
end struct

function _bits(value)
  return raw.readU32LE(tensor.packFloat32([value]), 0)
end function

struct Gpu
  driver
  weights
  arena
  programs
  params
  weightTop = 0
  top = 0
  permanent = 0
  encoder = void
  decoder = void

  function allocatedBytes()
    return WEIGHTS + ARENA * 4
  end function

  function close()
    if this.driver is void then return true end if
    done = try(this.driver.finish())
    for each name in this.programs.keysArray()
      this.driver.releaseKernel(this.programs.get(name))
    end for
    if this.arena != 0 then this.driver.release(this.arena) end if
    if this.weights != 0 then this.driver.release(this.weights) end if
    this.driver.close()
    this.driver = void
    return done
  end function

  function alloc(count)
    if count <= 0 or count > ARENA - this.top then return error(ERR, "Nemotron GPU workspace exhausted") end if
    start = this.top
    this.top = start + count
    return start
  end function

  function uploadWeight(model, name, kind, shape)
    t = model.tensor(name)
    count = 1
    for each d in shape
      count = count * d
    end for
    if kind == onnx.FLOAT then count = count * 4 end if
    if t.kind != kind or t.shape != shape or t.size != count then return error(ERR, "Unexpected Nemotron tensor layout: " + name) end if
    at = this.weightTop
    if count > WEIGHTS - at then return error(ERR, "Nemotron GPU weight buffer exhausted") end if
    written = this.driver.write(this.weights, at, nativeBytesPtr(model.data) + t.start, count)
    this.weightTop = at + ((count + 3) & -4)
    return at
  end function

  function dispatch(name, args, groups, localSize, rows)
    kernel = this.programs.get(name)
    if kernel is void then
      kernel = this.driver.kernel(name)
      this.programs.set(name, kernel)
    end if
    for i = 0 to len(args) - 1
      raw.writeU32LE(this.params, i * 4, args[i] & 0xFFFFFFFF)
    end for
    return this.driver.launch(kernel, this.weights, this.arena, this.params, groups, rows, 1, localSize, 1)
  end function

  function upload(values)
    return this.uploadBytes(tensor.packFloat32(values))
  end function

  function uploadBytes(data)
    at = this.alloc(len(data) div 4)
    written = this.driver.write(this.arena, at * 4, nativeBytesPtr(data), len(data))
    return at
  end function

  function read(at, count)
    data = bytes(count * 4)
    read = this.driver.read(this.arena, at * 4, data, len(data))
    return data
  end function

  function copy(dst, src, count)
    return this.driver.copy(this.arena, dst * 4, src * 4, count * 4)
  end function

  function quantize(src, count)
    dst = this.alloc(count + 1)
    task = this.dispatch("nem_quant", [src, dst, count], 1, 128, 1)
    return dst
  end function

  function linear(m, src, rows)
    dst = this.alloc(m.output * rows)
    temporary = this.top
    quantized = this.quantize(src, m.input * rows)
    task = this.dispatch("nem_linear", [quantized, dst, m.offset, m.input, m.output, rows, m.scale, m.zero, m.bias, m.layout], (m.output + 63) div 64, 64, rows)
    this.top = temporary
    return dst
  end function

  function norm(n, src)
    dst = this.alloc(2 * WIDTH)
    task = this.dispatch("nem_norm", [src, dst, WIDTH, n.gain, n.bias], 2, 128, 1)
    return dst
  end function

  function point(operation, x, count, y, scale)
    return this.dispatch("nem_point", [x, y, count, operation, scale], (count + 127) div 128, 128, 1)
  end function
end struct

function _matrix(g, model, name, input, output, layout = 0, bias = "", alternate = void)
  binding = model.binding(name)
  weight = binding[1]
  scaleName = ""
  zeroName = ""
  kind = onnx.UINT8
  dimensions = [input, output]
  if layout == 1 then
    dimensions = [output, input, 1]
    if alternate is not void then dimensions = alternate end if
  else if layout == 2 then
    kind = onnx.INT8
    dimensions = [1, input, output]
  end if
  suffix = "_quantized"
  if len(weight) <= len(suffix) or not strings.endsWith(weight, suffix) then return error(ERR, "Invalid Nemotron quantized weight name") end if
  base = strings.substr(weight, 0, len(weight) - len(suffix))
  scaleName = base + "_scale"
  zeroName = base + "_zero_point"
  start = g.uploadWeight(model, weight, kind, dimensions)
  scale = model.scalar(scaleName)
  zero = model.scalar(zeroName)
  if scale <= 0.0 or scale > 100.0 or zero < -128 or zero > 255 then return error(ERR, "Invalid Nemotron quantization metadata") end if
  biasAt = -1
  if bias != "" then biasAt = g.uploadWeight(model, bias, onnx.FLOAT, [output]) end if
  return Matrix(start, _bits(scale), zero, layout, input, output, biasAt)
end function

function _norm(g, model, name)
  gain = g.uploadWeight(model, name + ".weight", onnx.FLOAT, [WIDTH])
  bias = g.uploadWeight(model, name + ".bias", onnx.FLOAT, [WIDTH])
  return Norm(gain, bias)
end function

function _ffn(g, model, weights, prefix, slot)
  name = "feed_forward" + str(slot)
  n = _norm(g, model, weights + "norm_" + name)
  up = _matrix(g, model, prefix + name + "/linear1/MatMul_quant", WIDTH, 4096)
  down = _matrix(g, model, prefix + name + "/linear2/MatMul_quant", 4096, WIDTH)
  return Ffn(n, up, down)
end function

function _layer(g, model, i)
  prefix = "/layers." + str(i) + "/"
  weights = "encoder.layers." + str(i) + "."
  n = _norm(g, model, weights + "norm_self_att")
  a = prefix + "self_attn/linear_"
  q = _matrix(g, model, a + "q/MatMul_quant", WIDTH, WIDTH)
  k = _matrix(g, model, a + "k/MatMul_quant", WIDTH, WIDTH)
  v = _matrix(g, model, a + "v/MatMul_quant", WIDTH, WIDTH)
  pos = _matrix(g, model, a + "pos/MatMul_quant", WIDTH, WIDTH)
  attentionOutput = _matrix(g, model, a + "out/MatMul_quant", WIDTH, WIDTH)
  u = g.uploadWeight(model, weights + "self_attn.pos_bias_u", onnx.FLOAT, [8, 128])
  relative = g.uploadWeight(model, weights + "self_attn.pos_bias_v", onnx.FLOAT, [8, 128])
  convolution = _norm(g, model, weights + "norm_conv")
  cin = _matrix(g, model, prefix + "conv/pointwise_conv1/Conv_quant", WIDTH, WIDTH * 2, 1)
  depth = _matrix(g, model, prefix + "conv/depthwise_conv/Conv_quant", 9, WIDTH, 1, "", [WIDTH, 1, 9])
  dn = _norm(g, model, weights + "conv.batch_norm")
  cout = _matrix(g, model, prefix + "conv/pointwise_conv2/Conv_quant", WIDTH, WIDTH, 1)
  ffn1 = _ffn(g, model, weights, prefix, 1)
  ffn2 = _ffn(g, model, weights, prefix, 2)
  endNorm = _norm(g, model, weights + "norm_out")
  return Layer(ffn1, n, q, k, v, pos, 0, u, relative, attentionOutput, convolution, cin, depth, dn, cout, ffn2, endNorm)
end function

function _loadEncoder(g, path)
  model = onnx.open(path)
  for each pair in [["model_type", "EncDecRNNTBPEModelWithPrompt"], ["window_size", "25"], ["chunk_shift", "16"], ["feat_dim", "128"], ["cache_last_channel_dim1", "24"], ["cache_last_channel_dim2", "56"], ["cache_last_channel_dim3", "1024"], ["cache_last_time_dim3", "8"]]
    if model.metadata.get(pair[0]) != pair[1] then return error(ERR, "Unsupported Nemotron streaming export (" + pair[0] + ")") end if
  end for
  prompt = toNumber(model.metadata.get("auto_prompt_id"))
  if typeof(prompt) != "int" or prompt < 0 or prompt >= 128 then return error(ERR, "Missing Nemotron language prompt") end if
  front = array(5)
  ids = [0, 2, 3, 5, 6]
  for i = 0 to 4
    name = str(ids[i])
    shape = [256, 1, 3, 3]
    if i == 2 or i == 4 then shape = [256, 256, 1, 1] end if
    front[i] = _matrix(g, model, "/pre_encode/conv/conv." + name + "/Conv_quant", 256, 256, 1, "encoder.pre_encode.conv." + name + ".bias", shape)
  end for
  projection = _matrix(g, model, "/pre_encode/out/MatMul_quant", 4352, WIDTH, 0, "encoder.pre_encode.out.bias")
  layers = array(LAYERS)
  for i = 0 to LAYERS - 1
    layers[i] = _layer(g, model, i)
  end for
  p1 = _matrix(g, model, "/prompt_kernel/prompt_kernel.0/MatMul_quant", 1152, 2048, 0, "prompt_kernel.0.bias")
  p2 = _matrix(g, model, "/prompt_kernel/prompt_kernel.2/MatMul_quant", 2048, WIDTH, 0, "prompt_kernel.2.bias")
  return Encoder(front, projection, layers, p1, p2, prompt)
end function

function _lstmWeights(g, model, name)
  binding = model.binding(name)
  a = _matrix(g, model, name, HIDDEN, 4 * HIDDEN, 2)
  weight = binding[2]
  base = strings.substr(weight, 0, len(weight) - len("_quantized"))
  bAt = g.uploadWeight(model, weight, onnx.INT8, [1, HIDDEN, 4 * HIDDEN])
  scale = model.scalar(base + "_scale")
  zero = model.scalar(base + "_zero_point")
  if scale <= 0 or scale > 100 or zero < -128 or zero > 127 then return error(ERR, "Invalid Nemotron recurrent quantization") end if
  b = Matrix(bAt, _bits(scale), zero, 2, HIDDEN, 4 * HIDDEN, -1)
  bias = g.uploadWeight(model, binding[3], onnx.FLOAT, [1, HIDDEN * 8])
  return Lstm(a, b, bias)
end function

function _loadDecoder(g, path, joinerPath)
  model = onnx.open(path)
  embedding = g.uploadWeight(model, "prediction.embed.weight_quantized", onnx.UINT8, [VOCAB, HIDDEN])
  scale = model.scalar("prediction.embed.weight_scale")
  zero = model.scalar("prediction.embed.weight_zero_point")
  first = _lstmWeights(g, model, "/dec_rnn/lstm/LSTM_quant")
  second = _lstmWeights(g, model, "/dec_rnn/lstm/LSTM_1_quant")
  joiner = onnx.open(joinerPath)
  enc = _matrix(g, joiner, "/enc/MatMul_quant", WIDTH, HIDDEN, 0, "enc.bias")
  dec = _matrix(g, joiner, "/pred/MatMul_quant", HIDDEN, HIDDEN, 0, "pred.bias")
  output = _matrix(g, joiner, "/joint_net/joint_net.2/MatMul_quant", HIDDEN, VOCAB, 0, "joint_net.2.bias")
  return Decoder(embedding, _bits(scale), zero, [first, second], enc, dec, output)
end function

function _positions(g)
  // With the fixed 25-frame input the relative-position slice is constant.
  // Project it once for each layer and keep it across recordings.
  positions = array(POSITIONS * WIDTH)
  for pair = 0 to WIDTH div 2 - 1
    factor = math.exp(-math.ln(10000.0) * (pair * 2.0 / WIDTH))
    for t = 0 to POSITIONS - 1
      angle = (CONTEXT + 1 - t) * factor
      i = t * WIDTH + pair * 2
      positions[i] = math.sin(angle)
      positions[i + 1] = math.cos(angle)
    end for
  end for
  rawPositions = g.upload(positions)
  for each layer in g.encoder.layers
    layer.projectedPositions = g.linear(layer.relativePosition, rawPositions, POSITIONS)
  end for
  g.permanent = g.top
  return g.driver.finish()
end function

function _initialize(g, folder, maxAllocation)
  if maxAllocation < WEIGHTS then return error(ERR, "Nemotron needs a GPU supporting a 672 MiB OpenCL buffer") end if
  g.weights = g.driver.allocate(WEIGHTS)
  g.arena = g.driver.allocate(ARENA * 4)
  g.encoder = _loadEncoder(g, paths.join(folder, "encoder.int8.onnx"))
  g.decoder = _loadDecoder(g, paths.join(folder, "decoder.int8.onnx"), paths.join(folder, "joiner.int8.onnx"))
  return _positions(g)
end function

function open(folder)
  device = cl.compileProgram(kernels.source(), 128)
  g = Gpu(device[0], 0, 0, map.HashMap.new(), bytes(64))
  ready = try(_initialize(g, folder, device[2]))
  if typeof(ready) == "error" then
    closed = try(g.close())
    return ready
  end if
  return g
end function

function _downsample(g, m, source, times, frequencies, channels)
  dest = g.alloc((times div 2 + 1) * (frequencies div 2 + 1) * 256)
  mark = g.top
  input = g.quantize(source, times * frequencies * channels)
  task = g.dispatch("nem_subsample", [input, dest, m.offset, m.scale, m.zero, times, frequencies, channels, m.bias],
    (times div 2 + 1) * (frequencies div 2 + 1) * 2, 128, 1)
  g.top = mark
  return dest
end function

function _front(g, source)
  model = g.encoder
  xa = _downsample(g, model.front[0], source, 25, 128, 1)
  task = g.point(0, xa, 13 * 65 * 256, 0, 0)
  xb = _downsample(g, model.front[1], xa, 13, 65, 256)
  xc = g.linear(model.front[2], xb, 7 * 33)
  task = g.point(0, xc, 7 * 33 * 256, 0, 0)
  xd = _downsample(g, model.front[3], xc, 7, 33, 256)
  xe = g.linear(model.front[4], xd, 4 * 17)
  task = g.point(0, xe, 4 * 17 * 256, 0, 0)
  rows = g.alloc(4 * 4352)
  task = g.dispatch("nem_reorder", [xe, rows, 4, 17, 256], 136, 128, 1)
  projected = g.linear(model.projection, rows, 4)
  // The first two subsampled rows provide convolution context from the
  // overlapping feature window. The encoder emits the following two rows.
  return projected + 2 * WIDTH
end function

function _feedForward(g, ffn, input)
  mark = g.top
  norm = g.norm(ffn.norm, input)
  wide = g.linear(ffn.up, norm, 2)
  task = g.point(1, wide, 8192, 0, 0)
  narrow = g.linear(ffn.down, wide, 2)
  task = g.point(2, input, 2 * WIDTH, narrow, 0x3F000000)
  g.top = mark
end function

function _attention(g, layer, input, cache, seen)
  mark = g.top
  norm = g.norm(layer.attentionNorm, input)
  query = g.linear(layer.query, norm, 2)
  // The export caches the normalized attention inputs, before projection.
  // The oldest two rows leave the 56-row cache when the new pair arrives.
  context = g.alloc((CONTEXT + 2) * WIDTH)
  task = g.copy(context, cache, CONTEXT * WIDTH)
  task = g.copy(context + CONTEXT * WIDTH, norm, 2 * WIDTH)
  task = g.copy(cache, context + 2 * WIDTH, CONTEXT * WIDTH)
  keys = g.linear(layer.key, context, CONTEXT + 2)
  values = g.linear(layer.value, context, CONTEXT + 2)
  result = g.alloc(2 * WIDTH)
  task = g.dispatch("nem_attend", [query, keys, values, layer.projectedPositions, result, layer.positionU, layer.positionV, seen], 16, 64, 1)
  projected = g.linear(layer.attentionOutput, result, 2)
  task = g.point(2, input, 2 * WIDTH, projected, 0x3F800000)
  g.top = mark
end function

function _convolution(g, layer, input, cache)
  mark = g.top
  norm = g.norm(layer.convNorm, input)
  gates = g.linear(layer.convInput, norm, 2)
  // A causal nine-tap filter uses the eight prior gated frames.
  context = g.alloc(10 * WIDTH)
  task = g.copy(context, cache, 8 * WIDTH)
  task = g.dispatch("nem_glu", [gates, context + 8 * WIDTH], 16, 128, 1)
  task = g.copy(cache, context + 2 * WIDTH, 8 * WIDTH)
  q = g.quantize(context, 10 * WIDTH)
  depth = g.alloc(2 * WIDTH)
  task = g.dispatch("nem_depth", [q, depth, layer.depth.offset, layer.depth.scale, layer.depth.zero], 16, 128, 1)
  normalized = g.norm(layer.depthNorm, depth)
  task = g.point(1, normalized, 2 * WIDTH, 0, 0)
  projected = g.linear(layer.convOutput, normalized, 2)
  task = g.point(2, input, 2 * WIDTH, projected, 0x3F800000)
  g.top = mark
end function

struct State
  gpu
  cacheAttention
  cacheConv
  hidden
  cell
  prediction
  encoded
  scratch
  seen = 0

  static function create(g)
    g.top = g.permanent
    attention = g.alloc(LAYERS * CONTEXT * WIDTH)
    conv = g.alloc(LAYERS * 8 * WIDTH)
    hidden = g.alloc(2 * HIDDEN)
    cell = g.alloc(2 * HIDDEN)
    prediction = g.alloc(HIDDEN)
    encoded = g.alloc(2 * WIDTH)
    zeros = bytes((LAYERS * (CONTEXT + 8) * WIDTH + 4 * HIDDEN) * 4)
    cleared = g.driver.write(g.arena, attention * 4, nativeBytesPtr(zeros), len(zeros))
    return State(g, attention, conv, hidden, cell, prediction, encoded, g.top)
  end function

  function encode(features)
    g = this.gpu
    g.top = this.scratch
    src = g.uploadBytes(features)
    embedded = _front(g, src)
    input = this.encoded
    task = g.copy(input, embedded, 2 * WIDTH)
    g.top = this.scratch
    for i = 0 to LAYERS - 1
      if threadStopRequested() then return error(ERR, "Nemotron transcription cancelled") end if
      layer = g.encoder.layers[i]
      task = _feedForward(g, layer.ffn1, input)
      task = _attention(g, layer, input, this.cacheAttention + i * CONTEXT * WIDTH, this.seen)
      task = _convolution(g, layer, input, this.cacheConv + i * 8 * WIDTH)
      task = _feedForward(g, layer.ffn2, input)
      normalized = g.norm(layer.outputNorm, input)
      task = g.copy(input, normalized, 2 * WIDTH)
      g.top = this.scratch
    end for
    conditioned = g.alloc(2 * 1152)
    task = g.dispatch("nem_prompt", [input, conditioned, g.encoder.prompt], 18, 128, 1)
    first = g.linear(g.encoder.prompt1, conditioned, 2)
    task = g.point(0, first, 4096, 0, 0)
    output = g.linear(g.encoder.prompt2, first, 2)
    task = g.copy(input, output, 2 * WIDTH)
    this.seen = math.min(CONTEXT, this.seen + 2)
    g.top = this.scratch
    return input
  end function

  function predict(token)
    g = this.gpu
    g.top = this.scratch
    d = g.decoder
    x = g.alloc(HIDDEN)
    task = g.dispatch("nem_embedding", [x, d.embedding, token, d.embeddingZero, d.embeddingScale], 5, 128, 1)
    for i = 0 to 1
      layer = d.layers[i]
      h = this.hidden + i * HIDDEN
      c = this.cell + i * HIDDEN
      a = g.linear(layer.input, x, 1)
      b = g.linear(layer.recurrent, h, 1)
      task = g.dispatch("nem_lstm", [a, b, h, c, layer.bias], 5, 128, 1)
      x = h
    end for
    result = g.linear(d.predict, x, 1)
    task = g.copy(this.prediction, result, HIDDEN)
    g.top = this.scratch
  end function

  function classify(frame)
    g = this.gpu
    g.top = this.scratch
    d = g.decoder
    e = g.linear(d.encode, this.encoded + frame * WIDTH, 1)
    task = g.point(2, e, HIDDEN, this.prediction, 0x3F800000)
    task = g.point(0, e, HIDDEN, 0, 0)
    logits = g.linear(d.output, e, 1)
    index = g.alloc(1)
    task = g.dispatch("nem_argmax", [logits, index, VOCAB], 1, 128, 1)
    return raw.readU32LE(g.read(index, 1), 0)
  end function
end struct
