// SPDX-License-Identifier: Apache-2.0
// Timing harness: generates a fixed number of tokens and reports throughput,
// using a single thread when args[1] == "1" so pool scaling can be measured.
import std.llm as llm

function main(args)
  model = llm.Model.open(args[0], false, 0, "cpu")
  if typeof(model) == "error" then return model end if
  threads = 4
  if len(args) > 1 and args[1] == "1" then threads = 1 end if
  session = model.newSessionWithOptions(1024, 8, threads)
  if typeof(session) == "error" then return session end if
  result = session.generate("Die Hauptstadt von Frankreich ist", 12)
  stats = session.stats()
  print "threads=" + str(threads) + " out=" + str(stats.outputTokens) + " ms=" + str(stats.elapsedMs) + " tok/s=" + str(1000.0 * stats.outputTokens / stats.elapsedMs)
  print "result=" + result
  session.close()
  model.close()
  return 0
end function