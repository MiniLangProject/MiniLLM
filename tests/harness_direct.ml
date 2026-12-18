// SPDX-License-Identifier: Apache-2.0
// Direct decoder harness: drives the raw session forward path with progress
// prints, bypassing the engine streaming loop to isolate decoder hangs.
import std.llm as llm

function main(args)
  model = llm.Model.open(args[0], false, 0, "cpu")
  if typeof(model) == "error" then return model end if
  print "C1: opened"
  vocab = model.handle.model.vocabulary
  print "C2: ending=" + str(vocab.ending) + " bos=" + str(vocab.bos)
  ids = vocab.tokenize("Hallo Welt", true)
  joined = ""
  for each id in ids
    joined = joined + str(id) + " "
  end for
  print "C3: ids=" + joined
  session = model.newSessionWithOptions(512, 8, 4)
  if typeof(session) == "error" then return session end if
  gen = session.handle
  decoder = gen.decoder
  print "C4: backend=" + gen.backend
  // Feed the prompt through the decoder directly (skip chat template).
  for i = 0 to len(ids) - 2
    result = decoder.forward(ids[i], i == len(ids) - 2)
    if typeof(result) == "error" then return result end if
    print "C5." + str(i) + ": forward ok pos=" + str(decoder.position)
  end for
  token = ids[len(ids) - 1]
  for step = 0 to 7
    logits = decoder.forward(token, true)
    if typeof(logits) == "error" then return logits end if
    token = 0
    best = logits[0]
    for i = 1 to len(logits) - 1
      if logits[i] > best then best = logits[i] token = i end if
    end for
    print "C6." + str(step) + ": token=" + str(token) + " pos=" + str(decoder.position)
    if vocab.isEnding(token) then print "C7: ended" break end if
  end for
  session.close()
  model.close()
  print "C8: done"
  return 0
end function