// SPDX-License-Identifier: Apache-2.0
// Exercise the audio queue and its cleanup without a GPU or a model.
import std.llm_playback as playback
import std.time as clock
import std.threading as threads

function main(args)
  player = playback.Player.create()
  player.push(bytes(32768))
  player.push(bytes(32768))
  if len(args) == 1 and args[0] == "--expect-unavailable" then
    player.close(true, void)
    if player.failure == "" then return error(1802, "Expected an unavailable audio device") end if
    print "Audio unavailable as expected: " + player.failure
    return 0
  end if
  player.close(false, void)
  if player.failure != "" then return error(1802, player.failure) end if
  if player.device != 0 or player.queued != 65536 or clock.ticks() - player.first < 550 then
    return error(1802, "Playback returned before the audio drained")
  end if
  signal = threads.Event.new(true, false)
  player = playback.Player.create()
  player.push(bytes(88200 * 3))
  signal.set()
  start = clock.ticks()
  player.close(false, signal)
  signal.close()
  if player.failure != "" or player.device != 0 or clock.ticks() - start > 1000 then
    return error(1802, "Playback did not stop promptly")
  end if
  // A file generation can continue without an output device. A chat
  // narration must propagate the error instead of generating silently.
  unavailable = playback.Player.create()
  unavailable.failure = "No device"
  unavailable.push(bytes(16))
  unavailable.required = true
  failed = try(unavailable.push(bytes(16)))
  if typeof(failed) != "error" or failed.message != "No device" then return error(1802, "Lost device error in narration") end if
  print "Audio queue, drain and stop ok"
  return 0
end function
