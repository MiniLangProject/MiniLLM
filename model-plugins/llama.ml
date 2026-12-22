// SPDX-License-Identifier: Apache-2.0
package minillm.models.llama

function describe(api)
  register = api("decoder")
  preset = api("preset")
  createLoader = api("textLoader")
  read = api("llama.read")
  loader = createLoader("llama", "Llama 3", function(file) => read(file, "llama"), api("gpu.decoder"), false)
  return register("llama", loader, [
    preset("Llama 3.2 1B · Q4_K_M (Chat)", "bartowski/Llama-3.2-1B-Instruct-GGUF", "Llama-3.2-1B-Instruct-Q4_K_M.gguf", "", "main", "", "", 70)
  ])
end function

@[MiniLLM.ModelPlugin(1, "llama")]
function createPlugin()
  return describe
end function
