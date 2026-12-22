// SPDX-License-Identifier: Apache-2.0
package minillm.models.mistral3

function describe(api)
  register = api("decoder")
  preset = api("preset")
  createLoader = api("textLoader")
  read = api("llama.read")
  loader = createLoader("mistral3", "Mistral 3", function(file) => read(file, "mistral3"), api("gpu.decoder"), false)
  return register("mistral3", loader, [
    preset("Devstral Small 2 24B · Q4_K_M (Chat)", "bartowski/mistralai_Devstral-Small-2-24B-Instruct-2512-GGUF", "mistralai_Devstral-Small-2-24B-Instruct-2512-Q4_K_M.gguf", "", "027695770ae1de77c2f6fb19f8e1ba9d65fcd15d", "Chat, Tool Calls", "", 60)
  ])
end function

@[MiniLLM.ModelPlugin(1, "mistral3")]
function createPlugin()
  return describe
end function
