// Native Qwen streaming agent, persistence and summary integration.
import std.llm_chat as chat
import std.llm_engine as engine
import std.llm_settings as cfg
import std.string as strings

struct StreamFixture
  profile
  settings
  parts
  index

  function nextPiece()
    if this.index >= len(this.parts) then return end if
    piece = this.parts[this.index]
    this.index = this.index + 1
    return piece
  end function

  function streamResponse()
    return chat.Response("", [], "", void)
  end function
end struct

function checkStreamText(parts, expected)
  fixture = StreamFixture("chatml", cfg.Settings.defaults("fixture.gguf"), parts, 0)
  agent = chat.Agent(fixture, "generating", void, 0, "", 0, void, 0, void, void)
  text = ""
  while true
    event = agent.nextEvent()
    if event.kind == "done" then break end if
    if event.kind != "text" then return error(1785, "unexpected stream fixture event") end if
    data = bytes(event.text)
    complete = try(engine._completePrefix(data))
    if typeof(complete) == "error" or complete != len(data) then
      return error(1785, "agent event cuts through a UTF-8 character")
    end if
    text = text + event.text
  end while
  if text != expected then return error(1785, "agent stream changed visible text or leaked a tool marker") end if
end function

function addNumbers(call)
  return str(toNumber(call.get("a")) + toNumber(call.get("b")))
end function

function main(args)
  checked = checkStreamText(["groß123456789", " und Fähigkeiten 東京 🌍 <to", "ast>\n<to", "ol_", "call>", "hidden"], "groß123456789 und Fähigkeiten 東京 🌍 <toast>\n")
  checked = checkStreamText(["Grüße <tool_"], "Grüße <tool_")
  if len(args) < 2 then return error(1785, "pass model and save path") end if
  settings = cfg.Settings.defaults(args[0])
  settings.contextTokens = 1536
  settings.batchTokens = 256
  settings.maxTokens = 160
  settings.contextOverflow = "summarize"
  conversation = try(chat.Chat.open(settings))
  if typeof(conversation) == "error" then return conversation end if
  tool = try(chat.Tool.create("add_numbers", "Add two numbers exactly and return their sum.", [chat.TypedParameter("a", "First number", true, "number"), chat.TypedParameter("b", "Second number", true, "number")], addNumbers))
  try(conversation.addTool(tool))
  agent = chat.Agent.create(conversation)
  try(agent.beginStream("Use the add_numbers tool to add 17.5 and 23.25. Then state only the result."))
  sawCall = false
  sawResult = false
  sawDone = false
  text = ""
  while true
    event = try(agent.nextEvent())
    if typeof(event) == "error" then return event end if
    if event.kind == "text" then text = text + event.text end if
    if event.kind == "tool_call" then
      if event.call.name != "add_numbers" then return error(1785, "wrong tool call") end if
      if event.response.stats.promptTokens <= 0 then return error(1785, "missing tool-round usage") end if
      sawCall = true
    end if
    if event.kind == "tool_result" then
      if event.result != "40.75" then return error(1785, "wrong tool result") end if
      sawResult = true
    end if
    if event.kind == "done" then
      if not strings.contains(event.response.text, "40.75") then return error(1785, "wrong agent answer") end if
      sawDone = true
      break
    end if
  end while
  if not sawCall or not sawResult or not sawDone or strings.contains(text, "<tool_call>") then return error(1785, "agent stream events incomplete") end if
  beforeCancel = conversation.messages.len()
  try(agent.beginStream("Count from one to ten."))
  event = try(agent.nextEvent())
  if typeof(event) == "error" then return event end if
  agent.cancelStream()
  if conversation.messages.len() != beforeCancel then return error(1785, "cancel did not roll back") end if
  saved = try(conversation.save(args[1]))
  if typeof(saved) == "error" then print saved.message return saved end if
  restored = try(chat.Chat.load(settings, args[1]))
  if typeof(restored) == "error" then return restored end if
  if restored.messages.len() != conversation.messages.len() then return error(1785, "saved chat messages changed") end if
  restored.close()
  conversation.close()
  settings.contextTokens = 512
  settings.maxTokens = 80
  conversation = try(chat.Chat.open(settings))
  if typeof(conversation) == "error" then return conversation end if
  for i = 0 to 49
    response = try(conversation.send("Remember this turn number " + str(i) + ". Respond with OK."))
    if typeof(response) == "error" then return response end if
  end for
  if len(conversation.summary) == 0 then return error(1785, "long chat was not summarized") end if
  try(conversation.save(args[1]))
  restored = try(chat.Chat.load(settings, args[1]))
  if typeof(restored) == "error" or restored.summary != conversation.summary then return error(1785, "summary did not persist") end if
  restored.close()
  conversation.close()
  print "LLM AGENT STREAM [OK]"
end function
