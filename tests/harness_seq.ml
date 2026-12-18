// SPDX-License-Identifier: Apache-2.0
// Sequence harness: reproduces the exact engine token pattern (prefill of 2,
// then single forwards) to isolate whether a small prefill corrupts decoder
// state and makes the following forward hang.
import std.llm as llm

function main(args)
  model = llm.Model.open(args[0], false, 0, "cpu")
  if typeof(model) == "error" then return model end if
  vocab = model.handle.model.vocabulary
  ids = vocab.tokenize("Hallo", true)
  threads = 4
  if len(args) > 1 then threads = 1 end if
  print "F1: ids(" + str(len(ids)) + ")=" + str(ids[0]) + " " + str(ids[1]) + " " + str(ids[2]) + " threads=" + str(threads)
  session = model.newSessionWithOptions(512, 8, threads)
  if typeof(session) == "error" then return session end if
  decoder = session.handle.decoder
  // Engine does prefill(count=2) for a 3-token prompt, then forward(last).
  ready = decoder.prefill(ids, 0, 2, 0)
  print "F2: prefill(2) ready=" + str(ready) + " pos=" + str(decoder.position)
  logits = decoder.forward(ids[2], true)
  if typeof(logits) == "error" then return logits end if
  print "F3: forward(last) pos=" + str(decoder.position)
  token = 0
  best = logits[0]
  for i = 1 to len(logits) - 1
    if logits[i] > best then best = logits[i] token = i end if
  end for
  print "F4: greedy token=" + str(token)
  // Now the engine's second next() does forward(generatedToken).
  logits2 = decoder.forward(token, true)
  print "F5: forward(generated) returned pos=" + str(decoder.position)
  if typeof(logits2) == "error" then return logits2 end if
  token2 = 0
  best = logits2[0]
  for i = 1 to len(logits2) - 1
    if logits2[i] > best then best = logits2[i] token2 = i end if
  end for
  print "F6: greedy2 token=" + str(token2)
  session.close()
  model.close()
  print "F7: done"
  return 0
end function