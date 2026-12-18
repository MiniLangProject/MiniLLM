// SPDX-License-Identifier: Apache-2.0
// Prefill-path harness: exercises the batched prefill the engine uses, which
// the single-token forward harness never touched.
import std.llm as llm

function main(args)
  model = llm.Model.open(args[0], false, 0, "cpu")
  if typeof(model) == "error" then return model end if
  vocab = model.handle.model.vocabulary
  ids = vocab.tokenize("Hallo Welt", true)
  joined = ""
  for each id in ids
    joined = joined + str(id) + " "
  end for
  print "D1: ids(" + str(len(ids)) + ")=" + joined
  session = model.newSessionWithOptions(512, 8, 4)
  if typeof(session) == "error" then return session end if
  gen = session.handle
  decoder = gen.decoder
  print "D2: batchTokens=" + str(gen.batchTokens) + " context=" + str(gen.context) + " timeout=" + str(gen.timeout)
  // Mirror the engine: prefill all but the last token, then forward the last.
  ready = decoder.prefill(ids, 0, len(ids) - 1, 0)
  print "D3: prefill returned ready=" + str(ready) + " pos=" + str(decoder.position)
  if ready then
    logits = decoder.forward(ids[len(ids) - 1], true)
    if typeof(logits) == "error" then return logits end if
    print "D4: forward after prefill ok pos=" + str(decoder.position)
    token = 0
    best = logits[0]
    for i = 1 to len(logits) - 1
      if logits[i] > best then best = logits[i] token = i end if
    end for
    print "D5: greedy token=" + str(token)
  end if
  session.close()
  model.close()
  print "D6: done"
  return 0
end function