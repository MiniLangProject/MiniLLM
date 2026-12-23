// SPDX-License-Identifier: Apache-2.0
// Flat, versioned configuration for the native LLM runtime.
package std.llm_settings

import std.llm_json as json
import std.llm_backend as backends
import std.string as str
import std.fs as fs

const SETTINGS_ERROR = 1784

function _bad(message)
  return error(SETTINGS_ERROR, message)
end function

struct Settings
  modelPath
  projectorPath
  requireGpu
  gpuLayers
  contextTokens
  batchTokens
  threads
  maxTokens
  timeoutMs
  stopSequences
  temperature
  topK
  topP
  seed
  repeatPenalty
  maxToolCalls
  maxToolArgumentChars
  maxToolResultChars
  contextOverflow
  maxSummaryChars
  chatProfile
  systemPrompt
  reasoningMode
  backend
  remoteEndpoint
  remoteModel
  keyEnvironment
  protectedApiKey
  remoteSampling
  remoteUsage
  stopOnRepetition

  static function defaults(modelPath = "")
#if defined(MLLM_MINILANG_VULKAN) or defined(MLLM_MINILANG_CUDA) or defined(MLLM_MINILANG_OPENCL)
    return Settings(modelPath, "", true, -1, 4096, 512, 0, 0, 0, [], 0.0, 40, 0.95, 0, 1.0, 4, 4096, 8192, "drop_oldest", 2000, "auto", "You are a helpful assistant.", "auto", "auto", "", "", "", "", false, true, true)
#else
    return Settings(modelPath, "", false, 0, 4096, 512, 0, 0, 0, [], 0.0, 40, 0.95, 0, 1.0, 4, 4096, 8192, "drop_oldest", 2000, "auto", "You are a helpful assistant.", "auto", "auto", "", "", "", "", false, true, true)
#endif
  end function

  function toJson()
    stops = []
    if len(this.stopSequences) > 0 then
      for i = 0 to len(this.stopSequences) - 1
        stops = stops + [json.string(this.stopSequences[i])]
      end for
    end if
    keys = ["modelPath", "projectorPath", "requireGpu", "gpuLayers", "contextTokens", "batchTokens", "threads", "maxTokens", "timeoutMs", "stopSequences", "temperature", "topK", "topP", "seed", "repeatPenalty", "maxToolCalls", "maxToolArgumentChars", "maxToolResultChars", "contextOverflow", "maxSummaryChars", "chatProfile", "systemPrompt", "reasoningMode", "backend", "remoteEndpoint", "remoteModel", "keyEnvironment", "protectedApiKey", "remoteSampling", "remoteUsage"]
    values = [json.string(this.modelPath), json.string(this.projectorPath), json.bool(this.requireGpu), json.number(this.gpuLayers), json.number(this.contextTokens), json.number(this.batchTokens), json.number(this.threads), json.number(this.maxTokens), json.number(this.timeoutMs), json.array(stops), json.number(this.temperature), json.number(this.topK), json.number(this.topP), json.number(this.seed), json.number(this.repeatPenalty), json.number(this.maxToolCalls), json.number(this.maxToolArgumentChars), json.number(this.maxToolResultChars), json.string(this.contextOverflow), json.number(this.maxSummaryChars), json.string(this.chatProfile), json.string(this.systemPrompt), json.string(this.reasoningMode), json.string(this.backend), json.string(this.remoteEndpoint), json.string(this.remoteModel), json.string(this.keyEnvironment), json.string(this.protectedApiKey), json.bool(this.remoteSampling), json.bool(this.remoteUsage)]
    return json.stringify(json.object(keys + ["stopOnRepetition"], values + [json.bool(this.stopOnRepetition)]))
  end function

  function validate()
    if typeof(this.remoteEndpoint) != "string" or typeof(this.remoteModel) != "string" or typeof(this.keyEnvironment) != "string" or typeof(this.protectedApiKey) != "string" then return _bad("remote settings must be text") end if
    if typeof(this.remoteSampling) != "bool" or typeof(this.remoteUsage) != "bool" then return _bad("remote options must be boolean") end if
    if this.remoteEndpoint != "" then
      if this.remoteModel == "" then return _bad("remoteModel is required for a remote endpoint") end if
      if len(this.remoteEndpoint) > 2048 or len(this.remoteModel) > 256 or len(this.keyEnvironment) > 128 or len(this.protectedApiKey) > 16384 then return _bad("remote settings exceed the size limit") end if
      this.modelPath = "remote:" + this.remoteEndpoint + "|" + this.remoteModel
    end if
    if typeof(this.modelPath) != "string" or len(this.modelPath) == 0 then return _bad("modelPath must be a non-empty string") end if
    if typeof(this.projectorPath) != "string" then return _bad("projectorPath must be string") end if
    if typeof(this.requireGpu) != "bool" then return _bad("requireGpu must be boolean") end if
    if typeof(this.gpuLayers) != "int" or this.gpuLayers < -1 or this.gpuLayers > 10000 then return _bad("gpuLayers must be -1 or 0..10000") end if
    if not backends.valid(this.backend) then return _bad("backend must be auto, cpu, vulkan, cuda or opencl") end if
    if this.backend == "auto" and this.requireGpu and this.gpuLayers == 0 then return _bad("requireGpu conflicts with gpuLayers=0") end if
    if typeof(this.contextTokens) != "int" or this.contextTokens < 64 or this.contextTokens > 131072 then return _bad("contextTokens must be 64..131072") end if
    if typeof(this.batchTokens) != "int" or this.batchTokens < 1 or this.batchTokens > this.contextTokens then return _bad("batchTokens must be 1..contextTokens") end if
    if typeof(this.threads) != "int" or this.threads < 0 or this.threads > 256 then return _bad("threads must be 0..256") end if
    if typeof(this.maxTokens) != "int" or this.maxTokens < 0 or this.maxTokens > 8192 then return _bad("maxTokens must be 0..8192 (0 disables the output limit)") end if
    if typeof(this.timeoutMs) != "int" or this.timeoutMs < 0 or this.timeoutMs > 3600000 then return _bad("timeoutMs must be 0..3600000") end if
    if typeof(this.stopSequences) != "array" or len(this.stopSequences) > 16 then return _bad("stopSequences must contain at most 16 strings") end if
    if len(this.stopSequences) > 0 then
      for i = 0 to len(this.stopSequences) - 1
        if typeof(this.stopSequences[i]) != "string" or len(this.stopSequences[i]) == 0 or len(this.stopSequences[i]) > 128 then return _bad("invalid stop sequence") end if
      end for
    end if
    if (typeof(this.temperature) != "float" and typeof(this.temperature) != "int") or this.temperature < 0 or this.temperature > 5 then return _bad("temperature must be 0..5") end if
    if typeof(this.topK) != "int" or this.topK < 0 or this.topK > 100000 then return _bad("topK must be 0..100000") end if
    if (typeof(this.topP) != "float" and typeof(this.topP) != "int") or this.topP <= 0 or this.topP > 1 then return _bad("topP must be >0 and <=1") end if
    if typeof(this.seed) != "int" or this.seed < 0 or this.seed > 4294967295 then return _bad("seed must be uint32") end if
    if (typeof(this.repeatPenalty) != "float" and typeof(this.repeatPenalty) != "int") or this.repeatPenalty <= 0 or this.repeatPenalty > 5 then return _bad("repeatPenalty must be >0 and <=5") end if
    if typeof(this.stopOnRepetition) != "bool" then return _bad("stopOnRepetition must be a boolean") end if
    if typeof(this.maxToolCalls) != "int" or this.maxToolCalls < 0 or this.maxToolCalls > 64 then return _bad("maxToolCalls must be 0..64") end if
    if typeof(this.maxToolArgumentChars) != "int" or this.maxToolArgumentChars < 1 or this.maxToolArgumentChars > 1000000 then return _bad("maxToolArgumentChars must be 1..1000000") end if
    if typeof(this.maxToolResultChars) != "int" or this.maxToolResultChars < 1 or this.maxToolResultChars > 1000000 then return _bad("maxToolResultChars must be 1..1000000") end if
    if this.contextOverflow != "drop_oldest" and this.contextOverflow != "error" and this.contextOverflow != "summarize" then return _bad("contextOverflow must be drop_oldest, summarize or error") end if
    if typeof(this.maxSummaryChars) != "int" or this.maxSummaryChars < 128 or this.maxSummaryChars > 16000 then return _bad("maxSummaryChars must be 128..16000") end if
    if this.chatProfile != "auto" and this.chatProfile != "qwen3" and this.chatProfile != "qwen35" and this.chatProfile != "qwen25" and this.chatProfile != "chatml" and this.chatProfile != "llama3" and this.chatProfile != "llama4" and this.chatProfile != "qwen3asr" and this.chatProfile != "harmony" and this.chatProfile != "mistral" then return _bad("unsupported chat profile") end if
    if typeof(this.systemPrompt) != "string" or len(this.systemPrompt) > 16000 then return _bad("systemPrompt must be a string of at most 16000 characters") end if
    if this.reasoningMode != "auto" and this.reasoningMode != "off" and this.reasoningMode != "on" and this.reasoningMode != "low" and this.reasoningMode != "medium" and this.reasoningMode != "high" then return _bad("reasoningMode must be auto, off, on, low, medium or high") end if
    return true
  end function

  static function fromJson(source)
    root = try(json.parse(source))
    if typeof(root) == "error" then return root end if
    if root is not json.JsonValue or root.kind != "object" then return _bad("settings JSON root must be an object") end if
    settings = Settings.defaults()
    if len(root.objectKeys) > 0 then
      for i = 0 to len(root.objectKeys) - 1
        item = root.objectValues[i]
        value = item.stringValue
        if item.kind == "number" then value = item.numberValue end if
        if item.kind == "bool" then value = item.boolValue end if
        if item.kind == "array" and root.objectKeys[i] == "stopSequences" then
          values = []
          if len(item.arrayItems) > 0 then
            for j = 0 to len(item.arrayItems) - 1
              if item.arrayItems[j].kind != "string" then return _bad("stopSequences must contain strings") end if
              values = values + [item.arrayItems[j].stringValue]
            end for
          end if
          value = values
        else if item.kind != "string" and item.kind != "number" and item.kind != "bool" then return _bad("setting values must be string, number, boolean or stopSequences array") end if
        applied = try(_apply(settings, root.objectKeys[i], value))
        if typeof(applied) == "error" then return applied end if
      end for
    end if
    checked = try(settings.validate())
    if typeof(checked) == "error" then return checked end if
    return settings
  end function

  static function fromXml(source)
    if typeof(source) != "string" then return _bad("XML settings must be text") end if
    source = str.trim(source)
    if str.startsWith(source, "<?xml") then
      finish = str.indexOf(source, "?>", 0)
      if finish < 0 then return _bad("invalid XML declaration") end if
      source = str.trim(str.substr(source, finish + 2, len(source) - finish - 2))
    end if
    if not str.startsWith(source, "<llm>") or not str.endsWith(source, "</llm>") then return _bad("XML root must be <llm>") end if
    source = str.substr(source, 5, len(source) - 11)
    settings = Settings.defaults()
    source = str.trim(source)
    while len(source) > 0
      if not str.startsWith(source, "<") then return _bad("expected XML setting element") end if
      finish = str.indexOf(source, ">", 1)
      if finish < 2 then return _bad("invalid XML setting tag") end if
      key = str.substr(source, 1, finish - 1)
      if str.contains(key, " ") or str.contains(key, "/") then return _bad("XML settings must be flat elements") end if
      closeTag = "</" + key + ">"
      closeAt = str.indexOf(source, closeTag, finish + 1)
      if closeAt < 0 then return _bad("missing XML closing tag: " + key) end if
      raw = str.substr(source, finish + 1, closeAt - finish - 1)
      if str.contains(raw, "<") then return _bad("nested XML settings are unsupported") end if
      value = try(_xmlDecode(raw))
      if typeof(value) == "error" then return value end if
      applied = try(_apply(settings, key, str.trim(value)))
      if typeof(applied) == "error" then return applied end if
      source = str.trim(str.substr(source, closeAt + len(closeTag), len(source) - closeAt - len(closeTag)))
    end while
    checked = try(settings.validate())
    if typeof(checked) == "error" then return checked end if
    return settings
  end function

  static function load(path)
    if typeof(path) != "string" then return _bad("settings path must be string") end if
    source = try(fs.readAllText(path))
    if typeof(source) == "error" then return source end if
    if str.endsWith(path, ".json") then return Settings.fromJson(source) end if
    if str.endsWith(path, ".xml") then return Settings.fromXml(source) end if
    return _bad("settings path must end in .json or .xml")
  end function
end struct

function _xmlDecode(value)
  output = ""
  i = 0
  while i < len(value)
    if value[i] == "&" then
      endAt = str.indexOf(value, ";", i + 1)
      if endAt < 0 then return _bad("invalid XML entity") end if
      entity = str.substr(value, i, endAt - i + 1)
      if entity == "&amp;" then
        output = output + "&"
      else if entity == "&lt;" then
        output = output + "<"
      else if entity == "&gt;" then
        output = output + ">"
      else if entity == "&quot;" then
        output = output + "\""
      else if entity == "&apos;" then
        output = output + "'"
      else
        return _bad("unsupported XML entity")
      end if
      i = endAt + 1
    else
      output = output + value[i]
      i = i + 1
    end if
  end while
  return output
end function

function _apply(settings, key, value)
  if key == "remoteSampling" then settings.remoteSampling = _boolValue(value) return true end if
  if key == "remoteUsage" then settings.remoteUsage = _boolValue(value) return true end if
  if key == "stopOnRepetition" then settings.stopOnRepetition = _boolValue(value) return true end if
  if key == "remoteEndpoint" then settings.remoteEndpoint = value return true end if
  if key == "remoteModel" then settings.remoteModel = value return true end if
  if key == "protectedApiKey" then settings.protectedApiKey = value return true end if
  if key == "keyEnvironment" then settings.keyEnvironment = value return true end if
  if key == "modelPath" then settings.modelPath = value return true end if
  if key == "projectorPath" then settings.projectorPath = value return true end if
  if key == "requireGpu" then settings.requireGpu = _boolValue(value) return true end if
  if key == "backend" then settings.backend = value return true end if
  if key == "gpuLayers" then settings.gpuLayers = _numberValue(value) return true end if
  if key == "contextTokens" then settings.contextTokens = _numberValue(value) return true end if
  if key == "batchTokens" then settings.batchTokens = _numberValue(value) return true end if
  if key == "threads" then settings.threads = _numberValue(value) return true end if
  if key == "maxTokens" then settings.maxTokens = _numberValue(value) return true end if
  if key == "timeoutMs" then settings.timeoutMs = _numberValue(value) return true end if
  if key == "stopSequences" then
    if typeof(value) == "string" then
      if value == "" then settings.stopSequences = []
      else settings.stopSequences = str.split(value, "|") end if
    else settings.stopSequences = value end if
    return true
  end if
  if key == "temperature" then settings.temperature = _numberValue(value) return true end if
  if key == "topK" then settings.topK = _numberValue(value) return true end if
  if key == "topP" then settings.topP = _numberValue(value) return true end if
  if key == "seed" then settings.seed = _numberValue(value) return true end if
  if key == "repeatPenalty" then settings.repeatPenalty = _numberValue(value) return true end if
  if key == "maxToolCalls" then settings.maxToolCalls = _numberValue(value) return true end if
  if key == "maxToolArgumentChars" then settings.maxToolArgumentChars = _numberValue(value) return true end if
  if key == "maxToolResultChars" then settings.maxToolResultChars = _numberValue(value) return true end if
  if key == "contextOverflow" then settings.contextOverflow = value return true end if
  if key == "maxSummaryChars" then settings.maxSummaryChars = _numberValue(value) return true end if
  if key == "chatProfile" then settings.chatProfile = value return true end if
  if key == "systemPrompt" then settings.systemPrompt = value return true end if
  if key == "reasoningMode" then settings.reasoningMode = value return true end if
  return _bad("unknown setting: " + key)
end function

function _numberValue(value)
  if typeof(value) == "string" then return toNumber(value) end if
  return value
end function

function _boolValue(value)
  if value == "true" then return true end if
  if value == "false" then return false end if
  return value
end function
