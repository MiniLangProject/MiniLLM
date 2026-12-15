// SPDX-License-Identifier: Apache-2.0
import std.bytes as raw
import std.llm_backend as backend
import std.llm_gpu_plan as gpu
import std.llm_spirv_graph as ops
import std.llm_tensor as tensor
import std.math as math

const WIDTH = 320
const BATCH = 2
const EPSILON = 0.00001

function _dispatch(operation, args, perToken)
  data = bytes(ops.PUSH_WORDS * 4)
  for i = 0 to len(args) - 1
    raw.writeU32LE(data, i * 4, args[i])
  end for
  return gpu.GraphDispatch(operation, void, data, 1, 1, perToken, true)
end function

function _check(data, hidden, residual, weights, packedDot)
  normalizedWords = BATCH * WIDTH
  normalized = tensor.unpackFloat32(slice(data, 0, normalizedWords * 4))
  groups = WIDTH div 32
  for token = 0 to BATCH - 1
    first = token * WIDTH
    squares = 0.0
    for col = 0 to WIDTH - 1
      value = hidden[first + col] + residual[first + col]
      squares += value * value
    end for
    factor = 1.0 / math.sqrt(squares / WIDTH + EPSILON)
    for col = 0 to WIDTH - 1
      expected = (hidden[first + col] + residual[first + col]) * factor * weights[col]
      if not (math.abs(normalized[first + col] - expected) < 0.00002) then
        return error(1, "packed RMS normalization differs from the CPU reference")
      end if
      if packedDot then
        base = (normalizedWords + (token * groups + col div 32) * 10) * 4
        quant = data[base + col % 32]
        if quant > 127 then quant -= 256 end if
        scale = tensor.unpackFloat32(slice(data, base + 32, 4))[0]
        if not (math.abs(quant * scale - expected) <= scale * 0.51 + 0.00002) then
          return error(1, "packed RMS activation differs from the CPU reference")
        end if
      end if
    end for
  end for
  return true
end function

function _test(compute)
  words = BATCH * WIDTH
  input = 8
  source = input + BATCH * ops.INPUT_WORDS
  addend = source + words
  weight = addend + words
  output = weight + WIDTH
  packed = output + words
  partial = packed + BATCH * (WIDTH div 32) * 10
  best = partial + 1
  epsilon = raw.readU32LE(tensor.packFloat32([EPSILON]), 0)
  hidden = array(words)
  residual = array(words)
  weights = array(WIDTH)
  for i = 0 to words - 1
    hidden[i] = (i % 31 - 15) * 0.125
    residual[i] = (i % 7 - 3) * 0.25
  end for
  for i = 0 to WIDTH - 1
    weights[i] = 1.0 + (i % 11 - 5) * 0.0625
  end for
  body = []
  if compute.packedDot then
    body = [_dispatch(ops.NORM_PACKED, [source, output, WIDTH, weight, epsilon, addend, packed], true)]
  else
    body = [_dispatch(ops.RESIDUAL_NORM, [source, output, WIDTH, WIDTH, WIDTH, WIDTH, weight, epsilon, addend], true)]
  end if
  head = [_dispatch(ops.BEST_TOKEN_PART, [output, WIDTH, partial], false),
    _dispatch(ops.BEST_TOKEN, [output, 1, best, partial], false)]
  schedule = gpu.GraphPlan(best + 1, [], [[weight, tensor.packFloat32(weights)]], body, head, 1, BATCH,
    input, source, output, partial - output, best, [], 0)
  graph = compute.prepareGraph(schedule)
  result = try(graph.run(0, BATCH, bytes(BATCH * ops.INPUT_WORDS * 4), tensor.packFloat32(hidden + residual), true, false))
  graph.close()
  if typeof(result) == "error" then return result end if
  return _check(result, hidden, residual, weights, compute.packedDot)
end function

function main(args)
  compute = backend.open()
  print "GPU: " + compute.name
  result = try(_test(compute))
  packedDot = compute.packedDot
  compute.close()
  if typeof(result) == "error" then return result end if
  if packedDot then print "Packed GPU RMS [OK]"
  else print "Portable GPU residual RMS [OK]" end if
  return 0
end function
