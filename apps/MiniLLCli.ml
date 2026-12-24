// SPDX-License-Identifier: Apache-2.0
// In-process GGUF chat and optional local image and speech generators.
import std.llm_chat as chat
import std.llm as llm
import std.llm_settings as cfg
import std.llm_generation as generation
import std.llm_model_plugins as plugins
import std.llm_playback as playback
import std.llm_narration as narration
import std.llm_transcription as transcription
import std.llm_server as server
import std.string as strings
import std.time as clock
import std.threading as threads

#if TARGET_OS == "windows"
import std.llm_setup as setup
extern function _writeStdout(fd as i32, text as cstr, count as u32) from "ucrtbase.dll" symbol "_write" returns i32
#else
extern function _writeStdout(fd as i32, text as cstr, count as u64) from "libc.so.6" symbol "write" returns i64
#endif

function _addNumbers(call)
  a = toNumber(call.get("a"))
  b = toNumber(call.get("b"))
  if a is void or b is void then return "Both a and b must be numbers." end if
  return str(a + b)
end function

function _usage()
  print "usage: MiniLLCli --list-generators"
  print "       MiniLLCli --list-models"
  print "       MiniLLCli --devices"
  print "       MiniLLCli --check-generators"
#if TARGET_OS == "windows"
  print "       MiniLLCli --setup-generator sd35|sd35-int8|flux3|flux3-int8|drama3"
#endif
  print "       MiniLLCli --generate sd35|sd35-int8|flux3|flux3-int8|drama3 --prompt TEXT --output FILE.png|FILE.wav"
  print "       [--seed N] [--backend auto|opencl] [--timeout-ms N]"
  print "       Images: [--width N] [--height N] [--steps N] [--mosaic-columns 1..4] [--mosaic-rows 1..4] [--count N]"
  print "       Speech: [--cpu-expert-layers N] [--prompt MORE_TEXT]..."
  print "       Add --play for live speech playback. Voices: --voice 1|2|3|random"
  print "       MiniLLCli --transcribe FILE --model ASR.gguf --projector AUDIO.gguf [--backend auto|vulkan|cuda|opencl] [--device ID]"
  print "       MiniLLCli --model MODEL.gguf [--settings FILE.json|FILE.xml] [--demo-tools]"
  print "       [--context N] [--batch N] [--threads N] [--backend auto|cpu|vulkan|cuda|opencl] [--device ID] [--gpu-layers N]"
  print "       [--max-tokens N] [--temperature N] [--top-k N] [--top-p N]"
  print "       --max-tokens 0 disables the fixed output limit (default)"
  print "       [--seed N] [--repeat-penalty N] [--max-tool-calls N] [--system TEXT]"
  print "       [--reasoning auto|off|on|low|medium|high] (off/on: Qwen3, Qwen3.5 and Qwen3.8)"
  print "       [--timeout-ms N] [--stop TEXT] [--max-summary-chars N]"
  print "       [--projector FILE.gguf] [--chat-profile auto|qwen3|qwen35|qwen25|chatml|llama3|llama4|qwen3asr|harmony|mistral]"
  print "       [--context-overflow drop_oldest|summarize|error] [--read-aloud|--read-aloud-live] [--voice 1|2|3|random]"
  print "       MiniLLCli --serve --model MODEL.gguf [--model-id ID] [--model OTHER.gguf]"
  print "       [--host IPv4] [--port N] (default: 127.0.0.1:8080)"
  print "       MINILLM_API_KEY enables Bearer authentication and is required outside loopback."
  print "In chat: /image PATH | QUESTION, /audio PATH | QUESTION, /save PATH, /load PATH, /stats"
  print "         /system TEXT, /reasoning MODE, /devices, /device auto|cpu|BACKEND|DEVICE_ID"
end function

function _transcribe(args)
  if len(args) < 2 or len(args) % 2 != 0 then _usage() return 2 end if
  model = ""
  projector = ""
  backend = "auto"
  device = ""
  if len(args) > 2 then
    for i = 1 to (len(args) div 2) - 1
      option = args[i * 2]
      value = args[i * 2 + 1]
      if option == "--model" then model = value
      else if option == "--projector" then projector = value
      else if option == "--backend" then backend = value
      else if option == "--device" then device = value
      else print "Unknown transcription option: " + option return 2 end if
    end for
  end if
  if model == "" or projector == "" then _usage() return 2 end if
  result = try(transcription.transcribe(model, projector, args[1], backend, void, device))
  if typeof(result) == "error" then print result.message return 1 end if
  print result
  return 0
end function

function _generate(args)
  if len(args) < 2 then _usage() return 2 end if
  job = try(generation.Request.create(args[1], "", ""))
  if typeof(job) == "error" then print job.message return 2 end if
  image = job.model.extension == ".png"
  count = 1
  speech = []
  play = false
  i = 2
  while i < len(args)
    option = args[i]
    if option == "--play" and not image then
      play = true
      i += 1
      continue
    end if
    if i + 1 >= len(args) then _usage() return 2 end if
    value = args[i + 1]
    if option == "--prompt" then
      job.prompt = value
      if not image then speech = speech + [value] end if
    else if option == "--output" then job.output = value
    else if option == "--seed" then job.seed = toNumber(value)
    else if option == "--backend" then job.backend = value
    else if option == "--timeout-ms" then job.timeoutMs = toNumber(value)
    else if image and option == "--width" then job.width = toNumber(value)
    else if image and option == "--height" then job.height = toNumber(value)
    else if image and option == "--steps" then job.steps = toNumber(value)
    else if image and option == "--mosaic-columns" then job.mosaicColumns = toNumber(value)
    else if image and option == "--mosaic-rows" then job.mosaicRows = toNumber(value)
    else if image and option == "--count" then count = toNumber(value)
    else if not image and option == "--voice" then job.voice = value
    else if not image and option == "--cpu-expert-layers" then job.cpuExpertLayers = toNumber(value)
    else print "Invalid option for " + job.model.name + ": " + option return 2 end if
    i += 2
  end while
  checked = try(job.validate())
  if typeof(checked) == "error" then print checked.message return 2 end if
  if typeof(count) != "int" or count < 1 then print "Expected a positive image count" return 2 end if
  if not image then count = len(speech) end if
  print "Generating with " + job.model.name
  session = void
  if count > 1 then session = generation.ImageSession.create() end if
  initial = job.seed
  stem = strings.substr(job.output, 0, len(job.output) - 4)
  for index = 0 to count - 1
    if index > 0 then job.output = stem + "-" + str(index + 1) + job.model.extension end if
    if not image then job.prompt = speech[index] end if
    if image and initial >= 0 then job.seed = (initial + index) & 0x7FFFFFFF end if
    player = void
    if play then player = playback.Player.create() end if
    start = clock.ticks()
    output = try(job.runWithOutput(session, player, void))
    if typeof(output) == "error" then
      if player is not void then player.close(true, void) end if
      if session is not void then session.close() end if
      print output.message
      return 1
    end if
    timing = ""
    if count > 1 or play then timing = " (" + str(clock.ticks() - start) + " ms)" end if
    print "Saved " + output + timing
    if player is not void then
      player.close(false, void)
      if player.failure != "" then print "Playback unavailable: " + player.failure
      else print "First PCM queued after " + str(player.first - start) + " ms, buffer underruns: " + str(player.gaps) end if
    end if
  end for
  if session is not void then session.close() end if
  return 0
end function

function _setOption(settings, option, value)
  if option == "--cpu" then settings.backend = "cpu" settings.device = "" settings.requireGpu = false settings.gpuLayers = 0 return true end if
  if option == "--projector" then settings.projectorPath = value return true end if
  if option == "--chat-profile" then settings.chatProfile = value return true end if
  if option == "--context-overflow" then settings.contextOverflow = value return true end if
  if option == "--context" then settings.contextTokens = toNumber(value) return true end if
  if option == "--batch" then settings.batchTokens = toNumber(value) return true end if
  if option == "--threads" then settings.threads = toNumber(value) return true end if
  if option == "--backend" then settings.backend = value return true end if
  if option == "--device" then settings.device = value return true end if
  if option == "--gpu-layers" then settings.gpuLayers = toNumber(value) return true end if
  if option == "--max-tokens" then settings.maxTokens = toNumber(value) return true end if
  if option == "--timeout-ms" then settings.timeoutMs = toNumber(value) return true end if
  if option == "--stop" then settings.stopSequences = settings.stopSequences + [value] return true end if
  if option == "--max-summary-chars" then settings.maxSummaryChars = toNumber(value) return true end if
  if option == "--temperature" then settings.temperature = toNumber(value) return true end if
  if option == "--top-k" then settings.topK = toNumber(value) return true end if
  if option == "--top-p" then settings.topP = toNumber(value) return true end if
  if option == "--seed" then settings.seed = toNumber(value) return true end if
  if option == "--repeat-penalty" then settings.repeatPenalty = toNumber(value) return true end if
  if option == "--max-tool-calls" then settings.maxToolCalls = toNumber(value) return true end if
  if option == "--system" then settings.systemPrompt = value return true end if
  if option == "--reasoning" then settings.reasoningMode = value return true end if
  return false
end function

function _chatSettings(path, modelPath, options)
  settings = cfg.Settings.defaults()
  if path != "" then
    settings = try(cfg.Settings.load(path))
    if typeof(settings) == "error" then return settings end if
  end if
  if modelPath is not void then settings.modelPath = modelPath end if
  for each option in options
    if not _setOption(settings, option[0], option[1]) then return error(1, "Unknown option: " + option[0]) end if
  end for
  checked = try(settings.validate())
  if typeof(checked) == "error" then return checked end if
  return settings
end function

// The audio model needs most of the GPU. Keep chat history and tools in
// memory while its weights are unloaded, then resume on the next prompt.
function _readReply(conversation, answer, voice)
  parts = narration.passages(answer)
  if len(parts) == 0 then return conversation end if
  unload = conversation.profile != "remote" and conversation.settings.backend != "cpu"
  if unload then conversation.close() end if
  session = generation.ImageSession.create()
  player = playback.Player.create()
  player.required = true
  result = try(narration.speak(session, parts, voice, player, void))
  player.close(typeof(result) == "error", void)
  session.close()
  if typeof(result) == "error" then print "Speech failed: " + result.message
  else if player.failure != "" then print "Playback unavailable: " + player.failure end if
  if not unload then return conversation end if
  reopened = chat.Chat.open(conversation.settings)
  reopened.messages = conversation.messages
  reopened.summary = conversation.summary
  reopened.tools = conversation.tools
  return reopened
end function

function _listModels()
  registry = plugins.installed()
  for each loader in registry.loaders
    print loader.architecture + "  " + loader.name
  end for
  for each preset in registry.presets
    print preset.title + "  " + preset.downloadUrl()
    if preset.projector != "" then print "  Projector: " + preset.projectorUrl() end if
  end for
  for each generator in registry.generators
    print generator.key + "  " + generator.name
    for each asset in generator.assets
      print "  " + asset.filename + "  " + asset.url + "  " + asset.sha256
    end for
  end for
  for each id in registry.byId.keysArray()
    speech = plugins.streamingSpeech(id)
    if speech is void then continue end if
    print id + "  " + speech.name + " (" + speech.platform + ")"
    for each asset in speech.assets
      print "  " + asset.filename + "  " + asset.url + "  " + asset.sha256
    end for
  end for
  for each failure in registry.failures
    print failure
  end for
  if len(registry.failures) != 0 then return 1 end if
  return 0
end function

function _listDevices()
  print "cpu  CPU"
  available = llm.deviceDiscovery()
  for each device in available.devices
    print device.id + "  " + device.displayName() + "  " + str(device.memoryBytes div 1048576) + " MiB"
  end for
  for each reason in available.unavailable
    print reason
  end for
  return 0
end function

function _execution(conversation)
  print "Execution backend " + conversation.session.executionBackend()
  print "Device " + conversation.model.device
  if conversation.profile != "remote" then
    active = conversation.model.execution()
    if active.fallbackReason != "" then print "Automatic CPU fallback: " + active.fallbackReason end if
  end if
end function

function main(args)
#if TARGET_OS == "windows"
  if len(args) == 2 and args[0] == "--setup-generator" then
    folder = try(setup.install(args[1]))
    if typeof(folder) == "error" then print folder.message return 1 end if
    print "Model files ready in " + folder
    return 0
  end if
#endif
  if len(args) == 1 and args[0] == "--list-models" then return _listModels() end if
  if len(args) == 1 and args[0] == "--devices" then return _listDevices() end if
  if len(args) == 1 and args[0] == "--check-generators" then
    result = try(generation.checkDevice())
    if typeof(result) == "error" then print result.message return 1 end if
    print result
    return 0
  end if
  if len(args) == 1 and args[0] == "--list-generators" then
    root = generation.directory()
    print "Local generators in " + root
    for each model in generation.catalog()
      missing = model.missing(root)
      status = "installed"
      if missing != "" then status = "missing " + missing end if
      if not generation.available() then status = status + " (requires a compatible OpenCL GPU)" end if
      print model.key + "  " + model.name + "  " + model.extension + "  " + status
    end for
    return 0
  end if
  if len(args) > 0 and args[0] == "--generate" then return _generate(args) end if
  if len(args) > 0 and args[0] == "--transcribe" then return _transcribe(args) end if
  settingsPath = ""
  demoTools = false
  readAloud = false
  readDuring = false
  voice = ""
  serve = false
  host = "127.0.0.1"
  port = 8080
  serverOptions = false
  paths = []
  ids = []
  settingsId = ""
  options = []
  i = 0
  while i < len(args)
    option = args[i]
    if option == "--help" then _usage() return 0 end if
    if option == "--demo-tools" then demoTools = true i = i + 1
    else if option == "--read-aloud" then readAloud = true i = i + 1
    else if option == "--read-aloud-live" then readAloud = true readDuring = true i = i + 1
    else if option == "--serve" then serve = true i = i + 1
    else if option == "--cpu" then options = options + [[option, void]] i = i + 1
    else
      if i + 1 >= len(args) then _usage() return 2 end if
      value = args[i + 1]
      if option == "--settings" then settingsPath = value
      else if option == "--voice" then voice = value
      else if option == "--model" then paths = paths + [value] ids = ids + [""]
      else if option == "--model-id" then
        serverOptions = true
        if value == "" then print "Model ID cannot be empty." return 2 end if
        if len(ids) == 0 then settingsId = value
        else ids[len(ids) - 1] = value end if
      else if option == "--host" then serverOptions = true host = value
      else if option == "--port" then serverOptions = true port = toNumber(value)
      else options = options + [[option, value]]
      end if
      i = i + 2
    end if
  end while
  if len(paths) == 0 then paths = [void] ids = [settingsId]
  else if settingsId != "" then
    if ids[0] != "" then print "Specify one ID per model." return 2 end if
    ids[0] = settingsId
  end if
  if readAloud then
    if serve then print "Reading replies is only available in interactive chat." return 2 end if
    if voice == "" then voice = "1" end if
    if voice != "1" and voice != "2" and voice != "3" and voice != "random" then print "Choose voice 1, 2, 3 or random." return 2 end if
    if not generation.available() or not generation.speechReady() then
      print "Reading replies requires a compatible OpenCL GPU and the Drama 3 model."
      return 2
    end if
  else if voice != "" then print "Use --voice with --read-aloud, --read-aloud-live or --generate drama3." return 2 end if
  if serve then
    if demoTools then print "--demo-tools is unavailable in server mode." return 2 end if
    models = []
    for i = 0 to len(paths) - 1
      settings = try(_chatSettings(settingsPath, paths[i], options))
      if typeof(settings) == "error" then print settings.message return 2 end if
      models = models + [server.ModelConfig(ids[i], settings, "")]
    end for
    result = try(server.run(host, port, models))
    if typeof(result) == "error" then print result.message return 1 end if
    return 0
  end if
  if serverOptions then print "--host, --port and --model-id require --serve." return 2 end if
  settings = try(_chatSettings(settingsPath, paths[len(paths) - 1], options))
  if typeof(settings) == "error" then print settings.message return 2 end if
  conversation = try(chat.Chat.open(settings))
  if typeof(conversation) == "error" then print conversation.message return 1 end if
  tool = void
  if demoTools then
    tool = try(chat.Tool.create("add_numbers", "Add two numbers exactly and return their sum.", [chat.Parameter("a", "First number", true), chat.Parameter("b", "Second number", true)], _addNumbers))
    if typeof(tool) == "error" then print tool.message conversation.close() return 1 end if
    added = try(conversation.addTool(tool))
    if typeof(added) == "error" then print added.message conversation.close() return 1 end if
  end if
  agent = chat.Agent.create(conversation)
  speechSession = generation.ImageSession.create()
  print "MiniLang chat on " + conversation.model.device + " (" + conversation.profile + "). /reset clears history; /exit quits."
  _execution(conversation)
  if demoTools then print "Demo tool: add_numbers(a, b)" end if
  while true
    print "you>"
    line = input()
    if line is void then break end if
    if line == "/exit" or line == "/quit" then break end if
    if line == "/devices" then _listDevices() continue end if
    if strings.startsWith(line, "/device ") then
      selection = strings.trim(strings.substr(line, 8, len(line) - 8))
      backend = selection
      id = ""
      if strings.contains(selection, ":") then backend = "auto" id = selection end if
      speechSession.close()
      changed = try(conversation.selectDevice(backend, id))
      if typeof(changed) == "error" then print "error: " + changed.message
      else settings = conversation.settings _execution(conversation) end if
      continue
    end if
    if line == "/reset" then conversation.reset() print "History cleared." continue end if
    if line == "/system" then settings.systemPrompt = "" print "System prompt cleared." continue end if
    if strings.startsWith(line, "/system ") then
      settings.systemPrompt = strings.substr(line, 8, len(line) - 8)
      print "System prompt updated for the next answer."
      continue
    end if
    if strings.startsWith(line, "/reasoning ") then
      mode = strings.trim(strings.substr(line, 11, len(line) - 11))
      if not chat.supportsReasoning(conversation.profile, mode) then print "error: reasoning mode is incompatible with " + conversation.profile continue end if
      settings.reasoningMode = mode
      print "Reasoning: " + mode
      continue
    end if
    if strings.startsWith(line, "/save ") then
      saved = try(conversation.save(strings.trim(strings.substr(line, 6, len(line) - 6))))
      if typeof(saved) == "error" then print "error: " + saved.message else print "Chat saved." end if
      continue
    end if
    if strings.startsWith(line, "/load ") then
      speechSession.close()
      loaded = try(chat.Chat.load(settings, strings.trim(strings.substr(line, 6, len(line) - 6))))
      if typeof(loaded) == "error" then print "error: " + loaded.message
      else
        if demoTools then
          loaded.addTool(tool)
        end if
        conversation.close()
        conversation = loaded
        agent = chat.Agent.create(conversation)
        print "Chat loaded."
      end if
      continue
    end if
    if line == "/stats" then
      stats = conversation.session.stats()
      print "prompt=" + str(stats.promptTokens) + " output=" + str(stats.outputTokens) + " reused=" + str(stats.reusedTokens) + " elapsed_ms=" + str(stats.elapsedMs) + " first_token_ms=" + str(stats.firstTokenMs) + " tok_s=" + chat.formatTokenRate(chat.tokensPerSecond(stats)) + " finish=" + stats.finishReason
      continue
    end if
    if strings.trim(line) == "" then continue end if
    mediaPath = ""
    question = line
    isAudio = false
    if strings.startsWith(line, "/image ") or strings.startsWith(line, "/audio ") then
      isAudio = strings.startsWith(line, "/audio ")
      rest = strings.trim(strings.substr(line, 7, len(line) - 7))
      separator = strings.indexOf(rest, " | ", 0)
      if separator >= 0 then
        mediaPath = strings.trim(strings.substr(rest, 0, separator))
        question = strings.trim(strings.substr(rest, separator + 3, len(rest) - separator - 3))
      else
        mediaPath = rest
        question = "Describe this image."
        if isAudio then question = "Transcribe this audio." end if
      end if
      if mediaPath == "" then print "error: missing media path" continue end if
    end if
    reply = ""
    reader = void
    if demoTools or conversation.profile == "qwen3" or (readDuring and conversation.profile != "qwen3asr") then
      if readDuring and conversation.profile != "qwen3asr" then
        signal = threads.Event.new(true, false)
        player = playback.Player.create()
        launched = try(narration.LiveReader.start(conversation, speechSession, voice, signal, player, player))
        if typeof(launched) == "error" then signal.close() print launched.message
        else reader = launched end if
      end if
      started = void
      if mediaPath == "" then started = try(agent.beginStream(question))
      else started = try(agent.beginMediaStream(question, mediaPath)) end if
      if typeof(started) == "error" then print "error: " + started.message
      else
        print "assistant>"
        lastStats = void
        while true
          event = try(agent.nextEvent())
          if typeof(event) == "error" then print "error: " + event.message break end if
          if event.kind == "done" then lastStats = event.response.stats reply = event.response.text print "" break end if
          if event.kind == "text" then
            _writeStdout(1, event.text, len(event.text))
            if reader is not void then reader.push(event.text) end if
          end if
          if event.kind == "tool_call" then print "\n[tool call: " + event.call.name + "]" end if
          if event.kind == "tool_result" then print "[tool result: " + event.result + "]" end if
        end while
        if lastStats is not void then print "Last answer: " + chat.formatTokenRate(chat.tokensPerSecond(lastStats)) + " tok/s" end if
      end if
    else
      started = false
      if mediaPath == "" then started = try(conversation.beginStream(question))
      else started = try(conversation.beginMediaStream(question, mediaPath)) end if
      if typeof(started) == "error" then
        print "error: " + started.message
      else
        print "assistant>"
        awaitingAsrText = conversation.profile == "qwen3asr"
        asrPrefix = ""
        while true
          piece = try(conversation.nextPiece())
          if typeof(piece) == "error" then print "error: " + piece.message break end if
          if piece is void then break end if
          if awaitingAsrText then
            asrPrefix = asrPrefix + piece
            marker = strings.indexOf(asrPrefix, "<asr_text>", 0)
            if marker < 0 then continue end if
            piece = strings.substr(asrPrefix, marker + 10, len(asrPrefix) - marker - 10)
            awaitingAsrText = false
          end if
          if len(piece) > 0 then _writeStdout(1, piece, len(piece)) end if
        end while
        if awaitingAsrText and len(asrPrefix) > 0 then _writeStdout(1, asrPrefix, len(asrPrefix)) end if
        print ""
        completed = try(conversation.streamResponse())
        if typeof(completed) != "error" then
          reply = completed.text
          print "Last answer: " + chat.formatTokenRate(chat.tokensPerSecond(completed.stats)) + " tok/s"
        end if
      end if
    end if
    if reader is not void then
      spoken = try(reader.finish(reply != ""))
      reader.signal.close()
      if typeof(spoken) == "error" and reply != "" then
        print "Live speech: " + spoken.message
        if reader.player.queued != 0 or reader.player.failure != "" then reply = "" end if
      else reply = "" end if
    end if
    if readAloud and reply != "" then
      speechSession.close()
      resumed = try(_readReply(conversation, reply, voice))
      if typeof(resumed) == "error" then print resumed.message conversation.close() return 1 end if
      conversation = resumed
      agent = chat.Agent.create(conversation)
    end if
  end while
  speechSession.close()
  conversation.close()
  return 0
end function
