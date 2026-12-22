// SPDX-License-Identifier: Apache-2.0
package minillm.models.nemotron

function describe(api)
  register = api("streamingSpeech")
  assets = api("manifestAssets")
  return register("nemotron", "Nemotron 3.5 · Live", "Windows x64",
    api("nemotron.directory"), api("nemotron.installed"), api("nemotron.open"), assets(["nemotron-runtime", "nemotron-model"]))
end function

@[MiniLLM.ModelPlugin(1, "nemotron")]
function createPlugin()
  return describe
end function
