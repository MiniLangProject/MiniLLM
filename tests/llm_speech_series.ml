// SPDX-License-Identifier: Apache-2.0
// Measure the desktop request path with independent text and seed per request.
import std.llm_generation as generation
import std.time as clock

function main(args)
  if len(args) == 0 or len(args) % 3 != 0 then
    print "Expected one or more groups of TEXT OUTPUT.wav SEED"
    return 2
  end if
  session = generation.ImageSession.create()
  for i = 0 to len(args) div 3 - 1
    request = generation.Request.create("drama3", args[3 * i], args[3 * i + 1])
    request.seed = toNumber(args[3 * i + 2])
    start = clock.ticks()
    output = try(request.runIn(session))
    if typeof(output) == "error" then
      session.close()
      print output.message
      return 1
    end if
    print "Saved " + output + " (" + str(clock.ticks() - start) + " ms)"
  end for
  session.close()
  return 0
end function
