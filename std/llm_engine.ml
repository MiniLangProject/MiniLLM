// SPDX-License-Identifier: Apache-2.0
package std.llm_engine

import std.bytes as raw
import std.llm_gguf as gguf
import std.llm_gpu_plan as gpuPlan
import std.llm_llama_cpu as llama
import std.llm_tokenizer as tokenizer
import std.llm_loaders as loaders
import std.ds.hashmap as map
import std.ds.list as lists
import std.concurrent.thread_pool as workers
import std.sort as sorting
import std.math as math
import std.random as random
import std.string as strings
import std.time as clock
import std.llm_backend as backends
#if defined(MLLM_CPU_AVX2)
import std.llm_packed_cpu as packedCpu
#endif
import std.fs as fs
#if defined(MLLM_MINILANG_VULKAN)
import std.llm_qwen_gpu as gpuDecoder
#endif

#if TARGET_OS == "windows"
extern function _activeProcessors(groups as u32) from "kernel32.dll" symbol "GetActiveProcessorCount" returns u32
#else
extern function _activeProcessors() from "libc.so.6" symbol "get_nprocs" returns i32
#endif

function _cpuWorkers()
#if TARGET_OS == "windows"
  available = _activeProcessors(65535)
#else
  available = _activeProcessors()
#endif
  // Quantized GEMV is bandwidth-sensitive. Allow explicit overrides for
  // workstations with more memory channels or tighter CPU budgets.
  return math.max(1, math.min(8, available))
end function

function _openModel(path, progress = void)
  file = try(gguf.open(path, progress))
  loader = try(loaders.find(file))
  if typeof(loader) == "error" then
    file.close()
    return loader
  end if
  if loader is void then
    architecture = try(file.scalar("general.architecture", ""))
    file.close()
    if typeof(architecture) == "error" then return architecture end if
    return error(1793, "unsupported MiniLang architecture or variant: " + architecture)
  end if
  readDecoder = loader.readDecoder
  separateOutput = file.tensors.has("output.weight")
  model = try(readDecoder(file))
  loadedBytes = file.readBytes
  closed = try(file.close())
  if typeof(model) == "error" then return model end if
  if typeof(closed) == "error" then return closed end if
  return [model, loader, loadedBytes, separateOutput]
end function

function open(path)
  opened = try(_openModel(path))
  if typeof(opened) == "error" then return opened end if
  return opened[0]
end function

function _cpuResident(model, separateOutput)
  total = 0
  if model.embedding.data is not void then total = total + len(model.embedding.data) end if
  if separateOutput and model.output.data is not void then total = total + len(model.output.data) end if
  for each layer in model.layers
    for each weights in layer.projections()
      if weights.data is not void then total = total + len(weights.data) end if
    end for
  end for
  return total
end function

struct Engine
  model
  compute
  device
  gpuBytes
  projector
  mediaKind
  loader
  backend
  splitMemory
  cpuBytes
  modelBytes
  projectorGpuBytes
  projectorCpuBytes
  deviceId = "cpu"
  fallbackReason = ""

  function attachProjector(path)
#if defined(MLLM_MINILANG_VULKAN) or defined(MLLM_MINILANG_CUDA) or defined(MLLM_MINILANG_OPENCL)
    openProjector = this.loader.openProjector
    if this.compute is void or openProjector is void then
      return error(1796, "media inference requires a compatible model and GPU")
    end if
    if this.projector is not void then return error(1796, "reopen the model before replacing its projector") end if
    before = this.compute.residentBytes
    this.projector = try(openProjector(path, this.compute, this.model))
    this.mediaKind = this.loader.media
    this.gpuBytes = this.compute.residentBytes
    this.projectorGpuBytes = math.max(0, this.gpuBytes - before)
    // The projector can retain a small host-side copy in addition to its GPU buffers.
    this.projectorCpuBytes = math.max(0, fs.fileSize(path) - this.projectorGpuBytes)
    return true
#else
    return error(1796, "multimodal inference requires a GPU build")
#endif
  end function

  function close()
    if this.compute is not void then this.compute.close() end if
    this.compute = void
    this.model = void
    this.projector = void
  end function
end struct

function _openOn(path, choice, gpuLayers, projectorPath, progress)
  compute = void
  if choice is not void then
    compute = backends.open(choice.backend, choice.ordinal)
  end if
  opened = try(_openModel(path, progress))
  if typeof(opened) == "error" then
    if compute is not void then compute.close() end if
    return opened
  end if
  model = opened[0]
  loader = opened[1]
  loadedBytes = opened[2]
  separateOutput = opened[3]
  if compute is not void then
    uploaded = try(model.upload(compute, gpuLayers, progress))
    if typeof(uploaded) == "error" then
      compute.close()
      return uploaded
    end if
    splitMemory = false
#if defined(MLLM_MINILANG_VULKAN)
    if choice.backend == "vulkan" and gpuLayers > 0 and gpuLayers < len(model.layers) and loader.openGraph is not void then
      splitMemory = gpuDecoder.prepareSplitWeights(model, compute)
    end if
#endif
    engine = Engine(model, compute, choice.displayName(), compute.residentBytes, void, "", loader, choice.backend, splitMemory,
      _cpuResident(model, separateOutput), loadedBytes, 0, 0, choice.id)
    if projectorPath != "" then
      if progress is not void then progress.projector(0, 1) end if
      attached = try(engine.attachProjector(projectorPath))
      if typeof(attached) == "error" then engine.close() return attached end if
      if progress is not void then progress.projector(1, 1) end if
    end if
    return engine
  end if
  if progress is not void then progress.cpuReady() end if
  return Engine(model, void, "CPU", 0, void, "", loader, "cpu", false, _cpuResident(model, separateOutput), loadedBytes, 0, 0)
end function

function openEngine(path, requireGpu, gpuLayers, requestedBackend = "auto", progress = void, deviceId = "", projectorPath = "")
  automatic = requestedBackend == "auto" and deviceId == ""
  if requestedBackend == "cpu" or deviceId == "cpu" or (automatic and gpuLayers == 0) then
    if projectorPath != "" then return error(1796, "The selected projector requires a compatible GPU") end if
    return _openOn(path, void, 0, "", progress)
  end if
  options = backends.candidates(requestedBackend, deviceId)
  failures = options.unavailable
  if gpuLayers == 0 then gpuLayers = -1 end if
  for each choice in options.devices
    result = try(_openOn(path, choice, gpuLayers, projectorPath, progress))
    if typeof(result) != "error" then return result end if
    failures = failures + [choice.displayName() + ": " + result.message]
    // GGUF format and filesystem errors apply to every backend.
    if result.code == 1793 and strings.startsWith(result.message, "unsupported MiniLang architecture") then return result end if
  end for
  reason = strings.join(failures, " | ")
  if reason == "" then reason = "No suitable GPU was found" end if
  if not automatic or requireGpu or projectorPath != "" then return error(1793, reason) end if
  result = try(_openOn(path, void, 0, "", progress))
  if typeof(result) == "error" then return result end if
  result.fallbackReason = reason
  return result
end function

struct MediaPrompt
  tokens
  rotary
  nextPosition
end struct

function _mediaPrompt(vocab, projector, mediaKind, prompt, paths, deadline)
  pieces = strings.split(prompt, "<__media__>")
  if len(pieces) != len(paths) + 1 then return error(1796, "media placeholders do not match attachments") end if
  startToken = "<|vision_start|>"
  endToken = "<|vision_end|>"
  if mediaKind == "audio" then
    startToken = "<|audio_start|>"
    endToken = "<|audio_end|>"
  end if
  values = lists.List.new()
  rotary = lists.List.new()
  position = 0
  for i = 0 to len(pieces) - 1
    if llama.prefillInterrupted(deadline) then return end if
    segment = pieces[i]
    if i != 0 then segment = endToken + segment end if
    if i < len(paths) then segment = segment + startToken end if
    tokenIds = vocab.tokenizeForPrompt(segment, true, deadline)
    if tokenIds is void then return end if
    for each id in tokenIds
      values.add(id)
      rotary.add(position)
      position = position + 1
    end for
    if i < len(paths) then
      source = paths[i]
      projection = void
      if typeof(source) == "array" then projection = projector.encodeSamplesForPrompt(source, deadline)
      else projection = projector.encodeForPrompt(source, deadline) end if
      if projection is void or llama.prefillInterrupted(deadline) then return end if
      if mediaKind == "audio" then
        for each embedding in projection.states
          values.add(embedding)
          rotary.add(position)
          position = position + 1
        end for
      else
        for j = 0 to len(projection.states) - 1
          values.add(projection.states[j])
          rotary.add([position, position + (j div projection.columns), position + (j % projection.columns)])
        end for
        position = position + math.max(projection.rows, projection.columns)
      end if
    end if
  end for
  return MediaPrompt(values.toArray(), rotary.toArray(), position)
end function

function _better(a, b)
  if a[1] == b[1] then return a[0] < b[0] end if
  return a[1] > b[1]
end function

function _siftWorst(candidates, index)
  rank = candidates[index]
  count = len(candidates)
  while index * 2 + 1 < count
    child = index * 2 + 1
    if child + 1 < count and _better(candidates[child], candidates[child + 1]) then child += 1 end if
    if not _better(rank, candidates[child]) then break end if
    candidates[index] = candidates[child]
    index = child
  end while
  candidates[index] = rank
end function

function _rankCandidates(logits, topK)
  count = len(logits)
  if topK > 0 then count = math.min(count, topK) end if
  candidates = array(count)
  for i = 0 to count - 1
    candidates[i] = [i, logits[i]]
  end for
  if count < len(logits) then
    // Keep only the best K candidates, with the worst retained token at the root.
    parent = count div 2 - 1
    while parent >= 0
      _siftWorst(candidates, parent)
      parent -= 1
    end while
    for i = count to len(logits) - 1
      score = logits[i]
      // Candidates arrive in token-ID order, so an equal later score loses.
      if score <= candidates[0][1] then continue end if
      candidates[0] = [i, score]
      _siftWorst(candidates, 0)
    end for
  end if
  return sorting.sortFastBy(candidates, _better)
end function

function _sample(logits, recent, temperature, topK, topP, penalty, rng)
  if penalty != 1.0 then
    seen = map.HashMap.new()
    start = recent.len() - 64
    if start < 0 then start = 0 end if
    for i = start to recent.len() - 1
      token = recent.get(i)
      if token < len(logits) and not seen.has(token) then
        seen.set(token, true)
        if logits[token] < 0 then
          logits[token] = logits[token] * penalty
        else
          logits[token] = logits[token] / penalty
        end if
      end if
    end for
  end if
  if temperature == 0 then return llama.greedy(logits) end if
  sorted = _rankCandidates(logits, topK)
  return _sampleRanked(sorted, len(sorted), temperature, topP, rng)
end function

function _sampleCompact(data, temperature, topK, topP, rng)
  candidates = array(raw.readU32LE(data, 0))
  for i = 0 to len(candidates) - 1
    offset = 8 + i * 8
    candidates[i] = [raw.readU32LE(data, offset), gguf.float32(raw.readU32LE(data, offset + 4))]
  end for
  sorted = sorting.sortFastBy(candidates, _better)
  return _sampleRanked(sorted, topK, temperature, topP, rng)
end function

function _sampleRanked(sorted, count, temperature, topP, rng)
  maximum = sorted[0][1]
  weights = array(count)
  sum = 0.0
  for i = 0 to count - 1
    value = math.exp((sorted[i][1] - maximum) / temperature)
    weights[i] = value
    sum = sum + value
  end for
  limit = topP * sum
  retained = 0.0
  keep = 0
  while keep < count and retained < limit
    retained = retained + weights[keep]
    keep = keep + 1
  end while
  sample = rng.nextFloat() * retained
  for i = 0 to keep - 1
    sample = sample - weights[i]
    if sample <= 0 then return sorted[i][0] end if
  end for
  return sorted[keep - 1][0]
end function

// Generated byte-level BPE tokens can end in the middle of a UTF-8 code point.
function _completePrefix(data)
  index = 0
  while index < len(data)
    first = data[index]
    width = 1
    if first >= 194 and first < 224 then width = 2
    else if first >= 224 and first < 240 then width = 3
    else if first >= 240 and first < 245 then width = 4
    else if first >= 128 then return error(1793, "invalid UTF-8 in generated token") end if
    if width > len(data) - index then return index end if
    j = 1
    while j < width
      if (data[index + j] & 192) != 128 then return error(1793, "invalid UTF-8 in generated token") end if
      j = j + 1
    end while
    index = index + width
  end while
  return index
end function

const REPEAT_WINDOW = 512
const MIN_REPEAT_TOKENS = 32
const MAX_REPEAT_PERIOD = 128
const REPEAT_CONFIRM_TOKENS = 8
const REPEAT_EMIT = 0
const REPEAT_HOLD = 1
const REPEAT_STOP = 2

struct RepetitionGuard
  tokens
  count
  period
  matched

  static function new()
    return RepetitionGuard(array(REPEAT_WINDOW), 0, 0, 0)
  end function

  function observe(token)
    last = this.count
    mask = REPEAT_WINDOW - 1
    tokens = this.tokens
    tokens[last & mask] = token
    this.count = last + 1
    if this.period > 0 then
      if tokens[(last - this.period) & mask] == token then
        this.matched = this.matched + 1
        if this.matched == REPEAT_CONFIRM_TOKENS then return REPEAT_STOP end if
        return REPEAT_HOLD
      end if
      this.period = 0
      this.matched = 0
    end if
    minimum = MIN_REPEAT_TOKENS - REPEAT_CONFIRM_TOKENS
    if this.count < minimum then return REPEAT_EMIT end if
    maxPeriod = math.min(MAX_REPEAT_PERIOD, this.count div 2)
    for period = 1 to maxPeriod
      if tokens[(last - period) & mask] != token then continue end if
      size = math.max(minimum, 2 * period)
      offset = 1
      while offset < size - period
        if tokens[(last - offset) & mask] != tokens[(last - offset - period) & mask] then break end if
        offset = offset + 1
      end while
      if offset == size - period then
        this.period = period
        break
      end if
    end for
    return REPEAT_EMIT
  end function
end struct

struct Generation
  decoder
  vocabulary
  context
  batchTokens
  timeout
  stops
  prompt
  history
  position
  nextToken
  limit
  limitReason
  temperature
  topK
  topP
  penalty
  rng
  started
  ended
  first
  count
  pendingBytes
  pendingText
  result
  reason
  projector
  mediaKind
  mediaPaths
  rotary
  nextPosition
  cached
  checkpoints
  reused
  backend
  deviceGraph
  stopOnRepetition
  repetition
  repetitionBytes

  function close()
    if this.deviceGraph then return this.decoder.close() end if
    if this.decoder.pool is not void then this.decoder.pool.close() end if
    this.decoder.close()
  end function

  function clearMedia()
    this.mediaPaths = []
    return true
  end function

  function addMedia(path)
    if this.projector is void then return error(1796, "attach a compatible projector first") end if
    if len(this.mediaPaths) >= 16 then return error(1796, "too many media files in prompt") end if
    this.mediaPaths = this.mediaPaths + [path]
    return true
  end function

  function addAudioSamples(samples)
    if this.mediaKind != "audio" then return error(1796, "attach a compatible audio projector first") end if
    return this.addMedia(samples)
  end function

  function _resetCache()
    this.decoder.reset()
    this.cached = lists.List.new()
    this.checkpoints = []
    return 0
  end function

  function _reuse(ids)
    if this.cached.len() == 0 then return this._resetCache() end if
    // The last prompt token must run again to provide logits for the new answer.
    limit = math.min(this.cached.len(), len(ids) - 1)
    prefix = 0
    while prefix < limit and ids[prefix] == this.cached.get(prefix)
      prefix = prefix + 1
    end while
    if prefix == 0 then return this._resetCache() end if
    if prefix == this.decoder.position then return prefix end if
    if this.decoder.canRewind() then
      moved = this.decoder.rewind(prefix, void)
      if moved == false then return this._resetCache() end if
    else
      selected = void
      for each entry in this.checkpoints
        if entry[0] <= prefix then selected = entry end if
      end for
      if selected is void then return this._resetCache() end if
      prefix = selected[0]
      moved = this.decoder.rewind(prefix, selected[1])
    end if
    retained = []
    for each entry in this.checkpoints
      if entry[0] <= prefix then retained = retained + [entry] end if
    end for
    this.checkpoints = retained
    this.cached = lists.List.new()
    for i = 0 to prefix - 1
      this.cached.add(ids[i])
    end for
    return prefix
  end function

  function _record(token)
    if len(this.rotary) != 0 then return true end if
    this.cached.add(token)
    position = this.cached.len()
    if position % 32 == 0 and not this.decoder.canRewind() then
      checkpoint = this.decoder.checkpoint()
      if checkpoint is not void then
        entries = this.checkpoints
        if len(entries) >= 4 then entries = [entries[1], entries[2], entries[3]] end if
        this.checkpoints = entries + [[position, checkpoint]]
      end if
    end if
    return true
  end function

  function configure(timeout, stops)
    this.timeout = timeout
    this.stops = stops
  end function

  function begin(prompt, limit, temperature, topK, topP, seed, penalty)
    this.started = clock.ticks()
    this.ended = -1
    this.reason = "none"
    this.first = -1
    this.count = 0
    this.prompt = []
    this.reused = 0
    this.pendingBytes = bytes(0)
    this.pendingText = ""
    this.result = ""
    this.repetition = void
    this.repetitionBytes = bytes(0)
    deadline = 0
    if this.timeout > 0 then deadline = this.started + this.timeout end if
    ids = void
    rotary = []
    nextPosition = 0
    if len(this.mediaPaths) == 0 then
      ids = this.vocabulary.tokenizeForPrompt(prompt, true, deadline)
    else
      prepared = _mediaPrompt(this.vocabulary, this.projector, this.mediaKind, prompt, this.mediaPaths, deadline)
      if prepared is not void then
        ids = prepared.tokens
        rotary = prepared.rotary
        nextPosition = prepared.nextPosition
      end if
    end if
    if this._interrupted() then return this._promptInterrupted() end if
    if ids is void or len(ids) == 0 then return error(1793, "prompt is empty") end if
    remaining = this.context - len(ids)
    if remaining < 1 or limit > remaining then
      return error(1793, "prompt and requested output exceed the session context")
    end if
    reused = 0
    if len(rotary) == 0 then reused = this._reuse(ids)
    else reused = this._resetCache() end if
    this.prompt = ids
    this.rotary = rotary
    this.nextPosition = nextPosition
    this.history = lists.List.new()
    if reused > 0 then
      for i = 0 to reused - 1
        this.history.add(ids[i])
      end for
    end if
    this.reused = reused
    this.position = reused
    this.nextToken = -1
    this.limit = limit
    this.limitReason = "max_tokens"
    if limit == 0 then
      this.limit = remaining
      this.limitReason = "context_limit"
    end if
    this.temperature = temperature
    this.topK = topK
    this.topP = topP
    this.penalty = penalty
#if defined(MLLM_CPU_AVX2)
    if this.backend == "cpu-avx2" then this.decoder.greedy = temperature == 0 and penalty == 1.0 end if
#endif
    if this.deviceGraph then
      this.decoder.greedy = temperature == 0 and penalty == 1.0
      this.decoder.sampleTopK = 0
      if temperature > 0 and penalty == 1.0 and topK > 0 and topK <= this.decoder.candidateLimit() then
        this.decoder.sampleTopK = topK
      end if
    end if
    this.rng = random.seeded(seed)
    if this.stopOnRepetition then this.repetition = RepetitionGuard.new() end if
    if this._interrupted() then return this._promptInterrupted() end if
    return true
  end function

  function _promptInterrupted()
    if this.reason == "cancel" then return error(1793, "generation cancelled") end if
    return error(1793, "generation timed out")
  end function

  function finish(reason)
    this.reason = reason
    this.ended = clock.ticks()
  end function

  function _interrupted()
    if threadStopRequested() then
      this.finish("cancel")
      return true
    end if
    if this.timeout == 0 then return false end if
    if clock.ticks() - this.started < this.timeout then return false end if
    this.finish("timeout")
    return true
  end function

  function _prefill(count)
    deadline = 0
    if this.timeout > 0 then deadline = this.started + this.timeout end if
    ready = void
    if len(this.rotary) != 0 and this.deviceGraph then
      ready = try(this.decoder.prefillAt(this.prompt, this.rotary, this.position, count, deadline))
    else
      ready = try(this.decoder.prefill(this.prompt, this.position, count, deadline))
    end if
    if typeof(ready) == "error" then
      invalidated = this._resetCache()
      return ready
    end if
    if not ready then
      invalidated = this._resetCache()
      interrupted = this._interrupted()
      return false
    end if
    for i = this.position to this.position + count - 1
      token = this.prompt[i]
      if typeof(token) == "int" then this.history.add(token) end if
      recorded = this._record(token)
    end for
    this.position = this.position + count
    return true
  end function

  function _takeText(flush)
    text = this.pendingText
    endAt = len(text)
    stopFound = false
    for each stop in this.stops
      index = strings.indexOf(text, stop, 0)
      if index >= 0 and index < endAt then
        endAt = index
        stopFound = true
      end if
    end for
    if stopFound then
      this.finish("stop")
    else if not flush then
      hold = 0
      for each stop in this.stops
        size = len(stop) - 1
        if size > len(text) then size = len(text) end if
        while size > hold
          if strings.endsWith(text, strings.substr(stop, 0, size)) then
            hold = size
            break
          end if
          size = size - 1
        end while
      end for
      endAt = endAt - hold
    end if
    piece = strings.substr(text, 0, endAt)
    this.pendingText = ""
    if this.reason == "none" then this.pendingText = strings.substr(text, endAt, len(text) - endAt) end if
    if piece == "" then return end if
    this.result = this.result + piece
    return piece
  end function

  function _repeatAction(token)
    guard = this.repetition
    if guard is void then return REPEAT_EMIT end if
    action = guard.observe(token)
    if guard.period > 0 and guard.matched == 0 then
      // Completing a structured tool call takes precedence over the chat loop guard.
      output = this.result + this.pendingText
      if strings.lastIndexOf(output, "<tool_call>") > strings.lastIndexOf(output, "</tool_call>") then guard.period = 0 end if
    end if
    return action
  end function

  function _decodePiece(piece)
    raw = this.pendingBytes + piece
    complete = _completePrefix(raw)
    this.pendingBytes = slice(raw, complete, len(raw) - complete)
    if complete > 0 then this.pendingText = this.pendingText + decode(slice(raw, 0, complete)) end if
  end function

  function _releaseRepeatBytes()
    if len(this.repetitionBytes) == 0 then return end if
    this._decodePiece(this.repetitionBytes)
    this.repetitionBytes = bytes(0)
  end function

  function next()
    if this.ended >= 0 then return this._takeText(true) end if
    while this.ended < 0
      if this._interrupted() then break end if
      logits = void
      if this.position < len(this.prompt) then
        text = len(this.rotary) == 0
        graph = this.deviceGraph
        if this.batchTokens > 1 and (text or graph) then
          count = math.min(this.batchTokens, len(this.prompt) - this.position - 1)
          // Recurrent checkpoints must describe the boundary at which the
          // batched decoder actually stopped, never a token inside the batch.
          if text and (graph or this.backend == "cpu-avx2") and not this.decoder.canRewind() then count = math.min(count, 32 - this.position % 32) end if
          if count > 1 then
            ready = this._prefill(count)
            if not ready then break end if
            continue
          end if
        end if
        token = this.prompt[this.position]
        if typeof(token) == "int" then this.history.add(token) end if
        this.position = this.position + 1
        if len(this.rotary) != 0 then
          logits = this.decoder.forwardAt(token, this.rotary[this.position - 1], this.position == len(this.prompt))
        else
          logits = this.decoder.forward(token, this.position == len(this.prompt))
          recorded = this._record(token)
        end if
        if this.position < len(this.prompt) then continue end if
      else
        if len(this.rotary) != 0 then
          logits = this.decoder.forwardAt(this.nextToken, this.nextPosition, true)
          this.nextPosition = this.nextPosition + 1
        else
          logits = this.decoder.forward(this.nextToken, true)
          recorded = this._record(this.nextToken)
        end if
      end if
      if this.ended >= 0 or this._interrupted() then break end if
      token = logits
      if logits is gpuPlan.CandidateLogits then
        token = _sampleCompact(logits.data, this.temperature, this.topK, this.topP, this.rng)
      else if typeof(logits) != "int" then
        token = _sample(logits, this.history, this.temperature, this.topK, this.topP, this.penalty, this.rng)
      end if
      if this.vocabulary.isEnding(token) then
        if this.vocabulary is tokenizer.Tokenizer and this.vocabulary.harmony and this.vocabulary.tokens[token] == "<|call|>" then
          this._releaseRepeatBytes()
          this._decodePiece(bytes("<|call|>"))
        end if
        this.finish("eog")
        break
      end if
      if this.first < 0 then this.first = clock.ticks() - this.started end if
      this.count = this.count + 1
      this.nextToken = token
      this.history.add(token)
      action = this._repeatAction(token)
      if action == REPEAT_STOP then
        this.repetitionBytes = bytes(0)
        this.finish("repetition")
        break
      end if
      raw = this.vocabulary.piece(token)
      if action == REPEAT_HOLD then this.repetitionBytes = this.repetitionBytes + raw
      else
        this._releaseRepeatBytes()
        this._decodePiece(raw)
      end if
      if this.count >= this.limit then
        this._releaseRepeatBytes()
        this.finish(this.limitReason)
      end if
      piece = this._takeText(this.ended >= 0)
      if piece is not void then return piece end if
    end while
    this._releaseRepeatBytes()
    return this._takeText(true)
  end function

  function elapsed()
    if this.started < 0 then return 0 end if
    ending = this.ended
    if ending < 0 then ending = clock.ticks() end if
    return ending - this.started
  end function
end struct

function newGeneration(engine, context, batchTokens, threads)
  decoder = void
  batch = 1
  backend = "cpu"
#if defined(MLLM_MINILANG_VULKAN) or defined(MLLM_MINILANG_CUDA) or defined(MLLM_MINILANG_OPENCL)
  if engine.compute is not void then
    backend = engine.backend + "-mixed"
    if engine.model.output.accelerator is not void then
      prefix = engine.backend
      if engine.splitMemory then prefix = prefix + "-split" end if
      backend = prefix + "-layerwise"
      openGraph = engine.loader.openGraph
      if openGraph is not void then
        accelerated = try(openGraph(engine.model, engine.compute, context, batchTokens))
        if typeof(accelerated) == "error" and engine.loader.architecture == "gpt-oss" then return accelerated end if
        if accelerated is not void and typeof(accelerated) != "error" then
          decoder = accelerated
          batch = decoder.batch
          backend = prefix + "-graph"
        end if
      end if
    end if
  end if
#endif
  reference = decoder is void
  if reference then
#if defined(MLLM_CPU_AVX2)
    if engine.compute is void and engine.projector is void and engine.loader is not void and engine.loader.architecture == "qwen35" and packedCpu.accepts(engine.model) then
      decoder = packedCpu.create(engine.model, context)
      backend = "cpu-avx2"
    end if
#endif
    if decoder is void then decoder = engine.model.newSession(context) end if
    if threads == 0 then threads = _cpuWorkers() end if
  end if
  if reference and threads > 1 then
    pool = try(workers.ThreadPool.new(threads))
    if typeof(pool) == "error" then decoder.close() return pool end if
    decoder.pool = pool
  end if
  if engine.compute is void then batch = math.min(batchTokens, math.max(1, 131072 div engine.model.width)) end if
  return Generation(decoder, engine.model.vocabulary, context, batch, 0, [], [], void, 0, -1, 0, "max_tokens", 0.0, 0, 1.0, 1.0, void, -1, 0, -1, 0, bytes(0), "", "", "none", engine.projector, engine.mediaKind, [], [], 0, lists.List.new(), [], 0, backend, not reference, false, void, bytes(0))
end function
