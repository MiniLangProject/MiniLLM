// SPDX-License-Identifier: Apache-2.0
// Staged harness: verifies model open and session creation without generating.
import std.llm as llm

function main(args)
  print "A1: opening"
  model = llm.Model.open(args[0], false, 0, "cpu")
  if typeof(model) == "error" then return model end if
  print "A2: opened"
  session = model.newSessionWithOptions(512, 8, 4)
  if typeof(session) == "error" then return session end if
  print "A3: session ok"
  session.close()
  model.close()
  print "A4: closed"
  return 0
end function