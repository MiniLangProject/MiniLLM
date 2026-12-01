// Restore a saved chat in the same loaded model without allocating a second model.
import std.llm_chat as chat
import std.llm_settings as cfg

function main(args)
  if len(args) != 2 then return 2 end if
  settings = cfg.Settings.defaults(args[0])
  settings.maxTokens = 24
  conversation = try(chat.Chat.open(settings))
  if typeof(conversation) == "error" then return conversation end if
  response = try(conversation.send("Say only sunrise."))
  if typeof(response) == "error" then conversation.close() return response end if
  count = conversation.messages.len()
  if count < 2 then conversation.close() return error(1785, "chat response missing") end if
  conversation.messages.add(chat.Message("user", "Read this file: Project file", [], "Read the attached file.", ["notes.txt"]))
  count = conversation.messages.len()
  saved = try(conversation.save(args[1]))
  if typeof(saved) == "error" then conversation.close() return saved end if
  conversation.reset()
  if conversation.messages.len() != 0 then conversation.close() return error(1785, "reset failed") end if
  restored = try(conversation.restore(args[1]))
  if typeof(restored) == "error" then conversation.close() return restored end if
  if conversation.messages.len() != count or conversation.messages.get(0).content != "Say only sunrise." then
    conversation.close()
    return error(1785, "restore changed messages")
  end if
  if conversation.messages.get(count - 1).displayContent != "Read the attached file." or conversation.messages.get(count - 1).filePaths[0] != "notes.txt" then conversation.close() return error(1785, "attachment metadata not restored") end if
  conversation.close()
  print "restore ok"
  return 0
end function
