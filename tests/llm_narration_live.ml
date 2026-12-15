// SPDX-License-Identifier: Apache-2.0
// GPU integration test with real Drama 3 and a deliberately paused reply.
// No output device or chat model required.
import std.llm_narration as narration
import std.llm_generation as generation
import std.llm_playback as playback
import std.threading as threads
import std.time as clock

struct ChatSource
  profile
end struct

struct Capture
  ready
  blocks
  first
  cancel

  function push(data)
    if len(data) == 0 then return error(1802, "Empty speech block") end if
    if this.blocks == 0 then
      this.first = clock.ticks()
      this.ready.set()
      if this.cancel is not void then this.cancel.set() end if
    end if
    this.blocks = this.blocks + 1
  end function
end struct

function main(args)
  session = generation.ImageSession.create()
  for i = 1 to 3
    stop = threads.Event.new(true, false)
    ready = threads.Event.new(true, false)
    capture = Capture(ready, 0, 0, void)
    if i == 3 then capture.cancel = stop end if
    started = clock.ticks()
    reader = narration.LiveReader.start(ChatSource("remote"), session, "2", stop, playback.Player.create(), capture)
    reader.push("<think>Privat. </think>Die Sonne")
    reader.push(" scheint")
    reader.push(".")
    if reader.submitted != 1 then return error(1802, "Missing first sentence") end if
    // Do not provide the rest or close the stream before actual PCM arrives.
    while reader.worker.IsAlive() and not ready.waitFor(50) and clock.ticks() - started < 90000
    end while
    early = ready.tryWait()
    if i != 3 then reader.push(" Und das Meer ist blau") end if
    replyEnded = clock.ticks()
    result = try(reader.finish(early))
    stop.close()
    ready.close()
    if typeof(result) == "error" and i != 3 then session.close() return result end if
    if not early or capture.first > replyEnded then return error(1802, "Playback awaited final answer") end if
    if i == 3 then
      if capture.blocks != 1 then return error(1802, "Playback continued after Stop") end if
    else if reader.submitted != 2 or capture.blocks < 2 then return error(1802, "Final fragment lost or duplicated") end if
    print "First PCM before reply end: " + str(capture.first - started) + " ms, blocks " + str(capture.blocks)
  end for
  session.close()
  print "Live narration, reuse, flush and stop ok"
  return 0
end function
