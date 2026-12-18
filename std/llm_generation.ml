// SPDX-License-Identifier: Apache-2.0
// Local text-to-image and text-to-speech. No chat model or projector is loaded.
package std.llm_generation

#if defined(MLLM_MINILANG_VULKAN) or defined(MLLM_MINILANG_CUDA) or defined(MLLM_MINILANG_OPENCL)
import std.llm_generation_compute as compute
import std.llm_drama3 as drama
import std.llm_flux3 as flux
import std.llm_sd35 as sd
import std.llm_vae as vae
#endif
import std.llm_generation_media as generatedMedia
import std.math as math
import std.time as clock
import std.bytes as raw
import std.fs as fs
import std.io.file as files
import std.path as paths
import std.process as process
import std.string as strings
import std.uuid as uuid

#if TARGET_OS == "linux"
extern function _renameNew(oldDir as i32, source as cstr, newDir as i32, destination as cstr, flags as u32) from "libc.so.6" symbol "renameat2" returns i32
extern function _linkNew(source as cstr, destination as cstr) from "libc.so.6" symbol "link" returns i32
#endif

function _bad(message)
  return error(1802, message)
end function

function directory()
  root = process.environment("MINILLM_GENERATORS")
  if typeof(root) == "string" and root != "" then return paths.join(process.currentDirectory(), root) end if
  bin = paths.directoryName(process.executablePath())
  parent = paths.directoryName(bin)
  if paths.fileName(parent) == "build" then bin = parent end if
  return paths.join(bin, "generators")
end function

struct Generator
  key
  name
  extension
  weights
  steps

  function isFlux()
    return this.key == "flux3" or this.key == "flux3-int8"
  end function

  function usesInt8()
    return this.key == "flux3-int8" or this.key == "sd35-int8"
  end function

  function missing(root)
    for each name in this.weights
      path = paths.join(root, name)
      if not fs.isFile(path) then return path end if
    end for
    return ""
  end function
end struct

function catalog()
  sdFiles = ["sd3.5_medium_incl_clips_t5xxlfp8scaled.safetensors", "clip-merges.txt", "t5-tokenizer.json"]
  return [
    Generator("sd35", "Stable Diffusion 3.5 Medium", ".png", sdFiles, 28),
    Generator("sd35-int8", "Stable Diffusion 3.5 Medium INT8", ".png", sdFiles, 28),
    Generator("flux3", "FLUX 3 Image Klein", ".png", ["flux3-image-klein-Q4_0.gguf", "Qwen3VL-4B-Instruct-Q4_K_M.gguf", "flux2-vae.safetensors"], 16),
    Generator("flux3-int8", "FLUX 3 Image Klein INT8", ".png", ["flux3-image-klein-Q8_0.gguf", "Qwen3VL-4B-Instruct-Q4_K_M.gguf", "flux2-vae.safetensors"], 16),
    Generator("drama3", "Fish Audio Drama 3", ".wav", ["drama-3-backbone-8bit-experts-Q2_K.gguf"], 0)
  ]
end function

function find(key)
  for each model in catalog()
    if model.key == key then return model end if
  end for
end function

function _integer(value, low, high)
  return typeof(value) == "int" and value >= low and value <= high
end function

// Check the container before publishing a completed file. Read only the header
// and trailer, even for long speech recordings.
function _checkFile(file, job)
  size = file.size()
  if size < 45 then return false end if
  header = bytes(44, 0)
  file.readExactAt(0, header, 0, len(header))
  if job.model.extension == ".wav" then
    return slice(header, 0, 4) == bytes("RIFF") and raw.readU32LE(header, 4) + 8 == size and slice(header, 8, 8) == bytes("WAVEfmt ") and raw.readU32LE(header, 24) > 0
  end if
  tail = bytes(12, 0)
  file.readExactAt(size - 12, tail, 0, 12)
  return raw.toHex(slice(header, 0, 8)) == "89504e470d0a1a0a" and slice(header, 12, 4) == bytes("IHDR") and raw.readU32BE(header, 16) == job.width and raw.readU32BE(header, 20) == job.height and slice(tail, 4, 4) == bytes("IEND")
end function

function _publish(path, job)
  file = try(files.openRead(path))
  if typeof(file) == "error" then return _bad("Generator produced no output") end if
  valid = try(_checkFile(file, job))
  file.close()
  if typeof(valid) == "error" or not valid then return _bad("Invalid or incomplete " + job.model.extension + " output") end if
#if TARGET_OS == "windows"
  return files.atomicMove(path, job.output, false)
#else
  // RENAME_NOREPLACE prevents a concurrent publication or a dangling symlink
  // at the requested destination from being overwritten.
  if _renameNew(-100, path, -100, job.output, 1) == 0 then return true end if
  // WSL mounts may reject renameat2 flags. link also creates exclusively.
  if _linkNew(path, job.output) != 0 then return _bad("Cannot publish output: " + job.output) end if
  fs.delete(path)
  return true
#endif
end function

#if defined(MLLM_MINILANG_VULKAN) or defined(MLLM_MINILANG_CUDA) or defined(MLLM_MINILANG_OPENCL)
function _infer(g, job, root, seed, sink)
  if job.model.key == "drama3" then
    if g.model is void then g.load(paths.join(root, job.model.weights[0])) end if
    return drama.synthesize(g, job.prompt, seed, job.cpuExpertLayers, 960, sink, job.voice, job.reservedBytes)
  end if
  latents = 0
  if job.model.isFlux() then latents = flux.sample(g, job, root, seed)
  else latents = sd.sample(g, job, root, seed) end if
  data = vae.decode(g, job, latents)
  if job.model.isFlux() and g.cache is not void then g.swapModel() end if
  return data
end function
#endif

function available()
#if defined(MLLM_MINILANG_VULKAN) or defined(MLLM_MINILANG_CUDA) or defined(MLLM_MINILANG_OPENCL)
  return true
#else
  return false
#endif
end function

// Probe the selected OpenCL compiler and run real arithmetic without
// allocating a model-sized arena or requiring any downloaded weights.
function checkDevice()
#if defined(MLLM_MINILANG_VULKAN) or defined(MLLM_MINILANG_CUDA) or defined(MLLM_MINILANG_OPENCL)
  return compute.probe()
#else
  return _bad("This CPU build supports chat only. Install a GPU build for media generation.")
#endif
end function

// A single owner may reuse one graph. Images reuse conditioning, speech
// reuses weights and command bindings across independently sampled texts.
struct ImageSession
  graph
  root
  key
  prompt
  width
  height
  lastUse
  offload
  voice
  reservedBytes

  static function create()
    return ImageSession(void, "", "", "", 0, 0, 0, 0, "", -1)
  end function

  function close()
#if defined(MLLM_MINILANG_VULKAN) or defined(MLLM_MINILANG_CUDA) or defined(MLLM_MINILANG_OPENCL)
    if this.graph is not void then this.graph.close() end if
#endif
    this.graph = void
    this.prompt = ""
  end function

  function releaseIdle()
    if this.graph is not void and clock.ticks() - this.lastUse >= 60000 then this.close() end if
  end function

  function matches(job, root)
    if this.graph is void or this.root != root or this.key != job.model.key then return false end if
    if this.key == "drama3" then return this.offload == job.cpuExpertLayers and this.voice == job.voice and this.reservedBytes == job.reservedBytes end if
    return this.width == job.width and this.height == job.height and (this.prompt == job.prompt or this.graph.memory >= 15 * 1073741824)
  end function
end struct

function _generate(job, root, target, session, sink, stopSignal, started = -1)
#if defined(MLLM_MINILANG_VULKAN) or defined(MLLM_MINILANG_CUDA) or defined(MLLM_MINILANG_OPENCL)
  if started < 0 then started = clock.ticks() end if
  capacity = 128000000
  if job.model.extension == ".png" then
    pixels = job.width * job.height
    capacity = math.min(1000000000, math.max(160000000, 96000000 + 640 * pixels))
  end if
  seed = job.seed
  if seed == -1 and job.voice != "random" then seed = 23 end if
  if seed == -1 then seed = started & 0x7FFFFFFF end if
  g = void
  promptChanged = false
  if session is not void then
    if session.matches(job, root) then
      g = session.graph
      if job.model.extension == ".png" and session.prompt != job.prompt then
        promptChanged = true
        g.cache.conditioning = void
        session.prompt = job.prompt
      end if
    else session.close() end if
  end if
  if g is void then
    g = compute.open(job.timeoutMs, capacity, true, job.model.usesInt8())
    if session is not void then
      if job.model.extension == ".png" then g.enableReuse() end if
      if g.cache is not void or (job.model.key == "drama3" and (g.memory >= 15 * 1073741824 or job.reservedBytes >= 0)) then
        g.keepSpeech = job.model.key == "drama3"
        session.graph = g
        session.root = root
        session.key = job.model.key
        session.offload = job.cpuExpertLayers
        session.voice = job.voice
        session.reservedBytes = job.reservedBytes
        if job.model.extension == ".png" then session.prompt = job.prompt end if
        session.width = job.width
        session.height = job.height
      end if
    end if
  end if
  g.top = 16
  g.timeout = job.timeoutMs
  g.started = started
  g.stopSignal = stopSignal
  data = try(_infer(g, job, root, seed, sink))
  if session is void or session.graph is void then g.close()
  else if typeof(data) == "error" then session.close()
  else session.lastUse = clock.ticks() end if
  if typeof(data) == "error" then
    // On a display GPU the available memory can fall between requests.
    if promptChanged and strings.contains(data.message, "clCreateBuffer failed") then
      return _generate(job, root, target, session, sink, stopSignal, started)
    end if
    return data
  end if
  g.check()
  if target == "" then return true end if
  return generatedMedia.save(target, data)
#else
  return _bad("Use a GPU build of MiniLLM with an OpenCL driver for generation")
#endif
end function

// Run only the fixed voice prefix while the LLM is still producing text.
// Ordinary requests still reject empty prompts.
function primeVoice(session, voice, reservedBytes, stopSignal)
  job = Request.create("drama3", "", "")
  job.voice = voice
  job.reservedBytes = reservedBytes
  root = directory()
  if job.model.missing(root) != "" then return _bad("Zum Vorlesen bitte Fish Audio Drama 3 einrichten.") end if
  if session.matches(job, root) then return true end if
  result = try(_generate(job, root, "", session, void, stopSignal))
  if typeof(result) == "error" then session.close() end if
  return result
end function

struct Request
  model
  prompt
  output
  width
  height
  steps
  seed
  backend
  cpuExpertLayers
  timeoutMs
  voice
  reservedBytes

  static function create(key, prompt, output)
    model = find(key)
    if model is void then return _bad("Unknown generator. Use --list-generators.") end if
    return Request(model, prompt, output, 1024, 1024, model.steps, -1, "auto", 20, 0, "random", -1)
  end function

  function validate()
    return this._validate(false)
  end function

  function _validate(listenOnly)
    if typeof(this.prompt) != "string" or strings.trim(this.prompt) == "" or len(this.prompt) > 16000 or raw.indexOf(bytes(this.prompt), bytes(1, 0), 0) >= 0 then return _bad("Expected a non-empty prompt up to 16000 bytes") end if
    if not listenOnly then
      if typeof(this.output) != "string" or raw.indexOf(bytes(this.output), bytes(1, 0), 0) >= 0 or not strings.endsWith(strings.toLowerAscii(this.output), this.model.extension) then return _bad("Expected output path ending in " + this.model.extension) end if
      if fs.exists(this.output) then return _bad("Output already exists: " + this.output) end if
      parent = paths.directoryName(this.output)
      if parent != "" and not fs.isDir(parent) then return _bad("Missing output directory: " + parent) end if
    end if
    if this.voice != "random" and (this.model.key != "drama3" or (this.voice != "1" and this.voice != "2" and this.voice != "3")) then return _bad("Expected a Drama 3 voice (1, 2, 3 or random)") end if
    if not _integer(this.seed, -1, 2147483647) then return _bad("Invalid seed (-1 or 0..2147483647)") end if
    if not _integer(this.timeoutMs, 0, 86400000) then return _bad("Invalid timeout (0..86400000 ms)") end if
    if this.backend != "auto" and this.backend != "opencl" then return _bad("Native generation requires --backend auto or opencl") end if
    if this.model.extension == ".png" then
      for each n in [this.width, this.height]
        if not _integer(n, 256, 2048) or n % 16 != 0 then return _bad("Image dimensions must be multiples of 16 in 256..2048") end if
      end for
      if not _integer(this.steps, 1, 100) then return _bad("Steps must be in 1..100") end if
      if this.model.isFlux() and (this.steps < 4 or this.steps > 16) then return _bad("FLUX 3 Image Klein expects 4..16 steps") end if
    else
      if not _integer(this.cpuExpertLayers, 0, 40) then return _bad("CPU expert layers must be in 0..40") end if
    end if
    return true
  end function

  function run()
    return this.runIn(void)
  end function

  function runIn(session)
    return this.runWithOutput(session, void, void)
  end function

  // Optional speech sink receives contiguous mono PCM16 blocks at 44.1 kHz.
  function runWithOutput(session, sink, stopSignal)
    listenOnly = this.model.key == "drama3" and this.output == "" and sink is not void
    checked = try(this._validate(listenOnly))
    if typeof(checked) == "error" then return checked end if
    root = directory()
    missing = this.model.missing(root)
    if missing != "" then return _bad("Missing generator file: " + missing) end if
    if listenOnly then
      result = try(_generate(this, root, "", session, sink, stopSignal))
      if typeof(result) == "error" and session is not void then session.close() end if
      return result
    end if
    // Stage under a unique name and publish only a complete file.
    id = uuid.v4()
    target = paths.join(paths.directoryName(this.output), "minillm-" + id + this.model.extension)
    result = try(_generate(this, root, target, session, sink, stopSignal))
    if typeof(result) != "error" and stopSignal is not void and stopSignal.tryWait() then result = error(1802, "Generation cancelled") end if
    if typeof(result) != "error" then result = try(_publish(target, this)) end if
    if typeof(result) == "error" then
      if session is not void then session.close() end if
      if fs.isFile(target) then fs.delete(target) end if
      return result
    end if
    return this.output
  end function
end struct
