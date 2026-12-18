// SPDX-License-Identifier: Apache-2.0
// Staged harness: tokenization, begin and one generation step with progress prints.
import std.llm as llm

function main(args)
  model = llm.Model.open(args[0], false, 0, "cpu")
  if typeof(model) == "error" then return model end if
  print "B1: opened"
  tok = model.handle.model.vocabulary
  ids = tok.tokenize("Hallo Welt", true)
  print "B2: tokenized " + str(len(ids)) + " tokens"
  session = model.newSessionWithOptions(512, 8, 4)
  if typeof(session) == "error" then return session end if
  print "B3: session"
  ok = session.begin("Hallo", 4)
  print "B4: begin done"
  piece = session.nextPiece()
  if piece is void then
    print "B5: first piece void"
  else
    print "B5: " + piece
  end if
  while true
    piece = session.nextPiece()
    if piece is void then break end if
  end while
  print "B6: result: " + session.resultText()
  session.close()
  model.close()
  print "B7: done"
  return 0
end function