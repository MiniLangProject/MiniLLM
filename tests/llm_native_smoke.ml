// Opt-in native GPU inference smoke test for Qwen3.5-2B Q4_K_M.
import std.llm as llm
import std.llm_chat as chat
import std.llm_backend as backends
import std.llm_llama_cpu as llama
import std.llm_qwen_gpu as gpu
import std.llm_settings as cfg
import std.string as strings
import std.bytes as raw
import std.llm_gguf as gguf
import std.llm_tensor as tensor
import std.math as math

function checkRewind(model)
  decoder = model.handle.model.newSession(64)
  for each token in [31, 32, 33, 34]
    value = decoder.forward(token, false)
  end for
  saved = decoder.checkpoint()
  expected = decoder.forward(35, true)
  extra = decoder.forward(36, false)
  for i = 1 to 2
    rewound = decoder.rewind(4, saved)
    actual = decoder.forward(35, true)
    for j = 0 to len(expected) - 1
      if expected[j] != actual[j] then
        decoder.close()
        return error(1783, "Qwen rewind did not restore the full decoder state")
      end if
    end for
  end for
  decoder.close()
  return true
end function

function checkGraph(engine)
  decoder = gpu.open(engine.model, engine.compute, 128, 32)
  tokens = array(32)
  for i = 0 to 31
    tokens[i] = 31 + i
  end for
  prepared = decoder.prefill(tokens, 0, len(tokens), 0)
  saved = decoder.checkpoint()
  logits = decoder.forward(63, true)
  expected = llama.greedy(logits)
  decoder.greedy = true
  extra = decoder.forward(64, false)
  rewound = decoder.rewind(32, saved)
  replay = decoder.forward(63, true)
  reset = decoder.reset()
  for each token in tokens
    ignored = decoder.forward(token, false)
  end for
  individual = decoder.forward(63, true)
  decoder.close()
  if expected != replay or expected != individual then return error(1783, "GPU prefill, greedy selection or checkpoint replay changed the next token") end if
  return true
end function

function checkDenseGraph(path)
  settings = cfg.Settings.defaults(path)
  settings.contextTokens = 256
  settings.batchTokens = 64
  settings.maxTokens = 24
  conversation = chat.Chat.open(settings)
  if conversation.session.executionBackend() != backends.availableGpu() + "-graph" then return error(1783, "dense decoder did not select the GPU graph") end if
  prompt = "The capital of Germany is Berlin. Name the city from this sentence only. /no_think"
  first = conversation.send(prompt)
  if not strings.contains(first.text, "Berlin") then return error(1783, "dense GPU decoder missed the expected answer") end if
  verified = checkGraph(conversation.model.handle)
  conversation.close()
  return verified
end function

#if defined(MLLM_MINILANG_VULKAN)
function checkSplitGraph(path, prompt, expected, fullVram)
  model = llm.Model.open(path, true, 1)
  if model.handle.compute.systemMemoryCapacity() == 0 then return model.close() end if
  session = model.newSession(256)
  backend = session.executionBackend()
  answer = try(session.generate(prompt, 32))
  vram = model.gpuBytesEstimate
  session.close()
  model.close()
  if backend != "vulkan-split-graph" then return error(1783, "partial placement did not select the split-memory GPU graph") end if
  if vram >= fullVram then return error(1783, "system weights were counted as VRAM allocations") end if
  if typeof(answer) == "error" then return answer end if
  if answer != expected then return error(1783, "split-memory graph changed the greedy answer") end if
  print "split backend=" + backend
  return true
end function
#endif

function checkProjectionFormats(compute)
  width = 512
  rows = 5
  input = array(width)
  for col = 0 to width - 1
    input[col] = ((col * 7) % 17 - 8) * 0.125
  end for
  activation = tensor.packFloat32(input)
  for each kind in [gguf.TYPE_Q4_K, gguf.TYPE_Q5_K, gguf.TYPE_Q6_K]
    blockBytes = gguf.tensorLayout(kind)[1]
    rowBytes = blockBytes * 2
    data = bytes(rowBytes * rows)
    for i = 0 to len(data) - 1
      data[i] = (i * 73 + i div 13) & 255
    end for
    for block = 0 to rows * 2 - 1
      offset = block * blockBytes
      if kind == gguf.TYPE_Q6_K then
        raw.writeU16LE(data, offset + 208, 0x2000)
      else
        raw.writeU16LE(data, offset, 0x2800)
        raw.writeU16LE(data, offset + 2, 0x2400)
      end if
    end for
    reference = tensor.Matrix(width, rows, kind, rowBytes, data, void)
    expected = reference.multiply(input)
    prepared = compute.prepare(data, width, rows, kind)
    actual = try(prepared.multiplyBytes(activation))
    prepared.close()
    if typeof(actual) == "error" then return actual end if
    values = tensor.unpackFloat32(actual)
    for row = 0 to rows - 1
      if math.abs(expected[row] - values[row]) > 0.001 then
        return error(1783, "GPU projection differs from CPU for " + str(kind))
      end if
    end for
  end for
  return true
end function

function main(args)
  if len(args) < 1 then
    print "usage: llm_native_smoke MODEL.gguf"
    return
  end if
  model = try(llm.Model.open(args[0], true))
  if typeof(model) == "error" then return model end if
  print "device=" + model.device
  print "gpuBytesEstimate=" + model.gpuBytesEstimate
  if model.device == "CPU" or model.gpuBytesEstimate <= 0 then
    return error(1783, "model was not allocated on the GPU")
  end if
  session = try(model.newSession(256))
  if session.executionBackend() != backends.availableGpu() + "-graph" then return error(1783, "Qwen3.5 did not select the GPU graph") end if
  blocked = try(model.close())
  if typeof(blocked) != "error" then return error(1783, "model closed with an active session") end if
  prompt = "<|im_start|>system\nAnswer in one short sentence.<|im_end|>\n<|im_start|>user\nWhat is the capital of Germany?<|im_end|>\n<|im_start|>assistant\n"
  answer = try(session.generate(prompt, 32))
  print "answer=" + answer
  if len(answer) == 0 then return error(1783, "model returned no text") end if
  if strings.indexOf(answer, "Berlin", 0) < 0 then return error(1783, "Qwen3.5 did not answer the smoke prompt") end if
  repeated = try(session.generate(prompt, 32))
  if repeated != answer then return error(1783, "reset did not reproduce greedy output") end if
  tooLong = try(session.generate("The capital of Germany is", 256))
  if typeof(tooLong) != "error" then return error(1783, "context limit was ignored") end if
  try(session.close())
  try(session.close())
  if backends.availableGpu() == "vulkan" then verified = checkRewind(model) end if
  projection = checkProjectionFormats(model.handle.compute)
  graph = checkGraph(model.handle)
#if defined(MLLM_MINILANG_VULKAN)
  fullVram = model.gpuBytesEstimate
#endif
  try(model.close())
  try(model.close())
#if defined(MLLM_MINILANG_VULKAN)
  split = checkSplitGraph(args[0], prompt, answer, fullVram)
#endif
  cpuModel = try(llm.Model.open(args[0], false, 0))
  if cpuModel.device != "CPU" or cpuModel.gpuBytesEstimate != 0 then return error(1783, "CPU placement setting was ignored") end if
  try(cpuModel.close())
  if len(args) > 1 then
    for i = 1 to len(args) - 1
      verified = checkDenseGraph(args[i])
    end for
  end if
  print "LLM NATIVE [OK]"
end function
