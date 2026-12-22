// SPDX-License-Identifier: Apache-2.0
package minillm.models.flux3

function describe(api)
  register = api("generator")
  generator = api("generatorVariant")
  assets = api("manifestAssets")
  sample = api("image.flux3")
  infer = void
  if sample is not void then
    infer = function(graph, job, root, seed, sink, progress) => sample(graph, job, root, seed, progress)
  end if
  return register("flux3", [
    generator("flux3", "FLUX 3 Image Klein", ".png", assets(["flux3", "flux3-shared"]), 16, false, true, infer, 30),
    generator("flux3-int8", "FLUX 3 Image Klein INT8", ".png", assets(["flux3-int8", "flux3-shared"]), 16, true, true, infer, 40)
  ])
end function

@[MiniLLM.ModelPlugin(1, "flux3")]
function createPlugin()
  return describe
end function
