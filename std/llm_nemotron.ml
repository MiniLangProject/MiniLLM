// SPDX-License-Identifier: Apache-2.0
package std.llm_nemotron

import std.array as arrays
import std.fs as fs
import std.io.file as files
import std.llm_nemotron_features as features
import std.llm_nemotron_gpu as gpu
import std.llm_tensor as tensor
import std.path as paths
import std.string as strings
import std.string_builder as sb

const ERR = 1797
const BLANK = 13087
// Frames are 10 ms apart. A 25-frame window advances by 16 frames.
const WINDOW = 25
const ADVANCE = 16

function directory(root)
  return paths.join(paths.join(root, "Speech"), "Nemotron")
end function

function installed(folder)
  for each name in ["encoder.int8.onnx", "decoder.int8.onnx", "joiner.int8.onnx", "tokens.txt"]
    if not fs.isFile(paths.join(folder, name)) then return false end if
  end for
  return true
end function

function _tokens(path)
  source = files.readAllText(path, 2097152)
  tokens = array(BLANK + 1)
  count = 0
  for each rawLine in strings.split(source, "\n")
    line = strings.rtrim(rawLine)
    if line == "" then continue end if
    separator = strings.lastIndexOf(line, " ")
    if separator < 1 then return error(ERR, "Invalid Nemotron token line") end if
    id = toNumber(strings.substr(line, separator + 1, len(line) - separator - 1))
    if typeof(id) != "int" or id < 0 or id > BLANK or tokens[id] is not void then return error(ERR, "Invalid Nemotron token index") end if
    tokens[id] = strings.substr(line, 0, separator)
    count = count + 1
  end for
  if count != len(tokens) or tokens[BLANK] != "<blk>" then return error(ERR, "Incomplete Nemotron vocabulary") end if
  return tokens
end function

struct Recognizer
  device
  frontend
  tokens
  active = false

  static function open(folder)
    if not installed(folder) then return error(ERR, "Nemotron-Modell fehlt. Führe scripts/windows/install-nemotron.ps1 aus.") end if
    tokens = _tokens(paths.join(folder, "tokens.txt"))
    frontend = features.Frontend.create()
    device = gpu.open(folder)
    return Recognizer(device, frontend, tokens)
  end function

  function stream()
    if this.device is void or this.active then return error(ERR, "Nemotron recognizer is closed or already transcribing") end if
    state = gpu.State.create(this.device)
    ready = state.predict(BLANK)
    this.active = true
    return Stream(this, state, features.Stream.create(this.frontend), [], sb.StringBuilder.new())
  end function

  function gpuBytes()
    if this.device is void then return 0 end if
    return this.device.allocatedBytes()
  end function

  function close()
    if this.active then return error(ERR, "Finish the Nemotron audio stream before closing its recognizer") end if
    if this.device is void then return true end if
    device = this.device
    this.device = void
    return device.close()
  end function
end struct

struct Stream
  recognizer
  state
  audio
  frames
  text
  finished = false

  function _consume(samples)
    frames = this.frames + this.audio.accept(samples)
    start = 0
    chunk = array(WINDOW * features.MEL)
    while start + WINDOW <= len(frames)
      for i = 0 to WINDOW - 1
        frame = frames[start + i]
        for j = 0 to features.MEL - 1
          chunk[i * features.MEL + j] = frame[j]
        end for
      end for
      result = this.state.encode(tensor.packFloat32(chunk))
      for frame = 0 to 1
        for emission = 0 to 9
          token = this.state.classify(frame)
          if token == BLANK then break end if
          if token < 0 or token > BLANK then return error(ERR, "Nemotron returned an invalid token") end if
          piece = this.recognizer.tokens[token]
          if not (strings.startsWith(piece, "<") and strings.endsWith(piece, ">")) then
            this.text.appendString(strings.replaceAll(piece, "▁", " "))
          end if
          updated = this.state.predict(token)
        end for
      end for
      start = start + ADVANCE
    end while
    this.frames = arrays.slice(frames, start, len(frames) - start)
    return strings.trim(this.text.toString())
  end function

  function accept(samples)
    if this.state is void or this.finished then return error(ERR, "Nemotron audio stream is closed") end if
    if len(samples) == 0 then return strings.trim(this.text.toString()) end if
    return this._consume(samples)
  end function

  function finish()
    if this.state is void then return error(ERR, "Nemotron audio stream is closed") end if
    if this.finished then return strings.trim(this.text.toString()) end if
    this.finished = true
    // Let the frontend emit the last phrase past the overlapping window.
    return this._consume(array(4800, 0.0))
  end function

  function close()
    if this.state is void then return true end if
    this.state = void
    this.recognizer.active = false
    return this.recognizer.device.driver.finish()
  end function
end struct
