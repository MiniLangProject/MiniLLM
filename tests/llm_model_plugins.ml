// SPDX-License-Identifier: Apache-2.0
import std.llm_model_plugins as plugins
import std.llm_loaders as loaders
import std.llm_generation as generation
import std.string as strings

struct Header
  architecture
  chatTemplate

  function scalar(key, fallback)
    if key == "general.architecture" then return this.architecture end if
    if key == "tokenizer.chat_template" then return this.chatTemplate end if
    return fallback
  end function
end struct

function main(args)
  registry = plugins.installed()
  if len(registry.failures) != 0 then return error(1808, strings.join(registry.failures, "\n")) end if
  for each id in ["drama3", "flux3", "gpt_oss", "lfm2", "llama", "llama4", "mistral3", "nemotron",
      "qwen3", "qwen35", "qwen3_asr", "qwen3next", "qwen3vlmoe", "sd35"]
    model = registry.byId.get(id)
    if model is void then return error(1808, "Missing model plugin: " + id) end if
    if len(model.loaders) != 0 and len(model.presets) == 0 then return error(1808, "Missing downloads: " + id) end if
    for each preset in model.presets
      if not strings.endsWith(preset.downloadUrl(), "/" + preset.filename) then return error(1808, "Invalid download: " + id) end if
    end for
  end for
  for each architecture in ["gpt-oss", "lfm2", "llama", "llama4", "mistral3", "qwen3", "qwen35", "qwen3next", "qwen3vlmoe"]
    loader = loaders.find(Header(architecture, ""))
    if loader is void or loader.architecture != architecture then return error(1808, "Missing decoder: " + architecture) end if
  end for
  asr = loaders.find(Header("qwen3vl", "<asr_text>"))
  if asr is void or asr.media != "audio" or loaders.find(Header("qwen3vl", "ordinary vision template")) is not void then
    return error(1808, "ASR decoder must only recognize the supported qwen3vl variant.")
  end if
  for each key in ["sd35", "sd35-int8", "flux3", "flux3-int8", "drama3"]
    model = generation.find(key)
    if model is void or len(model.assets) != len(model.weights) or len(model.weights) < 1 then
      return error(1808, "Missing generator downloads: " + key)
    end if
  end for
  speech = plugins.streamingSpeech("nemotron")
  if len(speech.assets) != 2 then return error(1808, "Nemotron assets are incomplete.") end if
#if TARGET_OS == "windows"
  if speech.open is void then return error(1808, "Nemotron Windows hook is missing.") end if
#endif
  print "Model plugins [OK]"
  return 0
end function
