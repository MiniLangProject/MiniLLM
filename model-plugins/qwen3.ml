// SPDX-License-Identifier: Apache-2.0
package minillm.models.qwen3

function describe(api)
  register = api("decoder")
  preset = api("preset")
  createLoader = api("textLoader")
  read = api("qwen.readDense")
  loader = createLoader("qwen3", "Qwen3", function(file) => read(file, "qwen3", false), api("gpu.decoder"), false)
  return register("qwen3", loader, [
    preset("Qwen3 14B · Q6_K (Chat)", "Qwen/Qwen3-14B-GGUF", "Qwen3-14B-Q6_K.gguf", "", "530227a7d994db8eca5ab5ced2fb692b614357fd", "Chat, Tool Calls", "", 50),
    preset("Qwen3 0.6B · Q5_0 (Chat)", "second-state/Qwen3-0.6B-GGUF", "Qwen3-0.6B-Q5_0.gguf", "", "9c1e90ceb7ee4dfe02235b861aa08f0640f89459", "Chat", "", 90)
  ])
end function

@[MiniLLM.ModelPlugin(1, "qwen3")]
function createPlugin()
  return describe
end function
