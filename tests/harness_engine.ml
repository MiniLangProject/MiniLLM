// SPDX-License-Identifier: Apache-2.0
// Engine-state harness: drives the real Generation.begin/next loop and prints
// the engine + decoder position before and after every next() call, so the
// exact stuck iteration is visible even if the run is killed by a watchdog.
import std.llm as llm

function main(args)
  model = llm.Model.open(args[0], false, 0, "cpu")
  if typeof(model) == "error" then return model end if
  session = model.newSessionWithOptions(512, 8, 4)
  if typeof(session) == "error" then return session end if
  gen = session.handle
  ok = session.begin("Hallo", 4)
  print "E1: begin=" + str(ok) + " promptLen=" + str(len(gen.prompt)) + " limit=" + str(gen.limit) + " batchTokens=" + str(gen.batchTokens)
  pids = ""
  for each id in gen.prompt
    pids = pids + str(id) + " "
  end for
  print "E1b: prompt=" + pids + " decoderPos=" + str(gen.decoder.position)
  for step = 0 to 10
    print "E2.pre." + str(step) + ": gpos=" + str(gen.position) + " count=" + str(gen.count) + " ended=" + str(gen.ended) + " reason=" + gen.reason + " decPos=" + str(gen.decoder.position) + " nextTok=" + str(gen.nextToken)
    piece = gen.next()
    if piece is void then
      print "E2.post." + str(step) + ": VOID ended=" + str(gen.ended) + " reason=" + gen.reason + " count=" + str(gen.count)
      break
    end if
    print "E2.post." + str(step) + ": piece-len=" + str(len(piece)) + " gpos=" + str(gen.position) + " count=" + str(gen.count) + " ended=" + str(gen.ended) + " reason=" + gen.reason + " decPos=" + str(gen.decoder.position)
  end for
  print "E3: result=" + session.resultText()
  session.close()
  model.close()
  print "E4: done"
  return 0
end function