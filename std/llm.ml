/*
Copyright 2026 Nils Kopal

Licensed under the Apache License, Version 2.0 (the "License");
you may not use this file except in compliance with the License.
You may obtain a copy of the License at

http://www.apache.org/licenses/LICENSE-2.0
*/

// Public GGUF model and session API.
package std.llm

const LLM_ERROR = 1783

import std.llm_engine as engine
import std.llm_backend as backends

function _error(message)
  return error(LLM_ERROR, message)
end function

/// Enumerate device IDs and names. A GPU can appear under more than one backend.
function devices()
  return backends.devices()
end function

function deviceDiscovery()
  return backends.discover()
end function

struct Execution
  requestedBackend
  requestedDevice
  backend
  deviceId
  deviceName
  fallbackReason
end struct


/// A GGUF model resident in the current process. Call close() explicitly.
struct Model
  handle
  device
  gpuBytesEstimate
  activeSessions
  closed
  path
  requestedBackend
  requestedDevice
  requireGpu
  gpuLayers
  projectorPath

  static function open(path, requireGpu = false, gpuLayers = -1, backend = "auto", progress = void, device = "", projectorPath = "")
    if typeof(path) != "string" or len(path) == 0 then return _error("model path must be a non-empty string") end if
    if typeof(requireGpu) != "bool" then return _error("requireGpu must be bool") end if
    if typeof(gpuLayers) != "int" or gpuLayers < -1 or gpuLayers > 10000 then return _error("gpuLayers must be -1 or between 0 and 10000") end if
    if not backends.valid(backend) then return _error("invalid execution backend") end if
    requested = backends.validateDevice(backend, device)
    if typeof(projectorPath) != "string" then return _error("projectorPath must be text") end if
    if backend == "auto" and requireGpu and gpuLayers == 0 then return _error("GPU requested with no GPU layers") end if
    handle = try(engine.openEngine(path, requireGpu, gpuLayers, backend, progress, device, projectorPath))
    if typeof(handle) == "error" then return handle end if
    return std.llm.Model(handle, handle.device, handle.gpuBytes, 0, false, path, backend, device, requireGpu, gpuLayers, projectorPath)
  end function

  function execution()
    if this.closed then return _error("model is closed") end if
    return Execution(this.requestedBackend, this.requestedDevice, this.handle.backend, this.handle.deviceId, this.device, this.handle.fallbackReason)
  end function

  // Switch at an idle boundary. Failed selection leaves the previous model available.
  function selectDevice(backend, device)
    return this.selectDeviceWithProgress(backend, device, void)
  end function

  function selectDeviceWithProgress(backend, device, progress)
    if this.closed then return _error("model is closed") end if
    if this.activeSessions != 0 then return _error("close model sessions before switching devices") end if
    if this.requestedBackend == backend and this.requestedDevice == device then return this.execution() end if
    layers = this.gpuLayers
    if layers == 0 then layers = -1 end if
    replacement = try(Model.open(this.path, false, layers, backend, progress, device, this.projectorPath))
    if typeof(replacement) == "error" then return replacement end if
    this.handle.close()
    this.handle = replacement.handle
    this.device = replacement.device
    this.gpuBytesEstimate = replacement.gpuBytesEstimate
    this.requestedBackend = backend
    this.requestedDevice = device
    this.requireGpu = false
    this.gpuLayers = layers
    return this.execution()
  end function

  function newSession(contextTokens = 2048)
    batchTokens = 512
    if batchTokens > contextTokens then batchTokens = contextTokens end if
    return this.newSessionWithOptions(contextTokens, batchTokens, 0)
  end function

  function attachProjector(path)
    if this.closed then return _error("model is closed") end if
    if typeof(path) != "string" or len(path) == 0 then return _error("projector path must be non-empty") end if
    if this.activeSessions != 0 then return _error("attach the image projector before creating sessions") end if
    attached = try(this.handle.attachProjector(path))
    if typeof(attached) == "error" then return attached end if
    this.projectorPath = path
    this.gpuBytesEstimate = this.handle.gpuBytes
    return attached
  end function

  function supportsVision()
    if this.closed then return false end if
    return this.handle.mediaKind == "image"
  end function

  function chatTemplate()
    if this.closed then return _error("model is closed") end if
    return this.handle.model.template
  end function

  function supportsAudio()
    if this.closed then return false end if
    return this.handle.mediaKind == "audio"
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
    handle = try(engine.newGeneration(this.handle, contextTokens, batchTokens, threads))
    if typeof(handle) == "error" then
      if this.activeSessions != 0 or this.projectorPath != "" or this.requireGpu or this.requestedBackend != "auto" or this.requestedDevice != "" or this.handle.backend == "cpu" then return handle end if
      reason = this.device + ": " + handle.message
      fallback = try(engine.openEngine(this.path, false, 0, "cpu"))
      if typeof(fallback) == "error" then return handle end if
      retry = try(engine.newGeneration(fallback, contextTokens, batchTokens, threads))
      if typeof(retry) == "error" then fallback.close() return retry end if
      this.handle.close()
      this.handle = fallback
      this.handle.fallbackReason = reason
      this.device = fallback.device
      this.gpuBytesEstimate = 0
      handle = retry
    end if
    this.activeSessions = this.activeSessions + 1
    return std.llm.Session(handle, this, false)
  end function

  function close()
    if this.closed then return true end if
    if this.activeSessions > 0 then return _error("close model sessions first") end if
    this.handle.close()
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

  /// Actual execution backend and strategy for the session.
  function executionBackend()
    if this.closed then return _error("session is closed") end if
    return this.handle.backend
  end function

  function configure(timeoutMs = 0, stopSequences = [])
    if this.closed then return _error("session is closed") end if
    if typeof(timeoutMs) != "int" or timeoutMs < 0 or timeoutMs > 3600000 then return _error("timeoutMs must be 0..3600000") end if
    if typeof(stopSequences) != "array" or len(stopSequences) > 16 then return _error("stopSequences must be an array of at most 16 strings") end if
    for each stop in stopSequences
      if typeof(stop) != "string" or len(stop) == 0 or len(stop) > 128 then return _error("invalid stop sequence") end if
    end for
    this.handle.configure(timeoutMs, stopSequences)
    return true
  end function

  function setRepetitionStop(enabled)
    if this.closed then return _error("session is closed") end if
    if typeof(enabled) != "bool" then return _error("repetition stop must be a boolean") end if
    this.handle.stopOnRepetition = enabled
    return true
  end function

  function generate(prompt, maxTokens = 64)
    return this.generateWithOptions(prompt, maxTokens, 0.0, 40, 0.95, 0, 1.0)
  end function

  function generateWithOptions(prompt, maxTokens, temperature, topK, topP, seed, repeatPenalty)
    if this.closed then return _error("session is closed") end if
    started = this.beginWithOptions(prompt, maxTokens, temperature, topK, topP, seed, repeatPenalty)
    while true
      piece = this.nextPiece()
      if piece is void then break end if
    end while
    if this.handle.reason == "timeout" then return _error("generation timed out") end if
    if this.handle.reason == "cancel" then return _error("generation cancelled") end if
    return this.resultText()
  end function

  function begin(prompt, maxTokens = 64)
    return this.beginWithOptions(prompt, maxTokens, 0.0, 40, 0.95, 0, 1.0)
  end function

  function beginWithOptions(prompt, maxTokens, temperature, topK, topP, seed, repeatPenalty)
    if this.closed then return _error("session is closed") end if
    if typeof(prompt) != "string" or typeof(maxTokens) != "int" or maxTokens < 0 or maxTokens > 8192 then return _error("invalid prompt or maxTokens") end if
    if (typeof(temperature) != "float" and typeof(temperature) != "int") or temperature < 0 or temperature > 5 then return _error("invalid temperature") end if
    if typeof(topK) != "int" or topK < 0 or topK > 100000 then return _error("invalid topK") end if
    if (typeof(topP) != "float" and typeof(topP) != "int") or topP <= 0 or topP > 1 then return _error("invalid topP") end if
    if typeof(seed) != "int" or seed < 0 or seed > 4294967295 then return _error("invalid seed") end if
    if (typeof(repeatPenalty) != "float" and typeof(repeatPenalty) != "int") or repeatPenalty <= 0 or repeatPenalty > 5 then return _error("invalid repeatPenalty") end if
    return this.handle.begin(prompt, maxTokens, temperature, topK, topP, seed, repeatPenalty)
  end function

  /// Returns the next UTF-8 text piece, or void after completion or cancellation.
  function nextPiece()
    if this.closed then return _error("session is closed") end if
    return this.handle.next()
  end function

  function cancel()
    if this.closed then return _error("session is closed") end if
    if this.handle.ended < 0 then this.handle.finish("cancel") end if
    return true
  end function

  function resultText()
    if this.closed then return _error("session is closed") end if
    return this.handle.result
  end function

  function lastReusedTokens()
    if this.closed then return _error("session is closed") end if
    return this.handle.reused
  end function

  function stats()
    if this.closed then return _error("session is closed") end if
    generation = this.handle
    return GenerationStats(len(generation.prompt), generation.count, generation.reused, generation.elapsed(), generation.first, generation.reason)
  end function

  function clearMedia()
    if this.closed then return _error("session is closed") end if
    return this.handle.clearMedia()
  end function

  function addMedia(path)
    if this.closed then return _error("session is closed") end if
    if typeof(path) != "string" or len(path) == 0 then return _error("media path must be non-empty") end if
    return this.handle.addMedia(path)
  end function

  /// Attach up to 30 seconds of normalized mono samples at 16 kHz.
  function addAudioSamples(samples)
    if this.closed then return _error("session is closed") end if
    if typeof(samples) != "array" or len(samples) < 1 or len(samples) > 480000 then return _error("expected 1..480000 audio samples") end if
    return this.handle.addAudioSamples(samples)
  end function

  function close()
    if this.closed then return true end if
    handle = this.handle
    this.handle = 0
    this.closed = true
    handle.close()
    this.model.activeSessions = this.model.activeSessions - 1
    return true
  end function
end struct
