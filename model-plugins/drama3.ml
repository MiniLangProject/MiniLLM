// SPDX-License-Identifier: Apache-2.0
package minillm.models.drama3

function describe(api)
  register = api("generator")
  generator = api("generatorVariant")
  assets = api("manifestAssets")
  infer = api("speech.drama3")
  return register("drama3", [
    generator("drama3", "Fish Audio Drama 3", ".wav", assets(["drama3"]), 0, false, false, infer, 50)
  ])
end function

@[MiniLLM.ModelPlugin(1, "drama3")]
function createPlugin()
  return describe
end function
