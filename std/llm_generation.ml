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

function _outputDimensions(job)
  return [job.width * job.mosaicColumns - (job.mosaicColumns - 1) * job.mosaicOverlap,
    job.height * job.mosaicRows - (job.mosaicRows - 1) * job.mosaicOverlap]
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
  size = _outputDimensions(job)
  return raw.toHex(slice(header, 0, 8)) == "89504e470d0a1a0a" and slice(header, 12, 4) == bytes("IHDR") and raw.readU32BE(header, 16) == size[0] and raw.readU32BE(header, 20) == size[1] and slice(tail, 4, 4) == bytes("IEND")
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
function _infer(g, job, root, seed, sink, pixelsOnly = false, progress = void)
  if job.model.key == "drama3" then
    if progress is not void then progress.update(5, "Audiomodell vorbereiten") end if
    if g.model is void then g.load(paths.join(root, job.model.weights[0])) end if
    if progress is not void then progress.update(15, "Audio erzeugen (Schätzung)") end if
    return drama.synthesize(g, job.prompt, seed, job.cpuExpertLayers, 960, sink, job.voice, job.reservedBytes, progress)
  end if
  latents = 0
  if progress is not void then progress.update(5, "Bildmodell vorbereiten") end if
  if job.model.isFlux() then latents = flux.sample(g, job, root, seed, progress)
  else latents = sd.sample(g, job, root, seed, progress) end if
  data = void
  if progress is not void then progress.update(92, "Bild dekodieren") end if
  if pixelsOnly then data = vae.decodePixels(g, job, latents)
  else data = vae.decode(g, job, latents) end if
  if progress is not void then progress.update(98, "Bild fertigstellen") end if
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

function _generate(job, root, target, session, sink, stopSignal, pixelsOnly = false, progress = void, started = -1)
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
  data = try(_infer(g, job, root, seed, sink, pixelsOnly, progress))
  if session is void or session.graph is void then g.close()
  else if typeof(data) == "error" then session.close()
  else session.lastUse = clock.ticks() end if
  if typeof(data) == "error" then
    // On a display GPU the available memory can fall between requests.
    if promptChanged and strings.contains(data.message, "clCreateBuffer failed") then
      return _generate(job, root, target, session, sink, stopSignal, pixelsOnly, progress, started)
    end if
    return data
  end if
  g.check()
  if pixelsOnly then return data end if
  if target == "" then return true end if
  return generatedMedia.save(target, data)
#else
  return _bad("Use a GPU build of MiniLLM with an OpenCL driver for generation")
#endif
end function

function _upscaleMosaicBase(source, sourceWidth, sourceHeight, width, height)
  if len(source) != (sourceWidth * 3 + 1) * sourceHeight then return _bad("Mosaic base has an unexpected pixel count") end if
  output = bytes((width * 3 + 1) * height)
  sourceStride = sourceWidth * 3 + 1
  outputStride = width * 3 + 1
  for y = 0 to height - 1
    sy = y * (sourceHeight - 1) * 256 div (height - 1)
    y0 = sy div 256
    y1 = math.min(sourceHeight - 1, y0 + 1)
    fy = sy % 256
    for x = 0 to width - 1
      sx = x * (sourceWidth - 1) * 256 div (width - 1)
      x0 = sx div 256
      x1 = math.min(sourceWidth - 1, x0 + 1)
      fx = sx % 256
      destination = y * outputStride + 1 + x * 3
      a = y0 * sourceStride + 1 + x0 * 3
      b = y0 * sourceStride + 1 + x1 * 3
      c = y1 * sourceStride + 1 + x0 * 3
      d = y1 * sourceStride + 1 + x1 * 3
      for channel = 0 to 2
        top = source[a + channel] * (256 - fx) + source[b + channel] * fx
        bottom = source[c + channel] * (256 - fx) + source[d + channel] * fx
        output[destination + channel] = (top * (256 - fy) + bottom * fy + 32768) div 65536
      end for
    end for
  end for
  return output
end function

function _blendMosaicTile(canvas, weights, base, outputWidth, tile, tileWidth, tileHeight, column, row, columns, rows, overlap)
  if len(tile) != (tileWidth * 3 + 1) * tileHeight then return _bad("Mosaic tile has an unexpected pixel count") end if
  sourceStride = tileWidth * 3 + 1
  targetStride = outputWidth * 3 + 1
  left = column * (tileWidth - overlap)
  top = row * (tileHeight - overlap)
  for y = 0 to tileHeight - 1
    wy = 255
    if row > 0 and y < overlap then wy = math.min(wy, (y + 1) * 255 div (overlap + 1)) end if
    if row < rows - 1 and y >= tileHeight - overlap then wy = math.min(wy, (tileHeight - y) * 255 div (overlap + 1)) end if
    for x = 0 to tileWidth - 1
      wx = 255
      if column > 0 and x < overlap then wx = math.min(wx, (x + 1) * 255 div (overlap + 1)) end if
      if column < columns - 1 and x >= tileWidth - overlap then wx = math.min(wx, (tileWidth - x) * 255 div (overlap + 1)) end if
      weight = math.max(1, wx * wy div 255)
      targetIndex = (top + y) * outputWidth + left + x
      oldWeight = raw.readU16LE(weights, targetIndex * 2)
      newWeight = oldWeight + weight
      source = y * sourceStride + 1 + x * 3
      destination = (top + y) * targetStride + 1 + (left + x) * 3
      for channel = 0 to 2
        nearby = 0
        for dy = -1 to 1
          sampleY = math.max(0, math.min(tileHeight - 1, y + dy))
          for dx = -1 to 1
            sampleX = math.max(0, math.min(tileWidth - 1, x + dx))
            nearby = nearby + tile[sampleY * sourceStride + 1 + sampleX * 3 + channel]
          end for
        end for
        average = (nearby + 4) div 9
        baseValue = base[destination + channel]
        detail = math.max(-32, math.min(32, tile[source + channel] - average))
        match = math.max(0, 64 - math.abs(average - baseValue))
        value = math.max(0, math.min(255, baseValue + detail * match * 2 div 192))
        canvas[destination + channel] = (canvas[destination + channel] * oldWeight + value * weight + newWeight div 2) div newWeight
      end for
      raw.writeU16LE(weights, targetIndex * 2, newWeight)
    end for
  end for
  return true
end function

function _mosaicPrompt(text, column, row, columns, rows)
  return text + "\nRender only the cropped section at column " + str(column + 1) + " of " + str(columns) + " from the left and row " + str(row + 1) + " of " + str(rows) + " from the top of one larger continuous scene. Keep the same style, lighting, viewpoint and scale. Do not draw tile borders or labels."
end function

function _generateMosaic(job, root, session, stopSignal, progress)
  size = _outputDimensions(job)
  width = size[0]
  height = size[1]
  canvas = bytes((width * 3 + 1) * height)
  weights = bytes(width * height * 2)
  total = job.mosaicColumns * job.mosaicRows
  seed = job.seed
  if seed < 0 then seed = clock.ticks() & 0x7FFFFFFF end if
  baseJob = Request.create(job.model.key, job.prompt, "")
  baseJob.width = job.width
  baseJob.height = job.height
  baseJob.steps = job.steps
  baseJob.seed = seed
  baseJob.timeoutMs = job.timeoutMs
  baseJob.backend = job.backend
  if progress is not void then progress.tile(-1, total) end if
  basePixels = try(_generate(baseJob, root, "", session, void, stopSignal, true, progress))
  if typeof(basePixels) == "error" then return basePixels end if
  base = try(_upscaleMosaicBase(basePixels, job.width, job.height, width, height))
  if typeof(base) == "error" then return base end if
  if progress is not void then progress.tile(0, total) end if
  for row = 0 to job.mosaicRows - 1
    for column = 0 to job.mosaicColumns - 1
      if stopSignal is not void and stopSignal.tryWait() then return _bad("Generation cancelled") end if
      tile = Request.create(job.model.key, _mosaicPrompt(job.prompt, column, row, job.mosaicColumns, job.mosaicRows), "")
      tile.width = job.width
      tile.height = job.height
      tile.steps = job.steps
      tile.seed = (seed + row * job.mosaicColumns + column) & 0x7FFFFFFF
      tile.timeoutMs = job.timeoutMs
      tile.backend = job.backend
      pixels = try(_generate(tile, root, "", session, void, stopSignal, true, progress))
      if typeof(pixels) == "error" then return pixels end if
      merged = try(_blendMosaicTile(canvas, weights, base, width, pixels, job.width, job.height, column, row, job.mosaicColumns, job.mosaicRows, job.mosaicOverlap))
      if typeof(merged) == "error" then return merged end if
      if progress is not void then progress.tile(row * job.mosaicColumns + column + 1, total) end if
    end for
  end for
  return generatedMedia.png(width, height, canvas)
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
  mosaicColumns
  mosaicRows
  mosaicOverlap

  static function create(key, prompt, output)
    model = find(key)
    if model is void then return _bad("Unknown generator. Use --list-generators.") end if
    return Request(model, prompt, output, 1024, 1024, model.steps, -1, "auto", 20, 0, "random", -1, 1, 1, 64)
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
      if not _integer(this.mosaicColumns, 1, 4) or not _integer(this.mosaicRows, 1, 4) then return _bad("Mosaic columns and rows must be in 1..4") end if
      if this.mosaicOverlap != 64 then return _bad("Unsupported mosaic overlap") end if
      size = _outputDimensions(this)
      if size[0] > 8192 or size[1] > 8192 or size[0] * size[1] > 24000000 then return _bad("Mosaic is too large; reduce tile size or count") end if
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
    return this.runWithProgress(session, sink, stopSignal, void)
  end function

  function runWithProgress(session, sink, stopSignal, progress)
    listenOnly = this.model.key == "drama3" and this.output == "" and sink is not void
    checked = try(this._validate(listenOnly))
    if typeof(checked) == "error" then return checked end if
    root = directory()
    missing = this.model.missing(root)
    if missing != "" then return _bad("Missing generator file: " + missing) end if
    if listenOnly then
      result = try(_generate(this, root, "", session, sink, stopSignal, false, progress))
      if typeof(result) == "error" and session is not void then session.close() end if
      if typeof(result) != "error" and progress is not void then progress.finish() end if
      return result
    end if
    // Stage under a unique name and publish only a complete file.
    id = uuid.v4()
    target = paths.join(paths.directoryName(this.output), "minillm-" + id + this.model.extension)
    result = void
    if this.model.extension == ".png" and (this.mosaicColumns > 1 or this.mosaicRows > 1) then
      pixels = try(_generateMosaic(this, root, session, stopSignal, progress))
      if typeof(pixels) == "error" then result = pixels
      else result = try(generatedMedia.save(target, pixels)) end if
    else result = try(_generate(this, root, target, session, sink, stopSignal, false, progress)) end if
    if typeof(result) != "error" and stopSignal is not void and stopSignal.tryWait() then result = error(1802, "Generation cancelled") end if
    if typeof(result) != "error" then result = try(_publish(target, this)) end if
    if typeof(result) == "error" then
      if session is not void then session.close() end if
      if fs.isFile(target) then fs.delete(target) end if
      return result
    end if
    if progress is not void then progress.finish() end if
    return this.output
  end function
end struct
