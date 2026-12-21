// SPDX-License-Identifier: Apache-2.0
// Model selection shared by GGUF inspection and the inference engine.
package std.llm_loaders

import std.llm_gguf as gguf
import std.ds.hashmap as map
import std.llm_llama_cpu as llama
import std.llm_qwen35_cpu as qwen
import std.llm_lfm2_cpu as lfm2
import std.llm_llama4_cpu as llama4
import std.llm_gpt_oss as oss
import std.llm_tokenizer as tokenizer
import std.math as math
import std.string as strings
#if defined(MLLM_MINILANG_VULKAN) or defined(MLLM_MINILANG_CUDA) or defined(MLLM_MINILANG_OPENCL)
import std.llm_qwen_gpu as gpu
import std.llm_qwen_vision as vision
import std.llm_qwen_audio as asr
#endif

struct Loader
  architecture
  name
  recognize
  readDecoder
  openGraph
  recurrent
  media
  projectorKey
  projectorFlag
  projectorType
  projectorDimension
  openProjector
end struct

function _isAsr(file)
  return strings.contains(file.scalar("tokenizer.chat_template", ""), "<asr_text>")
end function

function _readQwen35(file)
  return qwen.readModel(file, "qwen35")
end function

function _readQwen3(file)
  return qwen.readDenseModel(file, "qwen3", false)
end function

function _readLlama(file)
  return llama.readModel(file, "llama")
end function

function _readMistral(file)
  return llama.readModel(file, "mistral3")
end function

function _readAsr(file)
  return qwen.readDenseModel(file, "qwen3vl", true)
end function

function _readQwen3VlMoe(file)
  return qwen.readDenseModel(file, "qwen3vlmoe", false)
end function

function _readQwen3Next(file)
  return qwen.readModel(file, "qwen3next")
end function

function _readLfm2(file)
  return lfm2.readModel(file)
end function

function _readLlama4(file)
  return llama4.readModel(file)
end function

#if defined(MLLM_MINILANG_VULKAN) or defined(MLLM_MINILANG_CUDA) or defined(MLLM_MINILANG_OPENCL)
function _openImage(path, compute, model)
  if len(model.ropeSections) < 3 then return error(1796, "Qwen model lacks image position metadata") end if
  return vision.open(path, compute, model.width)
end function

function _openAudio(path, compute, model)
  return asr.open(path, compute, model.width)
end function
#endif

// Each entry owns the variant predicate and its decoder, graph and projector
// hooks. openGraph returns a decoder session with a batch size and greedy
// selection flag, or void if that session layout cannot run as a GPU graph.
function registered()
  graph = void
  image = void
  audio = void
#if defined(MLLM_MINILANG_VULKAN) or defined(MLLM_MINILANG_CUDA) or defined(MLLM_MINILANG_OPENCL)
  graph = gpu.open
  image = _openImage
  audio = _openAudio
#endif
  return [
    Loader("llama", "Llama 3", void, _readLlama, graph, false, "", "", "", "", "", void),
    Loader("mistral3", "Mistral 3", void, _readMistral, graph, false, "", "", "", "", "", void),
    Loader("qwen3", "Qwen3", void, _readQwen3, graph, false, "", "", "", "", "", void),
    Loader("gpt-oss", "OpenAI gpt-oss", void, oss.readModel, graph, false, "", "", "", "", "", void),
    Loader("qwen35", "Qwen3.5", void, _readQwen35, graph, true, "image", "clip.projector_type", "clip.has_vision_encoder", "qwen3vl_merger", "clip.vision.projection_dim", image),
    Loader("qwen3vl", "Qwen3 ASR", _isAsr, _readAsr, graph, false, "audio", "clip.audio.projector_type", "clip.has_audio_encoder", "qwen3a", "clip.audio.projection_dim", audio),
    Loader("qwen3vlmoe", "Qwen3-VL MoE", void, _readQwen3VlMoe, void, false, "", "", "", "", "", void),
    Loader("qwen3next", "Qwen3 Next", void, _readQwen3Next, void, true, "", "", "", "", "", void),
    Loader("lfm2", "LFM2", void, _readLfm2, void, true, "", "", "", "", "", void),
    Loader("llama4", "Llama 4", void, _readLlama4, void, false, "", "", "", "", "", void)
  ]
end function

function find(file)
  architecture = file.scalar("general.architecture", "")
  for each entry in registered()
    if entry.architecture != architecture then continue end if
    recognize = entry.recognize
    if recognize is void or recognize(file) then return entry end if
  end for
end function

struct Compatibility
  architecture
  loader
  formats
  problems
  fileBytes
  vramBytes
  context
end struct

function _integer(file, key, fallback, limit)
  value = file.scalar(key, fallback)
  if typeof(value) != "int" or value < 0 or value > limit then return 0 end if
  return value
end function

function _draftStart(file, entry)
  if entry is void or not entry.recurrent then return 256 end if
  blocks = _integer(file, entry.architecture + ".block_count", 0, 256)
  drafts = _integer(file, entry.architecture + ".nextn_predict_layers", 0, 256)
  if drafts == 0 or drafts >= blocks then return 256 end if
  return blocks - drafts
end function

function _usedTensor(name, draftStart)
  if draftStart == 256 or not strings.startsWith(name, "blk.") then return true end if
  suffix = strings.split(name, ".")
  index = toNumber(suffix[1])
  return typeof(index) != "int" or index < draftStart
end function

function _tensorInfo(file, entry, projector)
  draftStart = _draftStart(file, entry)
  hasOutput = not projector and file.tensors.has("output.weight")
  seen = map.HashMap.new()
  formats = []
  unsupported = []
  oversized = 0
  resident = 0
  for each name in file.tensors.keysArray()
    if not _usedTensor(name, draftStart) then continue end if
    tensor = file.tensors.get(name)
    format = gguf.tensorTypeName(tensor.kind)
    if not seen.has(tensor.kind) then
      seen.set(tensor.kind, true)
      formats = formats + [format]
      if tensor.byteCount <= 0 then unsupported = unsupported + [format] end if
    end if
    if tensor.byteCount > gguf.MAX_TENSOR_BYTES then oversized = oversized + 1 end if
    if tensor.byteCount <= gguf.MAX_TENSOR_BYTES and (not hasOutput or name != "token_embd.weight") then resident = resident + tensor.byteCount end if
  end for
  return [formats, unsupported, oversized, resident]
end function

function _decoderMemory(file, entry, context, weights)
  key = entry.architecture + "."
  blocks = _integer(file, key + "block_count", 0, 256)
  embedding = _integer(file, key + "embedding_length", 0, 16384)
  heads = _integer(file, key + "attention.head_count", 0, 256)
  if blocks == 0 or embedding == 0 or heads == 0 then return 0 end if
  kvHeads = _integer(file, key + "attention.head_count_kv", heads, 256)
  headWidth = _integer(file, key + "attention.key_length", embedding div heads, 512)
  if kvHeads == 0 or headWidth == 0 then return 0 end if
  full = blocks
  recurrentBytes = 0
  if entry.recurrent then
    blocks = math.min(blocks, _draftStart(file, entry))
    interval = _integer(file, key + "full_attention_interval", 4, blocks)
    stateWidth = _integer(file, key + "ssm.state_size", 0, 256)
    keyHeads = _integer(file, key + "ssm.group_count", 0, 128)
    valueHeads = _integer(file, key + "ssm.time_step_rank", 0, 128)
    convolution = _integer(file, key + "ssm.conv_kernel", 0, 32)
    if interval == 0 or stateWidth == 0 or keyHeads == 0 or valueHeads == 0 or convolution == 0 then return 0 end if
    full = blocks div interval
    ring = (convolution - 1) * (keyHeads * 2 + valueHeads) * stateWidth
    recurrence = valueHeads * stateWidth * stateWidth
    recurrentBytes = (blocks - full) * (ring + recurrence) * 4 * 5
  end if
  cache = full * context * kvHeads * headWidth * 8
  workspace = math.min(67108864, (context + 1) * heads * 32 * 4)
  return weights + cache + recurrentBytes + workspace
end function

function inspect(file, context, projector)
  architecture = file.scalar("general.architecture", "")
  entry = find(file)
  kinds = _tensorInfo(file, entry, false)
  problems = []
  if entry is void then
    problems = ["Kein MiniLLM-Loader für diese Architektur oder Variante."]
  else if not tokenizer.supports(file) then
    problems = ["Tokenizer wird von MiniLLM nicht unterstützt."]
  end if
  if len(kinds[1]) != 0 then problems = problems + ["Tensorformate nicht unterstützt: " + strings.join(kinds[1], ", ")] end if
  if kinds[2] > 0 then problems = problems + ["Tensorlimit von 1 GiB überschritten."] end if
  if _integer(file, "split.count", 1, 65535) > 1 then problems = problems + ["Dieses Modell besteht aus mehreren GGUF-Teilen."] end if
  if entry is void then return Compatibility(architecture, void, kinds[0], problems, file.fileSize, 0, context) end if
  key = entry.architecture + "."
  limit = _integer(file, key + "context_length", 0, 1048576)
  if limit > 0 and context > limit then problems = problems + ["Gewählter Kontext überschreitet das Modelllimit (" + str(limit) + ")."] end if
  vram = 0
  if len(problems) == 0 then vram = _decoderMemory(file, entry, context, kinds[3]) end if
  if projector is not void then
    projected = _tensorInfo(projector, void, true)
    if entry.media == "" or projector.scalar(entry.projectorKey, "") != entry.projectorType or not projector.scalar(entry.projectorFlag, false) or
        projector.scalar(entry.projectorDimension, 0) != _integer(file, key + "embedding_length", 0, 16384) then
      problems = problems + ["Projektor passt nicht zum Modell."]
    else if entry.media == "image" and not file.metadata.has(key + "rope.dimension_sections") then
      problems = problems + ["Dem Modell fehlen die Positionsdaten für Bildtokens."]
    else if entry.openProjector is void then
      problems = problems + ["Bild- und Audioverarbeitung benötigen einen GPU-Build."]
    else if len(projected[1]) > 0 or projected[2] > 0 then
      problems = problems + ["Projektor enthält ein nicht unterstütztes Tensorformat oder einen zu großen Tensor."]
    else if vram > 0 then
      vram = vram + projected[3]
    end if
  else if entry.media == "audio" then
    problems = problems + ["Für Transkription wird ein passender Audioprojektor benötigt."]
  end if
  return Compatibility(architecture, entry.name, kinds[0], problems, file.fileSize, vram, context)
end function
