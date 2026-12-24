// SPDX-License-Identifier: Apache-2.0
package minillm.models.qwen3_asr

function describe(api)
  register = api("decoder")
  preset = api("preset")
  createLoader = api("loader")
  read = api("qwen.readDense")
  scalarContains = api("gguf.scalarContains")
  recognize = function(file) => scalarContains(file, "tokenizer.chat_template", "<asr_text>")
  decoder = function(file) => read(file, "qwen3vl", true)
  loader = createLoader("qwen3vl", "Qwen3 ASR", recognize, decoder, api("gpu.decoder"), false,
    "audio", "clip.audio.projector_type", "clip.has_audio_encoder", "qwen3a", "clip.audio.projection_dim", api("gpu.qwenAudio"))
  return register("qwen3_asr", loader, [
    preset("Qwen3 ASR 0.6B · Q8_0 (Audio)", "ggml-org/Qwen3-ASR-0.6B-GGUF", "Qwen3-ASR-0.6B-Q8_0.gguf", "mmproj-Qwen3-ASR-0.6B-Q8_0.gguf", "b98bf43", "", "Transkription", 80)
  ])
end function

@[MiniLLM.ModelPlugin(1, "qwen3_asr")]
function createPlugin()
  return describe
end function
