// SPDX-License-Identifier: Apache-2.0
// SPIR-V for a Vulkan-resident decoder. Buffer 0 is an optional weight or
// state buffer, and buffer 1 is a shared activation arena. Offsets are words.
package std.llm_spirv_graph

import std.ds.list as lists
import std.llm_gguf as gguf
import std.llm_spirv as baseSpv

const PROJECT = 1000 // add the GGUF element type
const RMS = 1100
const L2 = 1101
const ROTARY = 1102
const RESIDUAL = 1103
const FEED_GATE = 1104
const CONVOLUTION = 1105
const DELTA = 1106
const DELTA_GATE = 1107
const KV_APPEND = 1108
const SCORES = 1109
const SOFTMAX = 1110
const VALUES = 1111
const BEST_TOKEN = 1112
const QUANT_INPUT = 1113
const BEST_TOKEN_PART = 1114
const EXPERT_PROJECT = 1115
const BIAS = 1116
const ROUTE = 1117
const EXPERT_GATE = 1118
const EXPERT_MIX = 1119
const EXPERT_DOT = 1120
const EXPERT_GATE_DOT = 1121 // CUDA uses both resident expert matrices in one kernel.
const ROTARY_KV_HALF = 1122
const ATTENTION_TILE = 1123
const ATTENTION_MERGE = 1124
const NORM_PACKED = 1125
const QKV_DOT = 1126
const CANDIDATE_CUTOFF = 1127
const CANDIDATE_GATHER = 1128
const RESIDUAL_NORM = 1129
const AUDIO_CONV_F32 = 1130
const AUDIO_CONV_F16 = 1131
const AUDIO_LAYER_NORM = 1132
const AUDIO_GELU = 1133
const ATTENTION_TILE_SIZE = 64
const LOGITS_TILE = 1024
const BATCH_PROJECT = 1200
const DOT_PROJECT = 1300
const DOT_BATCH_PROJECT = 1400
const EMBEDDING = 1500
const BATCH_TILE = 4
const PUSH_WORDS = 16
const INPUT_WORDS = 5 // token ID, three rotary coordinates and the spatial flag

// Float and integer operations use the same type IDs as the GGUF decoder
// in std.llm_spirv so the quantized weight readers can be shared.
struct Shader
  kernel
  words

  function emit(op, operands)
    baseSpv._emit(this.words, op, operands)
  end function

  function id()
    id = this.kernel.nextId
    this.kernel.nextId = id + 1
    return id
  end function

  function label(id)
    this.emit(248, [id])
  end function

  function u(op, a, b)
    return this.kernel.value(op, 5, [a, b])
  end function

  function f(op, a, b)
    return this.kernel.value(op, 6, [a, b])
  end function

  function add(a, b) return this.u(128, a, b) end function
  function sub(a, b) return this.u(130, a, b) end function
  function mul(a, b) return this.u(132, a, b) end function
  function divu(a, b) return this.u(134, a, b) end function
  function mod(a, b) return this.u(137, a, b) end function
  function shr(a, b) return this.u(194, a, b) end function
  function shl(a, b) return this.u(196, a, b) end function
  function bitOr(a, b) return this.u(197, a, b) end function
  function bitXor(a, b) return this.u(198, a, b) end function
  function bitAnd(a, b) return this.u(199, a, b) end function
  function plus(a, b) return this.f(129, a, b) end function
  function minus(a, b) return this.f(131, a, b) end function
  function times(a, b) return this.f(133, a, b) end function
  function divide(a, b) return this.f(136, a, b) end function

  function less(a, b) return this.kernel.value(176, 19, [a, b]) end function
  function equal(a, b) return this.kernel.value(170, 19, [a, b]) end function
  function greater(a, b) return this.kernel.value(186, 19, [a, b]) end function
  function selectF(test, a, b) return this.kernel.value(169, 6, [test, a, b]) end function
  function selectU(test, a, b) return this.kernel.value(169, 5, [test, a, b]) end function
  function toFloat(a) return this.kernel.value(112, 6, [a]) end function
  function signedFloat(a) return this.kernel.value(111, 6, [a]) end function
  function asFloat(a) return this.kernel.value(124, 6, [a]) end function
  function asUint(a) return this.kernel.value(124, 5, [a]) end function
  function ext(op, args) return this.kernel.value(12, 6, [56, op] + args) end function
  function loadF(ptr) return this.kernel.value(61, 6, [ptr]) end function
  function loadU(ptr) return this.kernel.value(61, 5, [ptr]) end function

  function param(index)
    ptr = this.kernel.value(65, 18, [25, baseSpv._uint(index)])
    return this.loadU(ptr)
  end function

  function at(offset) return this.kernel.value(65, 12, [14, 22, offset]) end function
  function stateAt(offset) return this.kernel.value(65, 60, [13, 22, offset]) end function
  function get(offset) return this.loadF(this.at(offset)) end function
  function getState(offset) return this.asFloat(this.loadU(this.stateAt(offset))) end function
  function set(offset, value) this.emit(62, [this.at(offset), value]) end function
  function setState(offset, value) this.emit(62, [this.stateAt(offset), this.asUint(value)]) end function

  function coordinate(component)
    return this.coordinateOf(2, component)
  end function

  function coordinateOf(builtin, component)
    ids = this.kernel.value(61, 7, [builtin])
    return this.kernel.value(81, 5, [ids, component])
  end function

  function beginIf(condition)
    yes = this.id()
    merge = this.id()
    this.emit(247, [merge, 0])
    this.emit(250, [condition, yes, merge])
    this.label(yes)
    return merge
  end function

  function endIf(merge)
    this.emit(249, [merge])
    this.label(merge)
  end function

  function loopFrom(variable, first, limit, stride)
    header = this.id()
    body = this.id()
    advance = this.id()
    finished = this.id()
    this.emit(62, [variable, first])
    this.emit(249, [header])
    this.label(header)
    index = this.loadU(variable)
    condition = this.less(index, limit)
    this.emit(246, [finished, advance, 0])
    this.emit(250, [condition, body, finished])
    this.label(body)
    return [header, advance, finished, index, stride, variable]
  end function

  function endLoop(cycle)
    this.emit(249, [cycle[1]])
    this.label(cycle[1])
    this.emit(62, [cycle[5], this.add(cycle[3], cycle[4])])
    this.emit(249, [cycle[0]])
    this.label(cycle[2])
  end function

  function shared(index) return this.kernel.value(65, 42, [43, index]) end function
  function barrier() this.emit(224, [baseSpv._uint(2), baseSpv._uint(2), 44]) end function

  function reduce(sum, lane, scratch, width)
    here = this.shared(scratch)
    this.emit(62, [here, sum])
    this.barrier()
    step = width div 2
    while step > 0
      active = this.beginIf(this.less(lane, baseSpv._uint(step)))
      there = this.shared(this.add(scratch, baseSpv._uint(step)))
      partial = this.plus(this.loadF(here), this.loadF(there))
      this.emit(62, [here, partial])
      this.endIf(active)
      this.barrier()
      step = step div 2
    end while
  end function

  function sigmoid(value)
    negative = this.minus(24, value)
    return this.divide(45, this.plus(45, this.ext(27, [negative])))
  end function

  function silu(value) return this.times(value, this.sigmoid(value)) end function
end struct

function code(operation, subgroup32)
  words = lists.List.new()
  kernel = baseSpv.Kernel(words, 512)
  shader = Shader(kernel, words)
  x = 64
  y = 1
  projection = operation >= PROJECT and operation < RMS or operation >= BATCH_PROJECT and operation < EMBEDDING
  audioConv = operation == AUDIO_CONV_F32 or operation == AUDIO_CONV_F16
  if projection or audioConv or operation == EXPERT_PROJECT or operation == EXPERT_DOT then x = 32 y = 4 end if
  if operation == QUANT_INPUT then x = 32 end if
  if operation == NORM_PACKED then x = 32 y = 8 end if
  subgroup = (projection or audioConv) and subgroup32 or operation == QUANT_INPUT or operation == EXPERT_DOT or operation == NORM_PACKED
  packed = operation >= DOT_PROJECT and operation < EMBEDDING or operation == EXPERT_DOT
  _header(shader, x, y, subgroup, packed)
  if operation >= EMBEDDING then
    _embedding(shader, operation - EMBEDDING)
  else if projection then
    if operation >= DOT_BATCH_PROJECT then
      _projectSubgroup(shader, operation - DOT_BATCH_PROJECT, BATCH_TILE, true)
    else if operation >= DOT_PROJECT then
      _projectSubgroup(shader, operation - DOT_PROJECT, 1, true)
    else if operation >= BATCH_PROJECT then
      _projectSubgroup(shader, operation - BATCH_PROJECT, BATCH_TILE, false)
    else if subgroup then
      _projectSubgroup(shader, operation - PROJECT, 1, false)
    else
      _projection(shader, operation - PROJECT)
    end if
  else if operation == RMS or operation == L2 then
    _normalize(shader, operation == L2)
  else if operation == RESIDUAL_NORM then
    _normalize(shader, false, true)
  else if operation == ROTARY then
    _rotate(shader)
  else if operation == RESIDUAL or operation == FEED_GATE or operation == DELTA_GATE then
    _elementwise(shader, operation)
  else if operation == CONVOLUTION then
    _convolution(shader)
  else if audioConv then
    kind = gguf.TYPE_F32
    if operation == AUDIO_CONV_F16 then kind = gguf.TYPE_F16 end if
    _audioConvolution(shader, kind, subgroup)
  else if operation == AUDIO_LAYER_NORM then
    _audioLayerNorm(shader)
  else if operation == AUDIO_GELU then
    _audioActivation(shader)
  else if operation == DELTA then
    _delta(shader)
  else if operation == BEST_TOKEN or operation == BEST_TOKEN_PART then
    _bestToken(shader, operation == BEST_TOKEN_PART)
  else if operation == QUANT_INPUT then
    _quantInput(shader)
  else if operation == NORM_PACKED then
    _normPacked(shader)
  else if operation == EXPERT_PROJECT then
    _projection(shader, gguf.TYPE_MXFP4, true)
  else if operation == EXPERT_DOT then
    _expertDot(shader)
  else if operation == ROUTE then
    _route(shader)
  else if operation == BIAS or operation == EXPERT_GATE or operation == EXPERT_MIX then
    _expertVector(shader, operation)
  else
    _attention(shader, operation)
  end if
  shader.emit(253, [])
  shader.emit(56, [])
  return baseSpv._serialize(kernel)
end function

// Each 32-lane reduction computes one output channel at one spatial position.
// The tap table points into the arena, including its zero-padding vector.
function _audioConvolution(s, kind, subgroup)
  lane = s.mod(s.coordinate(0), baseSpv._uint(32))
  row = s.coordinate(1)
  if subgroup then
    lane = s.loadU(402)
    row = s.add(s.mul(s.coordinateOf(400, 1), baseSpv._uint(4)), s.loadU(401))
  end if
  cell = s.divu(s.coordinate(0), baseSpv._uint(32))
  width = s.param(2)
  taps = s.add(s.param(0), s.mul(cell, baseSpv._uint(9)))
  valid = s.less(row, s.param(3))
  s.emit(62, [28, 24])
  active = s.beginIf(valid)
  weights = s.mul(row, width)
  columns = s.loopFrom(27, lane, width, baseSpv._uint(32))
  column = columns[3]
  tap = s.mod(column, baseSpv._uint(9))
  channel = s.divu(column, baseSpv._uint(9))
  pixel = s.asUint(s.get(s.add(taps, tap)))
  value = s.get(s.add(pixel, channel))
  weight = s.kernel.decoded(kind, s.add(weights, column), void)
  s.emit(62, [28, s.ext(50, [weight, value, s.loadF(28)])])
  s.endLoop(columns)
  s.endIf(active)
  sum = s.loadF(28)
  if subgroup then
    sum = s.kernel.value(350, 6, [baseSpv._uint(3), 0, sum])
  else
    scratch = s.mul(s.mod(row, baseSpv._uint(4)), baseSpv._uint(32))
    s.reduce(sum, lane, s.add(scratch, lane), 32)
    sum = s.loadF(s.shared(scratch))
  end if
  leader = s.beginIf(s.kernel.value(167, 19, [valid, s.equal(lane, 22)]))
  value = s.plus(sum, s.get(s.add(s.param(4), row)))
  simple = s.add(s.mul(cell, s.param(3)), row)
  frames = s.param(5)
  frequencies = s.param(6)
  // The final layer writes [time][channel][frequency] for conv_out.
  packed = s.add(s.mul(s.add(s.mul(s.mod(cell, frames), s.param(3)), row), frequencies), s.divu(cell, frames))
  index = s.selectU(s.equal(frequencies, 22), simple, packed)
  s.set(s.add(s.param(1), index), _audioGelu(s, value))
  s.endIf(leader)
end function

function _audioGelu(s, value)
  argument = s.times(value, s.asFloat(s.param(7)))
  magnitude = s.ext(4, [argument]) // abs
  t = s.divide(45, s.plus(45, s.times(s.asFloat(s.param(9)), magnitude)))
  polynomial = s.asFloat(s.param(10))
  for i = 11 to 14
    polynomial = s.plus(s.times(polynomial, t), s.asFloat(s.param(i)))
  end for
  polynomial = s.times(polynomial, t)
  exponent = s.minus(24, s.times(magnitude, magnitude))
  erf = s.times(s.ext(6, [argument]), s.minus(45, s.times(polynomial, s.ext(27, [exponent]))))
  return s.times(s.times(s.asFloat(s.param(8)), value), s.plus(45, erf))
end function

function _audioLayerNorm(s)
  lane = s.coordinate(0)
  token = s.coordinate(2)
  enabled = s.beginIf(s.less(token, _tokenCount(s)))
  width = s.param(2)
  count = s.toFloat(width)
  input = s.add(s.param(0), s.mul(token, width))
  output = s.add(s.param(1), s.mul(token, width))
  s.emit(62, [28, 24])
  columns = s.loopFrom(27, lane, width, baseSpv._uint(64))
  s.emit(62, [28, s.plus(s.loadF(28), s.get(s.add(input, columns[3])))])
  s.endLoop(columns)
  s.reduce(s.loadF(28), lane, lane, 64)
  mean = s.divide(s.loadF(s.shared(22)), count)
  s.barrier()
  s.emit(62, [28, 24])
  columns = s.loopFrom(27, lane, width, baseSpv._uint(64))
  centered = s.minus(s.get(s.add(input, columns[3])), mean)
  s.emit(62, [28, s.ext(50, [centered, centered, s.loadF(28)])])
  s.endLoop(columns)
  s.reduce(s.loadF(28), lane, lane, 64)
  variance = s.divide(s.loadF(s.shared(22)), count)
  inverse = s.ext(32, [s.plus(variance, s.asFloat(s.param(5)))])
  columns = s.loopFrom(27, lane, width, baseSpv._uint(64))
  col = columns[3]
  centered = s.minus(s.get(s.add(input, col)), mean)
  weighted = s.times(s.times(centered, inverse), s.get(s.add(s.param(3), col)))
  s.set(s.add(output, col), s.plus(weighted, s.get(s.add(s.param(4), col))))
  s.endLoop(columns)
  s.endIf(enabled)
end function

function _audioActivation(s)
  index = s.coordinate(0)
  token = s.coordinate(2)
  width = s.param(2)
  enabled = s.beginIf(s.kernel.value(167, 19, [s.less(index, width), s.less(token, _tokenCount(s))]))
  address = s.add(s.param(0), s.add(s.mul(token, width), index))
  s.set(address, _audioGelu(s, s.get(address)))
  s.endIf(enabled)
end function

function _header(s, x, y, subgroup, packed)
  version = 0x00010000
  builtins = [2]
  if subgroup then version = 0x00010300 builtins = builtins + [400, 401, 402] end if
  s.words.addAll([0x07230203, version, 0, 0, 0])
  s.emit(17, [1])
  if subgroup then
    s.emit(17, [61]) // GroupNonUniform
    s.emit(17, [63]) // GroupNonUniformArithmetic
  end if
  if packed then
    s.emit(17, [6018]) // DotProductInput4x8BitPacked
    s.emit(17, [6019]) // DotProduct
    s.emit(10, [0x5f565053, 0x5f52484b, 0x65746e69, 0x5f726567, 0x5f746f64, 0x646f7270, 0x746375]) // SPV_KHR_integer_dot_product
  end if
  s.emit(11, [56, 0x4c534c47, 0x6474732e, 0x3035342e, 0])
  s.emit(14, [0, 1])
  s.emit(15, [5, 1, 0x6e69616d, 0] + builtins)
  s.emit(16, [1, 17, x, y, 1])
  s.emit(71, [2, 11, 28]) // GlobalInvocationId
  if subgroup then
    s.emit(71, [400, 11, 26]) // WorkgroupId
    s.emit(71, [401, 11, 40]) // SubgroupId
    s.emit(71, [402, 11, 41]) // SubgroupLocalInvocationId
  end if
  for each layout in [[9, 10], [57, 58]]
    s.emit(71, [layout[0], 6, 4])
    s.emit(72, [layout[1], 0, 35, 0])
    s.emit(71, [layout[1], 3])
  end for
  for binding = 0 to 1
    s.emit(71, [13 + binding, 34, 0])
    s.emit(71, [13 + binding, 33, binding])
  end for
  s.emit(71, [16, 2])
  members = [16]
  for i = 0 to PUSH_WORDS - 1
    s.emit(72, [16, i, 35, i * 4])
    members = members + [5]
  end for
  s.emit(19, [3])
  s.emit(33, [4, 3])
  s.emit(21, [5, 32, 0])
  s.emit(22, [6, 32])
  s.emit(23, [7, 5, 3])
  s.emit(32, [8, 1, 7])
  if subgroup then s.emit(32, [403, 1, 5]) end if
  s.emit(29, [9, 6])
  s.emit(30, [10, 9])
  s.emit(32, [11, 2, 10])
  s.emit(32, [12, 2, 6])
  s.emit(29, [57, 5])
  s.emit(30, [58, 57])
  s.emit(32, [59, 2, 58])
  s.emit(32, [60, 2, 5])
  s.emit(23, [61, 6, 2])
  s.emit(21, [62, 32, 1])
  s.emit(30, members)
  s.emit(32, [17, 9, 16])
  s.emit(32, [18, 9, 5])
  s.emit(20, [19])
  s.emit(32, [20, 7, 5])
  s.emit(32, [21, 7, 6])
  s.emit(43, [5, 22, 0])
  s.emit(43, [6, 24, 0])
  s.emit(43, [5, 44, 0x108]) // AcquireRelease | WorkgroupMemory
  s.emit(43, [5, 421, 0x148]) // AcquireRelease | WorkgroupMemory | UniformMemory
  s.emit(43, [6, 45, 0x3f800000])
  s.emit(43, [6, 46, 0xff800000]) // initial maximum: -infinity
  for i = 0 to 31
    s.emit(43, [5, baseSpv._uint(i), i])
  end for
  for each value in [32, 34, 48, 64, 66, 96, 98, 104, 108, 110, 127, 128, 136, 144, 160, 176, 192, 208, 210, 252, 255, 256]
    s.emit(43, [5, baseSpv._uint(value), value])
  end for
  s.emit(43, [5, 413, LOGITS_TILE])
  s.emit(43, [5, 489, 0xC8643210])
  s.emit(43, [6, 478, 0x3e800000])
  if subgroup then
    s.emit(43, [6, 408, 0x42fe0000]) // 127.0
  end if
  if packed then
    s.emit(43, [5, 409, 0x0f0f0f0f])
    s.emit(43, [5, 410, 0x01010101])
    s.emit(43, [5, 411, 0x03030303])
    s.emit(43, [5, 412, 0x20202020])
    s.emit(43, [5, 414, 0x07070707])
    s.emit(43, [5, 415, 0x08080808])
    s.emit(43, [5, 416, 0x04040404])
    s.emit(43, [5, 417, 0x02020202])
    s.emit(43, [5, 418, 0x00200000])
    s.emit(43, [5, 419, 0x7f7f7f7f])
    s.emit(43, [5, 420, 0x80808080])
  end if
  s.emit(28, [40, 6, baseSpv._uint(128)])
  s.emit(32, [41, 4, 40])
  s.emit(32, [42, 4, 6])
  s.emit(59, [41, 43, 4])
  s.emit(59, [8, 2, 1])
  if subgroup then
    s.emit(59, [8, 400, 1])
    s.emit(59, [403, 401, 1])
    s.emit(59, [403, 402, 1])
  end if
  s.emit(59, [59, 13, 2])
  s.emit(59, [11, 14, 2])
  s.emit(59, [17, 25, 9])
  s.emit(54, [3, 1, 0, 4])
  s.label(26)
  for each variable in [27, 29, 33]
    s.emit(59, [20, variable, 7])
  end for
  for each variable in [28, 30, 31]
    s.emit(59, [21, variable, 7])
  end for
  if subgroup then
    for i = 0 to BATCH_TILE - 1
      s.emit(59, [21, 404 + i, 7])
    end for
  end if
end function

function _tokenCount(s) return s.asUint(s.get(baseSpv._uint(1))) end function
function _basePosition(s) return s.asUint(s.get(22)) end function

// For tied embeddings, each weight buffer contributes only the token IDs
// falling in its row range. No copy of the vocabulary matrix is required.
function _embedding(s, kind)
  token = s.coordinate(2)
  column = s.coordinate(0)
  width = s.param(2)
  active = s.beginIf(s.kernel.value(167, 19, [s.less(token, _tokenCount(s)), s.less(column, width)]))
  input = s.add(s.param(0), s.mul(token, baseSpv._uint(INPUT_WORDS)))
  row = s.sub(s.asUint(s.get(input)), s.param(3))
  ownsRow = s.beginIf(s.less(row, s.param(4)))
  weight = s.kernel.decoded(kind, s.add(s.mul(row, width), column), s.param(5))
  destination = s.add(s.param(1), s.add(s.mul(token, width), column))
  s.set(destination, weight)
  s.endIf(ownsRow)
  s.endIf(active)
end function

function _projection(s, kind, expert = false)
  lane = s.mod(s.coordinate(0), baseSpv._uint(32))
  row = s.coordinate(1)
  token = s.coordinate(2)
  width = s.param(2)
  rows = s.param(3)
  localRow = s.mod(row, baseSpv._uint(4))
  localBase = s.mul(localRow, baseSpv._uint(32))
  scratch = s.add(localBase, lane)
  // The token guard is uniform throughout the workgroup.
  enabled = s.beginIf(s.less(token, _tokenCount(s)))
  weightRow = row
  input = s.add(s.param(0), s.mul(token, s.param(5)))
  output = s.add(s.param(1), s.add(s.mul(token, s.param(4)), row))
  active = s.less(row, rows)
  if expert then
    slot = s.divu(s.coordinate(0), baseSpv._uint(32))
    picks = s.param(8)
    routes = s.add(s.param(9), s.mul(token, s.mul(picks, baseSpv._uint(2))))
    chosen = s.asUint(s.get(s.add(routes, slot)))
    stride = s.param(10)
    weightRow = s.sub(s.add(s.mul(chosen, stride), row), s.param(11))
    active = s.kernel.value(167, 19, [s.less(weightRow, rows), s.less(row, stride)])
    input = s.add(input, s.mul(slot, s.param(12)))
    output = s.add(output, s.mul(slot, stride))
  end if
  s.emit(62, [28, 24])
  liveRow = s.beginIf(active)
  weightBase = s.mul(weightRow, width)
  cycle = s.loopFrom(27, lane, width, baseSpv._uint(32))
  col = cycle[3]
  weight = s.kernel.decoded(kind, s.add(weightBase, col), s.param(8))
  value = s.get(s.add(input, col))
  sum = s.ext(50, [weight, value, s.loadF(28)]) // Fma
  s.emit(62, [28, sum])
  s.endLoop(cycle)
  s.endIf(liveRow)
  s.reduce(s.loadF(28), lane, scratch, 32)
  leader = s.beginIf(s.kernel.value(167, 19, [active, s.equal(lane, 22)]))
  s.set(output, s.loadF(s.shared(localBase)))
  s.endIf(leader)
  s.endIf(enabled)
end function

function _route(s)
  token = s.coordinate(2)
  enabled = s.beginIf(s.kernel.value(167, 19, [s.equal(s.coordinate(0), 22), s.less(token, _tokenCount(s))]))
  count = s.param(2)
  picks = s.param(3)
  input = s.add(s.param(0), s.mul(token, count))
  routes = s.add(s.param(1), s.mul(token, s.mul(picks, baseSpv._uint(2))))
  probabilities = s.add(routes, picks)
  s.emit(62, [28, 24])
  cycle = s.loopFrom(27, 22, picks, baseSpv._uint(1))
  slot = cycle[3]
  s.emit(62, [30, 46])
  s.emit(62, [33, 22])
  scan = s.loopFrom(29, 22, count, baseSpv._uint(1))
  i = scan[3]
  score = s.get(s.add(input, i))
  better = s.beginIf(s.greater(score, s.loadF(30)))
  s.emit(62, [30, score])
  s.emit(62, [33, i])
  s.endIf(better)
  s.endLoop(scan)
  id = s.loadU(33)
  s.set(s.add(routes, slot), s.asFloat(id))
  s.set(s.add(input, id), 46)
  first = s.beginIf(s.equal(slot, 22))
  s.emit(62, [31, s.loadF(30)])
  s.endIf(first)
  weight = s.ext(27, [s.minus(s.loadF(30), s.loadF(31))])
  s.set(s.add(probabilities, slot), weight)
  s.emit(62, [28, s.plus(s.loadF(28), weight)])
  s.endLoop(cycle)
  normalize = s.loopFrom(27, 22, picks, baseSpv._uint(1))
  address = s.add(probabilities, normalize[3])
  s.set(address, s.divide(s.get(address), s.loadF(28)))
  s.endLoop(normalize)
  s.endIf(enabled)
end function

function _expertVector(s, operation)
  token = s.coordinate(2)
  i = s.coordinate(0)
  width = s.param(2)
  active = s.beginIf(s.kernel.value(167, 19, [s.less(i, width), s.less(token, _tokenCount(s))]))
  if operation == BIAS then
    address = s.add(s.param(0), s.add(s.mul(token, width), i))
    s.set(address, s.plus(s.get(address), s.get(s.add(s.param(1), i))))
  else
    picks = s.param(5)
    routes = s.add(s.param(6), s.mul(token, s.mul(picks, baseSpv._uint(2))))
    if operation == EXPERT_GATE then
      slot = s.coordinate(1)
      expert = s.asUint(s.get(s.add(routes, slot)))
      index = s.add(s.mul(s.add(s.mul(token, picks), slot), width), i)
      bias = s.add(s.mul(expert, width), i)
      gate = s.add(s.param(0), index)
      g = s.ext(37, [s.plus(s.get(gate), s.get(s.add(s.param(3), bias))), s.asFloat(s.param(7))])
      cap = s.asFloat(s.param(7))
      u = s.plus(s.get(s.add(s.param(1), index)), s.get(s.add(s.param(4), bias)))
      clamped = s.ext(43, [u, s.minus(24, cap), cap])
      s.set(gate, s.times(s.times(g, s.sigmoid(s.times(g, s.asFloat(s.param(8))))), s.plus(45, clamped)))
    else
      s.emit(62, [28, 24])
      cycle = s.loopFrom(27, 22, picks, baseSpv._uint(1))
      slot = cycle[3]
      expert = s.asUint(s.get(s.add(routes, slot)))
      index = s.add(s.mul(s.add(s.mul(token, picks), slot), width), i)
      bias = s.add(s.mul(expert, width), i)
      value = s.plus(s.get(s.add(s.param(0), index)), s.get(s.add(s.param(3), bias)))
      weight = s.get(s.add(s.add(routes, picks), slot))
      s.emit(62, [28, s.ext(50, [value, weight, s.loadF(28)])])
      s.endLoop(cycle)
      output = s.add(s.param(1), s.add(s.mul(token, width), i))
      s.set(output, s.plus(s.get(output), s.loadF(28)))
    end if
  end if
  s.endIf(active)
end function

// Each subgroup owns one output row. For prefill, keep several token dot
// products in registers so every decoded weight serves the whole tile.
function _projectSubgroup(s, kind, tile, packed)
  lane = s.loadU(402)
  row = s.add(s.mul(s.coordinateOf(400, 1), baseSpv._uint(4)), s.loadU(401))
  first = s.mul(s.coordinate(2), baseSpv._uint(tile))
  count = _tokenCount(s)
  enabled = s.beginIf(s.kernel.value(167, 19, [s.less(first, count), s.less(row, s.param(3))]))
  width = s.param(2)
  weightBase = s.mul(row, width)
  tokens = []
  inputs = []
  for i = 0 to tile - 1
    token = s.add(first, baseSpv._uint(i))
    tokens = tokens + [token]
    source = s.selectU(s.less(token, count), token, first)
    input = s.add(s.param(0), s.mul(source, s.param(5)))
    if packed then input = s.add(s.param(6), s.mul(source, s.param(7))) end if
    inputs = inputs + [input]
    s.emit(62, [404 + i, 24])
  end for
  if packed then
    if kind == gguf.TYPE_Q8_0 then _packedQ8(s, inputs, lane, row, width)
    else _packedProject(s, kind, inputs, lane, row, width) end if
  else
    cycle = s.loopFrom(27, lane, width, baseSpv._uint(32))
    column = cycle[3]
    weight = s.kernel.decoded(kind, s.add(weightBase, column), s.param(8))
    for i = 0 to tile - 1
      value = s.get(s.add(inputs[i], column))
      s.emit(62, [404 + i, s.ext(50, [weight, value, s.loadF(404 + i)])])
    end for
    s.endLoop(cycle)
  end if
  results = []
  for i = 0 to tile - 1
    results = results + [s.kernel.value(350, 6, [baseSpv._uint(3), 0, s.loadF(404 + i)])]
  end for
  leader = s.beginIf(s.equal(lane, 22))
  bias = 24
  if packed and kind == gguf.TYPE_Q8_0 then
    hasBias = s.less(22, s.param(9))
    address = s.selectU(hasBias, s.add(s.param(9), row), 22)
    bias = s.selectF(hasBias, s.get(address), 24)
  end if
  for i = 0 to tile - 1
    valid = s.beginIf(s.less(tokens[i], count))
    output = s.add(s.param(1), s.add(s.mul(tokens[i], s.param(4)), row))
    value = results[i]
    if packed and kind == gguf.TYPE_Q8_0 then value = s.plus(value, bias) end if
    s.set(output, value)
    s.endIf(valid)
  end for
  s.endIf(leader)
  s.endIf(enabled)
end function

function _packedQ8(s, inputs, lane, row, width)
  blocks = s.shr(width, baseSpv._uint(5))
  word = s.bitAnd(lane, baseSpv._uint(7))
  first = s.shr(lane, baseSpv._uint(3))
  cycle = s.loopFrom(27, first, blocks, baseSpv._uint(4))
  block = cycle[3]
  base = s.mul(s.add(s.mul(row, blocks), block), baseSpv._uint(34))
  address = s.add(s.add(base, baseSpv._uint(2)), s.shl(word, baseSpv._uint(2)))
  quant = s.kernel.unalignedWord(address)
  gain = s.kernel.half(base)
  for i = 0 to len(inputs) - 1
    input = s.add(inputs[i], s.mul(block, baseSpv._uint(10)))
    signal = s.asUint(s.get(s.add(input, word)))
    dot = s.kernel.value(4450, 62, [signal, quant, 0])
    scale = s.times(gain, s.get(s.add(input, baseSpv._uint(8))))
    s.emit(62, [404 + i, s.ext(50, [s.signedFloat(dot), scale, s.loadF(404 + i)])])
  end for
  s.endLoop(cycle)
end function

function _mxValues(s, packed)
  // Expand four E2M1 magnitudes to [0, 1, 2, 3, 4, 6, 8, 12] per byte.
  magnitudes = s.bitAnd(packed, 414)
  half = s.shr(s.bitAnd(magnitudes, 416), baseSpv._uint(2))
  low = s.bitAnd(magnitudes, 410)
  middle = s.bitAnd(magnitudes, 417)
  extra = s.add(s.add(low, middle), s.bitAnd(s.shl(low, baseSpv._uint(1)), middle))
  magnitude = s.add(magnitudes, s.bitAnd(extra, s.mul(half, baseSpv._uint(255))))
  // Exclude negative zero before negation to avoid carry into adjacent bytes.
  nonzero = s.shr(s.bitAnd(s.add(magnitude, 419), 420), baseSpv._uint(7))
  negative = s.bitAnd(s.shr(s.bitAnd(packed, 415), baseSpv._uint(3)), nonzero)
  return s.add(s.bitXor(magnitude, s.mul(negative, baseSpv._uint(255))), negative)
end function

function _expertDot(s)
  lane = s.loadU(402)
  row = s.add(s.mul(s.coordinateOf(400, 1), baseSpv._uint(4)), s.loadU(401))
  slot = s.coordinateOf(400, 0)
  token = s.coordinate(2)
  picks = s.param(8)
  routes = s.add(s.param(9), s.mul(token, s.mul(picks, baseSpv._uint(2))))
  expert = s.asUint(s.get(s.add(routes, slot)))
  rows = s.param(10)
  weightRow = s.sub(s.add(s.mul(expert, rows), row), s.param(11))
  active = s.kernel.value(167, 19, [s.less(weightRow, s.param(3)), s.less(row, rows)])
  active = s.kernel.value(167, 19, [active, s.less(token, _tokenCount(s))])
  enabled = s.beginIf(active)
  input = s.add(s.param(6), s.add(s.mul(token, s.param(7)), s.mul(slot, s.param(13))))
  blocks = s.shr(s.param(2), baseSpv._uint(5))
  word = s.bitAnd(lane, baseSpv._uint(3))
  first = s.shr(lane, baseSpv._uint(2))
  rowBase = s.mul(weightRow, blocks)
  s.emit(62, [28, 24])
  cycle = s.loopFrom(27, first, blocks, baseSpv._uint(8))
  block = cycle[3]
  base = s.mul(s.add(rowBase, block), baseSpv._uint(17))
  data = s.kernel.unalignedWord(s.add(s.add(base, baseSpv._uint(1)), s.shl(word, baseSpv._uint(2))))
  group = s.add(input, s.mul(block, baseSpv._uint(10)))
  low = s.asUint(s.get(s.add(group, word)))
  high = s.asUint(s.get(s.add(group, s.add(word, baseSpv._uint(4)))))
  left = s.kernel.value(4450, 62, [low, _mxValues(s, data), 0])
  right = s.kernel.value(4450, 62, [high, _mxValues(s, s.shr(data, baseSpv._uint(4))), 0])
  total = s.kernel.value(128, 62, [left, right])
  exponent = s.kernel.byte(base)
  exponentBits = s.shl(s.sub(exponent, baseSpv._uint(1)), baseSpv._uint(23))
  weightScale = s.asFloat(s.selectU(s.less(exponent, baseSpv._uint(2)), s.shl(418, exponent), exponentBits))
  gain = s.times(weightScale, s.get(s.add(group, baseSpv._uint(8))))
  s.emit(62, [28, s.ext(50, [s.signedFloat(total), gain, s.loadF(28)])])
  s.endLoop(cycle)
  dot = s.kernel.value(350, 6, [baseSpv._uint(3), 0, s.loadF(28)])
  leader = s.beginIf(s.equal(lane, 22))
  output = s.add(s.param(1), s.add(s.mul(token, s.param(4)), s.add(s.mul(slot, rows), row)))
  s.set(output, dot)
  s.endIf(leader)
  s.endIf(enabled)
end function

// Each 32-value activation group stores eight packed int8 words, its
// dequantization scale and the original float sum for affine K weights.
function _quantInput(s)
  lane = s.loadU(402)
  token = s.coordinate(2)
  group = s.coordinate(1)
  active = s.beginIf(s.less(token, _tokenCount(s)))
  word = s.mod(lane, baseSpv._uint(8))
  first = s.add(s.param(0), s.add(s.mul(token, s.param(1)), s.add(s.mul(group, baseSpv._uint(32)), s.mul(word, baseSpv._uint(4)))))
  values = []
  for i = 0 to 3
    values = values + [s.get(s.add(first, baseSpv._uint(i)))]
  end for
  output = s.add(s.param(2), s.add(s.mul(token, s.param(3)), s.mul(group, baseSpv._uint(10))))
  _packActivation(s, lane, word, values, output)
  s.endIf(active)
end function

function _packActivation(s, lane, word, values, output)
  maximum = 24
  sum = 24
  for each value in values
    maximum = s.ext(40, [maximum, s.ext(4, [value])])
    sum = s.plus(sum, value)
  end for
  maximum = s.kernel.value(358, 6, [baseSpv._uint(3), 0, maximum]) // FMax
  sum = s.kernel.value(350, 6, [baseSpv._uint(3), 0, s.selectF(s.less(lane, baseSpv._uint(8)), sum, 24)])
  scale = s.divide(maximum, 408)
  denominator = s.selectF(s.greater(maximum, 24), maximum, 45)
  inverse = s.divide(408, denominator)
  enabled = s.beginIf(s.less(lane, baseSpv._uint(8)))
  packed = 22
  for i = 0 to 3
    integer = s.kernel.value(110, 62, [s.ext(2, [s.times(values[i], inverse)])])
    unsigned = s.kernel.value(124, 5, [integer])
    byte = s.bitAnd(unsigned, baseSpv._uint(255))
    packed = s.bitOr(packed, s.shl(byte, baseSpv._uint(i * 8)))
  end for
  s.set(s.add(output, word), s.asFloat(packed))
  leader = s.beginIf(s.equal(lane, 22))
  s.set(s.add(output, baseSpv._uint(8)), scale)
  s.set(s.add(output, baseSpv._uint(9)), sum)
  s.endIf(leader)
  s.endIf(enabled)
end function

function _normPacked(s)
  lane = s.loadU(402)
  row = s.loadU(401)
  token = s.coordinate(2)
  active = s.beginIf(s.less(token, _tokenCount(s)))
  width = s.param(2)
  offset = s.mul(token, width)
  input = s.add(s.param(0), offset)
  output = s.add(s.param(1), offset)
  residual = s.param(5)
  first = s.add(s.mul(row, baseSpv._uint(32)), lane)
  s.emit(62, [28, 24])
  cycle = s.loopFrom(27, first, width, baseSpv._uint(256))
  col = cycle[3]
  address = s.add(input, col)
  s.emit(62, [30, s.get(address)])
  hasResidual = s.beginIf(s.less(22, residual))
  value = s.plus(s.loadF(30), s.get(s.add(s.add(residual, offset), col)))
  s.set(address, value)
  s.emit(62, [30, value])
  s.endIf(hasResidual)
  value = s.loadF(30)
  s.emit(62, [28, s.ext(50, [value, value, s.loadF(28)])])
  s.endLoop(cycle)
  partial = s.kernel.value(350, 6, [baseSpv._uint(3), 0, s.loadF(28)])
  leader = s.beginIf(s.equal(lane, 22))
  s.emit(62, [s.shared(row), partial])
  s.endIf(leader)
  // The next pass can read a residual written by a different invocation.
  s.emit(224, [baseSpv._uint(2), baseSpv._uint(2), 421])
  local = s.loadF(s.shared(s.bitAnd(lane, baseSpv._uint(7))))
  squares = s.kernel.value(350, 6, [baseSpv._uint(3), 0, s.selectF(s.less(lane, baseSpv._uint(8)), local, 24)])
  inverse = s.ext(32, [s.plus(s.divide(squares, s.toFloat(width)), s.asFloat(s.param(4)))])

  groups = s.divu(width, baseSpv._uint(32))
  word = s.bitAnd(lane, baseSpv._uint(7))
  pack = s.loopFrom(27, row, groups, baseSpv._uint(8))
  group = pack[3]
  col = s.add(s.mul(group, baseSpv._uint(32)), s.mul(word, baseSpv._uint(4)))
  values = []
  for i = 0 to 3
    index = s.add(col, baseSpv._uint(i))
    value = s.times(s.times(s.get(s.add(input, index)), inverse), s.get(s.add(s.param(3), index)))
    values = values + [value]
  end for
  writer = s.beginIf(s.less(lane, baseSpv._uint(8)))
  for i = 0 to 3
    s.set(s.add(s.add(output, col), baseSpv._uint(i)), values[i])
  end for
  s.endIf(writer)
  packed = s.add(s.param(6), s.mul(s.add(s.mul(token, groups), group), baseSpv._uint(10)))
  _packActivation(s, lane, word, values, packed)
  s.endLoop(pack)
  s.endIf(active)
end function

function packedKind(kind)
  return kind == gguf.TYPE_Q3_K or kind == gguf.TYPE_Q4_K or kind == gguf.TYPE_Q5_K or kind == gguf.TYPE_Q6_K or kind == gguf.TYPE_IQ3_XXS
end function

function _packedProject(s, kind, inputs, lane, row, width)
  blockCount = s.divu(width, baseSpv._uint(256))
  word = s.mod(lane, baseSpv._uint(8))
  byte = s.mul(word, baseSpv._uint(4))
  pair = s.divu(lane, baseSpv._uint(8))
  start = s.mul(row, blockCount)
  cycle = s.loopFrom(27, 22, blockCount, baseSpv._uint(1))
  block = cycle[3]
  index = s.add(start, block)
  if kind == gguf.TYPE_Q6_K then
    _packedQ6(s, index, block, inputs, word, byte, pair)
  else if kind == gguf.TYPE_Q3_K then
    _packedQ3(s, index, block, inputs, word, byte, pair)
  else if kind == gguf.TYPE_IQ3_XXS then
    _packedIQ3(s, index, block, inputs, word, pair)
  else
    _packedQ4Q5(s, index, block, inputs, word, byte, pair, kind == gguf.TYPE_Q5_K)
  end if
  s.endLoop(cycle)
end function

function _packedQ3(s, index, block, inputs, word, byte, pair)
  base = s.mul(index, baseSpv._uint(110))
  d = s.kernel.half(s.add(base, baseSpv._uint(108)))
  shift = s.shl(pair, baseSpv._uint(1))
  at = s.add(base, byte)
  high = _unalignedWord(s, at)
  for half = 0 to 1
    group = s.add(pair, baseSpv._uint(half * 4))
    codes = _unalignedWord(s, s.add(at, baseSpv._uint(32 + half * 32)))
    low = s.bitAnd(s.shr(codes, shift), 411)
    missing = s.bitAnd(s.bitXor(s.shr(high, group), 410), 410)
    quant = s.bitOr(low, s.mul(missing, baseSpv._uint(252)))
    scaleIndex = s.add(s.shl(group, baseSpv._uint(1)), s.shr(word, baseSpv._uint(2)))
    scale = s.times(d, s.kernel.q3Scale(base, scaleIndex))
    _dotAccumulate(s, inputs, block, group, word, quant, scale, 24, true)
  end for
end function

function _packedIQ3(s, index, block, inputs, word, pair)
  base = s.mul(index, baseSpv._uint(98))
  d = s.kernel.half(base)
  laneShift = s.mul(s.shr(word, baseSpv._uint(1)), baseSpv._uint(7))
  halfShift = s.shl(s.bitAnd(word, baseSpv._uint(1)), baseSpv._uint(2))
  for half = 0 to 1
    group = s.add(pair, baseSpv._uint(half * 4))
    meta = _unalignedWord(s, s.add(base, s.add(baseSpv._uint(66), s.shl(group, baseSpv._uint(2)))))
    codes = s.add(s.shl(group, baseSpv._uint(3)), word)
    grid = s.kernel.byte(s.add(base, s.add(baseSpv._uint(2), codes)))
    magnitude = s.kernel.codebook(grid, s.param(8))
    signs = s.bitAnd(s.shr(meta, laneShift), baseSpv._uint(127))
    parity = s.bitAnd(s.kernel.value(205, 5, [signs]), baseSpv._uint(1))
    pattern = s.shr(s.bitOr(signs, s.shl(parity, baseSpv._uint(7))), halfShift)
    ones = 22
    for i = 0 to 3
      bit = s.bitAnd(s.shr(pattern, baseSpv._uint(i)), baseSpv._uint(1))
      ones = s.bitOr(ones, s.shl(bit, baseSpv._uint(i * 8)))
    end for
    quant = s.add(s.bitXor(magnitude, s.mul(ones, baseSpv._uint(255))), ones)
    numerator = s.add(s.shl(s.shr(meta, baseSpv._uint(28)), baseSpv._uint(1)), baseSpv._uint(1))
    scale = s.times(s.times(d, 478), s.toFloat(numerator))
    _dotAccumulate(s, inputs, block, group, word, quant, scale, 24, true)
  end for
end function

function _packedQ4Q5(s, index, block, inputs, word, byte, pair, fiveBit)
  blockBytes = 144
  payload = 16
  if fiveBit then blockBytes = 176 payload = 48 end if
  base = s.mul(index, baseSpv._uint(blockBytes))
  wordBase = s.shr(base, baseSpv._uint(2))
  first = s.kernel.word(wordBase)
  scales = s.kernel.value(12, 61, [56, 62, first])
  d = s.kernel.value(81, 6, [scales, 0])
  dmin = s.kernel.value(81, 6, [scales, 1])
  address = s.add(base, s.add(baseSpv._uint(payload), s.add(s.mul(pair, baseSpv._uint(32)), byte)))
  packed = s.kernel.word(s.shr(address, baseSpv._uint(2)))
  high = 22
  if fiveBit then high = s.kernel.word(s.shr(s.add(base, s.add(baseSpv._uint(16), byte)), baseSpv._uint(2))) end if
  scaleLow = s.kernel.word(s.add(wordBase, baseSpv._uint(1)))
  minLow = s.kernel.word(s.add(wordBase, baseSpv._uint(2)))
  scaleMinHigh = s.kernel.word(s.add(wordBase, baseSpv._uint(3)))
  groupBase = s.mul(pair, baseSpv._uint(2))
  for phase = 0 to 1
    group = s.add(groupBase, baseSpv._uint(phase))
    quant = s.bitAnd(s.shr(packed, baseSpv._uint(phase * 4)), 409)
    if fiveBit then quant = s.bitOr(quant, s.shl(s.bitAnd(s.shr(high, group), 410), baseSpv._uint(4))) end if
    shift = s.mul(s.mod(group, baseSpv._uint(4)), baseSpv._uint(8))
    a = s.bitAnd(s.shr(scaleLow, shift), baseSpv._uint(255))
    b = s.bitAnd(s.shr(minLow, shift), baseSpv._uint(255))
    upper = s.bitAnd(s.shr(scaleMinHigh, shift), baseSpv._uint(255))
    lowerGroup = s.less(group, baseSpv._uint(4))
    mask = s.sub(s.shl(baseSpv._uint(1), baseSpv._uint(6)), baseSpv._uint(1))
    scaleHi = s.bitOr(s.bitAnd(upper, baseSpv._uint(15)), s.shl(s.shr(a, baseSpv._uint(6)), baseSpv._uint(4)))
    minHi = s.bitOr(s.shr(upper, baseSpv._uint(4)), s.shl(s.shr(b, baseSpv._uint(6)), baseSpv._uint(4)))
    scale = s.times(d, s.toFloat(s.selectU(lowerGroup, s.bitAnd(a, mask), scaleHi)))
    minimum = s.times(dmin, s.toFloat(s.selectU(lowerGroup, s.bitAnd(b, mask), minHi)))
    _dotAccumulate(s, inputs, block, group, word, quant, scale, minimum, false)
  end for
end function

function _unalignedWord(s, address)
  // Some quantized blocks alternate between 32- and 16-bit alignment.
  index = s.shr(address, baseSpv._uint(2))
  first = s.kernel.word(index)
  second = s.kernel.word(s.add(index, baseSpv._uint(1)))
  even = s.equal(s.bitAnd(address, baseSpv._uint(2)), 22)
  return s.selectU(even, first, s.bitOr(s.shr(first, baseSpv._uint(16)), s.shl(second, baseSpv._uint(16))))
end function

function _packedQ6(s, index, block, inputs, word, byte, pair)
  base = s.mul(index, baseSpv._uint(210))
  d = s.kernel.half(s.add(base, baseSpv._uint(208)))
  lowShift = s.mul(s.divu(pair, baseSpv._uint(2)), baseSpv._uint(4))
  highShift = s.mul(pair, baseSpv._uint(2))
  start = s.add(base, byte)
  lowIndex = s.add(start, s.mul(s.mod(pair, baseSpv._uint(2)), baseSpv._uint(32)))
  for half = 0 to 1
    group = s.add(pair, baseSpv._uint(half * 4))
    low = _unalignedWord(s, s.add(lowIndex, baseSpv._uint(half * 64)))
    high = _unalignedWord(s, s.add(start, baseSpv._uint(128 + half * 32)))
    bottom = s.bitAnd(s.shr(low, lowShift), 409)
    top = s.shl(s.bitAnd(s.shr(high, highShift), 411), baseSpv._uint(4))
    biasAdjusted = s.bitXor(s.bitOr(bottom, top), 412)
    sign = s.bitAnd(biasAdjusted, 412)
    quant = s.bitOr(biasAdjusted, s.bitOr(s.shl(sign, baseSpv._uint(1)), s.shl(sign, baseSpv._uint(2))))
    scaleIndex = s.add(s.mul(group, baseSpv._uint(2)), s.divu(word, baseSpv._uint(4)))
    scaleCode = s.kernel.byte(s.add(base, s.add(baseSpv._uint(192), scaleIndex)))
    scale = s.times(d, s.kernel.signedByte(scaleCode))
    _dotAccumulate(s, inputs, block, group, word, quant, scale, 24, true)
  end for
end function

function _dotAccumulate(s, inputs, block, group, word, quant, scale, minimum, centered)
  groupIndex = s.add(s.mul(block, baseSpv._uint(8)), group)
  groupOffset = s.mul(groupIndex, baseSpv._uint(10))
  dot = 4452 // signed activations, unsigned affine weights
  if centered then dot = 4450 end if
  for i = 0 to len(inputs) - 1
    input = s.add(inputs[i], groupOffset)
    signal = s.asUint(s.get(s.add(input, word)))
    product = s.kernel.value(dot, 62, [signal, quant, 0])
    gain = s.times(scale, s.get(s.add(input, baseSpv._uint(8))))
    sum = s.loadF(404 + i)
    if not centered then
      groupSum = s.get(s.add(input, baseSpv._uint(9)))
      correction = s.times(minimum, s.selectF(s.equal(word, 22), groupSum, 24))
      sum = s.minus(sum, correction)
    end if
    s.emit(62, [404 + i, s.ext(50, [s.signedFloat(product), gain, sum])])
  end for
end function

function _normalize(s, l2, withResidual = false)
  lane = s.coordinate(0)
  head = s.coordinate(1)
  token = s.coordinate(2)
  enabled = s.beginIf(s.less(token, _tokenCount(s)))
  width = s.param(2)
  offset = s.add(s.mul(token, s.param(4)), s.mul(head, s.param(3)))
  input = s.add(s.param(0), offset)
  output = s.add(s.param(1), s.add(s.mul(token, s.param(5)), s.mul(head, width)))
  s.emit(62, [28, 24])
  cycle = s.loopFrom(27, lane, width, baseSpv._uint(64))
  address = s.add(input, cycle[3])
  value = s.get(address)
  if withResidual then
    value = s.plus(value, s.get(s.add(s.add(s.param(8), offset), cycle[3])))
    s.set(address, value)
  end if
  s.emit(62, [28, s.ext(50, [value, value, s.loadF(28)])])
  s.endLoop(cycle)
  s.reduce(s.loadF(28), lane, lane, 64)
  if withResidual then s.emit(224, [baseSpv._uint(2), baseSpv._uint(2), 421]) end if
  squares = s.loadF(s.shared(22))
  if not l2 then squares = s.divide(squares, s.toFloat(width)) end if
  inverse = s.ext(32, [s.plus(squares, s.asFloat(s.param(7)))])
  cycle = s.loopFrom(27, lane, width, baseSpv._uint(64))
  col = cycle[3]
  value = s.times(s.get(s.add(input, col)), inverse)
  if not l2 then value = s.times(value, s.get(s.add(s.param(6), col))) end if
  s.set(s.add(output, col), value)
  s.endLoop(cycle)
  s.endIf(enabled)
end function

function _rotate(s)
  index = s.coordinate(0)
  token = s.coordinate(2)
  pairs = s.param(2)
  active = s.kernel.value(167, 19, [s.less(index, s.param(3)), s.less(token, _tokenCount(s))])
  enabled = s.beginIf(active)
  pair = s.mod(index, pairs)
  head = s.divu(index, pairs)
  width = s.param(4)
  step = s.param(6)
  destination = s.add(s.param(0), s.add(s.mul(token, s.param(5)), s.add(s.mul(head, width), s.mul(pair, step))))
  spacing = s.selectU(s.equal(step, baseSpv._uint(1)), pairs, baseSpv._uint(1))
  right = s.add(destination, spacing)
  first = s.get(destination)
  second = s.get(right)
  input = s.add(s.param(7), s.mul(token, baseSpv._uint(INPUT_WORDS)))
  scalar = s.asUint(s.get(s.add(input, baseSpv._uint(1))))
  axis = s.mod(pair, baseSpv._uint(3))
  coordinate = s.asUint(s.get(s.add(input, s.add(axis, baseSpv._uint(1)))))
  section = s.selectU(s.equal(axis, 22), s.param(8), s.selectU(s.equal(axis, baseSpv._uint(1)), s.param(9), s.param(10)))
  spatial = s.selectU(s.less(pair, s.mul(section, baseSpv._uint(3))), coordinate, 22)
  image = s.asUint(s.get(s.add(input, baseSpv._uint(4))))
  position = s.selectU(s.equal(image, 22), scalar, spatial)
  angle = s.times(s.toFloat(position), s.get(s.add(s.param(1), pair)))
  sine = s.ext(13, [angle])
  cosine = s.ext(14, [angle])
  s.set(destination, s.minus(s.times(first, cosine), s.times(second, sine)))
  s.set(right, s.plus(s.times(first, sine), s.times(second, cosine)))
  s.endIf(enabled)
end function

function _elementwise(s, operation)
  index = s.coordinate(0)
  token = s.coordinate(2)
  width = s.param(2)
  active = s.kernel.value(167, 19, [s.less(index, width), s.less(token, _tokenCount(s))])
  enabled = s.beginIf(active)
  lane = s.add(s.mul(token, width), index)
  left = s.get(s.add(s.param(0), lane))
  right = s.get(s.add(s.param(1), lane))
  result = void
  if operation == RESIDUAL then result = s.plus(left, right)
  else if operation == FEED_GATE then result = s.times(s.silu(left), right)
  else result = s.times(left, s.silu(right)) end if
  s.set(s.add(s.param(3), lane), result)
  s.endIf(enabled)
end function

function _convolution(s)
  channel = s.coordinate(0)
  width = s.param(2)
  lag = s.sub(s.param(3), baseSpv._uint(1))
  enabled = s.beginIf(s.less(channel, width))
  weights = s.add(s.param(4), s.mul(channel, s.param(3)))
  first = _basePosition(s)
  sequence = s.loopFrom(29, 22, _tokenCount(s), baseSpv._uint(1))
  position = s.add(first, sequence[3])
  address = s.add(s.mul(sequence[3], width), channel)
  current = s.get(s.add(s.param(0), address))
  s.emit(62, [28, s.times(current, s.get(s.add(weights, lag)))])

  taps = s.loopFrom(27, 22, lag, baseSpv._uint(1))
  time = s.add(position, taps[3])
  valid = s.beginIf(s.less(lag, s.add(time, baseSpv._uint(1))))
  history = s.mod(s.sub(time, lag), lag)
  past = s.getState(s.add(s.mul(history, width), channel))
  weight = s.get(s.add(weights, taps[3]))
  s.emit(62, [28, s.ext(50, [past, weight, s.loadF(28)])])
  s.endIf(valid)
  s.endLoop(taps)

  s.set(s.add(s.param(1), address), s.silu(s.loadF(28)))
  slot = s.mod(position, lag)
  s.setState(s.add(s.mul(slot, width), channel), current)
  s.endLoop(sequence)
  s.endIf(enabled)
end function

function _delta(s)
  row = s.coordinate(0)
  rows = s.param(7)
  enabled = s.beginIf(s.less(row, rows))
  width = s.param(5)
  keyHeads = s.param(6)
  head = s.divu(row, width)
  heads = s.divu(rows, width)
  keyWidth = s.mul(width, keyHeads)
  queryWidth = s.mul(keyWidth, baseSpv._uint(2))
  channel = s.mul(s.mod(head, keyHeads), width)
  dt = s.get(s.add(s.param(10), head))
  baseDecay = s.get(s.add(s.param(9), head))
  matrixBase = s.add(s.param(8), row)
  scale = s.asFloat(s.param(12))
  sequence = s.loopFrom(29, 22, _tokenCount(s), baseSpv._uint(1))
  token = sequence[3]
  position = s.add(_basePosition(s), token)
  headIndex = s.add(s.mul(token, heads), head)
  rate = s.sigmoid(s.get(s.add(s.param(3), headIndex)))
  alpha = s.plus(s.get(s.add(s.param(2), headIndex)), dt)
  capped = s.selectF(s.greater(alpha, s.asFloat(s.param(13))), s.asFloat(s.param(13)), alpha)
  softplus = s.ext(28, [s.plus(45, s.ext(27, [capped]))])
  softplus = s.selectF(s.greater(alpha, s.asFloat(s.param(13))), alpha, softplus)
  decay = s.ext(27, [s.times(baseDecay, softplus)])
  decay = s.selectF(s.equal(position, 22), 24, decay)
  query = s.add(s.param(0), s.add(s.mul(token, queryWidth), channel))
  key = s.add(query, keyWidth)
  value = s.get(s.add(s.param(1), s.add(s.mul(token, s.param(11)), s.add(queryWidth, row))))

  s.emit(62, [28, 24])
  predict = s.loopFrom(27, 22, width, baseSpv._uint(1))
  col = predict[3]
  state = s.getState(s.add(matrixBase, s.mul(col, rows)))
  k = s.get(s.add(key, col))
  s.emit(62, [28, s.ext(50, [s.times(decay, state), k, s.loadF(28)])])
  s.endLoop(predict)

  residual = s.times(rate, s.minus(value, s.loadF(28)))
  s.emit(62, [28, 24])
  update = s.loopFrom(27, 22, width, baseSpv._uint(1))
  col = update[3]
  address = s.add(matrixBase, s.mul(col, rows))
  state = s.getState(address)
  k = s.get(s.add(key, col))
  q = s.get(s.add(query, col))
  updated = s.ext(50, [residual, k, s.times(decay, state)])
  s.setState(address, updated)
  s.emit(62, [28, s.ext(50, [q, updated, s.loadF(28)])])
  s.endLoop(update)
  output = s.add(s.param(4), s.add(s.mul(token, rows), row))
  s.set(output, s.times(scale, s.loadF(28)))
  s.endLoop(sequence)
  s.endIf(enabled)
end function

function _attention(s, operation)
  index = s.coordinate(0)
  token = s.coordinate(2)
  enabled = s.beginIf(s.less(token, _tokenCount(s)))
  position = s.add(_basePosition(s), token)
  count = s.add(position, baseSpv._uint(1))
  // The audio encoder sees its whole window. Decoder attention stays causal.
  if operation != KV_APPEND then count = s.selectU(s.equal(s.param(15), 22), count, _tokenCount(s)) end if
  width = s.param(6)
  heads = s.param(7)
  kvHeads = s.param(8)
  queryWidth = s.mul(heads, width)
  kvWidth = s.mul(kvHeads, width)
  stride = s.mul(kvWidth, baseSpv._uint(2))
  scoreStride = s.add(s.param(9), baseSpv._uint(1))
  window = s.param(11)
  first = s.selectU(s.kernel.value(167, 19, [s.less(22, window), s.less(window, count)]), s.sub(count, window), 22)
  if operation == KV_APPEND then
    active = s.beginIf(s.less(index, kvWidth))
    offset = s.add(s.mul(token, kvWidth), index)
    key = s.get(s.add(s.param(1), offset))
    value = s.get(s.add(s.param(2), offset))
    cache = s.add(s.mul(position, stride), index)
    s.setState(cache, key)
    s.setState(s.add(cache, kvWidth), value)
    s.endIf(active)
  else if operation == SCORES then
    active = s.beginIf(s.kernel.value(167, 19, [s.less(index, count), s.kernel.value(174, 19, [index, first])]))
    head = s.coordinate(1)
    kvHead = s.divu(head, s.divu(heads, kvHeads))
    query = s.add(s.param(0), s.add(s.mul(token, queryWidth), s.mul(head, width)))
    key = s.add(s.mul(index, stride), s.mul(kvHead, width))
    score = s.add(s.param(3), s.mul(s.add(s.mul(token, heads), head), scoreStride))
    s.emit(62, [28, 24])
    cycle = s.loopFrom(27, 22, width, baseSpv._uint(1))
    col = cycle[3]
    q = s.get(s.add(query, col))
    k = s.getState(s.add(key, col))
    s.emit(62, [28, s.ext(50, [q, k, s.loadF(28)])])
    s.endLoop(cycle)
    scale = s.asFloat(s.param(10))
    length = s.param(13)
    s.emit(62, [31, scale])
    scaled = s.beginIf(s.less(22, length))
    band = s.toFloat(s.divu(position, length))
    temperature = s.plus(45, s.times(s.asFloat(s.param(14)), s.ext(28, [s.plus(45, band)])))
    s.emit(62, [31, s.times(scale, temperature)])
    s.endIf(scaled)
    s.set(s.add(score, index), s.times(s.loadF(28), s.loadF(31)))
    s.endIf(active)
  else if operation == SOFTMAX then
    active = s.beginIf(s.less(index, heads))
    score = s.add(s.param(3), s.mul(s.add(s.mul(token, heads), index), scoreStride))
    sink = s.selectF(s.equal(s.param(12), 22), 46, s.get(s.add(s.param(12), index)))
    s.emit(62, [28, sink])
    cycle = s.loopFrom(27, first, count, baseSpv._uint(1))
    value = s.get(s.add(score, cycle[3]))
    s.emit(62, [28, s.ext(40, [value, s.loadF(28)])])
    s.endLoop(cycle)
    maximum = s.loadF(28)
    s.emit(62, [28, s.ext(27, [s.minus(sink, maximum)])])
    cycle = s.loopFrom(27, first, count, baseSpv._uint(1))
    address = s.add(score, cycle[3])
    weight = s.ext(27, [s.minus(s.get(address), maximum)])
    s.set(address, weight)
    s.emit(62, [28, s.plus(s.loadF(28), weight)])
    s.endLoop(cycle)
    s.set(s.add(score, s.param(9)), s.loadF(28))
    s.endIf(active)
  else
    active = s.beginIf(s.less(index, queryWidth))
    head = s.divu(index, width)
    channel = s.mod(index, width)
    kvHead = s.divu(head, s.divu(heads, kvHeads))
    value = s.add(kvWidth, s.add(s.mul(kvHead, width), channel))
    score = s.add(s.param(3), s.mul(s.add(s.mul(token, heads), head), scoreStride))
    s.emit(62, [28, 24])
    cycle = s.loopFrom(27, first, count, baseSpv._uint(1))
    past = cycle[3]
    weight = s.get(s.add(score, past))
    cached = s.getState(s.add(s.mul(past, stride), value))
    s.emit(62, [28, s.ext(50, [cached, weight, s.loadF(28)])])
    s.endLoop(cycle)
    output = s.add(s.param(4), s.add(s.mul(token, queryWidth), index))
    averaged = s.divide(s.loadF(28), s.get(s.add(score, s.param(9))))
    s.emit(62, [31, averaged])
    gated = s.beginIf(s.less(22, s.param(5)))
    gateRow = s.add(s.param(5), s.mul(s.add(s.mul(token, heads), head), s.mul(width, baseSpv._uint(2))))
    gate = s.get(s.add(gateRow, s.add(width, channel)))
    s.emit(62, [31, s.times(averaged, s.sigmoid(gate))])
    s.endIf(gated)
    s.set(output, s.loadF(31))
    s.endIf(active)
  end if
  s.endIf(enabled)
end function

function _bestToken(s, partial)
  invocation = s.coordinate(0)
  lane = s.mod(invocation, baseSpv._uint(64))
  group = s.divu(invocation, baseSpv._uint(64))
  start = lane
  limit = s.param(1)
  if partial then
    offset = s.mul(group, 413)
    start = s.add(offset, lane)
    last = s.add(offset, 413)
    limit = s.selectU(s.less(limit, last), limit, last)
  end if
  s.emit(62, [28, 46])
  s.emit(62, [33, 22])
  cycle = s.loopFrom(27, start, limit, baseSpv._uint(64))
  index = cycle[3]
  if not partial then index = s.asUint(s.get(s.add(s.param(3), index))) end if
  score = s.get(s.add(s.param(0), index))
  previous = s.loadF(28)
  better = s.greater(score, previous)
  s.emit(62, [28, s.selectF(better, score, previous)])
  s.emit(62, [33, s.selectU(better, index, s.loadU(33))])
  s.endLoop(cycle)
  s.emit(62, [s.shared(lane), s.loadF(28)])
  s.emit(62, [s.shared(s.add(lane, baseSpv._uint(64))), s.asFloat(s.loadU(33))])
  s.barrier()
  leader = s.beginIf(s.equal(lane, 22))
  s.emit(62, [28, 46])
  s.emit(62, [33, 22])
  cycle = s.loopFrom(27, 22, baseSpv._uint(64), baseSpv._uint(1))
  score = s.loadF(s.shared(cycle[3]))
  index = s.asUint(s.loadF(s.shared(s.add(cycle[3], baseSpv._uint(64)))))
  previous = s.loadF(28)
  winner = s.loadU(33)
  equalScore = s.kernel.value(180, 19, [score, previous])
  lowerIndex = s.less(index, winner)
  tie = s.kernel.value(167, 19, [equalScore, lowerIndex])
  better = s.kernel.value(166, 19, [s.greater(score, previous), tie])
  s.emit(62, [28, s.selectF(better, score, previous)])
  s.emit(62, [33, s.selectU(better, index, winner)])
  s.endLoop(cycle)
  s.set(s.add(s.param(2), group), s.asFloat(s.loadU(33)))
  s.endIf(leader)
end function
