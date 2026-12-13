// Opt-in native GPU inference smoke test for Qwen3.5-2B Q4_K_M.
import std.llm as llm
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
  try(model.close())
  try(model.close())
  cpuModel = try(llm.Model.open(args[0], false, 0))
  if cpuModel.device != "CPU" or cpuModel.gpuBytesEstimate != 0 then return error(1783, "CPU placement setting was ignored") end if
  try(cpuModel.close())
  print "LLM NATIVE [OK]"
end function
