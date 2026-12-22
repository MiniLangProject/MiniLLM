// SPDX-License-Identifier: Apache-2.0
package minillm.models.gpt_oss

function describe(api)
  register = api("decoder")
  preset = api("preset")
  createLoader = api("textLoader")
  read = api("gptOss.read")
  loader = createLoader("gpt-oss", "OpenAI gpt-oss", read, api("gpu.decoder"), false)
  return register("gpt_oss", loader, [
    preset("OpenAI gpt-oss-20b · MXFP4", "ggml-org/gpt-oss-20b-GGUF", "gpt-oss-20b-MXFP4.gguf", "", "main", "Chat, Reasoning, Tool Calls", "", 20)
  ])
end function

@[MiniLLM.ModelPlugin(1, "gpt_oss")]
function createPlugin()
  return describe
end function
