// Opt-in long-chat rollover and prefix reuse check.
import std.llm_chat as chat
import std.llm_settings as cfg
import std.string as strings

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
  before = conversation.messages.toArray()
  oversized = strings.repeat(" ordinary word", 500)
  rejected = try(conversation.send(oversized))
  if typeof(rejected) != "error" or not strings.contains(rejected.message, "exceed the session context") then return error(1785, "oversized synchronous turn was not rejected") end if
  rejected = try(conversation.beginStream(oversized))
  if typeof(rejected) != "error" or not strings.contains(rejected.message, "exceed the session context") then return error(1785, "oversized streaming turn was not rejected") end if
  if conversation.messages.len() != len(before) then return error(1785, "rejected turn changed history length") end if
  for i = 0 to len(before) - 1
    if conversation.messages.get(i).content != before[i].content then return error(1785, "rejected turn changed message content") end if
  end for
  response = conversation.send("Say only Berlin.")
  if len(response.text) == 0 then return error(1785, "chat did not resume after rejected turn") end if
  conversation.close()
  print "LLM CONTEXT [OK]"
end function
