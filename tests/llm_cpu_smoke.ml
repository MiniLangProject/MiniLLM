// SPDX-License-Identifier: Apache-2.0
import std.llm_engine as backend
import std.llm_llama_cpu as cpu

function main(args)
  if len(args) != 2 then return 2 end if
  model = try(backend.open(args[0]))
  if typeof(model) == "error" then
    print model.message
    return 1
  end if
  print "GGUF weights loaded"
  tokenIds = model.vocabulary.tokenize(args[1], false)
  if len(tokenIds) == 0 or len(tokenIds) > 1024 then return 2 end if
  session = model.newSession(len(tokenIds) + 1)
  logits = void
  for i = 0 to len(tokenIds) - 1
    print "Evaluating token " + str(tokenIds[i])
    logits = session.forward(tokenIds[i], i == len(tokenIds) - 1)
  end for
  next = cpu.greedy(logits)
  print "next_token=" + str(next)
  piece = decode(model.vocabulary.piece(next))
  if piece is not void then print "piece=" + piece end if
  return 0
end function
