// SPDX-License-Identifier: Apache-2.0
import std.bytes as raw
import std.llm_cuda as cuda
import std.llm_gpu_plan as gpu
import std.llm_qwen_gpu as decoder
import std.llm_spirv_graph as ops
import std.llm_tensor as tensor
import std.math as math

const WIDTH = 64
const HEADS = 2
const BATCH = 4
const CAPACITY = 144

function _query(position, head, col)
  return ((position * 3 + head * 5 + col * 7) % 17 - 8) * 0.125
end function

function _key(position, col)
  return ((position * 11 + col * 3) % 19 - 9) * 0.125
end function

function _value(position, col)
  return ((position * 5 + col * 7) % 23 - 11) * 0.125
end function

function _quarterTurn(left, right, position, col)
  turn = position % 4
  if col >= WIDTH div 2 then turn = (turn + 3) % 4 end if
  if turn == 0 then return left end if
  if turn == 1 then return -right end if
  if turn == 2 then return -left end if
  return right
end function

function _dispatch(operation, state, args, x, y)
  packed = bytes(ops.PUSH_WORDS * 4)
  for i = 0 to len(args) - 1
    raw.writeU32LE(packed, i * 4, args[i])
  end for
  return gpu.GraphDispatch(operation, state, packed, x, y, true, true)
end function

function _compare(actual, position, window, sinks)
  for token = 0 to BATCH - 1
    last = position + token
    first = 0
    if window > 0 then first = math.max(0, last + 1 - window) end if
    for head = 0 to HEADS - 1
      sum = math.exp(sinks[head])
      values = array(WIDTH, 0.0)
      for past = first to last
        score = 0.0
        for col = 0 to WIDTH - 1
          pair = col % (WIDTH div 2)
          q = _quarterTurn(_query(last, head, pair), _query(last, head, pair + WIDTH div 2), last, col)
          k = _quarterTurn(_key(past, pair), _key(past, pair + WIDTH div 2), past, col)
          score += q * k
        end for
        weight = math.exp(score * 0.125)
        sum += weight
        for col = 0 to WIDTH - 1
          values[col] = values[col] + weight * _value(past, col)
        end for
      end for
      for col = 0 to WIDTH - 1
        output = actual[(token * HEADS + head) * WIDTH + col]
        if not (math.abs(output - values[col] / sum) < 0.00002) then
          return error(1, "CUDA attention differs from the reference at token " + str(last) + ", head " + str(head))
        end if
      end for
    end for
  end for
  return true
end function

function _append(graph, position)
  queries = array(BATCH * HEADS * WIDTH)
  keys = array(BATCH * WIDTH)
  values = array(BATCH * WIDTH)
  input = bytes(BATCH * ops.INPUT_WORDS * 4)
  for token = 0 to BATCH - 1
    raw.writeU32LE(input, (token * ops.INPUT_WORDS + 1) * 4, position + token)
    for col = 0 to WIDTH - 1
      keys[token * WIDTH + col] = _key(position + token, col)
      values[token * WIDTH + col] = _value(position + token, col)
      for head = 0 to HEADS - 1
        queries[(token * HEADS + head) * WIDTH + col] = _query(position + token, head, col)
      end for
    end for
  end for
  data = tensor.packFloat32(queries + keys + values)
  result = graph.run(position, BATCH, input, data, true, false)
  return tensor.unpackFloat32(result)
end function

function _test(compute, window)
  input = 8
  query = input + BATCH * ops.INPUT_WORDS
  key = query + BATCH * HEADS * WIDTH
  value = key + BATCH * WIDTH
  output = value + BATCH * WIDTH
  outputWords = BATCH * HEADS * WIDTH
  scratch = output + outputWords
  tiles = (CAPACITY + ops.ATTENTION_TILE_SIZE - 1) div ops.ATTENTION_TILE_SIZE
  sink = scratch + BATCH * HEADS * tiles * (WIDTH + 2)
  rope = sink + HEADS
  sinks = [0.375, -0.75]
  scale = raw.readU32LE(tensor.packFloat32([0.125]), 0)
  ring = 0
  cells = CAPACITY
  if window > 0 then ring = window + 3 * BATCH cells = ring end if
  args = [query, key, value, scratch, output, 0, WIDTH, HEADS, 1, CAPACITY, scale, window, sink, ring]
  rotate = [query, key, value, rope, input, HEADS, 1, ring]
  dispatches = [_dispatch(ops.ROTARY_KV_HALF, 0, rotate, 2, 1),
    _dispatch(ops.ATTENTION_TILE, 0, args, 0, HEADS),
    _dispatch(ops.ATTENTION_MERGE, void, args, HEADS, 1)]
  initialization = [[sink, tensor.packFloat32(sinks)], [rope, tensor.packFloat32(array(WIDTH div 2, 1.5707963267948966))]]
  schedule = gpu.GraphPlan(rope + WIDTH div 2, [gpu.GraphState(cells * WIDTH, false)], initialization,
    dispatches, [], HEADS, BATCH, input, query, output, outputWords, 0, [], 0)
  graph = compute.prepareGraph(schedule)
  for index = 0 to CAPACITY div BATCH - 1
    position = index * BATCH
    actual = _append(graph, position)
    if position == 0 or position == 60 or position == 64 or position == 140 then
      checked = try(_compare(actual, position, window, sinks))
      if typeof(checked) == "error" then graph.close() return checked end if
    end if
  end for
  // Overwrite a prior batch after the cache has extended beyond two tiles.
  actual = _append(graph, 136)
  checked = try(_compare(actual, 136, window, sinks))
  graph.close()
  return checked
end function

function main(args)
  session = decoder.Session(void, void, CAPACITY, CAPACITY, BATCH, false, false, false, [[79, 67]], CAPACITY, 0)
  if session.rewind(130, void) or session.position != CAPACITY then
    return error(1, "CUDA attention accepted a rewind past the retained keys")
  end if
  if not session.rewind(131, void) or session.position != 131 then
    return error(1, "CUDA attention rejected a rewind with retained keys")
  end if
  compute = cuda.open()
  for each window in [0, 17, 67]
    checked = try(_test(compute, window))
    if typeof(checked) == "error" then compute.close() return checked end if
  end for
  compute.close()
  print "CUDA FP16 attention [OK]"
  return 0
end function
