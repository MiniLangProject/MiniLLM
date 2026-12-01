// Opt-in long-chat rollover and prefix reuse check.
import std.llm_chat as chat
import std.llm_settings as cfg

function main(args)
  if len(args) < 1 then return error(1785, "pass GGUF") end if
  settings = cfg.Settings.defaults(args[0])
  settings.contextTokens = 256
  settings.batchTokens = 128
  settings.maxTokens = 24
  settings.systemPrompt = "Answer with one word."
  conversation = chat.Chat.open(settings)
  maximum = 0
  reused = false
  for i = 1 to 12
    response = try(conversation.send("What is Germany's capital? Say only the city name."))
    if typeof(response) == "error" then return response end if
    if conversation.session.lastReusedTokens() > 0 then reused = true end if
    if conversation.messages.len() > maximum then maximum = conversation.messages.len() end if
  end for
  if not reused then return error(1785, "KV prefix was never reused") end if
  if maximum >= 24 then return error(1785, "oldest chat turns were not trimmed") end if
  conversation.close()
  print "LLM CONTEXT [OK]"
end function
