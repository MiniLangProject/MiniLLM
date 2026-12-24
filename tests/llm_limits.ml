// Native stop sequence, timeout and generation telemetry integration.
import std.llm as llm
import std.string as strings

function main(args)
  if len(args) < 1 then return error(1783, "pass a GGUF model") end if
  model = try(llm.Model.open(args[0], true))
  if typeof(model) == "error" then return model end if
  session = try(model.newSession(512))
  if typeof(session) == "error" then return session end if
  prompt = "<|im_start|>system\nAnswer in one short sentence.<|im_end|>\n<|im_start|>user\nWhat is the capital of Germany?<|im_end|>\n<|im_start|>assistant\n"

  try(session.configure(0, ["Berlin"]))
  stopped = try(session.generate(prompt, 64))
  if typeof(stopped) == "error" then return stopped end if
  stats = session.stats()
  if stats.finishReason != "stop" or strings.contains(stopped, "Berlin") then return error(1783, "stop sequence was not applied") end if
  if stats.promptTokens <= 0 or stats.outputTokens <= 0 or stats.elapsedMs < stats.firstTokenMs or stats.firstTokenMs < 0 then return error(1783, "generation statistics are invalid") end if

  try(session.configure(0, []))
  capped = try(session.generate(prompt, 3))
  if typeof(capped) == "error" then return capped end if
  stats = session.stats()
  if stats.finishReason != "max_tokens" or stats.outputTokens != 3 then return error(1783, "token limit statistics are invalid") end if

  try(session.configure(1, []))
  timedOut = try(session.generate(prompt, 64))
  if typeof(timedOut) != "error" or session.stats().finishReason != "timeout" then return error(1783, "timeout was not enforced") end if
  longPrompt = strings.repeat(" ordinary", 200000)
  interrupted = try(session.begin(longPrompt, 8))
  if typeof(interrupted) != "error" or session.stats().finishReason != "timeout" then return error(1783, "timeout did not interrupt prompt preparation") end if
  session.configure(0, [])
  resumed = session.generate(prompt, 32)
  if not strings.contains(resumed, "Berlin") then return error(1783, "session did not recover after interruption") end if
  session.close()
  model.close()
  print "LLM LIMITS [OK]"
end function
