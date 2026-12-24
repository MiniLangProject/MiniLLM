// SPDX-License-Identifier: Apache-2.0
// Local GGUF chat and explicit MiniLang tool execution.
package std.llm_chat

import std.llm as llm
#if TARGET_OS == "windows"
import std.llm_remote as remote
#endif
import std.llm_settings as cfg
import std.llm_json as json
import std.string as str
import std.string_builder as sb
import std.ds.list as list
import std.fs as fs
import std.io.file as files
import std.uuid as uuid
import std.math as math
import std.time as clock

const CHAT_ERROR = 1785
const QWEN_NONTHINK_PREFIX = "<think>\n\n</think>\n\n"
const QWEN_THINK_PREFIX = "<think>\n"
const TOOL_CALL_OPEN = "<tool_call>"
const MISTRAL_CALL = "[TOOL_CALLS]"
const MISTRAL_ARGS = "[ARGS]"
const HARMONY_START = "<|start|>"
const HARMONY_END = "<|end|>"
const HARMONY_MESSAGE = "<|message|>"
const HARMONY_FINAL = "<|channel|>final<|message|>"
const HARMONY_CALL = "<|call|>"

function _harmonyVisible(raw, flush = false)
  marker = str.indexOf(raw, HARMONY_FINAL, 0)
  if marker < 0 then return [len(raw), len(raw)] end if
  begin = marker + len(HARMONY_FINAL)
  finish = str.indexOf(raw, "<|", begin)
  if finish < 0 then
    finish = len(raw)
    if not flush and finish > begin and raw[finish - 1] == "<" then finish -= 1 end if
  end if
  return [begin, finish]
end function

function _harmonyCall(raw)
  if not str.endsWith(raw, HARMONY_CALL) then return end if
  start = str.lastIndexOf(raw, HARMONY_START)
  if start < 0 then start = 0 else start += len(HARMONY_START) end if
  delimiter = str.indexOf(raw, HARMONY_MESSAGE, start)
  if delimiter < 0 then return _bad("invalid Harmony tool call header") end if
  header = str.substr(raw, start, delimiter - start)
  address = " to=functions."
  recipient = str.indexOf(header, address, 0)
  if recipient < 0 or not str.contains(header, "<|channel|>commentary") then return _bad("invalid Harmony tool recipient") end if
  begin = recipient + len(address)
  endName = begin
  while endName < len(header) and str.contains("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_", header[endName])
    endName += 1
  end while
  name = str.substr(header, begin, endName - begin)
  if not _identifier(name) then return _bad("invalid Harmony tool name") end if
  begin = delimiter + len(HARMONY_MESSAGE)
  arguments = str.substr(raw, begin, len(raw) - len(HARMONY_CALL) - begin)
  if str.contains(arguments, "<|") then return _bad("invalid Harmony tool arguments") end if
  node = try(json.parse(arguments))
  if typeof(node) == "error" or node.kind != "object" then return _bad("Harmony tool arguments must be a JSON object") end if
  return [name, node, start]
end function

function _jsonCall(name, arguments)
  args = list.List.new()
  i = 0
  for each key in arguments.objectKeys
    if not _identifier(key) then return _bad("invalid JSON tool parameter name") end if
    item = arguments.objectValues[i]
    value = item.stringValue
    if item.kind != "string" then value = json.stringify(item) end if
    args.add(Argument(key, value))
    i += 1
  end for
  return ToolCall(name, args.toArray())
end function

function _calls(raw, profile)
  if profile == "mistral" then return _mistralCalls(raw) end if
  if profile != "harmony" then return parseToolCalls(raw) end if
  call = _harmonyCall(raw)
  if call is void then return [] end if
  parsed = _jsonCall(call[0], call[1])
  return [parsed]
end function

function _mistralSafe(content)
  for each marker in ["<s>", "</s>", "[INST]", "[/INST]", "[SYSTEM_PROMPT]", "[/SYSTEM_PROMPT]", "[AVAILABLE_TOOLS]",
    "[/AVAILABLE_TOOLS]", MISTRAL_CALL, MISTRAL_ARGS, "[TOOL_RESULTS]", "[/TOOL_RESULTS]", "[IMG]"]
    if str.contains(content, marker) then return false end if
  end for
  return true
end function

function _mistralCalls(raw)
  calls = list.List.new()
  at = str.indexOf(raw, MISTRAL_CALL, 0)
  while at >= 0
    start = at + len(MISTRAL_CALL)
    next = str.indexOf(raw, MISTRAL_CALL, start)
    endAt = next
    if endAt < 0 then endAt = len(raw) end if
    args = str.indexOf(raw, MISTRAL_ARGS, start)
    if args < 0 or args >= endAt then return _bad("Mistral tool call has no arguments") end if
    name = str.trim(str.substr(raw, start, args - start))
    if not _identifier(name) then return _bad("invalid Mistral tool name") end if
    body = str.trim(str.substr(raw, args + len(MISTRAL_ARGS), endAt - args - len(MISTRAL_ARGS)))
    if not _mistralSafe(body) then return _bad("invalid Mistral tool arguments") end if
    value = try(json.parse(body))
    if typeof(value) == "error" or value.kind != "object" then return _bad("Mistral tool arguments must be a JSON object") end if
    call = _jsonCall(name, value)
    calls.add(call)
    at = next
  end while
  return calls.toArray()
end function

function _mistralPrompt(system, messages, tools)
  if not _mistralSafe(system) then return _bad("system prompt contains a Mistral delimiter") end if
  output = sb.StringBuilder.new()
  if system != "" then output.appendString("[SYSTEM_PROMPT]" + system + "[/SYSTEM_PROMPT]") end if
  definitions = list.List.new()
  for each tool in tools
    schema = _toolSchema(tool)
    if not _mistralSafe(schema) then return _bad("tool schema contains a Mistral delimiter") end if
    definitions.add(schema)
  end for
  if definitions.len() > 0 then
    output.appendString("[AVAILABLE_TOOLS][" + str.join(definitions.toArray(), ",") + "][/AVAILABLE_TOOLS]")
  end if
  for each message in messages
    content = message.content
    if message.role == "assistant" then
      calls = _mistralCalls(content)
      visible = _visible(content, "mistral")
      if not _mistralSafe(visible) then return _bad("invalid Mistral reply in history") end if
      output.appendString(content + "</s>")
    else
      if not _mistralSafe(content) then return _bad("message contains a Mistral delimiter") end if
      if message.role == "tool" then output.appendString("[TOOL_RESULTS]" + content + "[/TOOL_RESULTS]")
      else output.appendString("[INST]" + content + "[/INST]") end if
    end if
  end for
  return output.toString()
end function

function _harmonyType(parameter)
  kind = _parameterType(parameter)
  if kind == "integer" then return "number" end if
  if kind == "array" then return "any[]" end if
  return kind
end function

function _harmonyPrompt(developer, level, messages, tools)
  if level == "auto" then level = "medium" end if
  system = "You are ChatGPT, a large language model trained by OpenAI.\nKnowledge cutoff: 2024-06\nCurrent date: " +
    str.substr(clock.datetimeToString(clock.datetime.nowLocal()), 0, 10) + "\n\nReasoning: " + level +
    "\n\n# Valid channels: analysis, commentary, final. Channel must be included for every message."
  if len(tools) > 0 then system = system + "\nCalls to these tools must go to the commentary channel: 'functions'." end if
  if str.contains(developer, "<|") then return _bad("instructions contain a Harmony delimiter") end if
  output = sb.StringBuilder.new()
  output.appendString(HARMONY_START + "system" + HARMONY_MESSAGE + system + HARMONY_END)
  if len(developer) > 0 or len(tools) > 0 then
    output.appendString(HARMONY_START + "developer" + HARMONY_MESSAGE)
    if len(developer) > 0 then output.appendString("# Instructions\n\n" + developer + "\n\n") end if
    if len(tools) > 0 then
      output.appendString("# Tools\n\n## functions\n\nnamespace functions {\n")
      for each tool in tools
        description = str.replaceAll(str.replaceAll(tool.description, "\r", ""), "\n", "\n// ")
        if str.contains(description, "<|") then return _bad("tool description contains a Harmony delimiter") end if
        output.appendString("\n// " + description + "\ntype " + tool.name + " = (")
        if len(tool.parameters) > 0 then
          output.appendString("_: {\n")
          for each parameter in tool.parameters
            description = str.replaceAll(str.replaceAll(parameter.description, "\r", ""), "\n", "\n// ")
            if str.contains(description, "<|") then return _bad("tool parameter contains a Harmony delimiter") end if
            optional = "?"
            if parameter.required then optional = "" end if
            output.appendString("// " + description + "\n" + parameter.name + optional + ": " + _harmonyType(parameter) + ",\n")
          end for
          output.appendString("}")
        end if
        output.appendString(") => any;\n")
      end for
      output.appendString("\n} // namespace functions")
    end if
    output.appendString(HARMONY_END)
  end if
  lastTool = ""
  lastUser = -1
  for i = 0 to len(messages) - 1
    if messages[i].role == "user" then lastUser = i end if
  end for
  for i = 0 to len(messages) - 1
    message = messages[i]
    content = message.content
    if message.role == "assistant" then
      call = _harmonyCall(content)
      if call is void then
        if str.contains(content, "<|") then return _bad("invalid saved Harmony response") end if
        output.appendString(HARMONY_START + "assistant" + HARMONY_FINAL + content + HARMONY_END)
        lastTool = ""
      else
        if i > lastUser and call[2] > len(HARMONY_START) then
          prefix = str.substr(content, 0, call[2] - len(HARMONY_START))
          if str.startsWith(prefix, "<|channel|>analysis" + HARMONY_MESSAGE) and str.endsWith(prefix, HARMONY_END) then
            output.appendString(HARMONY_START + "assistant" + prefix)
          end if
        end if
        lastTool = call[0]
        output.appendString(HARMONY_START + "assistant to=functions." + lastTool + "<|channel|>commentary json" +
          HARMONY_MESSAGE + json.stringify(call[1]) + HARMONY_CALL)
      end if
    else
      if str.contains(content, "<|") then return _bad("message contains a Harmony delimiter") end if
      role = message.role
      if role == "tool" then
        if lastTool == "" then return _bad("Harmony tool result has no preceding call") end if
        role = "functions." + lastTool + " to=assistant<|channel|>commentary"
      end if
      output.appendString(HARMONY_START + role + HARMONY_MESSAGE + content + HARMONY_END)
    end if
  end for
  output.appendString(HARMONY_START + "assistant")
  return output.toString()
end function

function _streamTextEnd(text, flush, profile)
  opening = TOOL_CALL_OPEN
  if profile == "mistral" then opening = MISTRAL_CALL end if
  marker = str.indexOf(text, opening, 0)
  if marker >= 0 then return marker end if
  size = len(text)
  if not flush then
    // Hold only a potential tool marker. Its ASCII boundary also keeps each
    // emitted piece on a UTF-8 character boundary.
    candidate = str.lastIndexOf(text, opening[0])
    if candidate >= 0 and size - candidate < len(opening) and str.startsWith(opening, str.substr(text, candidate, size - candidate)) then
      return candidate
    end if
  end if
  return size
end function

function tokensPerSecond(stats)
  if stats is void or stats.outputTokens <= 0 or stats.elapsedMs <= 0 then return 0.0 end if
  decodeMs = stats.elapsedMs - stats.firstTokenMs
  if stats.outputTokens > 1 and stats.firstTokenMs >= 0 and decodeMs > 0 then return (stats.outputTokens - 1) * 1000.0 / decodeMs end if
  return stats.outputTokens * 1000.0 / stats.elapsedMs
end function

function formatTokenRate(rate)
  if rate <= 0 then return "–" end if
  tenths = math.roundInt(rate * 10.0)
  whole = math.floorInt(tenths / 10)
  return str(whole) + "." + str(tenths % 10)
end function

function _bad(message)
  return error(CHAT_ERROR, message)
end function

function supportsReasoning(profile, mode)
  if mode == "auto" then return true end if
  if profile == "harmony" then return mode == "low" or mode == "medium" or mode == "high" end if
  return (profile == "qwen3" or profile == "qwen35") and (mode == "off" or mode == "on")
end function

function _qwenThinking(profile, mode)
  return (profile == "qwen3" and mode != "off") or (profile == "qwen35" and mode == "on")
end function

function _matchingHistoryProfile(current, saved)
  return current == saved or (current == "qwen3" and saved == "qwen25")
end function

struct Message
  role
  content
  mediaPaths
  displayContent
  filePaths
  remoteCalls = ""
  remoteCallId = ""
end struct

struct Parameter
  name
  description
  required
end struct

struct TypedParameter
  name
  description
  required
  type
end struct

struct Argument
  name
  value
end struct

struct ToolCall
  name
  arguments
  remoteId = ""

  function get(name)
    if len(this.arguments) > 0 then
      for i = 0 to len(this.arguments) - 1
        if this.arguments[i].name == name then return this.arguments[i].value end if
      end for
    end if
    return
  end function

  function getNumber(name)
    value = this.get(name)
    if value is void then return end if
    return toNumber(value)
  end function

  function getBool(name)
    value = this.get(name)
    if value == "true" then return true end if
    if value == "false" then return false end if
    return
  end function

  function getJson(name)
    value = this.get(name)
    if value is void then return end if
    return json.parse(value)
  end function
end struct

struct Tool
  name
  description
  parameters
  handler
  approval

  static function create(name, description, parameters, handler)
    if not _identifier(name) then return _bad("invalid tool name") end if
    if typeof(description) != "string" or typeof(parameters) != "array" or typeof(handler) != "function" then return _bad("invalid tool definition") end if
    if len(parameters) > 0 then
      for i = 0 to len(parameters) - 1
        p = parameters[i]
        if p is not Parameter and p is not TypedParameter then return _bad("invalid tool parameter") end if
        if not _identifier(p.name) or typeof(p.description) != "string" or typeof(p.required) != "bool" then return _bad("invalid tool parameter") end if
        if not _validParameterType(_parameterType(p)) then return _bad("invalid tool parameter type") end if
        if i + 1 < len(parameters) then
          for j = i + 1 to len(parameters) - 1
            if parameters[j] is Parameter or parameters[j] is TypedParameter then
              if parameters[j].name == p.name then return _bad("duplicate tool parameter: " + p.name) end if
            end if
          end for
        end if
      end for
    end if
    return Tool(name, description, parameters, handler, void)
  end function

  static function createWithApproval(name, description, parameters, handler, approval)
    tool = try(Tool.create(name, description, parameters, handler))
    if typeof(tool) == "error" then return tool end if
    if typeof(approval) != "function" then return _bad("approval must be a MiniLang function") end if
    tool.approval = approval
    return tool
  end function
end struct

function _parameterType(parameter)
  if parameter is TypedParameter then return parameter.type end if
  return "string"
end function

function _validParameterType(value)
  return value == "string" or value == "number" or value == "integer" or value == "boolean" or value == "object" or value == "array"
end function

struct Response
  text
  toolCalls
  raw
  stats
end struct

struct AgentEvent
  kind
  text
  call
  result
  response
end struct

function _identifier(value)
  if typeof(value) != "string" or len(value) == 0 or len(value) > 64 then return false end if
  for i = 0 to len(value) - 1
    if not str.contains("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_", value[i]) then return false end if
  end for
  return true
end function

function _safeContent(value)
  if typeof(value) != "string" then return false end if
  if str.contains(value, "<|im_start|>") or str.contains(value, "<|im_end|>") then return false end if
  if str.contains(value, "<|start_header_id|>") or str.contains(value, "<|end_header_id|>") or str.contains(value, "<|eot_id|>") or str.contains(value, "<|begin_of_text|>") then return false end if
  if str.contains(value, "<|header_start|>") or str.contains(value, "<|header_end|>") or str.contains(value, "<|eot|>") then return false end if
  return true
end function

function _safeToolResult(value)
  if not _safeContent(value) then return false end if
  if str.contains(value, "</tool_response>") or str.contains(value, "<tool_call>") then return false end if
  return true
end function

function _toolSchema(tool)
  output = "{\"type\":\"function\",\"function\":{\"name\":" + json.quote(tool.name) + ",\"description\":" + json.quote(tool.description) + ",\"parameters\":{\"type\":\"object\",\"properties\":{"
  required = ""
  if len(tool.parameters) > 0 then
    for i = 0 to len(tool.parameters) - 1
      p = tool.parameters[i]
      if i > 0 then output = output + "," end if
      output = output + json.quote(p.name) + ":{\"type\":" + json.quote(_parameterType(p)) + ",\"description\":" + json.quote(p.description) + "}"
      if p.required then
        if len(required) > 0 then required = required + "," end if
        required = required + json.quote(p.name)
      end if
    end for
  end if
  return output + "},\"required\":[" + required + "]}}}"
end function

function _toolSystem(tools, systemPrompt, profile)
  if len(tools) == 0 then return systemPrompt end if
  prompt = "# Tools\n\nYou have access to the following functions:\n\n<tools>"
  for i = 0 to len(tools) - 1
    prompt = prompt + "\n" + _toolSchema(tools[i])
  end for
  if profile == "qwen25" or profile == "qwen3" then
    prompt = prompt + "\n</tools>\n\nFor each function call, reply with a JSON object inside <tool_call></tool_call> tags: <tool_call>{\"name\":\"function_name\",\"arguments\":{\"parameter_name\":\"actual value\"}}</tool_call>. Required parameters MUST be specified. If no function is appropriate, answer normally."
  else
    prompt = prompt + "\n</tools>\n\nIf you choose to call a function ONLY reply in the following format with NO suffix:\n\n<tool_call>\n<function=example_function_name>\n<parameter=example_parameter_1>\nvalue_1\n</parameter>\n</function>\n</tool_call>\n\nFunction calls MUST use the specified format. Required parameters MUST be specified. If no function is appropriate, answer normally."
  end if
  if len(systemPrompt) > 0 then prompt = prompt + "\n\n" + systemPrompt end if
  if profile == "qwen25" then
    for i = 0 to len(tools) - 1
      tool = tools[i]
      prompt = prompt + "\nWhen asked to use " + tool.name + ", emit the entire JSON call exactly in this shape: <tool_call>{\"name\":" + json.quote(tool.name) + ",\"arguments\":{"
      if len(tool.parameters) > 0 then
        for j = 0 to len(tool.parameters) - 1
          if j > 0 then prompt = prompt + "," end if
          prompt = prompt + json.quote(tool.parameters[j].name) + ":\"VALUE\""
        end for
      end if
      prompt = prompt + "}}</tool_call>. Replace VALUE with actual arguments. After receiving the tool result, use it in the final answer."
    end for
    prompt = prompt + "\nIf a <tool_response> is already present after your call, do not call a tool again for this request. The tool response is authoritative: answer with its returned value."
  end if
  if profile == "llama3" or profile == "llama4" or profile == "chatml" then
    prompt = prompt + "\n\nNever answer with only the function name. To call a tool, emit the complete tag structure. Replace every VALUE with an actual argument."
    for i = 0 to len(tools) - 1
      tool = tools[i]
      prompt = prompt + "\nWhen asked to use " + tool.name + ", you must call it. Do not write just the name. The entire tool request must be exactly <tool_call><function=" + tool.name + ">"
      if len(tool.parameters) > 0 then
        for j = 0 to len(tool.parameters) - 1
          prompt = prompt + "<parameter=" + tool.parameters[j].name + ">VALUE</parameter>"
        end for
      end if
      prompt = prompt + "</function></tool_call>. After the tool response, use its returned value in your final answer."
    end for
  end if
  return prompt
end function

function _visible(raw, profile, reasoningMode = "auto")
  if profile == "remote" then return str.trim(raw) end if
  if profile == "harmony" then
    bounds = _harmonyVisible(raw, true)
    return str.trim(str.substr(raw, bounds[0], bounds[1] - bounds[0]))
  end if
  if profile == "mistral" then return str.trim(str.substr(raw, 0, _streamTextEnd(raw, true, profile))) end if
  if profile == "qwen3asr" then
    speech = str.indexOf(raw, "<asr_text>", 0)
    if speech >= 0 then raw = str.substr(raw, speech + 10, len(raw) - speech - 10) end if
  end if
  endThink = str.indexOf(raw, "</think>", 0)
  if endThink >= 0 then raw = str.substr(raw, endThink + 8, len(raw) - endThink - 8) end if
  if endThink < 0 and (_qwenThinking(profile, reasoningMode) or (profile == "qwen35" and str.startsWith(raw, QWEN_THINK_PREFIX))) then return "" end if
  callAt = str.indexOf(raw, "<tool_call>", 0)
  if callAt >= 0 then raw = str.substr(raw, 0, callAt) end if
  return str.trim(raw)
end function

/// Parses the Qwen3.5 tool-call wire format; useful for validating model output.
function parseToolCalls(raw)
  if typeof(raw) != "string" then return _bad("tool-call input must be string") end if
  calls = list.List.new()
  cursor = 0
  while true
    start = str.indexOf(raw, "<tool_call>", cursor)
    if start < 0 then break end if
    finish = str.indexOf(raw, "</tool_call>", start + 11)
    if finish < 0 then
      tail = str.trim(str.substr(raw, start + 11, len(raw) - start - 11))
      if not str.startsWith(tail, "{") then return _bad("unterminated tool_call") end if
      finish = len(raw)
    end if
    body = str.trim(str.substr(raw, start + 11, finish - start - 11))
    if str.startsWith(body, "{") then
      parsed = try(json.parse(body))
      if typeof(parsed) == "error" or parsed.kind != "object" then return _bad("invalid JSON tool call") end if
      nameValue = json.get(parsed, "name")
      argumentsValue = json.get(parsed, "arguments")
      if nameValue is void or nameValue.kind != "string" or not _identifier(nameValue.stringValue) then return _bad("invalid JSON tool name") end if
      if argumentsValue is void or argumentsValue.kind != "object" then return _bad("JSON tool arguments must be an object") end if
      call = _jsonCall(nameValue.stringValue, argumentsValue)
      calls.add(call)
      cursor = finish + 12
      continue
    end if
    if not str.startsWith(body, "<function=") then return _bad("tool_call has no function") end if
    nameEnd = str.indexOf(body, ">", 10)
    if nameEnd < 0 then return _bad("invalid function tag") end if
    name = str.substr(body, 10, nameEnd - 10)
    if not _identifier(name) then return _bad("invalid function name") end if
    functionEnd = str.indexOf(body, "</function>", nameEnd + 1)
    if functionEnd < 0 then return _bad("unterminated function") end if
    if str.trim(str.substr(body, functionEnd + 11, len(body) - functionEnd - 11)) != "" then return _bad("unexpected text after function") end if
    args = list.List.new()
    remainder = str.trim(str.substr(body, nameEnd + 1, functionEnd - nameEnd - 1))
    while len(remainder) > 0
      if not str.startsWith(remainder, "<parameter=") then return _bad("invalid parameter tag") end if
      paramEnd = str.indexOf(remainder, ">", 11)
      if paramEnd < 0 then return _bad("invalid parameter name") end if
      paramName = str.substr(remainder, 11, paramEnd - 11)
      if not _identifier(paramName) then return _bad("invalid parameter name") end if
      valueEnd = str.indexOf(remainder, "</parameter>", paramEnd + 1)
      if valueEnd < 0 then return _bad("unterminated parameter") end if
      value = str.trim(str.substr(remainder, paramEnd + 1, valueEnd - paramEnd - 1))
      args.add(Argument(paramName, value))
      remainder = str.trim(str.substr(remainder, valueEnd + 12, len(remainder) - valueEnd - 12))
    end while
    calls.add(ToolCall(name, args.toArray()))
    cursor = finish + 12
  end while
  if str.contains(raw, "<tool_call>") and calls.len() == 0 then return _bad("invalid tool_call") end if
  return calls.toArray()
end function

struct SavedHistory
  modelPath
  profile
  summary
  messages

  function save(path)
    if typeof(path) != "string" or len(path) == 0 then return _bad("invalid chat path") end if
    output = sb.StringBuilder.new()
    output.appendString("{\"version\":1,\"modelPath\":" + json.quote(this.modelPath) + ",\"profile\":" + json.quote(this.profile) + ",\"summary\":" + json.quote(this.summary) + ",\"messages\":[")
    if len(this.messages) > 0 then
      for i = 0 to len(this.messages) - 1
        if i > 0 then output.appendString(",") end if
        message = this.messages[i]
        output.appendString("{\"role\":" + json.quote(message.role) + ",\"content\":" + json.quote(message.content) + ",\"mediaPaths\":")
        output.appendString(_encodePaths(message.mediaPaths))
        if message.role == "user" and message.displayContent != message.content then
          output.appendString(",\"displayContent\":" + json.quote(message.displayContent))
        end if
        if len(message.filePaths) > 0 then output.appendString(",\"filePaths\":" + _encodePaths(message.filePaths)) end if
        if message.remoteCalls != "" then output.appendString(",\"remoteCalls\":" + json.quote(message.remoteCalls)) end if
        if message.remoteCallId != "" then output.appendString(",\"remoteCallId\":" + json.quote(message.remoteCallId)) end if
        output.appendString("}")
        if output.len() > 10000000 then return _bad("chat exceeds 10 MB") end if
      end for
    end if
    output.appendString("]}")
    if output.len() > 10000000 then return _bad("chat exceeds 10 MB") end if
    id = uuid.v4()
    temporary = path + ".minillm-" + id + ".tmp"
    file = files.createNew(temporary)
    content = bytes(output.toString())
    written = try(file.writeAt(0, content, 0, len(content)))
    if typeof(written) != "error" then written = try(file.flush()) end if
    closed = try(file.close())
    if typeof(written) == "error" or typeof(closed) == "error" then
      fs.delete(temporary)
      if typeof(written) == "error" then return written end if
      return closed
    end if
    moved = try(files.atomicMove(temporary, path, true))
    if typeof(moved) == "error" then fs.delete(temporary) end if
    return moved
  end function
end struct

function _encodePaths(paths)
  output = sb.StringBuilder.new()
  output.appendString("[")
  if len(paths) > 0 then
    for i = 0 to len(paths) - 1
      if i > 0 then output.appendString(",") end if
      output.appendString(json.quote(paths[i]))
    end for
  end if
  output.appendString("]")
  return output.toString()
end function

function readHistory(path)
  if typeof(path) != "string" or len(path) == 0 then return _bad("invalid chat path") end if
  source = try(files.readAllText(path, 10000000))
  if typeof(source) == "error" then return source end if
  root = try(json.parse(source))
  if typeof(root) == "error" or root.kind != "object" then return _bad("invalid chat file") end if
  version = json.get(root, "version")
  modelPath = json.get(root, "modelPath")
  profile = json.get(root, "profile")
  summary = json.get(root, "summary")
  entries = json.get(root, "messages")
  if version is void or version.kind != "number" or version.numberValue != 1 or modelPath is void or modelPath.kind != "string" or profile is void or profile.kind != "string" or summary is void or summary.kind != "string" or len(summary.stringValue) > 16000 or entries is void or entries.kind != "array" then return _bad("chat file has incompatible schema or model") end if
  restored = list.List.withCapacity(len(entries.arrayItems))
  if len(entries.arrayItems) > 0 then
    for i = 0 to len(entries.arrayItems) - 1
      item = entries.arrayItems[i]
      if item.kind != "object" then return _bad("invalid saved message") end if
      role = json.get(item, "role")
      content = json.get(item, "content")
      media = json.get(item, "mediaPaths")
      if role is void or content is void or media is void or role.kind != "string" or content.kind != "string" or media.kind != "array" then return _bad("invalid saved message") end if
      if role.stringValue != "user" and role.stringValue != "assistant" and role.stringValue != "tool" then return _bad("invalid saved role") end if
      if profile.stringValue != "remote" and not _safeContent(content.stringValue) then return _bad("unsafe saved message") end if
      mediaPaths = []
      if len(media.arrayItems) > 0 then
        for j = 0 to len(media.arrayItems) - 1
          if media.arrayItems[j].kind != "string" then return _bad("invalid saved media path") end if
          mediaPaths = mediaPaths + [media.arrayItems[j].stringValue]
        end for
      end if
      display = json.get(item, "displayContent")
      visible = content.stringValue
      if display is not void then
        if display.kind != "string" then return _bad("invalid saved display content") end if
        visible = display.stringValue
      end if
      fileItems = json.get(item, "filePaths")
      filePaths = []
      if fileItems is not void then
        if fileItems.kind != "array" or len(fileItems.arrayItems) > 8 then return _bad("invalid saved file paths") end if
        if len(fileItems.arrayItems) > 0 then
          for j = 0 to len(fileItems.arrayItems) - 1
            if fileItems.arrayItems[j].kind != "string" then return _bad("invalid saved file path") end if
            filePaths = filePaths + [fileItems.arrayItems[j].stringValue]
          end for
        end if
      end if
      message = Message(role.stringValue, content.stringValue, mediaPaths, visible, filePaths)
      calls = json.get(item, "remoteCalls")
      callId = json.get(item, "remoteCallId")
      if calls is not void then
        if role.stringValue != "assistant" or calls.kind != "string" then return _bad("invalid saved tool calls") end if
        message.remoteCalls = calls.stringValue
      end if
      if callId is not void then
        if role.stringValue != "tool" or callId.kind != "string" then return _bad("invalid saved tool result") end if
        message.remoteCallId = callId.stringValue
      end if
      restored.add(message)
    end for
  end if
  return SavedHistory(modelPath.stringValue, profile.stringValue, summary.stringValue, restored.toArray())
end function

struct ChatCheckpoint
  messages
  count
  summary
  pendingCalls
  pendingIndex
end struct

struct Chat
  model
  session
  settings
  profile
  messages
  tools
  pendingCalls
  pendingIndex
  streaming
  streamVisible
  streamAnswer
  streamCheckpoint
  summary
  closed

  static function open(settings, progress = void)
    if settings is not cfg.Settings then return _bad("expected LLM Settings") end if
    checked = try(settings.validate())
    if typeof(checked) == "error" then return checked end if
    if settings.remoteEndpoint != "" then
#if TARGET_OS == "windows"
      target = try(remote.endpoint(settings.remoteEndpoint))
      if typeof(target) == "error" then return target end if
      session = remote.RemoteSession.create()
      configured = session.configure(settings.timeoutMs, settings.stopSequences)
      return Chat(remote.RemoteModel("Remote"), session, settings, "remote", list.List.new(), list.List.new(), [], 0, false, 0, void, void, "", false)
#else
      return _bad("remote inference is available on Windows")
#endif
    end if
    model = try(llm.Model.open(settings.modelPath, settings.requireGpu, settings.gpuLayers, settings.backend, progress, settings.device, settings.projectorPath))
    if typeof(model) == "error" then return model end if
    profile = settings.chatProfile
    if profile == "auto" then
      template = try(model.chatTemplate())
      if typeof(template) == "error" then model.close() return template end if
      if model.handle.loader.architecture == "gpt-oss" then profile = "harmony"
      else if model.handle.loader.architecture == "mistral3" then profile = "mistral"
      else if model.handle.loader.architecture == "qwen3" and str.contains(template, "enable_thinking") then profile = "qwen3"
      else if str.contains(template, "<asr_text>") then profile = "qwen3asr"
      else if str.contains(template, "<|start_header_id|>") then profile = "llama3"
      else if str.contains(template, "<|header_start|>") then profile = "llama4"
      else if str.contains(template, "<function=") then profile = "qwen35"
      else if str.contains(template, "<tool_call>") then profile = "qwen25"
      else if str.contains(template, "<|im_start|>") then profile = "chatml"
      else model.close() return _bad("unknown chat template; set chatProfile explicitly")
      end if
    end if
    if not supportsReasoning(profile, settings.reasoningMode) then model.close() return _bad("reasoning mode is incompatible with " + profile) end if
    if progress is not void then progress.session(0, 1) end if
    session = try(model.newSessionWithOptions(settings.contextTokens, settings.batchTokens, settings.threads))
    if typeof(session) == "error" then
      model.close()
      return session
    end if
    configured = try(session.configure(settings.timeoutMs, settings.stopSequences))
    if typeof(configured) == "error" then session.close() model.close() return configured end if
    if progress is not void then progress.session(1, 1) end if
    return Chat(model, session, settings, profile, list.List.new(), list.List.new(), [], 0, false, 0, void, void, "", false)
  end function

  function selectDevice(backend, device)
    return this.selectDeviceWithProgress(backend, device, void)
  end function

  function selectDeviceWithProgress(backend, device, progress)
    if this.closed or this.streaming or this.pendingIndex < len(this.pendingCalls) then return _bad("Finish the current chat turn before switching devices") end if
    if this.profile == "remote" then return _bad("Remote inference is controlled by its server") end if
    if this.settings.backend == backend and this.settings.device == device then return this.model.execution() end if
    settings = cfg.Settings.fromJson(this.settings.toJson())
    settings.backend = backend
    settings.device = device
    settings.requireGpu = false
    if settings.gpuLayers == 0 then settings.gpuLayers = -1 end if
    replacement = try(Chat.open(settings, progress))
    if typeof(replacement) == "error" then return replacement end if
    this.session.close()
    this.model.close()
    this.session = replacement.session
    this.model = replacement.model
    this.settings = settings
    return this.model.execution()
  end function

  function addTool(tool)
    if this.closed then return _bad("chat is closed") end if
    if this.profile == "qwen3asr" then return _bad("this profile does not support local tools") end if
    if tool is not Tool then return _bad("expected Tool") end if
    if this.tools.len() > 0 then
      for i = 0 to this.tools.len() - 1
        if this.tools.get(i).name == tool.name then return _bad("duplicate tool name") end if
      end for
    end if
    this.tools.add(tool)
    return true
  end function

  function reset()
    if this.closed then return _bad("chat is closed") end if
    if this.streaming then this.session.cancel() this.streaming = false end if
    this.messages.clear()
    this.pendingCalls = []
    this.pendingIndex = 0
    this.streamAnswer = void
    this.streamCheckpoint = void
    this.summary = ""
    return true
  end function

  function checkpoint()
    return ChatCheckpoint(this.messages, this.messages.len(), this.summary, this.pendingCalls, this.pendingIndex)
  end function

  function rollback(checkpoint)
    this.messages = checkpoint.messages
    while this.messages.len() > checkpoint.count
      this.messages.pop()
    end while
    this.summary = checkpoint.summary
    this.pendingCalls = checkpoint.pendingCalls
    this.pendingIndex = checkpoint.pendingIndex
  end function

  function send(text)
    return this.sendMedia(text, [])
  end function

  function sendMedia(text, paths)
    if this.closed then return _bad("chat is closed") end if
    if this.streaming then return _bad("finish or cancel the current stream") end if
    if not _safeContent(text) then return _bad("invalid user message or ChatML delimiter") end if
    if typeof(paths) == "string" then paths = [paths] end if
    if typeof(paths) != "array" then return _bad("media paths must be an array or string") end if
    if len(paths) > 0 and len(this.settings.projectorPath) == 0 then return _bad("media requires projectorPath") end if
    if str.contains(text, "<__media__>") then return _bad("media marker is reserved") end if
    if len(paths) > 0 then
      for i = 0 to len(paths) - 1
        if typeof(paths[i]) != "string" or len(paths[i]) == 0 then return _bad("invalid media path") end if
      end for
    end if
    if this.pendingIndex < len(this.pendingCalls) then return _bad("complete pending tool calls before the next user message") end if
    before = this.checkpoint()
    this.messages.add(Message("user", text, paths, text, []))
    answer = try(this.continueChat())
    if typeof(answer) == "error" then this.rollback(before) end if
    return answer
  end function

  function continueChat()
    if this.closed then return _bad("chat is closed") end if
    if this.streaming then return _bad("finish or cancel the current stream") end if
    if this.pendingIndex < len(this.pendingCalls) then return _bad("complete pending tool calls before continuing") end if
    if this.profile == "remote" then
      started = try(this.beginContinueStream())
      if typeof(started) == "error" then return started end if
      while true
        piece = try(this.nextPiece())
        if typeof(piece) == "error" then return piece end if
        if piece is void then return this.streamResponse() end if
      end while
    end if
    before = this.checkpoint()
    raw = ""
    while true
      loaded = try(this.prepareMedia())
      if typeof(loaded) == "error" then this.rollback(before) return loaded end if
      prompt = try(this.formatPrompt())
      if typeof(prompt) == "error" then this.rollback(before) return prompt end if
      raw = try(this.session.generateWithOptions(prompt, this.settings.maxTokens, this.settings.temperature, this.settings.topK, this.settings.topP, this.settings.seed, this.settings.repeatPenalty))
      if typeof(raw) != "error" then break end if
      if this.settings.contextOverflow == "error" or not str.contains(raw.message, "exceed the session context") or not this.trimOldestTurn() then this.rollback(before) return raw end if
    end while
    calls = try(_calls(raw, this.profile))
    if typeof(calls) == "error" then this.rollback(before) return calls end if
    this.rememberAssistant(raw, calls)
    this.pendingCalls = calls
    this.pendingIndex = 0
    return Response(_visible(raw, this.profile, this.settings.reasoningMode), calls, raw, this.session.stats())
  end function

  function trimOldestTurn()
    if this.messages.len() < 2 then return false end if
    nextUser = -1
    for i = 1 to this.messages.len() - 1
      if this.messages.get(i).role == "user" then nextUser = i break end if
    end for
    if nextUser < 0 then return false end if
    if this.settings.contextOverflow == "summarize" then
      old = ""
      for i = 0 to nextUser - 1
        message = this.messages.get(i)
        old = old + message.role + ": " + message.content + "\n"
      end for
      summaryPrompt = "Summarize durable facts and decisions from this conversation compactly. Do not invent facts.\nPrevious summary:\n" + this.summary + "\nConversation:\n" + old + "\nSummary:"
      // The summary prompt has no attachment markers. prepareMedia reloads the
      // retained turn's attachments before the next generation attempt.
      this.session.clearMedia()
      brief = try(this.session.generateWithOptions(summaryPrompt, 128, 0.0, 40, 0.95, 0, 1.0))
      if typeof(brief) == "error" then return false end if
      this.summary = str.trim(brief)
      summaryLimit = this.settings.maxSummaryChars
      if summaryLimit > this.settings.contextTokens then summaryLimit = this.settings.contextTokens end if
      if len(this.summary) > summaryLimit then this.summary = str.substr(this.summary, 0, summaryLimit) end if
    end if
    // Keep the original list available to checkpoints until the turn commits.
    retained = list.List.withCapacity(this.messages.len() - nextUser)
    for i = nextUser to this.messages.len() - 1
      retained.add(this.messages.get(i))
    end for
    this.messages = retained
    return true
  end function

  /// Start token streaming for a user message; call nextPiece() until void.
  function beginStream(text)
    return this.beginMediaStream(text, [])
  end function

  function beginMediaStream(text, paths)
    return this.beginMediaStreamWithAttachments(text, paths, text, [])
  end function

  function beginMediaStreamWithAttachments(text, paths, displayContent, filePaths)
    if this.closed or this.streaming then return _bad("chat is closed or already streaming") end if
    if not _safeContent(text) then return _bad("invalid user message") end if
    if typeof(paths) == "string" then paths = [paths] end if
    if typeof(paths) != "array" then return _bad("media paths must be an array or string") end if
    if len(paths) > 0 and len(this.settings.projectorPath) == 0 then return _bad("media requires projectorPath") end if
    if str.contains(text, "<__media__>") then return _bad("media marker is reserved") end if
    if len(paths) > 0 then
      for i = 0 to len(paths) - 1
        if typeof(paths[i]) != "string" or len(paths[i]) == 0 then return _bad("invalid media path") end if
      end for
    end if
    if displayContent is void then displayContent = text end if
    if typeof(displayContent) != "string" or typeof(filePaths) != "array" or len(filePaths) > 8 then return _bad("invalid display content or file paths") end if
    if len(filePaths) > 0 then
      for i = 0 to len(filePaths) - 1
        if typeof(filePaths[i]) != "string" or len(filePaths[i]) == 0 then return _bad("invalid file path") end if
      end for
    end if
    if this.pendingIndex < len(this.pendingCalls) then return _bad("complete pending tool calls first") end if
    before = this.checkpoint()
    this.messages.add(Message("user", text, paths, displayContent, filePaths))
    this.streamAnswer = void
    started = try(this.beginContinueStream())
    if typeof(started) == "error" then this.rollback(before)
    else this.streamCheckpoint = before end if
    return started
  end function

  /// Stream the assistant after all pending tool results were submitted.
  function beginContinueStream()
    if this.closed or this.streaming then return _bad("chat is closed or already streaming") end if
    if this.pendingIndex < len(this.pendingCalls) then return _bad("complete pending tool calls first") end if
    this.streamAnswer = void
    this.streamVisible = 0
    before = this.checkpoint()
    if this.profile == "remote" then
      schemas = []
      for each tool in this.tools.toArray()
        schema = try(json.parse(_toolSchema(tool)))
        if typeof(schema) == "error" then return schema end if
        schemas = schemas + [schema]
      end for
      started = try(this.session.begin(this.settings, this.messages.toArray(), this.summary, schemas))
      if typeof(started) == "error" then this.rollback(before) return started end if
      this.streaming = true
      this.streamCheckpoint = before
      return true
    end if
    while true
      loaded = try(this.prepareMedia())
      if typeof(loaded) == "error" then this.rollback(before) return loaded end if
      prompt = try(this.formatPrompt())
      if typeof(prompt) == "error" then this.rollback(before) return prompt end if
      started = try(this.session.beginWithOptions(prompt, this.settings.maxTokens, this.settings.temperature, this.settings.topK, this.settings.topP, this.settings.seed, this.settings.repeatPenalty))
      if typeof(started) != "error" then break end if
      if this.settings.contextOverflow == "error" or not str.contains(started.message, "exceed the session context") or not this.trimOldestTurn() then this.rollback(before) return started end if
    end while
    this.streaming = true
    this.streamCheckpoint = before
    return true
  end function

  function nextPiece()
    if not this.streaming then return _bad("no active stream") end if
    while true
      piece = try(this.session.nextPiece())
      if typeof(piece) == "error" then
        this.cancelStream()
        return piece
      end if
      if this.profile == "harmony" then
        raw = try(this.session.resultText())
        if typeof(raw) == "error" then this.cancelStream() return raw end if
        bounds = _harmonyVisible(raw, piece is void)
        if bounds[1] > bounds[0] then
          start = math.max(this.streamVisible, bounds[0])
          if bounds[1] > start then
            this.streamVisible = bounds[1]
            return str.substr(raw, start, bounds[1] - start)
          end if
        end if
      else if piece is not void then return piece end if
      if piece is void then break end if
    end while
    stats = try(this.session.stats())
    if typeof(stats) == "error" then this.cancelStream() return stats end if
    if stats.finishReason == "timeout" or stats.finishReason == "cancel" then
      this.cancelStream()
      if stats.finishReason == "timeout" then return _bad("generation timed out") end if
      return _bad("generation cancelled")
    end if
    raw = try(this.session.resultText())
    if typeof(raw) == "error" then this.cancelStream() return raw end if
    calls = []
    if this.profile == "remote" then
      remoteCalls = try(this.session.completedCalls())
      if typeof(remoteCalls) == "error" then this.cancelStream() return remoteCalls end if
      for each item in remoteCalls
        if not _identifier(item.name) then this.cancelStream() return _bad("invalid remote tool name") end if
        arguments = try(json.parse(item.arguments))
        if typeof(arguments) == "error" or arguments.kind != "object" then this.cancelStream() return _bad("remote tool arguments must be a JSON object") end if
        call = try(_jsonCall(item.name, arguments))
        if typeof(call) == "error" then this.cancelStream() return call end if
        call.remoteId = item.id
        calls = calls + [call]
      end for
    else
      calls = try(_calls(raw, this.profile))
      if typeof(calls) == "error" then this.cancelStream() return calls end if
    end if
    this.streaming = false
    this.streamCheckpoint = void
    this.rememberAssistant(raw, calls)
    this.pendingCalls = calls
    this.pendingIndex = 0
    this.streamAnswer = Response(_visible(raw, this.profile, this.settings.reasoningMode), calls, raw, stats)
    return
  end function

  function streamResponse()
    if this.streaming or this.streamAnswer is void then return _bad("stream has no completed response") end if
    return this.streamAnswer
  end function

  function cancelStream()
    if not this.streaming then return false end if
    this.session.cancel()
    this.streaming = false
    this.rollback(this.streamCheckpoint)
    this.streamCheckpoint = void
    this.streamAnswer = void
    return true
  end function

  /// Complete the next pending tool call. Results are submitted in call order.
  function addToolResult(call, result)
    if this.closed then return _bad("chat is closed") end if
    if call is not ToolCall or not _safeToolResult(result) then return _bad("invalid tool call or text result") end if
    if len(result) > this.settings.maxToolResultChars then return _bad("tool result exceeds maxToolResultChars") end if
    if this.pendingIndex >= len(this.pendingCalls) then return _bad("no pending tool call") end if
    expected = this.pendingCalls[this.pendingIndex]
    if expected.name != call.name or expected.remoteId != call.remoteId then return _bad("tool result is out of order") end if
    this.messages.add(Message("tool", result, [], result, [], "", expected.remoteId))
    this.pendingIndex = this.pendingIndex + 1
    return true
  end function

  function prepareMedia()
    if this.profile != "remote" then configured = this.session.setRepetitionStop(this.settings.stopOnRepetition) end if
    cleared = try(this.session.clearMedia())
    if typeof(cleared) == "error" then return cleared end if
    if this.messages.len() > 0 then
      for i = 0 to this.messages.len() - 1
        message = this.messages.get(i)
        if len(message.mediaPaths) > 0 then
          for j = 0 to len(message.mediaPaths) - 1
            added = try(this.session.addMedia(message.mediaPaths[j]))
            if typeof(added) == "error" then return added end if
          end for
        end if
      end for
    end if
    return true
  end function

  function assistantHistory(raw)
    if this.profile == "qwen35" or this.profile == "qwen3" then
      if _qwenThinking(this.profile, this.settings.reasoningMode) then return QWEN_THINK_PREFIX + raw end if
      return QWEN_NONTHINK_PREFIX + raw
    end if
    return raw
  end function

  function rememberAssistant(raw, calls)
    if this.profile == "remote" and len(calls) > 0 then
      this.messages.add(Message("assistant", raw, [], raw, [], this.session.callHistory()))
    else if this.profile == "harmony" then
      visible = _visible(raw, this.profile)
      content = visible
      if len(calls) > 0 then content = raw end if
      this.messages.add(Message("assistant", content, [], visible, []))
    else if this.profile == "mistral" or this.profile == "qwen3" then
      this.messages.add(Message("assistant", this.assistantHistory(raw), [], _visible(raw, this.profile, this.settings.reasoningMode), []))
    else
      this.messages.add(Message("assistant", this.assistantHistory(raw), [], raw, []))
    end if
  end function

  function formatPrompt()
    return this._formatPrompt(this.messages.toArray(), this.settings.systemPrompt, this.tools.toArray(), this.summary)
  end function

  /// Format API messages independently of the desktop chat's history and tools.
  function formatTextPrompt(messages, system)
    if this.profile == "qwen35" or this.profile == "qwen3" then
      for each message in messages
        if message.role == "assistant" then message.content = QWEN_NONTHINK_PREFIX + message.content end if
      end for
    end if
    return this._formatPrompt(messages, system, [], "")
  end function

  function _formatPrompt(messages, system, allTools, summary)
    if this.closed then return _bad("chat is closed") end if
    if this.profile != "harmony" and this.profile != "mistral" then
      system = _toolSystem(allTools, system, this.profile)
    end if
    if len(summary) > 0 then system = system + "\n\nConversation summary:\n" + summary end if
    if this.profile == "harmony" then return _harmonyPrompt(system, this.settings.reasoningMode, messages, allTools) end if
    if this.profile == "mistral" then return _mistralPrompt(system, messages, allTools) end if
    if not _safeContent(system) then return _bad("system prompt contains ChatML delimiter") end if
    output = sb.StringBuilder.new()
    header = "<|im_start|>"
    separator = "\n"
    ending = "<|im_end|>\n"
    if this.profile == "llama3" then
      header = "<|start_header_id|>"
      separator = "<|end_header_id|>\n\n"
      ending = "<|eot_id|>"
    else if this.profile == "llama4" then
      header = "<|header_start|>"
      separator = "<|header_end|>\n\n"
      ending = "<|eot|>"
    end if
    if len(system) > 0 or this.profile == "qwen35" then
      output.appendString(header + "system" + separator)
      output.appendString(system)
      output.appendString(ending)
    end if
    toolOpen = false
    for each message in messages
      if message.remoteCallId != "" or (message.remoteCalls != "" and message.content == "") then continue end if
      if message.role == "tool" then
        if this.profile == "qwen35" or this.profile == "qwen25" or this.profile == "qwen3" then
          if not toolOpen then output.appendString("<|im_start|>user") toolOpen = true end if
          output.appendString("\n<tool_response>\n")
          output.appendString(message.content)
          output.appendString("\n</tool_response>")
        else
          role = "tool"
          if this.profile == "llama4" then role = "ipython" end if
          output.appendString(header + role + separator + message.content + ending)
        end if
      else
        if toolOpen then output.appendString("<|im_end|>\n") toolOpen = false end if
        output.appendString(header + message.role + separator)
        if message.role == "user" and len(message.mediaPaths) > 0 then
          for j = 0 to len(message.mediaPaths) - 1
            output.appendString("<__media__>\n")
          end for
        end if
        output.appendString(message.content)
        output.appendString(ending)
      end if
    end for
    if toolOpen then
      if this.profile == "qwen25" then output.appendString("\nUse the tool result above to answer the original request. Do not call a tool again for this request.") end if
      output.appendString("<|im_end|>\n")
    end if
    if this.profile == "qwen35" or this.profile == "qwen3" then
      if _qwenThinking(this.profile, this.settings.reasoningMode) then output.appendString("<|im_start|>assistant\n" + QWEN_THINK_PREFIX)
      else output.appendString("<|im_start|>assistant\n" + QWEN_NONTHINK_PREFIX) end if
    else output.appendString(header + "assistant" + separator) end if
    return output.toString()
  end function

  function close()
    if this.closed then return true end if
    if this.streaming then this.session.cancel() end if
    this.session.close()
    this.model.close()
    this.closed = true
    return true
  end function

  function save(path)
    if this.closed or this.streaming or this.pendingIndex < len(this.pendingCalls) then return _bad("save requires a completed conversation") end if
    history = SavedHistory(this.settings.modelPath, this.profile, this.summary, this.messages.toArray())
    return history.save(path)
  end function

  // Restore a saved chat into the currently loaded model, avoiding a second
  // GGUF allocation when the desktop UI switches between conversations.
  function restore(path)
    if this.closed or this.streaming or this.pendingIndex < len(this.pendingCalls) then return _bad("restore requires an idle conversation") end if
    history = try(readHistory(path))
    if typeof(history) == "error" then return history end if
    return this.applyHistory(history)
  end function

  static function load(settings, path)
    if settings is not cfg.Settings then return _bad("invalid settings or chat path") end if
    history = readHistory(path)
    if history.modelPath != settings.modelPath or len(history.summary) > settings.maxSummaryChars then return _bad("chat file has incompatible schema or model") end if
    conversation = Chat.open(settings)
    restored = try(conversation.applyHistory(history))
    if typeof(restored) == "error" then conversation.close() return restored end if
    return conversation
  end function

  function applyHistory(history)
    // Older builds stored conversations for some local GGUFs in the HTTP format.
    legacyLocal = history.profile == "remote" and this.profile != "remote" and this.settings.remoteEndpoint == ""
    if history.modelPath != this.settings.modelPath or (not legacyLocal and not _matchingHistoryProfile(this.profile, history.profile)) or len(history.summary) > this.settings.maxSummaryChars then return _bad("chat file has incompatible schema or model") end if
    if legacyLocal then
      if not _safeContent(history.summary) then return _bad("unsafe saved summary") end if
      for each message in history.messages
        if not _safeContent(message.content) then return _bad("unsafe saved message") end if
      end for
    end if
    this.reset()
    this.summary = history.summary
    this.messages.addAll(history.messages)
    return true
  end function
end struct

struct Agent
  chat
  streamPhase
  streamCheckpoint
  streamUsed
  streamRaw
  streamEmitted
  streamResponseValue
  streamCallIndex
  streamCall
  streamTool

  static function create(chat)
    if chat is not Chat then return _bad("expected Chat") end if
    return Agent(chat, "idle", void, 0, "", 0, void, 0, void, void)
  end function

  function run(userText)
    if this.streamPhase != "idle" then return _bad("agent stream is active") end if
    before = this.chat.checkpoint()
    response = try(this.chat.send(userText))
    if typeof(response) == "error" then return response end if
    return this.complete(response, before)
  end function

  function runMedia(userText, paths)
    if this.streamPhase != "idle" then return _bad("agent stream is active") end if
    before = this.chat.checkpoint()
    response = try(this.chat.sendMedia(userText, paths))
    if typeof(response) == "error" then return response end if
    return this.complete(response, before)
  end function

  function complete(response, before)
    used = 0
    while len(response.toolCalls) > 0
      if used + len(response.toolCalls) > this.chat.settings.maxToolCalls then
        this.chat.rollback(before)
        return _bad("tool-call limit reached")
      end if
      for i = 0 to len(response.toolCalls) - 1
        call = response.toolCalls[i]
        tool = this.findTool(call.name)
        if tool is void then
          this.chat.rollback(before)
          return _bad("model requested unregistered tool: " + call.name)
        end if
        checked = try(_checkArguments(call, tool, this.chat.settings.maxToolArgumentChars))
        if typeof(checked) == "error" then
          this.chat.rollback(before)
          return checked
        end if
        if tool.approval is not void then
          approved = try(tool.approval(call))
          if approved != true then
            this.chat.rollback(before)
            return _bad("tool call was not approved: " + call.name)
          end if
        end if
        result = try(tool.handler(call))
        if typeof(result) == "error" then
          this.chat.rollback(before)
          return result
        end if
        if not _safeToolResult(result) or len(result) > this.chat.settings.maxToolResultChars then
          this.chat.rollback(before)
          return _bad("tool result is unsafe or exceeds maxToolResultChars")
        end if
        added = try(this.chat.addToolResult(call, result))
        if typeof(added) == "error" then
          this.chat.rollback(before)
          return added
        end if
        used = used + 1
      end for
      response = try(this.chat.continueChat())
      if typeof(response) == "error" then
        this.chat.rollback(before)
        return response
      end if
    end while
    return response
  end function

  function findTool(name)
    if this.chat.tools.len() > 0 then
      for i = 0 to this.chat.tools.len() - 1
        tool = this.chat.tools.get(i)
        if tool.name == name then return tool end if
      end for
    end if
    return
  end function

  function beginStream(text)
    return this.beginMediaStream(text, [])
  end function

  function beginMediaStream(text, paths)
    return this.beginMediaStreamWithAttachments(text, paths, text, [])
  end function

  function beginMediaStreamWithAttachments(text, paths, displayContent, filePaths)
    if this.streamPhase != "idle" then return _bad("agent stream is active") end if
    before = this.chat.checkpoint()
    started = try(this.chat.beginMediaStreamWithAttachments(text, paths, displayContent, filePaths))
    if typeof(started) == "error" then return started end if
    this.streamCheckpoint = before
    this.streamUsed = 0
    this.streamRaw = ""
    this.streamEmitted = 0
    this.streamResponseValue = void
    this.streamCallIndex = 0
    this.streamPhase = "generating"
    return true
  end function

  function nextEvent()
    if this.streamPhase == "idle" then return _bad("no active agent stream") end if
    while true
      if this.streamPhase == "generating" then
        piece = try(this.chat.nextPiece())
        if typeof(piece) == "error" then return this.streamError(piece) end if
        if piece is not void then
          this.streamRaw = this.streamRaw + piece
          if _qwenThinking(this.chat.profile, this.chat.settings.reasoningMode) then
            thoughtEnd = str.indexOf(this.streamRaw, "</think>", 0)
            if thoughtEnd < 0 then continue end if
            if this.streamEmitted < thoughtEnd + 8 then this.streamEmitted = thoughtEnd + 8 end if
          end if
          safeEnd = len(this.streamRaw)
          if this.chat.profile != "remote" and this.chat.profile != "harmony" then safeEnd = _streamTextEnd(this.streamRaw, false, this.chat.profile) end if
          if safeEnd > this.streamEmitted then
            visible = str.substr(this.streamRaw, this.streamEmitted, safeEnd - this.streamEmitted)
            this.streamEmitted = safeEnd
            return AgentEvent("text", visible, void, void, void)
          end if
          continue
        end if
        response = try(this.chat.streamResponse())
        if typeof(response) == "error" then return this.streamError(response) end if
        this.streamResponseValue = response
        if _qwenThinking(this.chat.profile, this.chat.settings.reasoningMode) then
          thoughtEnd = str.indexOf(this.streamRaw, "</think>", 0)
          if thoughtEnd < 0 then this.streamEmitted = len(this.streamRaw)
          else if this.streamEmitted < thoughtEnd + 8 then this.streamEmitted = thoughtEnd + 8 end if
        end if
        safeEnd = len(this.streamRaw)
        if this.chat.profile != "remote" and this.chat.profile != "harmony" then safeEnd = _streamTextEnd(this.streamRaw, true, this.chat.profile) end if
        if safeEnd > this.streamEmitted then
          visible = str.substr(this.streamRaw, this.streamEmitted, safeEnd - this.streamEmitted)
          this.streamEmitted = safeEnd
          this.streamPhase = "after_text"
          return AgentEvent("text", visible, void, void, void)
        end if
        this.streamPhase = "after_text"
      end if
      if this.streamPhase == "after_text" then
        if len(this.streamResponseValue.toolCalls) == 0 then
          this.streamPhase = "idle"
          this.streamCheckpoint = void
          return AgentEvent("done", "", void, void, this.streamResponseValue)
        end if
        if this.streamUsed + len(this.streamResponseValue.toolCalls) > this.chat.settings.maxToolCalls then return this.streamError(_bad("tool-call limit reached")) end if
        this.streamCallIndex = 0
        this.streamPhase = "call"
      end if
      if this.streamPhase == "call" then
        if this.streamCallIndex >= len(this.streamResponseValue.toolCalls) then
          started = try(this.chat.beginContinueStream())
          if typeof(started) == "error" then return this.streamError(started) end if
          this.streamRaw = ""
          this.streamEmitted = 0
          this.streamPhase = "generating"
          continue
        end if
        this.streamCall = this.streamResponseValue.toolCalls[this.streamCallIndex]
        this.streamTool = this.findTool(this.streamCall.name)
        if this.streamTool is void then return this.streamError(_bad("model requested unregistered tool: " + this.streamCall.name)) end if
        checked = try(_checkArguments(this.streamCall, this.streamTool, this.chat.settings.maxToolArgumentChars))
        if typeof(checked) == "error" then return this.streamError(checked) end if
        this.streamPhase = "execute"
        return AgentEvent("tool_call", "", this.streamCall, void, this.streamResponseValue)
      end if
      if this.streamPhase == "execute" then
        if this.streamTool.approval is not void then
          approved = try(this.streamTool.approval(this.streamCall))
          if approved != true then return this.streamError(_bad("tool call was not approved: " + this.streamCall.name)) end if
        end if
        result = try(this.streamTool.handler(this.streamCall))
        if typeof(result) == "error" then return this.streamError(result) end if
        if not _safeToolResult(result) or len(result) > this.chat.settings.maxToolResultChars then return this.streamError(_bad("tool result is unsafe or exceeds maxToolResultChars")) end if
        added = try(this.chat.addToolResult(this.streamCall, result))
        if typeof(added) == "error" then return this.streamError(added) end if
        this.streamUsed = this.streamUsed + 1
        this.streamCallIndex = this.streamCallIndex + 1
        this.streamPhase = "call"
        return AgentEvent("tool_result", "", this.streamCall, result, void)
      end if
    end while
  end function

  function streamError(err)
    if this.chat.streaming then this.chat.cancelStream() end if
    // The checkpoint restores conversation state. Handlers may already have
    // committed external effects, such as a tool writing a file.
    this.chat.rollback(this.streamCheckpoint)
    this.streamCheckpoint = void
    this.streamPhase = "idle"
    return err
  end function

  function cancelStream()
    if this.streamPhase == "idle" then return false end if
    if this.chat.streaming then this.chat.cancelStream() end if
    this.chat.rollback(this.streamCheckpoint)
    this.streamCheckpoint = void
    this.streamPhase = "idle"
    return true
  end function
end struct

function _checkArguments(call, tool, maxChars)
  if len(call.arguments) > 0 then
  for i = 0 to len(call.arguments) - 1
    arg = call.arguments[i]
    if len(arg.value) > maxChars then return _bad("tool argument exceeds maxToolArgumentChars") end if
    found = false
    if len(tool.parameters) > 0 then
      for j = 0 to len(tool.parameters) - 1
        if tool.parameters[j].name == arg.name then
          found = true
          parameterType = _parameterType(tool.parameters[j])
          if parameterType == "number" or parameterType == "integer" then
            numeric = toNumber(arg.value)
            if typeof(numeric) != "int" and typeof(numeric) != "float" then return _bad("invalid numeric tool argument: " + arg.name) end if
            if parameterType == "integer" and typeof(numeric) != "int" then return _bad("tool argument must be integer: " + arg.name) end if
          end if
          if parameterType == "boolean" and arg.value != "true" and arg.value != "false" then return _bad("invalid boolean tool argument: " + arg.name) end if
          if parameterType == "object" or parameterType == "array" then
            parsed = try(json.parse(arg.value))
            if typeof(parsed) == "error" or parsed.kind != parameterType then return _bad("invalid JSON tool argument: " + arg.name) end if
          end if
        end if
      end for
    end if
    if not found then return _bad("unknown tool parameter: " + arg.name) end if
    if i + 1 < len(call.arguments) then
      for j = i + 1 to len(call.arguments) - 1
        if call.arguments[j].name == arg.name then return _bad("duplicate tool parameter: " + arg.name) end if
      end for
    end if
  end for
  end if
  if len(tool.parameters) > 0 then
    for i = 0 to len(tool.parameters) - 1
      if tool.parameters[i].required and call.get(tool.parameters[i].name) is void then return _bad("missing tool parameter: " + tool.parameters[i].name) end if
    end for
  end if
  return true
end function
