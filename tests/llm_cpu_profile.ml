// SPDX-License-Identifier: Apache-2.0
import std.time as clock
import std.llm_gguf as gguf
import std.llm_tensor as tensor
import std.concurrent.thread_pool as workers

function main(args)
  if len(args) != 1 then return error(1, "Pass a Qwen3.5 GGUF path") end if
  file = gguf.open(args[0])
  for each name in file.tensors.keysArray()
    info = file.tensors.get(name)
    if len(info.dimensions) >= 2 then print name + " " + str(info.dimensions[0]) + "x" + str(info.dimensions[1]) + " " + str(info.kind) end if
  end for
  shape = file.tensor("blk.0.ffn_gate.weight").dimensions
  weight = tensor.load(file, "blk.0.ffn_gate.weight", shape[0], shape[1])
  file.close()
  input = array(weight.width, 0.125)
  for each n in [1, 8]
    pool = void
    if n > 1 then pool = workers.ThreadPool.new(n) end if
    for each count in [1, 16]
      inputs = array(count, input)
      started = clock.ticks()
      value = weight.multiplyRows(input, pool, 0, 256)
      print "256 rows " + str(n) + " workers " + str(clock.ticks()-started) + " ms, y0=" + str(value[0])
      tile = tensor.Matrix(weight.width, 256, weight.kind, weight.rowBytes, weight.data, void)
      started = clock.ticks()
      result = tile.multiplyBatch(inputs,pool)
      print "256 rows " + str(n) + " workers batch " + str(count) + " " + str(clock.ticks()-started) + " ms"
      if result[0] != value then return error(1, "projection mismatch") end if
    end for
    if pool is not void then pool.close() end if
  end for
  return 0
end function
