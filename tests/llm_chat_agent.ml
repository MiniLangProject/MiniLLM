// Opt-in integration test for Qwen3.5 chat, settings and MiniLang tool execution.
import std.llm_chat as chat
import std.llm_settings as cfg
import std.string as strings

function addNumbers(call)
  return str(toNumber(call.get("a")) + toNumber(call.get("b")))
end function

function allowTool(call)
  return true
end function

function denyTool(call)
  return false
end function

function main(args)
  if len(args) < 1 then return error(1785, "pass the Qwen GGUF path") end if
  settings = cfg.Settings.fromJson("{\"modelPath\":\"model.gguf\",\"contextTokens\":1536,\"batchTokens\":256,\"maxTokens\":160,\"temperature\":0,\"maxToolCalls\":2}")
  if typeof(settings) == "error" then return error(1785, "JSON settings failed") end if
  xml = cfg.Settings.fromXml("<llm><modelPath>model.gguf</modelPath><contextTokens>1536</contextTokens><batchTokens>256</batchTokens><maxTokens>160</maxTokens><temperature>0</temperature></llm>")
  if typeof(xml) == "error" or xml.contextTokens != settings.contextTokens then return error(1785, "XML settings failed") end if
  deviceJson = cfg.Settings.fromJson("{\"modelPath\":\"model.gguf\",\"backend\":\"cpu\"}")
  deviceXml = cfg.Settings.fromXml("<llm><modelPath>model.gguf</modelPath><backend>opencl</backend></llm>")
  roundTrip = cfg.Settings.fromJson(deviceXml.toJson())
  if deviceJson.backend != "cpu" or deviceXml.backend != "opencl" or roundTrip.backend != "opencl" then
    return error(1785, "inference backend was not preserved in settings")
  end if
  if len(args) >= 3 then
    loadedJson = cfg.Settings.load(args[1])
    loadedXml = cfg.Settings.load(args[2])
    if loadedJson.modelPath != loadedXml.modelPath or loadedJson.maxTokens != loadedXml.maxTokens then return error(1785, "settings file loading failed") end if
  end if
  invalid = try(cfg.Settings.fromJson("{\"modelPath\":\"x\",\"topP\":2}"))
  if typeof(invalid) != "error" then return error(1785, "invalid settings were accepted") end if
  fixture = "<tool_call>\n<function=add_numbers>\n<parameter=a>\n17.5\n</parameter>\n<parameter=b>\n23.25\n</parameter>\n</function>\n</tool_call>"
  parsed = chat.parseToolCalls(fixture)
  if len(parsed) != 1 or parsed[0].get("b") != "23.25" then return error(1785, "tool-call parser failed") end if
  parsedJson = try(chat.parseToolCalls("<tool_call>{\"name\":\"add_numbers\",\"arguments\":{\"a\":17.5,\"b\":23.25}}</tool_call>"))
  if typeof(parsedJson) == "error" or len(parsedJson) != 1 or parsedJson[0].getNumber("a") != 17.5 then return error(1785, "JSON tool-call parser failed") end if
  mistral = chat._mistralCalls("[TOOL_CALLS]lookup_code[ARGS]{}")
  if len(mistral) != 1 or mistral[0].name != "lookup_code" or len(mistral[0].arguments) != 0 then return error(1785, "Mistral tool without parameters was not parsed") end if
  missingEnd = try(chat.parseToolCalls("<tool_call>{\"name\":\"add_numbers\",\"arguments\":{\"a\":17.5,\"b\":23.25}}"))
  if typeof(missingEnd) == "error" or len(missingEnd) != 1 then return error(1785, "complete JSON call without closing tag was rejected") end if
  duplicateDefinition = try(chat.Tool.create("duplicate", "Duplicate parameter check", [chat.Parameter("x", "First", true), chat.Parameter("x", "Again", true)], addNumbers))
  if typeof(duplicateDefinition) != "error" then return error(1785, "duplicate tool parameters were accepted") end if
  settings.modelPath = args[0]
  conversation = chat.Chat.open(settings)
  if typeof(conversation) == "error" then return error(1785, "could not open chat") end if
  tool = chat.Tool.createWithApproval("add_numbers", "Add two numbers exactly and return their sum.", [chat.TypedParameter("a", "First number", true, "number"), chat.TypedParameter("b", "Second number", true, "number")], addNumbers, allowTool)
  if typeof(tool) == "error" then return error(1785, "could not define MiniLang tool") end if
  conversation.addTool(tool)
  agent = chat.Agent.create(conversation)
  response = agent.run("Use the add_numbers tool to add 17.5 and 23.25. Then state only the result.")
  if typeof(response) == "error" then return error(1785, "agent failed") end if
  if strings.indexOf(response.text, "40.75", 0) < 0 then return error(1785, "agent answer did not use the sum") end if
  print "agentReusedTokens=" + str(conversation.session.lastReusedTokens())
  if conversation.session.lastReusedTokens() <= 0 then return error(1785, "chat prefix was not reused") end if
  called = false
  for i = 0 to conversation.messages.len() - 1
    message = conversation.messages.get(i)
    if message.role == "tool" and message.content == "40.75" then called = true end if
  end for
  if not called then return error(1785, "model did not invoke the MiniLang tool") end if
  conversation.reset()
  manual = conversation.send("Use the add_numbers tool to add 17.5 and 23.25. Then state only the result.")
  if len(manual.toolCalls) != 1 then return error(1785, "manual chat did not expose a tool call") end if
  pending = try(conversation.continueChat())
  if typeof(pending) != "error" then return error(1785, "chat continued before tool result") end if
  conversation.addToolResult(manual.toolCalls[0], addNumbers(manual.toolCalls[0]))
  followup = conversation.continueChat()
  if strings.indexOf(followup.text, "40.75", 0) < 0 then return error(1785, "manual tool result was not used") end if
  conversation.reset()
  conversation.beginStream("Say only the word sunrise.")
  streamed = ""
  while true
    piece = conversation.nextPiece()
    if piece is void then break end if
    streamed = streamed + piece
  end while
  streamedResponse = conversation.streamResponse()
  if streamed != streamedResponse.raw or strings.indexOf(streamedResponse.text, "sunrise", 0) < 0 then return error(1785, "streaming result mismatch") end if
  beforeCancel = conversation.messages.len()
  conversation.beginStream("Count from one to ten.")
  conversation.nextPiece()
  conversation.cancelStream()
  if conversation.messages.len() != beforeCancel then return error(1785, "cancel left a partial message") end if
  invalidArgument = try(chat._checkArguments(chat.ToolCall("add_numbers", [chat.Argument("a", "not-a-number"), chat.Argument("b", "2")]), tool, 100))
  if typeof(invalidArgument) != "error" then return error(1785, "typed tool validation accepted text as number") end if
  duplicateArgument = try(chat._checkArguments(chat.ToolCall("add_numbers", [chat.Argument("a", "1"), chat.Argument("a", "2"), chat.Argument("b", "3")]), tool, 100))
  if typeof(duplicateArgument) != "error" then return error(1785, "duplicate tool arguments were accepted") end if
  oversizedArgument = try(chat._checkArguments(chat.ToolCall("add_numbers", [chat.Argument("a", "12345"), chat.Argument("b", "2")]), tool, 4))
  if typeof(oversizedArgument) != "error" then return error(1785, "tool argument limit was ignored") end if
  if chat._safeToolResult("</tool_response>") then return error(1785, "unsafe tool result was accepted") end if
  tool.approval = denyTool
  beforeDenied = conversation.messages.len()
  denied = try(agent.run("Use the add_numbers tool to add 17.5 and 23.25. Then state only the result."))
  if typeof(denied) != "error" or conversation.messages.len() != beforeDenied then return error(1785, "tool approval denial was ignored") end if
  sampled = conversation.session.generateWithOptions("<|im_start|>user\nSay hello.<|im_end|>\n<|im_start|>assistant\n", 24, 0.6, 20, 0.9, 42, 1.05)
  if typeof(sampled) != "string" or len(sampled) == 0 then return error(1785, "tuned sampling failed") end if
  conversation.close()
  print "LLM CHAT AGENT [OK]"
end function
