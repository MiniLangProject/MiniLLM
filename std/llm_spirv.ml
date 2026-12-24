// SPDX-License-Identifier: Apache-2.0
package std.llm_spirv

import std.bytes as raw
import std.ds.list as lists
import std.llm_gguf as gguf
import std.llm_iq as iq
import std.llm_iq2 as iq2

const IQ_PTR = 470
const IQ_TABLE = 471

// SPIR-V 1.0 instructions used by the matrix/vector reference kernel.
const OP_ENTRY_POINT = 15
const OP_EXECUTION_MODE = 16
const OP_CAPABILITY = 17
const OP_TYPE_VOID = 19
const OP_TYPE_BOOL = 20
const OP_TYPE_INT = 21
const OP_TYPE_FLOAT = 22
const OP_TYPE_VECTOR = 23
const OP_TYPE_RUNTIME_ARRAY = 29
const OP_TYPE_STRUCT = 30
const OP_TYPE_POINTER = 32
const OP_TYPE_FUNCTION = 33
const OP_CONSTANT = 43
const OP_FUNCTION = 54
const OP_FUNCTION_END = 56
const OP_VARIABLE = 59
const OP_LOAD = 61
const OP_STORE = 62
const OP_ACCESS_CHAIN = 65
const OP_DECORATE = 71
const OP_MEMBER_DECORATE = 72
const OP_COMPOSITE_EXTRACT = 81
const OP_IADD = 128
const OP_FADD = 129
const OP_ISUB = 130
const OP_FSUB = 131
const OP_IMUL = 132
const OP_FMUL = 133
const OP_UDIV = 134
const OP_FDIV = 136
const OP_UMOD = 137
const OP_SELECT = 169
const OP_ULESS_THAN = 176
const OP_LOOP_MERGE = 246
const OP_SELECTION_MERGE = 247
const OP_LABEL = 248
const OP_BRANCH = 249
const OP_BRANCH_CONDITIONAL = 250
const OP_RETURN = 253
const DELTA_STATE = -1
const ATTENTION_SCORES = -2
const ATTENTION_SOFTMAX = -3
const ATTENTION_VALUES = -4
const ATTENTION_APPEND = -5
const ATTENTION_INPUT_WORDS = 6

function _emit(words, opcode, operands)
  words.add(((len(operands) + 1) << 16) | opcode)
  for each operand in operands
    words.add(operand)
  end for
end function

// IDs 64..95 are uint constants 0..31. The remaining constants are block
// sizes and offsets used by the quantized GGUF layouts.
function _uint(value)
  if value < 32 then return value + 64 end if
  return value + 96
end function

struct Kernel
  words
  nextId

  function value(opcode, typeId, operands)
    id = this.nextId
    this.nextId = id + 1
    _emit(this.words, opcode, [typeId, id] + operands)
    return id
  end function

  function uintOp(opcode, x, y)
    return this.value(opcode, 5, [x, y])
  end function

  function word(index)
    pointer = this.value(OP_ACCESS_CHAIN, 60, [13, 22, index])
    return this.value(OP_LOAD, 5, [pointer])
  end function

  function input(index)
    pointer = this.value(OP_ACCESS_CHAIN, 12, [14, 22, index])
    return this.value(OP_LOAD, 6, [pointer])
  end function

  function byte(offset)
    index = this.uintOp(194, offset, _uint(2)) // ShiftRightLogical
    word = this.word(index)
    lane = this.uintOp(199, offset, _uint(3)) // BitwiseAnd
    shift = this.uintOp(196, lane, _uint(3)) // ShiftLeftLogical
    extracted = this.uintOp(194, word, shift)
    return this.uintOp(199, extracted, _uint(255))
  end function

  function halfBits(offset)
    index = this.uintOp(194, offset, _uint(2))
    word = this.word(index)
    lane = this.uintOp(199, offset, _uint(2))
    shift = this.uintOp(196, lane, _uint(3))
    return this.uintOp(194, word, shift)
  end function

  function half(offset)
    bits = this.halfBits(offset)
    pair = this.value(12, 61, [56, 62, bits]) // GLSL.std.450 UnpackHalf2x16
    return this.value(OP_COMPOSITE_EXTRACT, 6, [pair, 0])
  end function

  function unalignedWord(offset)
    index = this.uintOp(194, offset, _uint(2))
    lane = this.uintOp(199, offset, _uint(3))
    bits = this.uintOp(196, lane, _uint(3))
    first = this.uintOp(194, this.word(index), bits)
    aligned = this.value(170, 19, [lane, _uint(0)])
    next = this.uintOp(OP_IADD, index, _uint(1))
    second = this.word(this.value(169, 5, [aligned, index, next]))
    high = this.uintOp(196, second, this.uintOp(199, this.uintOp(OP_ISUB, _uint(32), bits), _uint(31)))
    return this.value(169, 5, [aligned, first, this.uintOp(197, first, high)])
  end function

  function codebook(index, table = void)
    if table is not void then return this.value(124, 5, [this.input(this.uintOp(OP_IADD, table, index))]) end if
    pointer = this.value(OP_ACCESS_CHAIN, IQ_PTR, [IQ_TABLE, index])
    return this.value(OP_LOAD, 5, [pointer])
  end function

  function signedFloat(bits)
    signed = this.value(124, 62, [bits]) // Bitcast
    return this.value(111, 6, [signed]) // ConvertSToF
  end function

  function signedByte(bits)
    flipped = this.uintOp(198, bits, _uint(128)) // BitwiseXor
    return this.signedFloat(this.uintOp(OP_ISUB, flipped, _uint(128)))
  end function

  function decoded(kind, index, table = void)
    if kind == gguf.TYPE_MXFP4 then return this.mx(index) end if
    if kind == gguf.TYPE_F32 then return this.value(124, 6, [this.word(index)]) end if
    if kind == gguf.TYPE_F16 or kind == gguf.TYPE_BF16 then
      offset = this.uintOp(196, index, _uint(1))
      if kind == gguf.TYPE_F16 then return this.half(offset) end if
      bits = this.uintOp(196, this.halfBits(offset), _uint(16))
      return this.value(124, 6, [bits])
    end if
    if kind == gguf.TYPE_Q4_0 or kind == gguf.TYPE_Q4_1 or kind == gguf.TYPE_Q5_0 or kind == gguf.TYPE_Q5_1 or kind == gguf.TYPE_Q8_0 then return this.legacy(kind, index) end if
    block = this.uintOp(194, index, _uint(8))
    column = this.uintOp(199, index, _uint(255))
    if kind == gguf.TYPE_Q3_K then return this.q3(block, column) end if
    if kind == gguf.TYPE_Q2_K then return this.q2(block, column) end if
    if kind == gguf.TYPE_IQ2_XXS or kind == gguf.TYPE_IQ2_XS then return this.iq2(block, column, table, kind == gguf.TYPE_IQ2_XS) end if
    if kind == gguf.TYPE_IQ3_XXS then return this.iq3(block, column, table) end if
    if kind == gguf.TYPE_IQ4_XS then return this.iq4(block, column, table) end if
    if kind == gguf.TYPE_Q6_K then return this.q6(block, column) end if
    return this.q4q5(block, column, kind == gguf.TYPE_Q5_K)
  end function

  function q2(block, column)
    offset = this.uintOp(OP_IMUL, block, _uint(84))
    group = this.uintOp(194, column, _uint(4))
    scale = this.byte(this.uintOp(OP_IADD, offset, group))
    low = this.uintOp(199, scale, _uint(15))
    high = this.uintOp(194, scale, _uint(4))
    region = this.uintOp(196, this.uintOp(194, column, _uint(7)), _uint(5))
    lane = this.uintOp(199, column, _uint(31))
    address = this.uintOp(OP_IADD, this.uintOp(OP_IADD, offset, _uint(16)), this.uintOp(OP_IADD, region, lane))
    shift = this.uintOp(196, this.uintOp(199, this.uintOp(194, column, _uint(5)), _uint(3)), _uint(1))
    value = this.uintOp(199, this.uintOp(194, this.byte(address), shift), _uint(3))
    normalized = this.value(112, 6, [this.uintOp(OP_IMUL, low, value)])
    gain = this.value(OP_FMUL, 6, [this.half(this.uintOp(OP_IADD, offset, _uint(80))), normalized])
    bias = this.value(OP_FMUL, 6, [this.half(this.uintOp(OP_IADD, offset, _uint(82))), this.value(112, 6, [high])])
    return this.value(OP_FSUB, 6, [gain, bias])
  end function

  function iq2(block, column, table, extraScale)
    size = 66
    if extraScale then size = 74 end if
    offset = this.uintOp(OP_IMUL, block, _uint(size))
    group = this.uintOp(194, column, _uint(5))
    part = this.uintOp(199, this.uintOp(194, column, _uint(3)), _uint(3))
    lane = this.uintOp(199, column, _uint(7))
    symbols = this.uintOp(OP_IADD, this.uintOp(OP_IADD, offset, _uint(2)), this.uintOp(196, group, _uint(3)))
    index = void
    signs = void
    scale = void
    if extraScale then
      word = this.halfBits(this.uintOp(OP_IADD, symbols, this.uintOp(196, part, _uint(1))))
      mask = this.uintOp(OP_ISUB, this.uintOp(196, _uint(1), _uint(9)), _uint(1))
      index = this.uintOp(199, word, mask)
      signs = this.uintOp(199, this.uintOp(194, word, _uint(9)), _uint(127))
      scales = this.byte(this.uintOp(OP_IADD, this.uintOp(OP_IADD, offset, _uint(66)), group))
      shift = this.uintOp(196, this.uintOp(194, part, _uint(1)), _uint(2))
      scale = this.uintOp(199, this.uintOp(194, scales, shift), _uint(15))
    else
      index = this.byte(this.uintOp(OP_IADD, symbols, part))
      packed = this.unalignedWord(this.uintOp(OP_IADD, symbols, _uint(4)))
      signs = this.uintOp(199, this.uintOp(194, packed, this.uintOp(OP_IMUL, part, _uint(7))), _uint(127))
      scale = this.uintOp(194, packed, _uint(28))
    end if
    code = this.codebook(this.uintOp(OP_IADD, this.uintOp(196, index, _uint(1)), this.uintOp(194, lane, _uint(2))), table)
    shift = this.uintOp(196, this.uintOp(199, lane, _uint(3)), _uint(3))
    magnitude = this.uintOp(199, this.uintOp(194, code, shift), _uint(255))
    parity = this.uintOp(199, this.value(205, 5, [signs]), _uint(1))
    pattern = this.uintOp(197, signs, this.uintOp(196, parity, _uint(7)))
    sign = this.uintOp(199, this.uintOp(194, pattern, lane), _uint(1))
    mask = this.uintOp(OP_ISUB, _uint(0), sign)
    value = this.signedFloat(this.uintOp(OP_ISUB, this.uintOp(198, magnitude, mask), mask))
    numerator = this.uintOp(OP_IADD, this.uintOp(196, scale, _uint(1)), _uint(1))
    factor = this.value(OP_FMUL, 6, [this.value(112, 6, [numerator]), 478])
    product = this.value(OP_FMUL, 6, [this.half(offset), factor])
    return this.value(OP_FMUL, 6, [product, this.value(OP_FMUL, 6, [value, 479])])
  end function

  function iq3(block, column, table)
    offset = this.uintOp(OP_IMUL, block, _uint(98))
    group = this.uintOp(194, column, _uint(5))
    lane = this.uintOp(199, column, _uint(31))
    metadata = this.uintOp(OP_IADD, offset, this.uintOp(OP_IADD, _uint(66), this.uintOp(196, group, _uint(2))))
    meta = this.unalignedWord(metadata)
    gridIndex = this.byte(this.uintOp(OP_IADD, offset, this.uintOp(OP_IADD, _uint(2), this.uintOp(194, column, _uint(2)))))
    code = this.codebook(gridIndex, table)
    shift = this.uintOp(196, this.uintOp(199, lane, _uint(3)), _uint(3))
    magnitude = this.uintOp(199, this.uintOp(194, code, shift), _uint(255))
    signShift = this.uintOp(OP_IMUL, this.uintOp(194, lane, _uint(3)), _uint(7))
    signs = this.uintOp(199, this.uintOp(194, meta, signShift), _uint(127))
    parity = this.uintOp(199, this.value(205, 5, [signs]), _uint(1))
    pattern = this.uintOp(197, signs, this.uintOp(196, parity, _uint(7)))
    sign = this.uintOp(199, this.uintOp(194, pattern, this.uintOp(199, lane, _uint(7))), _uint(1))
    signed = this.signedFloat(this.uintOp(OP_ISUB, this.uintOp(198, magnitude, this.uintOp(OP_ISUB, _uint(0), sign)), this.uintOp(OP_ISUB, _uint(0), sign)))
    scaleIndex = this.uintOp(194, meta, _uint(28))
    numerator = this.uintOp(OP_IADD, this.uintOp(196, scaleIndex, _uint(1)), _uint(1))
    factor = this.value(OP_FMUL, 6, [this.value(112, 6, [numerator]), 478])
    return this.value(OP_FMUL, 6, [this.value(OP_FMUL, 6, [this.half(offset), factor]), signed])
  end function

  function iq4(block, column, table)
    offset = this.uintOp(OP_IMUL, block, _uint(136))
    group = this.uintOp(194, column, _uint(5))
    lane = this.uintOp(199, column, _uint(31))
    lowCode = this.byte(this.uintOp(OP_IADD, offset, this.uintOp(OP_IADD, _uint(4), this.uintOp(194, group, _uint(1)))))
    low = this.uintOp(199, this.uintOp(194, lowCode, this.uintOp(196, this.uintOp(199, group, _uint(1)), _uint(2))), _uint(15))
    hiWord = this.halfBits(this.uintOp(OP_IADD, offset, _uint(2)))
    high = this.uintOp(199, this.uintOp(194, hiWord, this.uintOp(196, group, _uint(1))), _uint(3))
    scale = this.uintOp(197, low, this.uintOp(196, high, _uint(4)))
    address = this.uintOp(OP_IADD, this.uintOp(OP_IADD, offset, _uint(8)), this.uintOp(OP_IADD, this.uintOp(196, group, _uint(4)), this.uintOp(199, lane, _uint(15))))
    nibble = this.uintOp(199, this.uintOp(194, this.byte(address), this.uintOp(196, this.uintOp(194, lane, _uint(4)), _uint(2))), _uint(15))
    quant = this.signedFloat(this.uintOp(OP_ISUB, this.codebook(nibble, table), _uint(128)))
    gain = this.signedFloat(this.uintOp(OP_ISUB, scale, _uint(32)))
    return this.value(OP_FMUL, 6, [this.value(OP_FMUL, 6, [this.half(offset), gain]), quant])
  end function

  function q3Scale(offset, group)
    lowCode = this.byte(this.uintOp(OP_IADD, offset, this.uintOp(OP_IADD, _uint(96), this.uintOp(199, group, _uint(7)))))
    lowScale = this.uintOp(199, this.uintOp(194, lowCode, this.uintOp(196, this.uintOp(194, group, _uint(3)), _uint(2))), _uint(15))
    highCode = this.byte(this.uintOp(OP_IADD, offset, this.uintOp(OP_IADD, _uint(104), this.uintOp(199, group, _uint(3)))))
    highScale = this.uintOp(199, this.uintOp(194, highCode, this.uintOp(196, this.uintOp(194, group, _uint(2)), _uint(1))), _uint(3))
    scale = this.uintOp(OP_IADD, lowScale, this.uintOp(196, highScale, _uint(4)))
    return this.signedFloat(this.uintOp(OP_ISUB, scale, _uint(32)))
  end function

  function q3(block, column)
    offset = this.uintOp(OP_IMUL, block, _uint(110))
    group = this.uintOp(194, column, _uint(4))
    region = this.uintOp(194, column, _uint(5))
    lane = this.uintOp(199, column, _uint(31))
    half = this.uintOp(199, this.uintOp(194, column, _uint(2)), _uint(32))
    lowAddress = this.uintOp(OP_IADD, offset, this.uintOp(OP_IADD, _uint(32), this.uintOp(OP_IADD, half, lane)))
    shift = this.uintOp(196, this.uintOp(199, region, _uint(3)), _uint(1))
    quant = this.uintOp(199, this.uintOp(194, this.byte(lowAddress), shift), _uint(3))
    top = this.uintOp(199, this.uintOp(194, this.byte(this.uintOp(OP_IADD, offset, lane)), region), _uint(1))
    quant = this.signedFloat(this.uintOp(OP_ISUB, this.uintOp(OP_IADD, quant, this.uintOp(196, top, _uint(2))), _uint(4)))
    d = this.half(this.uintOp(OP_IADD, offset, _uint(108)))
    return this.value(OP_FMUL, 6, [this.value(OP_FMUL, 6, [d, this.q3Scale(offset, group)]), quant])
  end function

  function mx(index)
    block = this.uintOp(194, index, _uint(5))
    lane = this.uintOp(199, index, _uint(31))
    offset = this.uintOp(OP_IMUL, block, _uint(17))
    exponent = this.byte(offset)
    column = this.uintOp(199, lane, _uint(15))
    packed = this.byte(this.uintOp(OP_IADD, offset, this.uintOp(OP_IADD, _uint(1), column)))
    shift = this.uintOp(194, lane, _uint(4))
    nibble = this.uintOp(199, this.uintOp(194, packed, this.uintOp(196, shift, _uint(2))), _uint(15))
    bit = this.uintOp(196, this.uintOp(199, nibble, _uint(7)), _uint(2))
    magnitude = this.uintOp(199, this.uintOp(194, 489, bit), _uint(15))
    value = this.value(112, 6, [magnitude])
    opposite = this.value(127, 6, [value])
    negative = this.value(176, 19, [_uint(7), nibble])
    signed = this.value(169, 6, [negative, opposite, value])
    unbiased = this.signedFloat(this.uintOp(OP_ISUB, exponent, _uint(128)))
    scale = this.value(12, 6, [56, 29, unbiased])
    return this.value(OP_FMUL, 6, [signed, scale])
  end function

  function legacy(kind, index)
    block = this.uintOp(194, index, _uint(5))
    column = this.uintOp(199, index, _uint(31))
    layout = gguf.tensorLayout(kind)
    offset = this.uintOp(OP_IMUL, block, _uint(layout[1]))
    scale = this.half(offset)
    payload = this.uintOp(OP_IADD, offset, _uint(2))
    if kind == gguf.TYPE_Q8_0 then
      quant = this.signedByte(this.byte(this.uintOp(OP_IADD, payload, column)))
      return this.value(OP_FMUL, 6, [scale, quant])
    end if
    affine = kind == gguf.TYPE_Q4_1 or kind == gguf.TYPE_Q5_1
    fiveBits = kind == gguf.TYPE_Q5_0 or kind == gguf.TYPE_Q5_1
    minimum = 0
    if affine then
      minimum = this.half(payload)
      payload = this.uintOp(OP_IADD, payload, _uint(2))
    end if
    high = _uint(0)
    center = 8
    if fiveBits then
      center = 16
      highByte = this.byte(this.uintOp(OP_IADD, payload, this.uintOp(194, column, _uint(3))))
      bit = this.uintOp(199, this.uintOp(194, highByte, this.uintOp(199, column, _uint(7))), _uint(1))
      high = this.uintOp(196, bit, _uint(4))
      payload = this.uintOp(OP_IADD, payload, _uint(4))
    end if
    location = this.uintOp(OP_IADD, payload, this.uintOp(199, column, _uint(15)))
    packed = this.byte(location)
    nibbleShift = this.uintOp(194, this.uintOp(199, column, _uint(16)), _uint(2))
    low = this.uintOp(199, this.uintOp(194, packed, nibbleShift), _uint(15))
    bits = this.uintOp(197, high, low)
    if affine then
      quant = this.value(112, 6, [bits])
      return this.value(OP_FADD, 6, [this.value(OP_FMUL, 6, [scale, quant]), minimum])
    end if
    quant = this.signedFloat(this.uintOp(OP_ISUB, bits, _uint(center)))
    return this.value(OP_FMUL, 6, [scale, quant])
  end function

  function q4q5(block, column, fiveBit)
    bytesPerBlock = 144
    quantOffset = 16
    if fiveBit then
      bytesPerBlock = 176
      quantOffset = 48
    end if
    base = this.uintOp(OP_IMUL, block, _uint(bytesPerBlock))
    d = this.half(base)
    dmin = this.half(this.uintOp(OP_IADD, base, _uint(2)))
    group = this.uintOp(194, column, _uint(5))
    groupLow = this.uintOp(199, group, _uint(3))
    scaleLocation = this.uintOp(OP_IADD, base, groupLow)
    a = this.byte(this.uintOp(OP_IADD, scaleLocation, _uint(4)))
    b = this.byte(this.uintOp(OP_IADD, scaleLocation, _uint(8)))
    packed = this.byte(this.uintOp(OP_IADD, scaleLocation, _uint(12)))
    lower = this.value(OP_ULESS_THAN, 19, [group, _uint(4)])
    // Low groups take the lower six bits. High groups use a separate nibble
    // plus the two high bits of the low-group byte.
    lowMask = this.uintOp(OP_ISUB, this.uintOp(196, _uint(1), _uint(6)), _uint(1))
    scaleHi = this.uintOp(197, this.uintOp(199, packed, _uint(15)), this.uintOp(196, this.uintOp(194, a, _uint(6)), _uint(4)))
    minHi = this.uintOp(197, this.uintOp(194, packed, _uint(4)), this.uintOp(196, this.uintOp(194, b, _uint(6)), _uint(4)))
    scaleCode = this.value(OP_SELECT, 5, [lower, this.uintOp(199, a, lowMask), scaleHi])
    minCode = this.value(OP_SELECT, 5, [lower, this.uintOp(199, b, lowMask), minHi])
    location = this.uintOp(OP_IADD, base, _uint(quantOffset))
    samePair = this.uintOp(194, column, _uint(6))
    lane = this.uintOp(199, column, _uint(31))
    offset = this.uintOp(OP_IADD, this.uintOp(196, samePair, _uint(5)), lane)
    byte = this.byte(this.uintOp(OP_IADD, location, offset))
    shift = this.uintOp(196, this.uintOp(199, group, _uint(1)), _uint(2))
    quant = this.uintOp(199, this.uintOp(194, byte, shift), _uint(15))
    if fiveBit then
      high = this.byte(this.uintOp(OP_IADD, this.uintOp(OP_IADD, base, _uint(16)), lane))
      bit = this.uintOp(199, this.uintOp(194, high, group), _uint(1))
      quant = this.uintOp(197, quant, this.uintOp(196, bit, _uint(4)))
    end if
    scaled = this.value(OP_FMUL, 6, [d, this.value(112, 6, [scaleCode])])
    minimum = this.value(OP_FMUL, 6, [dmin, this.value(112, 6, [minCode])])
    weighted = this.value(OP_FMUL, 6, [scaled, this.value(112, 6, [quant])])
    return this.value(OP_FSUB, 6, [weighted, minimum])
  end function

  function q6(block, column)
    base = this.uintOp(OP_IMUL, block, _uint(210))
    d = this.half(this.uintOp(OP_IADD, base, _uint(208)))
    lane = this.uintOp(199, column, _uint(31))
    halfIndex = this.uintOp(194, column, _uint(7))
    group = this.uintOp(194, column, _uint(5))
    lowOffset = this.uintOp(OP_IADD, this.uintOp(196, halfIndex, _uint(6)), this.uintOp(196, this.uintOp(199, group, _uint(1)), _uint(5)))
    lowOffset = this.uintOp(OP_IADD, lowOffset, lane)
    low = this.byte(this.uintOp(OP_IADD, base, lowOffset))
    lowShift = this.uintOp(196, this.uintOp(199, this.uintOp(194, column, _uint(6)), _uint(1)), _uint(2))
    low = this.uintOp(199, this.uintOp(194, low, lowShift), _uint(15))
    highOffset = this.uintOp(OP_IADD, _uint(128), this.uintOp(196, halfIndex, _uint(5)))
    highOffset = this.uintOp(OP_IADD, highOffset, lane)
    high = this.byte(this.uintOp(OP_IADD, base, highOffset))
    highShift = this.uintOp(196, this.uintOp(199, group, _uint(3)), _uint(1))
    high = this.uintOp(199, this.uintOp(194, high, highShift), _uint(3))
    value = this.uintOp(197, low, this.uintOp(196, high, _uint(4)))
    quant = this.signedFloat(this.uintOp(OP_ISUB, value, _uint(32)))
    scaleOffset = this.uintOp(OP_IADD, _uint(192), this.uintOp(194, column, _uint(4)))
    scale = this.signedByte(this.byte(this.uintOp(OP_IADD, base, scaleOffset)))
    factor = this.value(OP_FMUL, 6, [d, scale])
    return this.value(OP_FMUL, 6, [factor, quant])
  end function
end struct

function iqDefinitions(kernel, kind)
  values = void
  if kind == gguf.TYPE_IQ3_XXS then values = iq.grid3()
  else if kind == gguf.TYPE_IQ2_XXS then values = iq2.gridXXS()
  else if kind == gguf.TYPE_IQ2_XS then values = iq2.gridXS()
  else if kind == gguf.TYPE_IQ4_XS then values = iq.levels4()
  else return end if
  words = kernel.words
  count = kernel.nextId
  kernel.nextId = kernel.nextId + 1
  _emit(words, 43, [5, count, len(values)])
  _emit(words, 28, [472, 5, count])
  _emit(words, 32, [473, 6, 472])
  _emit(words, 32, [IQ_PTR, 6, 5])
  _emit(words, 43, [6, 478, 0x3e800000])
  _emit(words, 43, [6, 479, 0x3f000000])
  members = lists.List.new()
  members.add(472)
  members.add(474)
  for each value in values
    id = kernel.nextId
    kernel.nextId = id + 1
    _emit(words, 43, [5, id, value])
    members.add(id)
  end for
  _emit(words, 44, members.toArray())
  _emit(words, 59, [473, IQ_TABLE, 6, 474])
end function

function _serialize(kernel)
  words = kernel.words
  words.set(3, kernel.nextId)
  code = bytes(words.len() * 4)
  for i = 0 to words.len() - 1
    raw.writeU32LE(code, i * 4, words.get(i))
  end for
  return code
end function

// One invocation per matrix row. Bindings 0/1/2 hold row-major weights,
// the input vector, and the result. Push constants specify width and rows.
function matrixVector(kind)
  words = lists.List.new()
  kernel = Kernel(words, 512)
  words.addAll([0x07230203, 0x00010000, 0, 0, 0])
  _emit(words, OP_CAPABILITY, [1]) // Shader
  _emit(words, 11, [56, 0x4c534c47, 0x6474732e, 0x3035342e, 0]) // GLSL.std.450
  _emit(words, 14, [0, 1]) // Logical / GLSL450
  _emit(words, OP_ENTRY_POINT, [5, 1, 0x6e69616d, 0, 2]) // GLCompute main
  _emit(words, OP_EXECUTION_MODE, [1, 17, 64, 1, 1]) // LocalSize
  _emit(words, OP_DECORATE, [2, 11, 28]) // GlobalInvocationId
  _emit(words, OP_DECORATE, [9, 6, 4]) // ArrayStride
  _emit(words, OP_MEMBER_DECORATE, [10, 0, 35, 0]) // Offset
  _emit(words, OP_DECORATE, [10, 3]) // BufferBlock
  _emit(words, OP_DECORATE, [57, 6, 4])
  _emit(words, OP_MEMBER_DECORATE, [58, 0, 35, 0])
  _emit(words, OP_DECORATE, [58, 3])
  for i = 0 to 2
    _emit(words, OP_DECORATE, [13 + i, 34, 0]) // DescriptorSet
    _emit(words, OP_DECORATE, [13 + i, 33, i]) // Binding
  end for
  _emit(words, OP_DECORATE, [16, 2]) // Block
  _emit(words, OP_MEMBER_DECORATE, [16, 0, 35, 0])
  _emit(words, OP_MEMBER_DECORATE, [16, 1, 35, 4])
  _emit(words, OP_TYPE_VOID, [3])
  _emit(words, OP_TYPE_FUNCTION, [4, 3])
  _emit(words, OP_TYPE_INT, [5, 32, 0])
  _emit(words, OP_TYPE_FLOAT, [6, 32])
  _emit(words, OP_TYPE_VECTOR, [7, 5, 3])
  _emit(words, OP_TYPE_POINTER, [8, 1, 7]) // Input
  _emit(words, OP_TYPE_RUNTIME_ARRAY, [9, 6])
  _emit(words, OP_TYPE_STRUCT, [10, 9])
  _emit(words, OP_TYPE_POINTER, [11, 2, 10]) // Uniform buffer blocks
  _emit(words, OP_TYPE_POINTER, [12, 2, 6])
  _emit(words, OP_TYPE_RUNTIME_ARRAY, [57, 5])
  _emit(words, OP_TYPE_STRUCT, [58, 57])
  _emit(words, OP_TYPE_POINTER, [59, 2, 58])
  _emit(words, OP_TYPE_POINTER, [60, 2, 5])
  _emit(words, OP_TYPE_VECTOR, [61, 6, 2])
  _emit(words, OP_TYPE_INT, [62, 32, 1])
  _emit(words, OP_TYPE_STRUCT, [16, 5, 5])
  _emit(words, OP_TYPE_POINTER, [17, 9, 16]) // PushConstant
  _emit(words, OP_TYPE_POINTER, [18, 9, 5])
  _emit(words, OP_TYPE_BOOL, [19])
  _emit(words, OP_TYPE_POINTER, [20, 7, 5]) // Function-local uint
  _emit(words, OP_TYPE_POINTER, [21, 7, 6])
  _emit(words, OP_CONSTANT, [5, 22, 0])
  _emit(words, OP_CONSTANT, [5, 23, 1])
  _emit(words, OP_CONSTANT, [6, 24, 0])
  for i = 0 to 31
    _emit(words, OP_CONSTANT, [5, i + 64, i])
  end for
  _emit(words, 43, [5, 489, 0xC8643210])
  for each value in [32, 34, 48, 66, 74, 80, 82, 84, 96, 98, 104, 108, 110, 127, 128, 136, 144, 176, 192, 208, 210, 255, 256]
    _emit(words, OP_CONSTANT, [5, _uint(value), value])
  end for
  iqDefinitions(kernel, kind)
  _emit(words, OP_VARIABLE, [8, 2, 1])
  _emit(words, OP_VARIABLE, [59, 13, 2])
  _emit(words, OP_VARIABLE, [11, 14, 2])
  _emit(words, OP_VARIABLE, [11, 15, 2])
  _emit(words, OP_VARIABLE, [17, 25, 9])
  _emit(words, OP_FUNCTION, [3, 1, 0, 4])
  _emit(words, OP_LABEL, [26])
  _emit(words, OP_VARIABLE, [20, 27, 7]) // column index
  _emit(words, OP_VARIABLE, [21, 28, 7]) // sum
  _emit(words, OP_LOAD, [7, 29, 2])
  _emit(words, OP_COMPOSITE_EXTRACT, [5, 30, 29, 0]) // row
  _emit(words, OP_ACCESS_CHAIN, [18, 31, 25, 23])
  _emit(words, OP_LOAD, [5, 32, 31]) // row count
  _emit(words, OP_ULESS_THAN, [19, 33, 30, 32])
  _emit(words, OP_SELECTION_MERGE, [34, 0])
  _emit(words, OP_BRANCH_CONDITIONAL, [33, 35, 34])
  _emit(words, OP_LABEL, [35])
  _emit(words, OP_ACCESS_CHAIN, [18, 36, 25, 22])
  _emit(words, OP_LOAD, [5, 37, 36]) // row width
  _emit(words, OP_IMUL, [5, 38, 30, 37]) // row offset
  keyRow = 0
  decay = 0
  rate = 0
  if kind == DELTA_STATE then
    head = kernel.uintOp(OP_UDIV, 30, 37)
    keyRow = kernel.uintOp(OP_IADD, kernel.uintOp(OP_IMUL, head, 37), 32)
    decayStart = kernel.uintOp(OP_IMUL, 32, _uint(3))
    decayIndex = kernel.uintOp(OP_IADD, decayStart, head)
    decay = kernel.input(decayIndex)
    heads = kernel.uintOp(OP_UDIV, 32, 37)
    rate = kernel.input(kernel.uintOp(OP_IADD, decayIndex, heads))
  end if
  _emit(words, OP_STORE, [27, 22])
  _emit(words, OP_STORE, [28, 24])
  _emit(words, OP_BRANCH, [39])
  _emit(words, OP_LABEL, [39])
  _emit(words, OP_LOAD, [5, 40, 27])
  _emit(words, OP_ULESS_THAN, [19, 41, 40, 37])
  _emit(words, OP_LOOP_MERGE, [42, 43, 0])
  _emit(words, OP_BRANCH_CONDITIONAL, [41, 44, 42])
  _emit(words, OP_LABEL, [44])
  _emit(words, OP_IADD, [5, 45, 38, 40])
  if kind == DELTA_STATE then
    weight = kernel.decoded(gguf.TYPE_F32, 45)
    key = kernel.input(kernel.uintOp(OP_IADD, keyRow, 40))
    decayed = kernel.value(OP_FMUL, 6, [weight, decay])
    _emit(words, OP_FMUL, [6, 50, decayed, key])
  else
    weight = kernel.decoded(kind, 45)
    _emit(words, OP_ACCESS_CHAIN, [12, 47, 14, 22, 40])
    _emit(words, OP_LOAD, [6, 49, 47])
    _emit(words, OP_FMUL, [6, 50, weight, 49])
  end if
  _emit(words, OP_LOAD, [6, 51, 28])
  _emit(words, OP_FADD, [6, 52, 51, 50])
  _emit(words, OP_STORE, [28, 52])
  _emit(words, OP_BRANCH, [43])
  _emit(words, OP_LABEL, [43])
  _emit(words, OP_IADD, [5, 53, 40, 23])
  _emit(words, OP_STORE, [27, 53])
  _emit(words, OP_BRANCH, [39])
  _emit(words, OP_LABEL, [42])
  if kind == DELTA_STATE then _deltaPass(kernel, keyRow, decay, rate) end if
  _emit(words, OP_ACCESS_CHAIN, [12, 54, 15, 22, 30])
  _emit(words, OP_LOAD, [6, 55, 28])
  _emit(words, OP_STORE, [54, 55])
  _emit(words, OP_BRANCH, [34])
  _emit(words, OP_LABEL, [34])
  _emit(words, OP_RETURN, [])
  _emit(words, OP_FUNCTION_END, [])
  return _serialize(kernel)
end function

// Binding 0 stores interleaved K and V rows. Binding 1 contains the current
// dimensions, query, key, and value. Binding 2 holds the result, followed by scores
// in token/head order and one denominator per head.
function attention(stage)
  words = lists.List.new()
  kernel = Kernel(words, 512)
  words.addAll([0x07230203, 0x00010000, 0, 0, 0])
  _emit(words, OP_CAPABILITY, [1])
  _emit(words, 11, [56, 0x4c534c47, 0x6474732e, 0x3035342e, 0])
  _emit(words, 14, [0, 1])
  _emit(words, OP_ENTRY_POINT, [5, 1, 0x6e69616d, 0, 2])
  _emit(words, OP_EXECUTION_MODE, [1, 17, 64, 1, 1])
  _emit(words, OP_DECORATE, [2, 11, 28])
  _emit(words, OP_DECORATE, [9, 6, 4])
  _emit(words, OP_MEMBER_DECORATE, [10, 0, 35, 0])
  _emit(words, OP_DECORATE, [10, 3])
  for i = 0 to 2
    _emit(words, OP_DECORATE, [13 + i, 34, 0])
    _emit(words, OP_DECORATE, [13 + i, 33, i])
  end for
  _emit(words, OP_TYPE_VOID, [3])
  _emit(words, OP_TYPE_FUNCTION, [4, 3])
  _emit(words, OP_TYPE_INT, [5, 32, 0])
  _emit(words, OP_TYPE_FLOAT, [6, 32])
  _emit(words, OP_TYPE_VECTOR, [7, 5, 3])
  _emit(words, OP_TYPE_POINTER, [8, 1, 7])
  _emit(words, OP_TYPE_RUNTIME_ARRAY, [9, 6])
  _emit(words, OP_TYPE_STRUCT, [10, 9])
  _emit(words, OP_TYPE_POINTER, [11, 2, 10])
  _emit(words, OP_TYPE_POINTER, [12, 2, 6])
  _emit(words, OP_TYPE_BOOL, [19])
  _emit(words, OP_TYPE_POINTER, [20, 7, 5])
  _emit(words, OP_TYPE_POINTER, [21, 7, 6])
  _emit(words, OP_CONSTANT, [5, 22, 0])
  _emit(words, OP_CONSTANT, [6, 24, 0])
  for i = 0 to ATTENTION_INPUT_WORDS
    _emit(words, OP_CONSTANT, [5, _uint(i), i])
  end for
  _emit(words, OP_VARIABLE, [8, 2, 1])
  for i = 13 to 15
    _emit(words, OP_VARIABLE, [11, i, 2])
  end for
  _emit(words, OP_FUNCTION, [3, 1, 0, 4])
  _emit(words, OP_LABEL, [26])
  _emit(words, OP_VARIABLE, [20, 27, 7]) // loop index
  _emit(words, OP_VARIABLE, [21, 28, 7]) // accumulator

  gids = kernel.value(OP_LOAD, 7, [2])
  lane = kernel.value(OP_COMPOSITE_EXTRACT, 5, [gids, 0])
  count = kernel.value(124, 5, [kernel.input(_uint(0))])
  width = kernel.value(124, 5, [kernel.input(_uint(1))])
  heads = kernel.value(124, 5, [kernel.input(_uint(2))])
  groupSize = kernel.value(124, 5, [kernel.input(_uint(3))])
  kvWidth = kernel.value(124, 5, [kernel.input(_uint(4))])
  queryWidth = kernel.uintOp(OP_IMUL, heads, width)
  limit = count
  if stage == ATTENTION_SOFTMAX then limit = heads end if
  if stage == ATTENTION_VALUES then limit = queryWidth end if
  if stage == ATTENTION_APPEND then limit = kernel.uintOp(OP_IMUL, kvWidth, _uint(2)) end if
  active = kernel.value(OP_ULESS_THAN, 19, [lane, limit])
  _emit(words, OP_SELECTION_MERGE, [30, 0])
  _emit(words, OP_BRANCH_CONDITIONAL, [active, 31, 30])
  _emit(words, OP_LABEL, [31])
  if stage == ATTENTION_SCORES then
    head = kernel.value(OP_COMPOSITE_EXTRACT, 5, [gids, 1])
    _attentionScores(kernel, lane, head, width, heads, groupSize, kvWidth, queryWidth)
  else if stage == ATTENTION_SOFTMAX then
    _attentionSoftmax(kernel, lane, count, heads, queryWidth)
  else if stage == ATTENTION_APPEND then
    previous = kernel.uintOp(OP_ISUB, count, _uint(1))
    index = kernel.uintOp(OP_IADD, kernel.uintOp(OP_IMUL, previous, limit), lane)
    source = kernel.uintOp(OP_IADD, kernel.uintOp(OP_IADD, queryWidth, _uint(ATTENTION_INPUT_WORDS)), lane)
    _emit(words, OP_STORE, [_attentionPointer(kernel, 13, index), kernel.input(source)])
  else
    _attentionValues(kernel, lane, count, width, heads, groupSize, kvWidth, queryWidth)
  end if
  _emit(words, OP_BRANCH, [30])
  _emit(words, OP_LABEL, [30])
  _emit(words, OP_RETURN, [])
  _emit(words, OP_FUNCTION_END, [])
  return _serialize(kernel)
end function

function _attentionPointer(kernel, binding, index)
  return kernel.value(OP_ACCESS_CHAIN, 12, [binding, 22, index])
end function

function _attentionRead(kernel, binding, index)
  return kernel.value(OP_LOAD, 6, [_attentionPointer(kernel, binding, index)])
end function

function _attentionLoop(kernel, limit, initial)
  words = kernel.words
  header = kernel.nextId
  kernel.nextId = header + 4
  body = header + 1
  step = header + 2
  ending = header + 3
  _emit(words, OP_STORE, [27, 22])
  _emit(words, OP_STORE, [28, initial])
  _emit(words, OP_BRANCH, [header])
  _emit(words, OP_LABEL, [header])
  index = kernel.value(OP_LOAD, 5, [27])
  more = kernel.value(OP_ULESS_THAN, 19, [index, limit])
  _emit(words, OP_LOOP_MERGE, [ending, step, 0])
  _emit(words, OP_BRANCH_CONDITIONAL, [more, body, ending])
  _emit(words, OP_LABEL, [body])
  return [header, step, ending, index]
end function

function _attentionLoopEnd(kernel, iteration, sum)
  words = kernel.words
  _emit(words, OP_STORE, [28, sum])
  _emit(words, OP_BRANCH, [iteration[1]])
  _emit(words, OP_LABEL, [iteration[1]])
  nextIndex = kernel.uintOp(OP_IADD, iteration[3], _uint(1))
  _emit(words, OP_STORE, [27, nextIndex])
  _emit(words, OP_BRANCH, [iteration[0]])
  _emit(words, OP_LABEL, [iteration[2]])
  return kernel.value(OP_LOAD, 6, [28])
end function

function _attentionScores(kernel, token, head, width, heads, groupSize, kvWidth, queryWidth)
  stride = kernel.uintOp(OP_IMUL, kvWidth, _uint(2))
  kvHead = kernel.uintOp(OP_UDIV, head, groupSize)
  keyRow = kernel.uintOp(OP_IADD, kernel.uintOp(OP_IMUL, token, stride), kernel.uintOp(OP_IMUL, kvHead, width))
  queryRow = kernel.uintOp(OP_IADD, kernel.uintOp(OP_IMUL, head, width), _uint(ATTENTION_INPUT_WORDS))
  iteration = _attentionLoop(kernel, width, 24)
  key = _attentionRead(kernel, 13, kernel.uintOp(OP_IADD, keyRow, iteration[3]))
  query = kernel.input(kernel.uintOp(OP_IADD, queryRow, iteration[3]))
  term = kernel.value(OP_FMUL, 6, [key, query])
  sum = kernel.value(OP_FADD, 6, [kernel.value(OP_LOAD, 6, [28]), term])
  sum = _attentionLoopEnd(kernel, iteration, sum)
  score = kernel.value(OP_FMUL, 6, [sum, kernel.input(_uint(5))])
  index = kernel.uintOp(OP_IADD, kernel.uintOp(OP_IADD, queryWidth, head), kernel.uintOp(OP_IMUL, token, heads))
  _emit(kernel.words, OP_STORE, [_attentionPointer(kernel, 15, index), score])
end function

function _attentionSoftmax(kernel, head, count, heads, queryWidth)
  base = kernel.uintOp(OP_IADD, queryWidth, head)
  initial = _attentionRead(kernel, 15, base)
  iteration = _attentionLoop(kernel, count, initial)
  index = kernel.uintOp(OP_IADD, base, kernel.uintOp(OP_IMUL, iteration[3], heads))
  score = _attentionRead(kernel, 15, index)
  maximum = kernel.value(12, 6, [56, 40, kernel.value(OP_LOAD, 6, [28]), score]) // FMax
  maximum = _attentionLoopEnd(kernel, iteration, maximum)

  iteration = _attentionLoop(kernel, count, 24)
  index = kernel.uintOp(OP_IADD, base, kernel.uintOp(OP_IMUL, iteration[3], heads))
  score = _attentionRead(kernel, 15, index)
  centered = kernel.value(OP_FSUB, 6, [score, maximum])
  weight = kernel.value(12, 6, [56, 27, centered]) // Exp
  _emit(kernel.words, OP_STORE, [_attentionPointer(kernel, 15, index), weight])
  sum = kernel.value(OP_FADD, 6, [kernel.value(OP_LOAD, 6, [28]), weight])
  denominator = _attentionLoopEnd(kernel, iteration, sum)
  index = kernel.uintOp(OP_IADD, base, kernel.uintOp(OP_IMUL, count, heads))
  _emit(kernel.words, OP_STORE, [_attentionPointer(kernel, 15, index), denominator])
end function

function _attentionValues(kernel, lane, count, width, heads, groupSize, kvWidth, queryWidth)
  head = kernel.uintOp(OP_UDIV, lane, width)
  kvHead = kernel.uintOp(OP_UDIV, head, groupSize)
  channel = kernel.uintOp(OP_UMOD, lane, width)
  stride = kernel.uintOp(OP_IMUL, kvWidth, _uint(2))
  valueBase = kernel.uintOp(OP_IADD, kvWidth, kernel.uintOp(OP_IADD, kernel.uintOp(OP_IMUL, kvHead, width), channel))
  scoreBase = kernel.uintOp(OP_IADD, queryWidth, head)
  denominator = _attentionRead(kernel, 15, kernel.uintOp(OP_IADD, scoreBase, kernel.uintOp(OP_IMUL, count, heads)))
  iteration = _attentionLoop(kernel, count, 24)
  value = _attentionRead(kernel, 13, kernel.uintOp(OP_IADD, valueBase, kernel.uintOp(OP_IMUL, iteration[3], stride)))
  weight = _attentionRead(kernel, 15, kernel.uintOp(OP_IADD, scoreBase, kernel.uintOp(OP_IMUL, iteration[3], heads)))
  term = kernel.value(OP_FMUL, 6, [value, weight])
  sum = kernel.value(OP_FADD, 6, [kernel.value(OP_LOAD, 6, [28]), term])
  sum = _attentionLoopEnd(kernel, iteration, sum)
  result = kernel.value(OP_FDIV, 6, [sum, denominator])
  _emit(kernel.words, OP_STORE, [_attentionPointer(kernel, 15, lane), result])
end function

// The first loop predicts v from the decayed recurrent matrix. The second
// updates that same row and projects it against q. Each invocation owns a
// complete output row and no two invocations write the same state.
function _deltaPass(kernel, keyRow, decay, rate)
  words = kernel.words
  vIndex = kernel.uintOp(OP_IADD, kernel.uintOp(196, 32, _uint(1)), 30)
  value = kernel.input(vIndex)
  predicted = kernel.value(OP_LOAD, 6, [28])
  difference = kernel.value(OP_FSUB, 6, [value, predicted])
  delta = kernel.value(OP_FMUL, 6, [difference, rate])
  queryRow = kernel.uintOp(OP_ISUB, keyRow, 32)
  _emit(words, OP_STORE, [27, 22])
  _emit(words, OP_STORE, [28, 24])
  _emit(words, OP_BRANCH, [372])
  _emit(words, OP_LABEL, [372])
  column = kernel.value(OP_LOAD, 5, [27])
  more = kernel.value(OP_ULESS_THAN, 19, [column, 37])
  _emit(words, OP_LOOP_MERGE, [373, 374, 0])
  _emit(words, OP_BRANCH_CONDITIONAL, [more, 375, 373])
  _emit(words, OP_LABEL, [375])
  stateIndex = kernel.uintOp(OP_IADD, 38, column)
  pointer = kernel.value(OP_ACCESS_CHAIN, 60, [13, 22, stateIndex])
  word = kernel.value(OP_LOAD, 5, [pointer])
  previous = kernel.value(124, 6, [word])
  decayed = kernel.value(OP_FMUL, 6, [previous, decay])
  key = kernel.input(kernel.uintOp(OP_IADD, keyRow, column))
  corrected = kernel.value(OP_FMUL, 6, [key, delta])
  updated = kernel.value(OP_FADD, 6, [decayed, corrected])
  bits = kernel.value(124, 5, [updated])
  _emit(words, OP_STORE, [pointer, bits])
  query = kernel.input(kernel.uintOp(OP_IADD, queryRow, column))
  projection = kernel.value(OP_FMUL, 6, [query, updated])
  sum = kernel.value(OP_LOAD, 6, [28])
  sum = kernel.value(OP_FADD, 6, [sum, projection])
  _emit(words, OP_STORE, [28, sum])
  _emit(words, OP_BRANCH, [374])
  _emit(words, OP_LABEL, [374])
  _emit(words, OP_STORE, [27, kernel.uintOp(OP_IADD, column, 23)])
  _emit(words, OP_BRANCH, [372])
  _emit(words, OP_LABEL, [373])
end function
