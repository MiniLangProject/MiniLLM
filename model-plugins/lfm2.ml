// SPDX-License-Identifier: Apache-2.0
package minillm.models.lfm2

function describe(api)
  register = api("decoder")
  preset = api("compatibilityPreset")
  createLoader = api("textLoader")
  read = api("lfm2.read")
  loader = createLoader("lfm2", "LFM2", read, void, true)
  return register("lfm2", loader, [
    preset("LFM2 350M · Q4_K_M", "LiquidAI/LFM2-350M-GGUF", "LFM2-350M-Q4_K_M.gguf", "", "8fdc9d526b7ed346b19257551b05816c7912ecc2", "", "", 120)
  ])
end function

@[MiniLLM.ModelPlugin(1, "lfm2")]
function createPlugin()
  return describe
end function
