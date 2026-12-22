// SPDX-License-Identifier: Apache-2.0
package minillm.models.qwen3next

function describe(api)
  register = api("decoder")
  preset = api("compatibilityPreset")
  createLoader = api("textLoader")
  read = api("qwen.read")
  loader = createLoader("qwen3next", "Qwen3 Next", function(file) => read(file, "qwen3next"), void, true)
  return register("qwen3next", loader, [
    preset("Qwen3 Next 80B · Q4_K_M", "Qwen/Qwen3-Next-80B-A3B-Instruct-GGUF", "Qwen3-Next-80B-A3B-Instruct-Q4_K_M.gguf", "", "4c8630cf7af926a9c5095cb4bbbbc65d36e20f77", "", "", 110)
  ])
end function

@[MiniLLM.ModelPlugin(1, "qwen3next")]
function createPlugin()
  return describe
end function
