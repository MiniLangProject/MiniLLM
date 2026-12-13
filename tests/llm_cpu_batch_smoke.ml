// SPDX-License-Identifier: Apache-2.0
import std.concurrent.thread_pool as workers
import std.llm as llm
import std.llm_gguf as gguf
import std.llm_llama_cpu as llama
import std.llm_qwen35_cpu as qwen
import std.llm_tensor as tensor

function matrix(width, rows)
  weights = array(width * rows)
  for i = 0 to len(weights) - 1
    weights[i] = ((i * 3 + i div width) % 17 - 8) * 0.045
  end for
  return tensor.Matrix(width, rows, gguf.TYPE_F32, width * 4, tensor.packFloat32(weights), void)
end function

function verifyDecoder(model, pool)
  sequential = model.newSession(64)
  batched = model.newSession(64)
  batched.pool = pool
  prefix = [0, 3, 5, 1]
  for each id in prefix
    step = sequential.forward(id, false)
  end for
  expected = sequential.forward(2, true)
  ready = batched.prefill(prefix, 0, len(prefix), 0)
  if not ready then return error(1, "CPU prefill was interrupted") end if
  actual = batched.forward(2, true)
  sequential.close()
  batched.close()
  if expected != actual then return error(1, "CPU batch logits differ from token-by-token inference") end if
end function

function verifyModel(path)
  model = llm.Model.open(path, false, 0)
  session = model.newSessionWithOptions(64, 4, 4)
  result = session.generate("Hello Hello Hello", 1)
  stats = session.stats()
  session.close()
  model.close()
  if stats.promptTokens < 3 or stats.outputTokens != 1 or result == "" then
    return error(1, "threaded GGUF CPU inference failed")
  end if
  print "CPU GGUF [OK], " + str(stats.elapsedMs) + " ms"
end function

function main(args)
  pool = workers.ThreadPool.new(2)
  if pool.workerCount() != 2 then return 1 end if
  weights = matrix(128, 4096)
  first = array(128, 0.5)
  second = array(128, -0.75)
  batch = weights.multiplyBatch([first, second], pool)
  if batch[0] != weights.multiply(first) or batch[1] != weights.multiply(second) then return error(1, "threaded projections differ") end if

  norm = array(4, 1.0)
  rope = [1.0]
  tokenTable = matrix(4, 8)
  gate = matrix(4, 8)
  up = matrix(4, 8)
  down = matrix(8, 4)
  llamaLayer = llama.Layer(norm, matrix(4, 4), matrix(4, 2), matrix(4, 2), matrix(4, 4), norm, gate, up, down, rope)
  llamaModel = llama.LlamaModel(void, "", 4, 2, 2, 1, 64, 0.00001, [llamaLayer], tokenTable, norm, tokenTable)
  checked = verifyDecoder(llamaModel, pool)

  headNorm = [1.0, 1.0]
  dense = qwen.DenseAttention(true, matrix(4, 8), matrix(4, 2), matrix(4, 2), headNorm, headNorm, matrix(4, 4))
  delta = qwen.DeltaAttention(3, 1, 2, 2, matrix(4, 8), matrix(4, 4), matrix(4, 2), matrix(4, 2), [0.0, 0.0], [-0.5, -0.6], array(24, 0.12), headNorm, matrix(4, 4), void)
  qwenLayers = [qwen.Layer(true, norm, delta, norm, gate, up, down), qwen.Layer(false, norm, dense, norm, gate, up, down)]
  qwenModel = qwen.QwenModel(false, true, void, "", 4, 2, 2, 1, 64, 0.00001, rope, [], qwenLayers, tokenTable, norm, tokenTable)
  checked = verifyDecoder(qwenModel, pool)
  if not pool.close() then return 1 end if
  print "CPU batch and workers [OK]"
  if len(args) == 1 then verified = verifyModel(args[0]) end if
  return 0
end function
