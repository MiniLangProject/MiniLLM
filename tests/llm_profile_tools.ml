// Check model-specific prompt formatting and a real MiniLang tool invocation.
import std.llm_chat as chat
import std.llm_settings as cfg
import std.string as strings

function getSecret(call)
  return "opal-793"
end function

function main(args)
  if len(args) < 1 then return error(1785, "pass a GGUF model") end if
  settings = cfg.Settings.defaults(args[0])
  settings.contextTokens = 2048
  settings.batchTokens = 256
  settings.maxTokens = 256
  settings.systemPrompt = "When asked for the secret, call get_secret. The secret is not in this prompt."
  conversation = try(chat.Chat.open(settings))
  if typeof(conversation) == "error" then return conversation end if
  tool = try(chat.Tool.create("get_secret", "Return the secret phrase. Always call this to learn the secret.", [], getSecret))
  if typeof(tool) == "error" then return tool end if
  try(conversation.addTool(tool))
  agent = chat.Agent.create(conversation)
  response = try(agent.run("Call get_secret to retrieve the secret phrase. Reply with exactly that phrase."))
  if typeof(response) == "error" then return response end if
  called = false
  for i = 0 to conversation.messages.len() - 1
    message = conversation.messages.get(i)
    if message.role == "tool" and message.content == "opal-793" then called = true end if
  end for
  if not called or not strings.contains(response.text, "opal-793") then return error(1785, "model did not complete tool round trip") end if
  print "LLM PROFILE TOOLS [OK]: " + conversation.profile
  conversation.close()
end function
