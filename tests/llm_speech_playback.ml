// SPDX-License-Identifier: Apache-2.0
// Verify live output without opening the default audio device.
import std.llm_generation as generation
import std.time as clock
import std.fs as fs
import std.threading as threads

struct Capture
  path
  start
  data
  size
  chunks
  first
  late
  signal

  function push(block)
    if fs.exists(this.path) then return error(1802, "Audio arrived after publication") end if
    elapsed = clock.ticks() - this.start
    if this.size == 0 then this.first = elapsed
    else if elapsed - this.first > this.size * 1000 div 88200 then this.late = this.late + 1 end if
    if len(block) == 0 or len(block) % 4096 != 0 then return error(1802, "Invalid PCM block") end if
    copyBytes(this.data, this.size, block, 0, len(block))
    this.size = this.size + len(block)
    this.chunks = this.chunks + 1
    if this.signal is not void then this.signal.set() end if
  end function
end struct

function main(args)
  if len(args) == 0 or len(args) % 3 != 0 then return 2 end if
  session = generation.ImageSession.create()
  for i = 0 to len(args) div 3 - 1
    req = generation.Request.create("drama3", args[i * 3], args[i * 3 + 1])
    req.seed = toNumber(args[i * 3 + 2])
    sink = Capture(req.output, clock.ticks(), bytes(960 * 4096), 0, 0, 0, 0, void)
    result = try(req.runWithOutput(session, sink, void))
    if typeof(result) == "error" then session.close() print result.message return 1 end if
    print "Saved " + result + " (" + str(clock.ticks() - sink.start) + " ms)"
    print "First PCM " + str(sink.first) + " ms, late blocks " + str(sink.late)
    wave = fs.readAllBytes(result)
    if sink.chunks < 2 or len(wave) != sink.size + 44 or slice(wave, 44, sink.size) != slice(sink.data, 0, sink.size) then
      session.close()
      print "Expected multiple blocks matching the saved WAV"
      return 1
    end if
  end for
  // Request cancellation as soon as the first PCM arrives. A partial clip
  // must never appear under the requested name or poison the next session.
  req = generation.Request.create("drama3", args[0], args[1] + "-cancel.wav")
  req.seed = toNumber(args[2])
  signal = threads.Event.new(true, false)
  sink = Capture(req.output, clock.ticks(), bytes(960 * 4096), 0, 0, 0, 0, signal)
  stopped = try(req.runWithOutput(session, sink, signal))
  signal.close()
  released = session.graph is void
  session.close()
  if typeof(stopped) != "error" or stopped.message != "Generation cancelled" or sink.chunks != 1 or fs.exists(req.output) or not released then
    print "Live cancellation failed"
    return 1
  end if
  return 0
end function
