// SPDX-License-Identifier: Apache-2.0
package minillm.models.llama4

function describe(api)
  register = api("decoder")
  preset = api("compatibilityPreset")
  createLoader = api("textLoader")
  read = api("llama4.read")
  loader = createLoader("llama4", "Llama 4", read, void, false)
  return register("llama4", loader, [
    preset("Llama 4 Scout · IQ2_XXS (Text)", "bartowski/meta-llama_Llama-4-Scout-17B-16E-Instruct-GGUF", "meta-llama_Llama-4-Scout-17B-16E-Instruct-IQ2_XXS.gguf", "", "91d32823a1855f7ca12919dffa86701254271eb9", "", "", 130)
  ])
end function

@[MiniLLM.ModelPlugin(1, "llama4")]
function createPlugin()
  return describe
end function
