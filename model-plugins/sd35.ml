// SPDX-License-Identifier: Apache-2.0
package minillm.models.sd35

function describe(api)
  register = api("generator")
  generator = api("generatorVariant")
  manifestAssets = api("manifestAssets")
  sample = api("image.sd35")
  infer = void
  if sample is not void then
    infer = function(graph, job, root, seed, sink, progress) => sample(graph, job, root, seed, progress)
  end if
  assets = manifestAssets(["sd35"])
  return register("sd35", [
    generator("sd35", "Stable Diffusion 3.5 Medium", ".png", assets, 28, false, false, infer, 10),
    generator("sd35-int8", "Stable Diffusion 3.5 Medium INT8", ".png", assets, 28, true, false, infer, 20)
  ])
end function

@[MiniLLM.ModelPlugin(1, "sd35")]
function createPlugin()
  return describe
end function
