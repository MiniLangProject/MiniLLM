// SPDX-License-Identifier: Apache-2.0
// OpenAI-compatible text chat over HTTP/1.1.
package std.llm_server

import std.llm_chat as chat
import std.llm_json as json
import std.ds.list as list
import std.net as net
import std.path as paths
import std.process as process
import std.string as strings
import std.string_builder as sb
import std.time as clock

#if TARGET_OS == "linux"
extern function ignoreSignal(number as i32, handler as ptr) from "libc.so.6" symbol "signal" returns ptr
#else
extern function WSAPoll(descriptors as bytes, count as u32, timeoutMs as i32) from "ws2_32.dll" returns i32
#endif

const HEADER_LIMIT = 16384
const BODY_LIMIT = 1048576
const IO_TIMEOUT = 5000
const MODELS_PATH = "/v1/models"
const CHAT_PATH = "/v1/chat/completions"
const MODEL_ID_CHARS = "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_."

struct ModelConfig
  id
  settings
  name
end struct

struct LoadedModel
  config
  conversation
end struct

struct Listener
  socket
  client

  function close()
    if this.client is not void then net.close(this.client) this.client = void end if
    if this.socket is not void then net.close(this.socket) this.socket = void end if
  end function
end struct

struct Request
  method
  target
  authorization
  contentType
  size
  expectContinue
  buffer
  bodyOffset
  available
  started
end struct

struct Completion
  id
  created
  model
  stream
  includeUsage
  messages
  instructions
  limit
  temperature
  topP
  seed
  stops
end struct

function _bad(message)
  return error(400, message)
end function

function _reason(status)
  if status == 400 then return "Bad Request" end if
  if status == 401 then return "Unauthorized" end if
  if status == 404 then return "Not Found" end if
  if status == 405 then return "Method Not Allowed" end if
  if status == 411 then return "Length Required" end if
  if status == 413 then return "Content Too Large" end if
  if status == 415 then return "Unsupported Media Type" end if
  if status == 417 then return "Expectation Failed" end if
  if status == 431 then return "Request Header Fields Too Large" end if
  if status == 503 then return "Service Unavailable" end if
  if status == 504 then return "Gateway Timeout" end if
  return "Internal Server Error"
end function

function _headers(client, status, reason, contentType, extra)
  return net.tcpSendAll(client, "HTTP/1.1 " + str(status) + " " + reason + "\r\nConnection: close\r\nContent-Type: " + contentType + "\r\n" + extra + "\r\n")
end function

function _sendJson(client, status, value, extra = "")
  body = bytes(json.stringify(value))
  reason = "OK"
  if status != 200 then reason = _reason(status) end if
  sent = try(_headers(client, status, reason, "application/json; charset=utf-8", extra + "Content-Length: " + str(len(body)) + "\r\n"))
  if typeof(sent) == "error" then return sent end if
  return net.tcpSendAll(client, body)
end function

function _errorBody(status, message, code)
  kind = "invalid_request_error"
  if status == 401 then kind = "authentication_error" end if
  if status >= 500 then kind = "server_error" end if
  return json.object(["error"], [json.object(["message", "type", "param", "code"], [json.string(message), json.string(kind), json.null(), json.string(code)])])
end function

function sendError(client, status, message, code = "invalid_request", extra = "")
  return _sendJson(client, status, _errorBody(status, message, code), extra)
end function

function _read(client, buffer, offset, count, started)
  remaining = IO_TIMEOUT - (clock.ticks() - started)
  if remaining <= 0 or threadStopRequested() then return _bad("Request timed out") end if
  configured = try(net.setReceiveTimeout(client, remaining))
  if typeof(configured) == "error" then return _bad("Cannot receive request") end if
  got = try(net.tcpRecvInto(client, buffer, offset, count))
  if typeof(got) == "error" then return _bad("Incomplete HTTP request") end if
  return got
end function

function _request(client)
  buffer = bytes(HEADER_LIMIT)
  started = clock.ticks()
  used = 0
  endAt = -1
  scanned = 0
  while endAt < 0 and used < HEADER_LIMIT
    got = try(_read(client, buffer, used, HEADER_LIMIT - used, started))
    if typeof(got) == "error" then return got end if
    if got == 0 then
      if used == 0 then return end if
      return _bad("Incomplete HTTP headers")
    end if
    used += got
    while scanned + 3 < used
      if buffer[scanned] == 13 and buffer[scanned + 1] == 10 and buffer[scanned + 2] == 13 and buffer[scanned + 3] == 10 then
        endAt = scanned
        break
      end if
      scanned += 1
    end while
  end while
  if endAt < 0 then return error(431, "HTTP headers exceed 16 KiB") end if
  header = decode(slice(buffer, 0, endAt))
  if header is void then return _bad("Invalid HTTP headers") end if
  for i = 0 to endAt - 1
    value = buffer[i]
    if (value < 32 and value != 9 and value != 10 and value != 13) or value == 127 then return _bad("Invalid HTTP header character") end if
  end for
  lines = strings.split(header, "\r\n")
  first = strings.split(lines[0], " ")
  if len(first) != 3 or (first[2] != "HTTP/1.1" and first[2] != "HTTP/1.0") then return _bad("Invalid HTTP request line") end if
  request = Request(first[0], first[1], void, "", -1, false, buffer, endAt + 4, used, started)
  for i = 1 to len(lines) - 1
    line = lines[i]
    colon = strings.indexOf(line, ":", 0)
    if colon < 1 or strings.contains(line, "\r") or strings.contains(line, "\n") then return _bad("Invalid HTTP header") end if
    name = strings.substr(line, 0, colon)
    if strings.contains(name, " ") or strings.contains(name, "\t") then return _bad("Invalid HTTP header name") end if
    name = strings.toLowerAscii(name)
    value = strings.trim(strings.substr(line, colon + 1, len(line) - colon - 1))
    if name == "content-length" then
      if request.size >= 0 or value == "" then return _bad("Invalid Content-Length") end if
      size = 0
      for j = 0 to len(value) - 1
        digit = strings.indexOf("0123456789", value[j], 0)
        if digit < 0 then return _bad("Invalid Content-Length") end if
        size = size * 10 + digit
        if size > BODY_LIMIT then return error(413, "Request body exceeds 1 MiB") end if
      end for
      request.size = size
    else if name == "transfer-encoding" then return _bad("Send the request body with Content-Length")
    else if name == "content-type" then request.contentType = strings.toLowerAscii(strings.trim(strings.split(value, ";")[0]))
    else if name == "authorization" then
      if request.authorization is not void then return _bad("Duplicate Authorization header") end if
      request.authorization = value
    else if name == "expect" then
      if strings.toLowerAscii(value) != "100-continue" then return error(417, "Unsupported Expect header") end if
      request.expectContinue = true
    end if
  end for
  return request
end function

function _body(client, request)
  data = bytes(request.size)
  copied = request.available - request.bodyOffset
  if copied > request.size then copied = request.size end if
  for i = 0 to copied - 1
    data[i] = request.buffer[request.bodyOffset + i]
  end for
  while copied < request.size
    got = try(_read(client, data, copied, request.size - copied, request.started))
    if typeof(got) == "error" then return got end if
    if got == 0 then return _bad("Incomplete HTTP body") end if
    copied += got
  end while
  content = decode(data)
  if content is void then return _bad("Request body must be UTF-8") end if
  return content
end function

function _content(value)
  text = json.asString(value, void)
  if text is not void then return text end if
  if value is void or value.kind != "array" then return _bad("Message content must be text") end if
  output = sb.StringBuilder.new()
  for each part in value.arrayItems
    text = json.asString(json.get(part, "text"), void)
    if json.asString(json.get(part, "type"), "") != "text" or text is void then return _bad("Only text content parts are supported") end if
    output.appendString(text)
  end for
  return output.toString()
end function

function _option(body, key)
  value = json.get(body, key)
  if value is not void and value.kind != "null" then return value end if
  return
end function

function _stops(value, fallback)
  if value is void then return fallback end if
  if value.kind == "string" then value = json.array([value]) end if
  if value.kind != "array" or len(value.arrayItems) > 4 then return _bad("stop must be text or an array of up to four strings") end if
  stops = []
  for each item in value.arrayItems
    text = json.asString(item, "")
    if text == "" or len(text) > 128 then return _bad("Invalid stop sequence") end if
    stops = stops + [text]
  end for
  return stops
end function

function _completion(body, id, settings)
  messages = json.get(body, "messages")
  if messages is void or messages.kind != "array" or len(messages.arrayItems) == 0 then return _bad("messages must be a non-empty array") end if
  history = list.List.new()
  instructions = list.List.new()
  lastRole = ""
  for each message in messages.arrayItems
    role = json.asString(json.get(message, "role"), "")
    if role != "system" and role != "developer" and role != "user" and role != "assistant" then return _bad("Unsupported message role") end if
    if _option(message, "tool_calls") is not void or _option(message, "function_call") is not void then return _bad("Tool messages are unsupported") end if
    content = try(_content(json.get(message, "content")))
    if typeof(content) == "error" then return content end if
    if not chat._safeContent(content) or strings.contains(content, "<__media__>") then return _bad("Message contains a reserved model delimiter") end if
    if role == "system" or role == "developer" then
      if history.len() > 0 then return _bad("Place system and developer messages before the conversation") end if
      instructions.add(content)
    else
      history.add(chat.Message(role, content, [], content, []))
    end if
    lastRole = role
  end for
  if lastRole != "user" then return _bad("The final message must have the user role") end if
  system = settings.systemPrompt
  if instructions.len() > 0 then system = strings.join(instructions.toArray(), "\n\n") end if
  if len(system) > 16000 then return _bad("System and developer messages exceed the size limit") end if
  stream = json.asBool(_option(body, "stream"), void)
  if stream is void and _option(body, "stream") is not void then return _bad("stream must be boolean") end if
  streamOptions = _option(body, "stream_options")
  include = _option(streamOptions, "include_usage")
  if streamOptions is not void and (stream != true or streamOptions.kind != "object" or (include is not void and include.kind != "bool")) then return _bad("stream_options requires streaming and a boolean include_usage") end if
  limitOption = _option(body, "max_completion_tokens")
  if limitOption is void then limitOption = _option(body, "max_tokens") end if
  limit = json.asNumber(limitOption, -1)
  if limitOption is void then limit = settings.maxTokens
  else if typeof(limit) != "int" or limit < 1 or limit > 8192 then return _bad("max_completion_tokens or max_tokens must be an integer in 1..8192") end if
  temperature = settings.temperature
  if _option(body, "temperature") is not void then
    temperature = json.asNumber(_option(body, "temperature"), -1)
    if temperature < 0 or temperature > 2 then return _bad("temperature must be in 0..2") end if
  end if
  topP = settings.topP
  if _option(body, "top_p") is not void then
    topP = json.asNumber(_option(body, "top_p"), 0)
    if topP <= 0 or topP > 1 then return _bad("top_p must be above 0 and at most 1") end if
  end if
  seed = settings.seed
  if _option(body, "seed") is not void then
    seed = json.asNumber(_option(body, "seed"), -1)
    if typeof(seed) != "int" or seed < 0 or seed > 4294967295 then return _bad("seed must be an unsigned 32-bit integer") end if
  end if
  stops = try(_stops(_option(body, "stop"), settings.stopSequences))
  if typeof(stops) == "error" then return stops end if
  created = clock.datetime.nowUnixMillisUtc() div 1000
  return Completion("chatcmpl-" + id, created, json.asString(json.get(body, "model"), ""), stream == true, json.asBool(include, false), history.toArray(), system, limit, temperature, topP, seed, stops)
end function

function _visibleBounds(raw, flush, profile, mode)
  if profile == "harmony" then return chat._harmonyVisible(raw, flush) end if
  start = 0
  if chat._qwenThinking(profile, mode) then
    finish = strings.indexOf(raw, "</think>", 0)
    if finish < 0 then return [0, 0] end if
    start = finish + 8
  else
    first = 0
    while first < len(raw) and strings.contains(" \t\r\n", raw[first])
      first += 1
    end while
    opening = strings.substr(raw, first, len(raw) - first)
    if strings.startsWith(opening, "<think>") then
      finish = strings.indexOf(raw, "</think>", first + 7)
      if finish < 0 then return [0, 0] end if
      start = finish + 8
    else if not flush and strings.startsWith("<think>", opening) then return [0, 0] end if
  end if
  visible = strings.substr(raw, start, len(raw) - start)
  return [start, start + chat._streamTextEnd(visible, flush, profile)]
end function

function _usage(stats)
  return json.object(["prompt_tokens", "completion_tokens", "total_tokens"], [json.number(stats.promptTokens), json.number(stats.outputTokens), json.number(stats.promptTokens + stats.outputTokens)])
end function

function _choice(field, value, finish)
  return json.array([json.object(["index", field, "finish_reason", "logprobs"], [json.number(0), value, finish, json.null()])])
end function

function _response(request, kind, choices, usage)
  keys = ["id", "object", "created", "model", "choices"]
  values = [json.string(request.id), json.string(kind), json.number(request.created), json.string(request.model), choices]
  if usage is not void then keys = keys + ["usage"] values = values + [usage] end if
  return json.object(keys, values)
end function

function _event(client, value)
  return net.tcpSendAll(client, "data: " + json.stringify(value) + "\n\n")
end function

function _chunk(client, request, choices, usage)
  return _event(client, _response(request, "chat.completion.chunk", choices, usage))
end function

function _generationError(client, streaming, status, message, code)
  if streaming then return _event(client, _errorBody(status, message, code)) end if
  return sendError(client, status, message, code)
end function

function complete(client, body, id, conversation, settings = void)
  if settings is void then settings = conversation.settings end if
  request = try(_completion(body, id, settings))
  if typeof(request) == "error" then return sendError(client, 400, request.message) end if
  prompt = try(conversation.formatTextPrompt(request.messages, request.instructions))
  if typeof(prompt) == "error" then return sendError(client, 400, prompt.message) end if
  session = conversation.session
  cleared = try(session.clearMedia())
  configured = try(session.configure(settings.timeoutMs, request.stops))
  guarded = try(session.setRepetitionStop(settings.stopOnRepetition))
  if typeof(cleared) == "error" or typeof(configured) == "error" or typeof(guarded) == "error" then return sendError(client, 500, "Cannot configure model session", "model_error") end if
  started = try(session.beginWithOptions(prompt, request.limit, request.temperature, settings.topK, request.topP, request.seed, settings.repeatPenalty))
  if typeof(started) == "error" then
    if started.code == 1793 then return sendError(client, 400, started.message, "context_length_exceeded") end if
    return sendError(client, 500, "Cannot start model generation", "model_error")
  end if
  sent = 0
  usage = void
  if request.includeUsage then usage = json.null() end if
  if request.stream then
    noDelay = try(net.setNoDelay(client, true))
    sent = try(_headers(client, 200, "OK", "text/event-stream; charset=utf-8", "Cache-Control: no-cache\r\nX-Accel-Buffering: no\r\n"))
    if typeof(sent) != "error" then
      role = json.object(["role", "content"], [json.string("assistant"), json.string("")])
      sent = try(_chunk(client, request, _choice("delta", role, json.null()), usage))
    end if
    if typeof(sent) == "error" then session.cancel() return sent end if
  end if
  offset = 0
  content = ""
  while not threadStopRequested()
    piece = try(session.nextPiece())
    if typeof(piece) == "error" then
      session.cancel()
      return _generationError(client, request.stream, 500, "Model generation failed", "model_error")
    end if
    finished = piece is void
    if finished or request.stream then
      raw = session.resultText()
      bounds = _visibleBounds(raw, finished, conversation.profile, settings.reasoningMode)
      start = bounds[0]
      if offset > start then start = offset end if
      if bounds[1] > start then
        content = strings.substr(raw, start, bounds[1] - start)
        offset = bounds[1]
        if request.stream then
          delta = json.object(["content"], [json.string(content)])
          sent = try(_chunk(client, request, _choice("delta", delta, json.null()), usage))
          if typeof(sent) == "error" then session.cancel() return sent end if
        end if
      end if
    end if
    if finished then break end if
  end while
  if threadStopRequested() then session.cancel() return end if
  stats = session.stats()
  if stats.finishReason == "timeout" then return _generationError(client, request.stream, 504, "Model generation timed out", "timeout") end if
  finish = json.string("stop")
  if stats.finishReason == "max_tokens" or stats.finishReason == "context_limit" then finish = json.string("length") end if
  if not request.stream then
    message = json.object(["role", "content"], [json.string("assistant"), json.string(content)])
    return _sendJson(client, 200, _response(request, "chat.completion", _choice("message", message, finish), _usage(stats)))
  end if
  sent = try(_chunk(client, request, _choice("delta", json.object([], []), finish), usage))
  if typeof(sent) == "error" then return sent end if
  if request.includeUsage then
    sent = try(_chunk(client, request, json.array([]), _usage(stats)))
    if typeof(sent) == "error" then return sent end if
  end if
  return net.tcpSendAll(client, "data: [DONE]\n\n")
end function

function _model(config)
  return json.object(["id", "object", "created", "owned_by", "name"], [json.string(config.id), json.string("model"), json.number(0), json.string("minillm"), json.string(config.name)])
end function

function _supported(body)
  for each feature in ["tools", "functions"]
    value = _option(body, feature)
    if value is not void and (value.kind != "array" or len(value.arrayItems) > 0) then return false end if
  end for
  format = _option(body, "response_format")
  if format is not void and json.asString(json.get(format, "type"), "") != "text" then return false end if
  return json.asNumber(_option(body, "n"), 1) == 1 and json.asBool(_option(body, "logprobs"), false) == false and
    json.asNumber(_option(body, "frequency_penalty"), 0) == 0 and json.asNumber(_option(body, "presence_penalty"), 0) == 0
end function

function _handle(client, key, id, getModels, respond, state)
  request = try(_request(client))
  if request is void then return end if
  if typeof(request) == "error" then return sendError(client, request.code, request.message) end if
  if key != "" then
    auth = request.authorization
    if auth is void or strings.toLowerAscii(strings.substr(auth, 0, 7)) != "bearer " or not bytesConstantTimeEquals(bytes(strings.substr(auth, 7, len(auth) - 7)), bytes(key)) then
      return sendError(client, 401, "A valid Bearer API key is required", "invalid_api_key", "WWW-Authenticate: Bearer\r\n")
    end if
  end if
  target = strings.split(request.target, "?")[0]
  if target == MODELS_PATH or strings.startsWith(target, MODELS_PATH + "/") then
    if request.method != "GET" then return sendError(client, 405, "Use GET for this endpoint", "method_not_allowed", "Allow: GET\r\n") end if
    models = try(getModels(state))
    if typeof(models) == "error" then return sendError(client, 503, models.message, "server_unavailable") end if
    values = []
    for each config in models
      if target == MODELS_PATH + "/" + config.id then return _sendJson(client, 200, _model(config)) end if
      if target == MODELS_PATH then values = values + [_model(config)] end if
    end for
    if target != MODELS_PATH then return sendError(client, 404, "Unknown model ID", "model_not_found") end if
    return _sendJson(client, 200, json.object(["object", "data"], [json.string("list"), json.array(values)]))
  end if
  if target != CHAT_PATH then return sendError(client, 404, "Unknown API endpoint", "not_found") end if
  if request.method != "POST" then return sendError(client, 405, "Use POST for this endpoint", "method_not_allowed", "Allow: POST\r\n") end if
  if request.size < 0 then return sendError(client, 411, "Content-Length is required") end if
  if request.contentType != "application/json" then return sendError(client, 415, "Content-Type must be application/json") end if
  if request.expectContinue then
    sent = try(net.tcpSendAll(client, "HTTP/1.1 100 Continue\r\n\r\n"))
    if typeof(sent) == "error" then return sent end if
  end if
  content = try(_body(client, request))
  if typeof(content) == "error" then return sendError(client, 400, content.message) end if
  body = try(json.parse(content))
  if typeof(body) == "error" or body.kind != "object" then return sendError(client, 400, "Expected a JSON request object") end if
  model = json.asString(json.get(body, "model"), "")
  if model == "" then return sendError(client, 400, "model is required") end if
  if not _supported(body) then return sendError(client, 400, "This endpoint supports one plain-text choice without tools or log probabilities", "unsupported_parameter") end if
  return respond(client, model, body, id, state)
end function

function apiKey()
#if TARGET_OS == "windows"
  // The size includes the terminator, even when the value is empty.
  if process.GetEnvironmentVariableW("MINILLM_API_KEY", void, 0) <= 1 then return "" end if
#endif
  key = try(process.environment("MINILLM_API_KEY"))
  if key is void then return "" end if
  return key
end function

function listen(host, port, key)
  if typeof(port) != "int" or port < 1 or port > 65535 then return _bad("Port must be an integer in 1..65535") end if
  if host != "127.0.0.1" and key == "" then return _bad("Set MINILLM_API_KEY before binding outside 127.0.0.1") end if
  for each byte in bytes(key)
    if byte < 33 or byte > 126 then return _bad("MINILLM_API_KEY must contain visible ASCII characters without spaces") end if
  end for
#if TARGET_OS == "linux"
  // A client disconnect during a write must not terminate the server.
  ignoreSignal(13, 1)
#endif
  socket = try(net.tcpListenAddress(host, port, 16))
  if typeof(socket) == "error" then return socket end if
  return Listener(socket, void)
end function

function serve(listener, key, getModels, respond, state, pollStop = false)
  count = 0
  prefix = str(clock.datetime.nowUnixMillisUtc())
  result = true
#if TARGET_OS == "windows"
  poll = bytes(16, 0)
  for i = 0 to 7
    poll[i] = (listener.socket >> (i * 8)) & 255
  end for
  poll[9] = 1 // POLLRDNORM
#endif
  while not threadStopRequested()
#if TARGET_OS == "windows"
    if pollStop then
      ready = WSAPoll(poll, 1, 150)
      if ready < 0 then result = error(500, "Listener poll failed (" + net.lastError() + ")") break end if
      if ready == 0 then continue end if
      if threadStopRequested() then break end if
    end if
#endif
    client = try(net.tcpAccept(listener.socket))
    if typeof(client) == "error" then result = client break end if
    listener.client = client
    if not threadStopRequested() then
      count += 1
      timeout = try(net.setSendTimeout(client, IO_TIMEOUT))
      if typeof(timeout) != "error" then handled = try(_handle(client, key, prefix + "-" + str(count), getModels, respond, state)) end if
    end if
    net.close(client)
    listener.client = void
  end while
  return result
end function

function _models(loaded)
  result = []
  for each model in loaded
    result = result + [model.config]
  end for
  return result
end function

function _respond(client, id, body, completionId, loaded)
  for each model in loaded
    if model.config.id == id then return complete(client, body, completionId, model.conversation) end if
  end for
  return sendError(client, 404, "Unknown model ID", "model_not_found")
end function

function _close(loaded)
  for each model in loaded
    model.conversation.close()
  end for
end function

function run(host, port, models)
  ids = []
  for each model in models
    if model.settings.remoteEndpoint != "" or model.settings.chatProfile == "qwen3asr" then return _bad("The server requires local text chat models") end if
    if model.id == "" then
      model.id = paths.fileName(paths.changeExtension(model.settings.modelPath, ""))
    end if
    if model.id == "" or len(model.id) > 128 then return _bad("Use --model-id to set a model ID of 1..128 characters") end if
    for i = 0 to len(model.id) - 1
      if not strings.contains(MODEL_ID_CHARS, model.id[i]) then return _bad("Use --model-id with letters, digits, dots, underscores or hyphens") end if
    end for
    for each id in ids
      if model.id == id then return _bad("Duplicate model ID: " + id) end if
    end for
    ids = ids + [model.id]
    model.name = model.id
  end for
  key = try(apiKey())
  if typeof(key) == "error" then return key end if
  listener = try(listen(host, port, key))
  if typeof(listener) == "error" then return listener end if
  loaded = []
  for each model in models
    conversation = try(chat.Chat.open(model.settings))
    if typeof(conversation) == "error" then listener.close() _close(loaded) return conversation end if
    if conversation.profile == "qwen3asr" then
      conversation.close()
      listener.close()
      _close(loaded)
      return _bad("The server requires local text chat models")
    end if
    loaded = loaded + [LoadedModel(model, conversation)]
    print "Loaded " + model.id + " (" + conversation.session.executionBackend() + ")"
  end for
  print "OpenAI-compatible API at http://" + host + ":" + str(port) + "/v1"
  result = try(serve(listener, key, _models, _respond, loaded))
  listener.close()
  _close(loaded)
  return result
end function
