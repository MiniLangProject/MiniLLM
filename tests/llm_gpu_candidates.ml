// SPDX-License-Identifier: Apache-2.0
import std.bytes as raw
import std.llm_backend as backend
import std.llm_gpu_plan as gpu
import std.llm_spirv_graph as ops
import std.llm_tensor as tensor
import std.sort as sorting

const TILES = 64
const VOCABULARY = TILES * ops.LOGITS_TILE

function _dispatch(operation, args, groups)
  data = bytes(ops.PUSH_WORDS * 4)
  for i = 0 to len(args) - 1
    raw.writeU32LE(data, i * 4, args[i])
  end for
  return gpu.GraphDispatch(operation, void, data, groups, 1, false, true)
end function

function _better(first, second)
  if first[1] == second[1] then return first[0] < second[0] end if
  return first[1] > second[1]
end function

function _check(result, topK)
  if not (result is gpu.CandidateLogits) then return error(1, "GPU candidate selection unexpectedly fell back") end if
  data = result.data
  candidates = array(raw.readU32LE(data, 0))
  for i = 0 to len(candidates) - 1
    offset = 8 + i * 8
    candidates[i] = [raw.readU32LE(data, offset), tensor.unpackFloat32(slice(data, offset + 4, 4))[0]]
  end for
  sorted = sorting.sortFastBy(candidates, _better)
  for i = 0 to topK - 1
    expectedId = (i div 2) * ops.LOGITS_TILE + i % 2
    if sorted[i][0] != expectedId or sorted[i][1] != 10.0 - (i div 2) * 0.125 then
      return error(1, "GPU candidate selection lost a Top-k score or broke a token-ID tie")
    end if
  end for
  return true
end function

function _test(graph)
  input = bytes(ops.INPUT_WORDS * 4)
  values = array(VOCABULARY, -100.0)
  for tile = 0 to TILES - 1
    values[tile * ops.LOGITS_TILE] = 10.0 - tile * 0.125
    values[tile * ops.LOGITS_TILE + 1] = 10.0 - tile * 0.125
  end for
  packed = tensor.packFloat32(values)
  result = graph.run(0, 1, input, packed, true, 8)
  checked = _check(result, 8)
  result = graph.run(1, 1, input, packed, true, 64)
  checked = _check(result, 64)
  zeros = bytes(VOCABULARY * 4)
  result = graph.run(2, 1, input, zeros, true, 8)
  if typeof(result) != "bytes" or result != zeros then
    return error(1, "too many GPU candidates must return the original logits")
  end if
  return true
end function

function main(args)
  compute = backend.open()
  print "GPU: " + compute.name
  input = 8
  logits = input + ops.INPUT_WORDS
  partial = logits + VOCABULARY
  best = partial + TILES
  output = best + 1
  count = output + 2 + gpu.CANDIDATE_CAPACITY * 2
  head = [_dispatch(ops.BEST_TOKEN_PART, [logits, VOCABULARY, partial], TILES),
    _dispatch(ops.BEST_TOKEN, [logits, TILES, best, partial], 1)]
  args = [logits, VOCABULARY, partial, ops.LOGITS_TILE, TILES, output, gpu.CANDIDATE_CAPACITY]
  sampling = [_dispatch(ops.CANDIDATE_CUTOFF, args, 1), _dispatch(ops.CANDIDATE_GATHER, args, VOCABULARY div 64)]
  schedule = gpu.GraphPlan(count, [], [], [], head, 1, 1, input, logits, logits, VOCABULARY, best, sampling, output)
  graph = compute.prepareGraph(schedule)
  result = try(_test(graph))
  graph.close()
  compute.close()
  if typeof(result) == "error" then return result end if
  print "Exact GPU Top-k and overflow fallback [OK]"
  return 0
end function
