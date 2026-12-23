// SPDX-License-Identifier: Apache-2.0
import std.llm_chat as chat
import std.llm_settings as config
import std.string as strings
import std.time as clock

function main(args)
  settings = config.Settings.defaults(args[0])
  settings.backend = "cpu"
  settings.requireGpu = false
  settings.gpuLayers = 0
  settings.reasoningMode = "off"
  settings.maxTokens = 12
  started = clock.ticks()
  model = chat.Chat.open(settings)
  defer model.close()
  backend = model.session.executionBackend()
  print backend + " open " + str(clock.ticks()-started) + " ms"
  if backend != "cpu-avx2" then return error(1,"expected accelerated CPU") end if
  stats = void
  for each target in ["Hello","Bye","Hello"]
    response = model.send("Reply with the word "+target+".")
    stats = response.stats
    print response.text+" prompt "+str(stats.promptTokens)+" reused "+str(stats.reusedTokens)+" answer "+str(stats.outputTokens)+" ms "+str(stats.elapsedMs)
    if not strings.contains(response.text,target) then return error(1,"unexpected answer") end if
  end for
  if stats.reusedTokens < 32 then return error(1,"no prefix reuse") end if
  return 0
end function
