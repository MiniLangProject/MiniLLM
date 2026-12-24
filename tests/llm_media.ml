// Opt-in in-process image and audio integration using two pinned GGUF pairs.
import std.llm_chat as chat
import std.llm_backend as backends
import std.llm_settings as cfg
import std.llm_transcription as transcription
import std.string as strings
#if TARGET_OS == "windows"
import std.llm_audio_windows as audioInput
#else
import std.llm_audio_linux as audioInput
#endif

function main(args)
  if len(args) != 6 then return error(1785, "expected vision model/projector/image and ASR model/projector/audio") end if
  vision = cfg.Settings.defaults(args[0])
  vision.projectorPath = args[1]
  vision.contextTokens = 4096
  vision.maxTokens = 12
  visualChat = try(chat.Chat.open(vision))
  if typeof(visualChat) == "error" then return visualChat end if
  if not visualChat.model.supportsVision() or visualChat.model.supportsAudio() then return error(1785, "wrong Qwen3.5 media capabilities") end if
  if visualChat.session.executionBackend() != backends.availableGpu() + "-graph" then return error(1785, "vision decoder did not select the GPU graph") end if
  visualChat.session.configure(1, [])
  timedOut = try(visualChat.beginMediaStream("What color is the square?", args[2]))
  if typeof(timedOut) != "error" or visualChat.session.stats().finishReason != "timeout" then return error(1785, "vision prompt preparation exceeded its deadline") end if
  visualChat.session.configure(0, [])
  agent = chat.Agent.create(visualChat)
  seen = try(agent.runMedia("What color is the square? Answer with one word.", args[2]))
  if typeof(seen) == "error" then return seen end if
  if not strings.contains(strings.toLowerAscii(seen.text), "red") then return error(1785, "vision answer missed the red square") end if
  visualChat.close()

  audio = cfg.Settings.defaults(args[3])
  audio.projectorPath = args[4]
  audio.systemPrompt = ""
  audio.contextTokens = 4096
  audio.maxTokens = 24
  audioChat = try(chat.Chat.open(audio))
  if typeof(audioChat) == "error" then return audioChat end if
  if audioChat.model.supportsVision() or not audioChat.model.supportsAudio() then return error(1785, "wrong ASR media capabilities") end if
  if audioChat.session.executionBackend() != backends.availableGpu() + "-graph" then return error(1785, "ASR decoder did not select the GPU graph") end if
  projector = audioChat.model.handle.projector
  if projector.frontend is void or projector.encoder is void then return error(1785, "Qwen3-ASR audio projector did not select both GPU graphs") end if
  audioChat.session.configure(1, [])
  timedOut = try(audioChat.beginMediaStream("Transcribe this audio.", args[5]))
  if typeof(timedOut) != "error" or audioChat.session.stats().finishReason != "timeout" then return error(1785, "audio prompt preparation exceeded its deadline") end if
  audioChat.session.configure(0, [])
  transcript = try(audioChat.sendMedia("Transcribe this audio.", args[5]))
  if typeof(transcript) == "error" then return transcript end if
  if not strings.contains(strings.toLowerAscii(transcript.text), "hallo welt") then return error(1785, "audio transcript missed expected phrase") end if
  audioChat.close()

  samples = audioInput.load(args[5])
  recognizer = transcription.Recognizer.open(args[3], args[4])
  dictated = try(recognizer.recognize(samples, void))
  repeated = try(recognizer.recognize(args[5], void))
  recognizer.close()
  if typeof(dictated) == "error" then return dictated end if
  if typeof(repeated) == "error" then return repeated end if
  if repeated != dictated then return error(1785, "a reused ASR session changed the transcript") end if
  if not strings.contains(strings.toLowerAscii(dictated), "hallo welt") then return error(1785, "in-memory audio transcript missed expected phrase") end if
  print "LLM MEDIA [OK]"
end function
