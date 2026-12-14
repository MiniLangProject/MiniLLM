// Opt-in native GPU inference smoke test for Qwen3.5-2B Q4_K_M.
import std.llm as llm
import std.llm_chat as chat
import std.llm_llama_cpu as llama
import std.llm_qwen_gpu as gpu
import std.llm_settings as cfg
import std.string as strings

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
  if conversation.session.executionBackend() != "vulkan-graph" then return error(1783, "dense decoder did not select the Vulkan graph") end if
  prompt = "The capital of Germany is Berlin. Name the city from this sentence only. /no_think"
  first = conversation.send(prompt)
  if not strings.contains(first.text, "Berlin") then return error(1783, "dense Vulkan decoder missed the expected answer") end if
  verified = checkGraph(conversation.model.handle)
  conversation.close()
  return verified
end function

function main(args)
  if len(args) < 1 then
    print "usage: llm_native_smoke MODEL.gguf"
    return
  end if
  model = try(llm.Model.open(args[0], true))
  print "device=" + model.device
  print "gpuBytesEstimate=" + model.gpuBytesEstimate
  if model.device == "CPU" or model.gpuBytesEstimate <= 0 then
    return error(1783, "model was not allocated on the GPU")
  end if
  session = try(model.newSession(256))
  if session.executionBackend() != "vulkan-graph" then return error(1783, "Qwen3.5 did not select the Vulkan graph") end if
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
  verified = checkRewind(model)
  graph = checkGraph(model.handle)
  try(model.close())
  try(model.close())
  cpuModel = try(llm.Model.open(args[0], false, 0))
  if cpuModel.device != "CPU" or cpuModel.gpuBytesEstimate != 0 then return error(1783, "CPU placement setting was ignored") end if
  try(cpuModel.close())
  for i = 1 to len(args) - 1
    verified = checkDenseGraph(args[i])
  end for
  print "LLM NATIVE [OK]"
end function
