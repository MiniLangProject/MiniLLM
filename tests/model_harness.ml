// SPDX-License-Identifier: Apache-2.0
// Generic GGUF harness: opens a model through the engine and runs a short
// generation, used to verify new decoders without rebuilding the apps.
import std.llm as llm

function main(args)
  if len(args) != 1 then return error(1, "usage: model_harness MODEL.gguf") end if
  model = llm.Model.open(args[0], false, 0, "cpu")
  if typeof(model) == "error" then return model end if
  session = model.newSessionWithOptions(512, 8, 4)
  if typeof(session) == "error" then return session end if
  result = session.generate("Antworte mit genau drei Woertern:", 16)
  stats = session.stats()
  session.close()
  model.close()
  print "prompt=" + str(stats.promptTokens) + " output=" + str(stats.outputTokens) + " ms=" + str(stats.elapsedMs)
  print result
  return 0
end function