// SPDX-License-Identifier: Apache-2.0
// In-process GGUF chat and optional local image and speech generators.
import std.llm_chat as chat
import std.llm_settings as cfg
import std.llm_generation as generation
import std.string as strings
import std.time as clock

#if TARGET_OS == "windows"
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
  print "       MiniLLCli --check-generators"
  print "       MiniLLCli --generate sd35|sd35-int8|flux3|flux3-int8|drama3 --prompt TEXT --output FILE.png|FILE.wav"
  print "       [--seed N] [--backend auto|opencl] [--timeout-ms N]"
  print "       Images: [--width N] [--height N] [--steps N] [--count N]  Speech: [--cpu-expert-layers N]"
  print "       MiniLLCli --model MODEL.gguf [--settings FILE.json|FILE.xml] [--demo-tools]"
  print "       [--context N] [--batch N] [--threads N] [--backend auto|cpu|vulkan|cuda|opencl] [--gpu-layers N]"
  print "       [--max-tokens N] [--temperature N] [--top-k N] [--top-p N]"
  print "       --max-tokens 0 disables the fixed output limit (default)"
  print "       [--seed N] [--repeat-penalty N] [--max-tool-calls N] [--system TEXT]"
  print "       [--reasoning auto|off|on|low|medium|high] (off/on: Qwen3, Qwen3.5 and Qwen3.8)"
  print "       [--timeout-ms N] [--stop TEXT] [--max-summary-chars N]"
  print "       [--projector FILE.gguf] [--chat-profile auto|qwen3|qwen35|qwen25|chatml|llama3|qwen3asr|harmony|mistral]"
  print "       [--context-overflow drop_oldest|summarize|error]"
  print "In chat: /image PATH | QUESTION, /audio PATH | QUESTION, /save PATH, /load PATH, /stats"
  print "         /system TEXT, /reasoning MODE"
end function

function _generate(args)
  if len(args) < 2 or len(args) % 2 != 0 then _usage() return 2 end if
  job = try(generation.Request.create(args[1], "", ""))
  if typeof(job) == "error" then print job.message return 2 end if
  image = job.model.extension == ".png"
  count = 1
  i = 2
  while i < len(args)
    option = args[i]
    value = args[i + 1]
    if option == "--prompt" then job.prompt = value
    else if option == "--output" then job.output = value
    else if option == "--seed" then job.seed = toNumber(value)
    else if option == "--backend" then job.backend = value
    else if option == "--timeout-ms" then job.timeoutMs = toNumber(value)
    else if image and option == "--width" then job.width = toNumber(value)
    else if image and option == "--height" then job.height = toNumber(value)
    else if image and option == "--steps" then job.steps = toNumber(value)
    else if image and option == "--count" then count = toNumber(value)
    else if not image and option == "--cpu-expert-layers" then job.cpuExpertLayers = toNumber(value)
    else print "Invalid option for " + job.model.name + ": " + option return 2 end if
    i += 2
  end while
  checked = try(job.validate())
  if typeof(checked) == "error" then print checked.message return 2 end if
  if typeof(count) != "int" or count < 1 then print "Expected a positive image count" return 2 end if
  print "Generating with " + job.model.name
  if count > 1 then
    session = generation.ImageSession.create()
    initial = job.seed
    stem = strings.substr(job.output, 0, len(job.output) - 4)
    for index = 0 to count - 1
      if index > 0 then job.output = stem + "-" + str(index + 1) + ".png" end if
      if initial >= 0 then job.seed = (initial + index) & 0x7FFFFFFF end if
      start = clock.ticks()
      output = try(job.runIn(session))
      if typeof(output) == "error" then session.close() print output.message return 1 end if
      print "Saved " + output + " (" + str(clock.ticks() - start) + " ms)"
    end for
    session.close()
    return 0
  end if
  output = try(job.run())
  if typeof(output) == "error" then print output.message return 1 end if
  print "Saved " + output
  return 0
end function

function _setOption(settings, option, value)
  if option == "--model" then settings.modelPath = value return true end if
  if option == "--projector" then settings.projectorPath = value return true end if
  if option == "--chat-profile" then settings.chatProfile = value return true end if
  if option == "--context-overflow" then settings.contextOverflow = value return true end if
  if option == "--context" then settings.contextTokens = toNumber(value) return true end if
  if option == "--batch" then settings.batchTokens = toNumber(value) return true end if
  if option == "--threads" then settings.threads = toNumber(value) return true end if
  if option == "--backend" then settings.backend = value return true end if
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

function main(args)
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
      if not generation.available() then status = status + " (requires GPU build)" end if
      print model.key + "  " + model.name + "  " + model.extension + "  " + status
    end for
    return 0
  end if
  if len(args) > 0 and args[0] == "--generate" then return _generate(args) end if
  settingsPath = ""
  for i = 0 to len(args) - 1
    if args[i] == "--settings" then
      if i + 1 >= len(args) then _usage() return 2 end if
      settingsPath = args[i + 1]
    end if
  end for
  settings = cfg.Settings.defaults()
  if len(settingsPath) > 0 then
    settings = try(cfg.Settings.load(settingsPath))
    if typeof(settings) == "error" then print settings.message return 2 end if
  end if
  demoTools = false
  i = 0
  while i < len(args)
    option = args[i]
    if option == "--help" then _usage() return 0 end if
    if option == "--demo-tools" then demoTools = true i = i + 1
    else if option == "--cpu" then settings.backend = "cpu" settings.requireGpu = false settings.gpuLayers = 0 i = i + 1
    else if option == "--settings" then i = i + 2
    else
      if i + 1 >= len(args) or not _setOption(settings, option, args[i + 1]) then _usage() return 2 end if
      i = i + 2
    end if
  end while
  checked = try(settings.validate())
  if typeof(checked) == "error" then print checked.message return 2 end if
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
  print "MiniLang chat on " + conversation.model.device + " (" + conversation.profile + "). /reset clears history; /exit quits."
  print "Execution backend " + conversation.session.executionBackend()
  if demoTools then print "Demo tool: add_numbers(a, b)" end if
  while true
    print "you>"
    line = input()
    if line is void then break end if
    if line == "/exit" or line == "/quit" then break end if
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
    if demoTools or conversation.profile == "qwen3" then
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
          if event.kind == "done" then lastStats = event.response.stats print "" break end if
          if event.kind == "text" then _writeStdout(1, event.text, len(event.text)) end if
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
        if typeof(completed) != "error" then print "Last answer: " + chat.formatTokenRate(chat.tokensPerSecond(completed.stats)) + " tok/s" end if
      end if
    end if
  end while
  conversation.close()
  return 0
end function
