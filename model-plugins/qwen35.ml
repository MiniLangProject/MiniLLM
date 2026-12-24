// SPDX-License-Identifier: Apache-2.0
package minillm.models.qwen35

function describe(api)
  register = api("decoder")
  preset = api("preset")
  createLoader = api("loader")
  read = api("qwen.read")
  decoder = function(file) => read(file, "qwen35")
  loader = createLoader("qwen35", "Qwen3.5", void, decoder, api("gpu.decoder"), true,
    "image", "clip.projector_type", "clip.has_vision_encoder", "qwen3vl_merger", "clip.vision.projection_dim", api("gpu.qwenImage"))
  return register("qwen35", loader, [
    preset("Qwen3.5 2B · Q4_K_M (Chat + Bild)", "bartowski/Qwen_Qwen3.5-2B-GGUF", "Qwen_Qwen3.5-2B-Q4_K_M.gguf", "mmproj-Qwen_Qwen3.5-2B-bf16.gguf", "7d26695454df6de5fbcce2e58681e62dae06ce43", "Chat, Tool Calls", "Bildfragen", 10),
    preset("Qwen3.8 27B · IQ3_XXS", "bartowski/Qwen3.8-27B-GGUF", "Qwen3.8-27B-IQ3_XXS.gguf", "", "87410e7b9a5c21e6ca70c0c9cc5237de909fe621", "Chat", "", 30),
    preset("Qwen3.8 27B · Q3_K_M", "bartowski/Qwen3.8-27B-GGUF", "Qwen3.8-27B-Q3_K_M.gguf", "", "87410e7b9a5c21e6ca70c0c9cc5237de909fe621", "Chat", "", 40)
  ])
end function

@[MiniLLM.ModelPlugin(1, "qwen35")]
function createPlugin()
  return describe
end function
