// SPDX-License-Identifier: Apache-2.0
package std.llm_model_plugin_services

import std.llm_model_plugin as contract
import std.llm_generator_assets as assetManifest
import std.llm_llama_cpu as llama
import std.llm_qwen35_cpu as qwen
import std.llm_lfm2_cpu as lfm2
import std.llm_llama4_cpu as llama4
import std.llm_gpt_oss as oss
import std.string as strings
#if TARGET_OS == "windows"
import std.llm_nemotron_windows as nemotron
#endif
#if defined(MLLM_MINILANG_VULKAN) or defined(MLLM_MINILANG_CUDA) or defined(MLLM_MINILANG_OPENCL)
import std.llm_qwen_gpu as gpu
import std.llm_qwen_vision as vision
import std.llm_qwen_audio as asr
import std.llm_drama3 as drama
import std.llm_flux3 as flux
import std.llm_sd35 as sd
import std.path as paths
#endif

function _loader(arch, name, recognize, readDecoder, graph, recurrent, media, key, flag, kind, dimension, projector)
  return contract.Loader(arch, name, recognize, readDecoder, graph, recurrent, media, key, flag, kind, dimension, projector)
end function

function _preset(title, repo, filename, projector, revision, textTests, projectorTests, order)
  return contract.Preset(title, repo, filename, projector, revision, textTests, projectorTests, order, false)
end function

function _compatibilityPreset(title, repo, filename, projector, revision, textTests, projectorTests, order)
  return contract.Preset(title, repo, filename, projector, revision, textTests, projectorTests, order, true)
end function

function _asset(filename, url, sha256)
  return contract.Asset(filename, url, sha256)
end function

function _manifestAssets(groups)
  assets = []
  for each line in strings.split(assetManifest.csv(), "\n")
    columns = strings.split(line, ",")
    if len(columns) != 4 then continue end if
    for each group in groups
      if columns[0] == group then assets = assets + [_asset(columns[1], columns[2], columns[3])] end if
    end for
  end for
  return assets
end function

function _generator(key, name, extension, assets, steps, int8, recycleGraph, infer, order)
  weights = []
  for each asset in assets
    weights = weights + [asset.filename]
  end for
  return contract.Generator(key, name, extension, weights, steps, int8, recycleGraph, infer, assets, order)
end function

function _scalarContains(file, key, text)
  return strings.contains(file.scalar(key, ""), text)
end function

#if TARGET_OS == "windows"
function _nemotronOpen(folder)
  return nemotron.Recognizer.open(folder)
end function
#endif

#if defined(MLLM_MINILANG_VULKAN) or defined(MLLM_MINILANG_CUDA) or defined(MLLM_MINILANG_OPENCL)
function _image(path, compute, model)
  if len(model.ropeSections) < 3 then return error(1796, "Qwen model lacks image position metadata") end if
  return vision.open(path, compute, model.width)
end function

function _audio(path, compute, model)
  return asr.open(path, compute, model.width)
end function

function _speech(graph, job, root, seed, sink, progress)
  if progress is not void then progress.update(5, "Audiomodell vorbereiten") end if
  if graph.model is void then graph.load(paths.join(root, job.model.weights[0])) end if
  if progress is not void then progress.update(15, "Audio erzeugen (Schätzung)") end if
  return drama.synthesize(graph, job.prompt, seed, job.cpuExpertLayers, 960, sink, job.voice, job.reservedBytes, progress)
end function
#endif

// Plugins use registered functions from the current host rather than linking a
// second copy of the inference runtime or choosing a GPU backend themselves.
function lookup(name)
  if name == "loader" then return _loader end if
  if name == "textLoader" then return contract.textLoader end if
  if name == "preset" then return _preset end if
  if name == "compatibilityPreset" then return _compatibilityPreset end if
  if name == "decoder" then return contract.decoder end if
  if name == "generator" then return contract.generator end if
  if name == "generatorVariant" then return _generator end if
  if name == "asset" then return _asset end if
  if name == "manifestAssets" then return _manifestAssets end if
  if name == "streamingSpeech" then return contract.speech end if
#if TARGET_OS == "windows"
  if name == "nemotron.directory" then return nemotron.directory end if
  if name == "nemotron.installed" then return nemotron.installed end if
  if name == "nemotron.open" then return _nemotronOpen end if
#endif
  if name == "gguf.scalarContains" then return _scalarContains end if
  if name == "llama.read" then return llama.readModel end if
  if name == "qwen.read" then return qwen.readModel end if
  if name == "qwen.readDense" then return qwen.readDenseModel end if
  if name == "gptOss.read" then return oss.readModel end if
  if name == "lfm2.read" then return lfm2.readModel end if
  if name == "llama4.read" then return llama4.readModel end if
#if defined(MLLM_MINILANG_VULKAN) or defined(MLLM_MINILANG_CUDA) or defined(MLLM_MINILANG_OPENCL)
  if name == "gpu.decoder" then return gpu.open end if
  if name == "gpu.qwenImage" then return _image end if
  if name == "gpu.qwenAudio" then return _audio end if
  if name == "speech.drama3" then return _speech end if
  if name == "image.flux3" then return flux.sample end if
  if name == "image.sd35" then return sd.sample end if
#endif
end function
