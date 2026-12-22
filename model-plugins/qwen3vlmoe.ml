// SPDX-License-Identifier: Apache-2.0
package minillm.models.qwen3vlmoe

function describe(api)
  register = api("decoder")
  preset = api("compatibilityPreset")
  createLoader = api("textLoader")
  read = api("qwen.readDense")
  loader = createLoader("qwen3vlmoe", "Qwen3-VL MoE", function(file) => read(file, "qwen3vlmoe", false), void, false)
  return register("qwen3vlmoe", loader, [
    preset("Qwen3-VL MoE 30B · Q4_K_M (Text)", "Qwen/Qwen3-VL-30B-A3B-Instruct-GGUF", "Qwen3VL-30B-A3B-Instruct-Q4_K_M.gguf", "", "f54435e6cc31258f04b0969105c3f6badb197931", "", "", 100)
  ])
end function

@[MiniLLM.ModelPlugin(1, "qwen3vlmoe")]
function createPlugin()
  return describe
end function
