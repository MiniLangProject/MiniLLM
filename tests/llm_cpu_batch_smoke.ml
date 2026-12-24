// SPDX-License-Identifier: Apache-2.0
import std.concurrent.thread_pool as workers
import std.llm as llm
import std.llm_engine as engine
import std.llm_settings as cfg
import std.llm_gguf as gguf
import std.llm_llama_cpu as llama
import std.llm_qwen35_cpu as qwen
import std.llm_tensor as tensor

struct LoopVocabulary
  endToken
  function tokenizeForPrompt(prompt, addSpecial, deadline) return [0] end function
  function isEnding(token) return token == this.endToken end function
  function piece(token) return bytes(1, token) end function
end struct

struct LoopDecoder
  position
  pool
  mismatch

  function reset() this.position = 0 return true end function
  function canRewind() return true end function
  function forward(token, wantLogits)
    next = 65 + this.position % 16
    if this.position == this.mismatch then next = 90 end if
    this.position = this.position + 1
    return next
  end function
end struct

struct LoopModel
  width
  vocabulary
  mismatch

  function newSession(context) return LoopDecoder(0, void, this.mismatch) end function
end struct

function verifyRepetition()
  defaults = cfg.Settings.fromJson("{\"modelPath\":\"fixture.gguf\"}")
  if not defaults.stopOnRepetition then return error(1, "an older profile did not enable the repetition stop") end if
  defaults.stopOnRepetition = false
  restored = cfg.Settings.fromJson(defaults.toJson())
  if restored.stopOnRepetition then return error(1, "repetition setting did not round-trip") end if
  guard = engine.RepetitionGuard.new()
  for i = 0 to 599
    if guard.observe(i) != engine.REPEAT_EMIT then return error(1, "distinct tokens triggered the repetition stop") end if
  end for
  for i = 0 to 38
    if guard.observe(i % 16) == engine.REPEAT_STOP then return error(1, "the loop was stopped before the confirmation prefix") end if
  end for
  if guard.observe(7) != engine.REPEAT_STOP then return error(1, "a repeated sequence survived the ring-buffer wrap") end if

  fixture = engine.Engine(LoopModel(16, LoopVocabulary(-1), -1), void, "CPU", 0, void, "", void, "cpu", false, 0, 0, 0, 0)
  generation = engine.newGeneration(fixture, 128, 1, 1)
  session = llm.Session(generation, void, false)
  session.setRepetitionStop(true)
  trimmed = session.generate("test", 64)
  if session.stats().finishReason != "repetition" or len(trimmed) != 32 then return error(1, "generation did not discard the confirmed prefix of the third repetition") end if
  session.setRepetitionStop(false)
  full = session.generate("test", 64)
  if session.stats().finishReason != "max_tokens" or len(full) != 64 then return error(1, "the repetition stop could not be disabled") end if

  fixture.model.mismatch = 36
  session = llm.Session(engine.newGeneration(fixture, 128, 1, 1), void, false)
  session.setRepetitionStop(true)
  resumed = session.generate("test", 52)
  session.setRepetitionStop(false)
  expected = session.generate("test", 52)
  if resumed != expected or len(resumed) != 52 then return error(1, "a diverging response lost its buffered prefix") end if
  print "Repetition stop [OK]"
end function

function verifyOutputLimit()
  defaults = cfg.Settings.fromJson("{\"modelPath\":\"fixture.gguf\"}")
  saved = cfg.Settings.fromJson("{\"modelPath\":\"fixture.gguf\",\"maxTokens\":256}")
  if defaults.maxTokens != 0 or saved.maxTokens != 256 then return error(1, "output limit defaults changed an explicit profile limit") end if
  fixture = engine.Engine(LoopModel(16, LoopVocabulary(-1), -1), void, "CPU", 0, void, "", void, "cpu", false, 0, 0, 0, 0)
  session = llm.Session(engine.newGeneration(fixture, 128, 1, 1), void, false)
  output = session.generate("test", 0)
  if len(output) != 127 or session.stats().finishReason != "context_limit" then return error(1, "uncapped generation did not use the remaining context") end if
  output = session.generate("test", 5)
  if len(output) != 5 or session.stats().finishReason != "max_tokens" then return error(1, "the explicit output limit was ignored") end if
  tooLarge = try(session.generate("test", 128))
  if typeof(tooLarge) != "error" then return error(1, "the prompt must fit alongside the explicit output budget") end if
  full = llm.Session(engine.newGeneration(fixture, 1, 1, 1), void, false)
  noRoom = try(full.generate("test", 0))
  if typeof(noRoom) != "error" then return error(1, "a full context must leave room for an output token") end if
  fixture.model = LoopModel(16, LoopVocabulary(90), 12)
  session = llm.Session(engine.newGeneration(fixture, 128, 1, 1), void, false)
  output = session.generate("test", 0)
  if len(output) != 12 or session.stats().finishReason != "eog" then return error(1, "uncapped generation ignored the model's end token") end if
  print "Optional output limit [OK]"
end function

function verifyTopK()
  scores = array(4096)
  for i = 0 to len(scores) - 1
    scores[i] = ((i * 43) % 103 - 52) * 0.125
  end for
  expected = engine._rankCandidates(scores, 0)
  for each count in [1, 2, 40, 100, 4096, 6000]
    actual = engine._rankCandidates(scores, count)
    for i = 0 to len(actual) - 1
      if actual[i] != expected[i] then return error(1, "Top-K pruning changed token rank or tie-breaking") end if
    end for
  end for
  print "Top-K ranking [OK]"
end function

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
  repetitions = verifyRepetition()
  outputLimit = verifyOutputLimit()
  ranking = verifyTopK()
  pool = workers.ThreadPool.new(2)
  if pool.workerCount() != 2 then return 1 end if
  weights = matrix(128, 4096)
  first = array(128, 0.5)
  second = array(128, -0.75)
  batch = weights.multiplyBatch([first, second], pool)
  if batch[0] != weights.multiply(first) or batch[1] != weights.multiply(second) then return error(1, "threaded projections differ") end if
  selected = weights.multiplyRows(first, pool, 193, 128)
  for i = 0 to len(selected) - 1
    if selected[i] != batch[0][193 + i] then return error(1, "threaded projection slice selects the wrong rows") end if
  end for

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
  delta = qwen.DeltaAttention(3, 1, 2, 2, matrix(4, 8), matrix(4, 4), matrix(4, 2), matrix(4, 2), [0.0, 0.0], [-0.5, -0.6], array(24, 0.12), headNorm, matrix(4, 4), void, void, true)
  qwenLayers = [qwen.Layer(true, norm, delta, norm, gate, up, down, void, void, void, void, void, void, void, void), qwen.Layer(false, norm, dense, norm, gate, up, down, void, void, void, void, void, void, void, void)]
  qwenModel = qwen.QwenModel(false, true, void, "", 4, 2, 2, 1, 64, 0.00001, rope, [], qwenLayers, tokenTable, norm, tokenTable, false, 0, 0, 0)
  checked = verifyDecoder(qwenModel, pool)
  if not pool.close() then return 1 end if
  print "CPU batch and workers [OK]"
  if len(args) == 1 then verified = verifyModel(args[0]) end if
  return 0
end function
