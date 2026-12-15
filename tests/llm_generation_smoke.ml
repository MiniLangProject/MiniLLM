// SPDX-License-Identifier: Apache-2.0
// No GPU or model downloads required.
import std.llm_generation as generation
import std.llm_generation_media as generatedMedia
import std.bytes as raw
import std.process as process
import std.path as paths
import std.fs as fs
import std.uuid as uuid

function main(args)
  tricky = "Möwen \"am Meer\" & $HOME | ' \\\\\" Ende\\"
  folder = paths.directoryName(process.executablePath())
  prefix = paths.join(folder, uuid.v4())
  for each model in generation.catalog()
    output = prefix + model.extension
    job = generation.Request.create(model.key, tricky, output)
    valid = try(job.validate())
    if typeof(valid) == "error" then return valid end if
    if job.prompt != tricky or job.output != output then return error(1802, "lost prompt or path") end if
    if model.extension == ".png" then job.width = 513 else job.cpuExpertLayers = 41 end if
    invalid = try(job.validate())
    if typeof(invalid) != "error" then return error(1802, "invalid dimensions or expert layers accepted") end if
    job = generation.Request.create(model.key, "test", output)
    pending = prefix + ".partial"
    fs.writeAllText(pending, "not a media file")
    invalid = try(generation._publish(pending, job))
    fs.delete(pending)
    if typeof(invalid) != "error" or fs.exists(output) then return error(1802, "corrupt file published") end if
    fs.writeAllText(output, "existing file")
    existing = try(job.validate())
    fs.delete(output)
    if typeof(existing) != "error" then return error(1802, "overwrite allowed") end if
  end for
  standard = generation.find("sd35")
  sd = generation.Request.create("sd35-int8", "test", prefix + ".png")
  if standard.usesInt8() or not sd.model.usesInt8() or sd.model.isFlux() or sd.steps != 28 then return error(1802, "wrong SD variant or defaults") end if
  if len(sd.model.weights) != len(standard.weights) then return error(1802, "unexpected SD assets") end if
  for i = 0 to len(standard.weights) - 1
    if sd.model.weights[i] != standard.weights[i] then return error(1802, "SD checkpoint mismatch") end if
  end for
  sd.steps = 30
  sd.validate()
  sd.steps = 0
  invalid = try(sd.validate())
  if typeof(invalid) != "error" then return error(1802, "zero SD steps accepted") end if
  bad = try(generation.Request.create("unknown", "test", prefix + ".png"))
  if typeof(bad) != "error" then return error(1802, "unknown model accepted") end if
  // One 16-bit PCM sample. Exercise successful publication even on WSL mounts
  // and a second writer racing with a destination created after validation.
  wave = raw.fromHex("524946462600000057415645666d7420100000000100010044ac0000885801000200100064617461020000000100")
  if generatedMedia.wav(44100, raw.fromHex("0100")) != wave then return error(1802, "invalid PCM encoder") end if
  rgb = generatedMedia.png(1, 1, raw.fromHex("00ff0000"))
  if raw.toHex(slice(rgb, len(rgb) - 12, 12)) != "0000000049454e44ae426082" then return error(1802, "invalid PNG checksum") end if
  pixel = generation.Request.create("flux3", tricky, prefix + " pixel.png")
  pixel.width = 1
  pixel.height = 1
  staged = prefix + " staging.png"
  generatedMedia.save(staged, rgb)
  generation._publish(staged, pixel)
  if fs.readAllBytes(pixel.output) != rgb then return error(1802, "PNG roundtrip failed") end if
  fs.delete(pixel.output)
  pending = prefix + " pending.wav"
  speech = generation.Request.create("drama3", tricky, prefix + " finished.wav")
  fs.writeAllBytes(pending, wave)
  published = try(generation._publish(pending, speech))
  if typeof(published) == "error" or fs.exists(pending) or not fs.isFile(speech.output) then return error(1802, "WAV publication failed") end if
  wave[44] = 2
  fs.writeAllBytes(pending, wave)
  raced = try(generation._publish(pending, speech))
  saved = fs.readAllBytes(speech.output)
  fs.delete(speech.output)
  if fs.exists(pending) then fs.delete(pending) end if
  if typeof(raced) != "error" or saved[44] != 1 then return error(1802, "concurrent output replaced") end if
  print "generation smoke ok"
  return 0
end function
