/*
Copyright 2026 Nils Kopal

Licensed under the Apache License, Version 2.0 (the "License");
you may not use this file except in compliance with the License.
You may obtain a copy of the License at

http://www.apache.org/licenses/LICENSE-2.0
*/

// Native GGUF inference bridge. No server or Python runtime is used.
package std.llm

const LLM_ERROR = 1783
const LLM_ABI_VERSION = 4

#if TARGET_OS == "windows"
extern function _abiVersion() from "minilang_llm.dll" symbol "mllm_abi_version" returns u32
extern function _modelOpen(path as cstr, requireGpu as i32) from "minilang_llm.dll" symbol "mllm_model_open" returns ptr
extern function _modelOpenEx(path as cstr, requireGpu as i32, gpuLayers as i32) from "minilang_llm.dll" symbol "mllm_model_open_ex" returns ptr
extern function _modelClose(handle as ptr) from "minilang_llm.dll" symbol "mllm_model_close" returns i32
extern function _modelDevice(handle as ptr, output as bytes, capacity as i32) from "minilang_llm.dll" symbol "mllm_model_device" returns i32
extern function _modelGpuBytes(handle as ptr) from "minilang_llm.dll" symbol "mllm_model_gpu_bytes_estimate" returns i64
extern function _modelChatTemplate(handle as ptr, output as bytes, capacity as i32) from "minilang_llm.dll" symbol "mllm_model_chat_template" returns i32
extern function _modelAttachProjector(handle as ptr, path as cstr) from "minilang_llm.dll" symbol "mllm_model_attach_projector" returns i32
extern function _modelSupportsVision(handle as ptr) from "minilang_llm.dll" symbol "mllm_model_supports_vision" returns i32
extern function _modelSupportsAudio(handle as ptr) from "minilang_llm.dll" symbol "mllm_model_supports_audio" returns i32
extern function _sessionOpen(handle as ptr, contextTokens as i32) from "minilang_llm.dll" symbol "mllm_session_open" returns ptr
extern function _sessionOpenEx(handle as ptr, contextTokens as i32, batchTokens as i32, threads as i32) from "minilang_llm.dll" symbol "mllm_session_open_ex" returns ptr
extern function _sessionGenerate(handle as ptr, prompt as cstr, maxTokens as i32) from "minilang_llm.dll" symbol "mllm_session_generate" returns i32
extern function _sessionGenerateEx(handle as ptr, prompt as cstr, maxTokens as i32, temperature as double, topK as i32, topP as double, seed as u32, repeatPenalty as double) from "minilang_llm.dll" symbol "mllm_session_generate_ex" returns i32
extern function _sessionBegin(handle as ptr, prompt as cstr, maxTokens as i32, temperature as double, topK as i32, topP as double, seed as u32, repeatPenalty as double) from "minilang_llm.dll" symbol "mllm_session_begin" returns i32
extern function _sessionNext(handle as ptr) from "minilang_llm.dll" symbol "mllm_session_next" returns i32
extern function _sessionPiece(handle as ptr, output as bytes, capacity as i32) from "minilang_llm.dll" symbol "mllm_session_piece" returns i32
extern function _sessionCancel(handle as ptr) from "minilang_llm.dll" symbol "mllm_session_cancel" returns void
extern function _sessionReused(handle as ptr) from "minilang_llm.dll" symbol "mllm_session_reused_tokens" returns i32
extern function _sessionSetTimeout(handle as ptr, timeoutMs as i32) from "minilang_llm.dll" symbol "mllm_session_set_timeout" returns i32
extern function _sessionClearStops(handle as ptr) from "minilang_llm.dll" symbol "mllm_session_clear_stops" returns void
extern function _sessionAddStop(handle as ptr, stopText as cstr) from "minilang_llm.dll" symbol "mllm_session_add_stop" returns i32
extern function _sessionPromptTokens(handle as ptr) from "minilang_llm.dll" symbol "mllm_session_prompt_tokens" returns i32
extern function _sessionOutputTokens(handle as ptr) from "minilang_llm.dll" symbol "mllm_session_output_tokens" returns i32
extern function _sessionElapsedMs(handle as ptr) from "minilang_llm.dll" symbol "mllm_session_elapsed_ms" returns i64
extern function _sessionFirstTokenMs(handle as ptr) from "minilang_llm.dll" symbol "mllm_session_first_token_ms" returns i64
extern function _sessionFinishReason(handle as ptr) from "minilang_llm.dll" symbol "mllm_session_finish_reason" returns i32
extern function _sessionMediaAdd(handle as ptr, path as cstr) from "minilang_llm.dll" symbol "mllm_session_media_add" returns i32
extern function _sessionMediaClear(handle as ptr) from "minilang_llm.dll" symbol "mllm_session_media_clear" returns void
extern function _sessionResult(handle as ptr, output as bytes, capacity as i32) from "minilang_llm.dll" symbol "mllm_session_result" returns i32
extern function _sessionClose(handle as ptr) from "minilang_llm.dll" symbol "mllm_session_close" returns void
extern function _lastError(output as bytes, capacity as i32) from "minilang_llm.dll" symbol "mllm_last_error" returns i32
#else
extern function _abiVersion() from "libminilang_llm.so" symbol "mllm_abi_version" returns u32
extern function _modelOpen(path as cstr, requireGpu as i32) from "libminilang_llm.so" symbol "mllm_model_open" returns ptr
extern function _modelOpenEx(path as cstr, requireGpu as i32, gpuLayers as i32) from "libminilang_llm.so" symbol "mllm_model_open_ex" returns ptr
extern function _modelClose(handle as ptr) from "libminilang_llm.so" symbol "mllm_model_close" returns i32
extern function _modelDevice(handle as ptr, output as bytes, capacity as i32) from "libminilang_llm.so" symbol "mllm_model_device" returns i32
extern function _modelGpuBytes(handle as ptr) from "libminilang_llm.so" symbol "mllm_model_gpu_bytes_estimate" returns i64
extern function _modelChatTemplate(handle as ptr, output as bytes, capacity as i32) from "libminilang_llm.so" symbol "mllm_model_chat_template" returns i32
extern function _modelAttachProjector(handle as ptr, path as cstr) from "libminilang_llm.so" symbol "mllm_model_attach_projector" returns i32
extern function _modelSupportsVision(handle as ptr) from "libminilang_llm.so" symbol "mllm_model_supports_vision" returns i32
extern function _modelSupportsAudio(handle as ptr) from "libminilang_llm.so" symbol "mllm_model_supports_audio" returns i32
extern function _sessionOpen(handle as ptr, contextTokens as i32) from "libminilang_llm.so" symbol "mllm_session_open" returns ptr
extern function _sessionOpenEx(handle as ptr, contextTokens as i32, batchTokens as i32, threads as i32) from "libminilang_llm.so" symbol "mllm_session_open_ex" returns ptr
extern function _sessionGenerate(handle as ptr, prompt as cstr, maxTokens as i32) from "libminilang_llm.so" symbol "mllm_session_generate" returns i32
extern function _sessionGenerateEx(handle as ptr, prompt as cstr, maxTokens as i32, temperature as double, topK as i32, topP as double, seed as u32, repeatPenalty as double) from "libminilang_llm.so" symbol "mllm_session_generate_ex" returns i32
extern function _sessionBegin(handle as ptr, prompt as cstr, maxTokens as i32, temperature as double, topK as i32, topP as double, seed as u32, repeatPenalty as double) from "libminilang_llm.so" symbol "mllm_session_begin" returns i32
extern function _sessionNext(handle as ptr) from "libminilang_llm.so" symbol "mllm_session_next" returns i32
extern function _sessionPiece(handle as ptr, output as bytes, capacity as i32) from "libminilang_llm.so" symbol "mllm_session_piece" returns i32
extern function _sessionCancel(handle as ptr) from "libminilang_llm.so" symbol "mllm_session_cancel" returns void
extern function _sessionReused(handle as ptr) from "libminilang_llm.so" symbol "mllm_session_reused_tokens" returns i32
extern function _sessionSetTimeout(handle as ptr, timeoutMs as i32) from "libminilang_llm.so" symbol "mllm_session_set_timeout" returns i32
extern function _sessionClearStops(handle as ptr) from "libminilang_llm.so" symbol "mllm_session_clear_stops" returns void
extern function _sessionAddStop(handle as ptr, stopText as cstr) from "libminilang_llm.so" symbol "mllm_session_add_stop" returns i32
extern function _sessionPromptTokens(handle as ptr) from "libminilang_llm.so" symbol "mllm_session_prompt_tokens" returns i32
extern function _sessionOutputTokens(handle as ptr) from "libminilang_llm.so" symbol "mllm_session_output_tokens" returns i32
extern function _sessionElapsedMs(handle as ptr) from "libminilang_llm.so" symbol "mllm_session_elapsed_ms" returns i64
extern function _sessionFirstTokenMs(handle as ptr) from "libminilang_llm.so" symbol "mllm_session_first_token_ms" returns i64
extern function _sessionFinishReason(handle as ptr) from "libminilang_llm.so" symbol "mllm_session_finish_reason" returns i32
extern function _sessionMediaAdd(handle as ptr, path as cstr) from "libminilang_llm.so" symbol "mllm_session_media_add" returns i32
extern function _sessionMediaClear(handle as ptr) from "libminilang_llm.so" symbol "mllm_session_media_clear" returns void
extern function _sessionResult(handle as ptr, output as bytes, capacity as i32) from "libminilang_llm.so" symbol "mllm_session_result" returns i32
extern function _sessionClose(handle as ptr) from "libminilang_llm.so" symbol "mllm_session_close" returns void
extern function _lastError(output as bytes, capacity as i32) from "libminilang_llm.so" symbol "mllm_last_error" returns i32
#endif

function _error(message)
  return error(LLM_ERROR, message)
end function

function _nativeError(fallback)
  size = _lastError(void, 0)
  if size <= 0 or size > 65536 then return _error(fallback) end if
  output = bytes(size)
  if _lastError(output, size) != size then return _error(fallback) end if
  detail = decode(output)
  if detail is void or detail == "" then return _error(fallback) end if
  return _error(detail)
end function

/// A GGUF model resident in the current process. Call close() explicitly.
struct Model
  handle
  device
  gpuBytesEstimate
  activeSessions
  closed

  static function open(path, requireGpu = true, gpuLayers = -1)
    if typeof(path) != "string" or len(path) == 0 then return _error("model path must be a non-empty string") end if
    if typeof(requireGpu) != "bool" then return _error("requireGpu must be bool") end if
    if typeof(gpuLayers) != "int" or gpuLayers < -1 or gpuLayers > 10000 then return _error("gpuLayers must be -1 or between 0 and 10000") end if
    if _abiVersion() != LLM_ABI_VERSION then return _error("native LLM bridge ABI mismatch") end if
    needed = 0
    if requireGpu then needed = 1 end if
    handle = _modelOpenEx(path, needed, gpuLayers)
    if handle == 0 then return _nativeError("could not load the GGUF model") end if
    size = _modelDevice(handle, void, 0)
    if size < 0 or size > 4096 then
      _modelClose(handle)
      return _error("invalid GPU device description")
    end if
    buffer = bytes(size)
    if _modelDevice(handle, buffer, size) != size then
      _modelClose(handle)
      return _error("could not read GPU device description")
    end if
    device = decode(buffer)
    if device is void then device = "" end if
    return std.llm.Model(handle, device, _modelGpuBytes(handle), 0, false)
  end function

  function newSession(contextTokens = 2048)
    batchTokens = 512
    if batchTokens > contextTokens then batchTokens = contextTokens end if
    return this.newSessionWithOptions(contextTokens, batchTokens, 0)
  end function

  function attachProjector(path)
    if this.closed then return _error("model is closed") end if
    if typeof(path) != "string" or len(path) == 0 then return _error("projector path must be non-empty") end if
    if _modelAttachProjector(this.handle, path) == 0 then return _nativeError("could not attach projector") end if
    return true
  end function

  function supportsVision()
    if this.closed then return false end if
    return _modelSupportsVision(this.handle) != 0
  end function

  function chatTemplate()
    if this.closed then return _error("model is closed") end if
    size = _modelChatTemplate(this.handle, void, 0)
    if size < 0 or size > 1000000 then return _error("invalid chat template") end if
    output = bytes(size)
    if _modelChatTemplate(this.handle, output, size) != size then return _error("could not copy chat template") end if
    return decode(output)
  end function

  function supportsAudio()
    if this.closed then return false end if
    return _modelSupportsAudio(this.handle) != 0
  end function

  function newSessionWithOptions(contextTokens, batchTokens, threads)
    if this.closed then return _error("model is closed") end if
    if typeof(contextTokens) != "int" or contextTokens < 64 or contextTokens > 131072 then
      return _error("contextTokens must be between 64 and 131072")
    end if
    if typeof(batchTokens) != "int" or batchTokens < 0 or batchTokens > contextTokens then return _error("invalid batchTokens") end if
    if typeof(threads) != "int" or threads < 0 or threads > 256 then return _error("threads must be between 0 and 256") end if
    if batchTokens == 0 then
      batchTokens = 512
      if batchTokens > contextTokens then batchTokens = contextTokens end if
    end if
    handle = _sessionOpenEx(this.handle, contextTokens, batchTokens, threads)
    if handle == 0 then return _nativeError("could not create the model session") end if
    this.activeSessions = this.activeSessions + 1
    return std.llm.Session(handle, this, false)
  end function

  function close()
    if this.closed then return true end if
    if this.activeSessions > 0 then return _error("close model sessions first") end if
    if _modelClose(this.handle) == 0 then return _nativeError("could not close model") end if
    this.handle = 0
    this.closed = true
    return true
  end function
end struct

/// Usage for the most recent generation. Times include prompt evaluation.
struct GenerationStats
  promptTokens
  outputTokens
  reusedTokens
  elapsedMs
  firstTokenMs
  finishReason
end struct

/// One inference context. Separate sessions can share a loaded model.
struct Session
  handle
  model
  closed

  function configure(timeoutMs = 0, stopSequences = [])
    if this.closed then return _error("session is closed") end if
    if typeof(timeoutMs) != "int" or timeoutMs < 0 or timeoutMs > 3600000 then return _error("timeoutMs must be 0..3600000") end if
    if typeof(stopSequences) != "array" or len(stopSequences) > 16 then return _error("stopSequences must be an array of at most 16 strings") end if
    if _sessionSetTimeout(this.handle, timeoutMs) == 0 then return _nativeError("could not set timeout") end if
    _sessionClearStops(this.handle)
    if len(stopSequences) > 0 then
      for i = 0 to len(stopSequences) - 1
        stop = stopSequences[i]
        if typeof(stop) != "string" or len(stop) == 0 or len(stop) > 128 then
          _sessionClearStops(this.handle)
          return _error("invalid stop sequence")
        end if
        if _sessionAddStop(this.handle, stop) == 0 then
          _sessionClearStops(this.handle)
          return _nativeError("could not add stop sequence")
        end if
      end for
    end if
    return true
  end function

  function generate(prompt, maxTokens = 64)
    return this.generateWithOptions(prompt, maxTokens, 0.0, 40, 0.95, 0, 1.0)
  end function

  function generateWithOptions(prompt, maxTokens, temperature, topK, topP, seed, repeatPenalty)
    if this.closed then return _error("session is closed") end if
    if typeof(prompt) != "string" then return _error("prompt must be a string") end if
    if typeof(maxTokens) != "int" or maxTokens < 1 or maxTokens > 8192 then
      return _error("maxTokens must be between 1 and 8192")
    end if
    if (typeof(temperature) != "float" and typeof(temperature) != "int") or temperature < 0 or temperature > 5 then return _error("temperature must be between 0 and 5") end if
    if typeof(topK) != "int" or topK < 0 or topK > 100000 then return _error("topK must be between 0 and 100000") end if
    if (typeof(topP) != "float" and typeof(topP) != "int") or topP <= 0 or topP > 1 then return _error("topP must be greater than 0 and at most 1") end if
    if typeof(seed) != "int" or seed < 0 or seed > 4294967295 then return _error("seed must be a uint32") end if
    if (typeof(repeatPenalty) != "float" and typeof(repeatPenalty) != "int") or repeatPenalty <= 0 or repeatPenalty > 5 then return _error("repeatPenalty must be greater than 0 and at most 5") end if
    size = _sessionGenerateEx(this.handle, prompt, maxTokens, temperature, topK, topP, seed, repeatPenalty)
    if size < 0 then return _nativeError("model generation failed") end if
    output = bytes(size)
    if _sessionResult(this.handle, output, size) != size then return _error("could not copy the generated text") end if
    result = decode(output)
    if result is void then return _error("generated text is not valid UTF-8") end if
    return result
  end function

  function begin(prompt, maxTokens = 64)
    return this.beginWithOptions(prompt, maxTokens, 0.0, 40, 0.95, 0, 1.0)
  end function

  function beginWithOptions(prompt, maxTokens, temperature, topK, topP, seed, repeatPenalty)
    if this.closed then return _error("session is closed") end if
    if typeof(prompt) != "string" or typeof(maxTokens) != "int" or maxTokens < 1 or maxTokens > 8192 then return _error("invalid prompt or maxTokens") end if
    if (typeof(temperature) != "float" and typeof(temperature) != "int") or temperature < 0 or temperature > 5 then return _error("invalid temperature") end if
    if typeof(topK) != "int" or topK < 0 or topK > 100000 then return _error("invalid topK") end if
    if (typeof(topP) != "float" and typeof(topP) != "int") or topP <= 0 or topP > 1 then return _error("invalid topP") end if
    if typeof(seed) != "int" or seed < 0 or seed > 4294967295 then return _error("invalid seed") end if
    if (typeof(repeatPenalty) != "float" and typeof(repeatPenalty) != "int") or repeatPenalty <= 0 or repeatPenalty > 5 then return _error("invalid repeatPenalty") end if
    if _sessionBegin(this.handle, prompt, maxTokens, temperature, topK, topP, seed, repeatPenalty) != 0 then return _nativeError("could not start generation") end if
    return true
  end function

  /// Returns the next UTF-8 text piece, or void after completion or cancellation.
  function nextPiece()
    if this.closed then return _error("session is closed") end if
    status = _sessionNext(this.handle)
    if status < 0 then return _nativeError("generation step failed") end if
    if status == 0 then return end if
    size = _sessionPiece(this.handle, void, 0)
    if size < 0 or size > 65536 then return _error("invalid generated piece") end if
    output = bytes(size)
    if _sessionPiece(this.handle, output, size) != size then return _error("could not copy generated piece") end if
    piece = decode(output)
    if piece is void then return _error("generated piece is not UTF-8") end if
    return piece
  end function

  function cancel()
    if this.closed then return _error("session is closed") end if
    _sessionCancel(this.handle)
    return true
  end function

  function resultText()
    if this.closed then return _error("session is closed") end if
    size = _sessionResult(this.handle, void, 0)
    if size < 0 then return _error("invalid generation result") end if
    output = bytes(size)
    if _sessionResult(this.handle, output, size) != size then return _error("could not copy generation result") end if
    result = decode(output)
    if result is void then return _error("generated text is not UTF-8") end if
    return result
  end function

  function lastReusedTokens()
    if this.closed then return _error("session is closed") end if
    return _sessionReused(this.handle)
  end function

  function stats()
    if this.closed then return _error("session is closed") end if
    reasonCode = _sessionFinishReason(this.handle)
    reason = "none"
    if reasonCode == 1 then reason = "eog" end if
    if reasonCode == 2 then reason = "max_tokens" end if
    if reasonCode == 3 then reason = "stop" end if
    if reasonCode == 4 then reason = "cancel" end if
    if reasonCode == 5 then reason = "timeout" end if
    if reasonCode == 6 then reason = "error" end if
    return GenerationStats(_sessionPromptTokens(this.handle), _sessionOutputTokens(this.handle), _sessionReused(this.handle), _sessionElapsedMs(this.handle), _sessionFirstTokenMs(this.handle), reason)
  end function

  function clearMedia()
    if this.closed then return _error("session is closed") end if
    _sessionMediaClear(this.handle)
    return true
  end function

  function addMedia(path)
    if this.closed then return _error("session is closed") end if
    if typeof(path) != "string" or len(path) == 0 then return _error("media path must be non-empty") end if
    if _sessionMediaAdd(this.handle, path) == 0 then return _nativeError("could not add media") end if
    return true
  end function

  function close()
    if this.closed then return true end if
    handle = this.handle
    this.handle = 0
    this.closed = true
    _sessionClose(handle)
    this.model.activeSessions = this.model.activeSessions - 1
    return true
  end function
end struct
