// SPDX-License-Identifier: Apache-2.0
package std.llm_nemotron_windows

import std.bytes as raw
import std.ds.hashmap as map
import std.fs as fs
import std.llm_tensor as tensor
import std.path as paths
import std.string as strings

extern function _load(path as wstr, file as ptr, flags as u32) from "kernel32.dll" symbol "LoadLibraryExW" returns ptr
extern function _free(module as ptr) from "kernel32.dll" symbol "FreeLibrary" returns bool
extern function _symbol(module as ptr, name as cstr) from "kernel32.dll" symbol "GetProcAddress" returns ptr
extern function _length(text as ptr) from "kernel32.dll" symbol "lstrlenA" returns i32
extern function _copy(destination as ptr, source as ptr, count as u64) from "kernel32.dll" symbol "RtlMoveMemory" returns void
extern function _invoke(instance as ptr, address as u64, convention as i32, returnType as u32, count as u32, types as bytes, arguments as bytes, result as bytes) from "oleaut32.dll" symbol "DispCallFunc" returns i32

const NEMOTRON_ERROR = 1797
const RUNTIME_VERSION = "1.13.8"
const SAMPLE_RATE = 16000
const VT_EMPTY = 0
const VT_I4 = 3
const VT_UI8 = 21

function directory(root)
  return paths.join(paths.join(root, "Speech"), "Nemotron")
end function

function installed(folder)
  for each name in ["sherpa-onnx-c-api.dll", "onnxruntime.dll", "onnxruntime_providers_shared.dll", "encoder.int8.onnx", "decoder.int8.onnx", "joiner.int8.onnx", "tokens.txt"]
    if not fs.isFile(paths.join(folder, name)) then return false end if
  end for
  return true
end function

function _pointer(data, offset)
  return raw.readU32LE(data, offset) | (raw.readU32LE(data, offset + 4) << 32)
end function

function _writePointer(data, offset, value)
  raw.writeU32LE(data, offset, value & 0xFFFFFFFF)
  raw.writeU32LE(data, offset + 4, (value >> 32) & 0xFFFFFFFF)
end function

function _text(pointer)
  if pointer == 0 then return "" end if
  length = _length(pointer)
  if length <= 0 then return "" end if
  data = bytes(length)
  _copy(nativeBytesPtr(data), pointer, length)
  return raw.decodeUtf8(data)
end function

// Invoke only the pinned sherpa-onnx exports. Loading explicitly keeps the DLL optional.
function _call(address, types, values, returnType)
  count = len(types)
  signature = bytes(count * 2)
  references = bytes(count * 8)
  variants = bytes(count * 24)
  if count > 0 then
    for i = 0 to count - 1
      raw.writeU16LE(signature, i * 2, types[i])
      raw.writeU16LE(variants, i * 24, types[i])
      _writePointer(variants, i * 24 + 8, values[i])
      _writePointer(references, i * 8, nativeBytesPtr(variants) + i * 24)
    end for
  end if
  result = bytes(24)
  if _invoke(0, address, 4, returnType, count, signature, references, result) < 0 then
    return error(NEMOTRON_ERROR, "sherpa-onnx-Aufruf fehlgeschlagen.")
  end if
  if returnType == VT_UI8 then return _pointer(result, 8) end if
  if returnType == VT_I4 then return raw.readU32LE(result, 8) end if
end function

function _cstring(text)
  return bytes(text) + bytes(1)
end function

function _open(folder, exports)
  version = _call(exports.get("GetVersionStr"), [], [], VT_UI8)
  if _text(version) != RUNTIME_VERSION then return error(NEMOTRON_ERROR, "Nemotron benötigt sherpa-onnx " + RUNTIME_VERSION + ".") end if
  // SherpaOnnxOnlineRecognizerConfig in the 1.13.8 Windows x64 C ABI.
  config = bytes(272)
  raw.writeU32LE(config, 0, SAMPLE_RATE)
  raw.writeU32LE(config, 4, 80)
  encoder = _cstring(paths.join(folder, "encoder.int8.onnx"))
  decoder = _cstring(paths.join(folder, "decoder.int8.onnx"))
  joiner = _cstring(paths.join(folder, "joiner.int8.onnx"))
  tokens = _cstring(paths.join(folder, "tokens.txt"))
  provider = _cstring("cpu")
  method = _cstring("greedy_search")
  _writePointer(config, 8, nativeBytesPtr(encoder))
  _writePointer(config, 16, nativeBytesPtr(decoder))
  _writePointer(config, 24, nativeBytesPtr(joiner))
  _writePointer(config, 56, nativeBytesPtr(tokens))
  raw.writeU32LE(config, 64, 4)
  _writePointer(config, 72, nativeBytesPtr(provider))
  _writePointer(config, 144, nativeBytesPtr(method))
  raw.writeU32LE(config, 152, 4)
  result = _call(exports.get("CreateOnlineRecognizer"), [VT_UI8], [nativeBytesPtr(config)], VT_UI8)
  if result == 0 then return error(NEMOTRON_ERROR, "Das Nemotron-Modell konnte nicht geladen werden.") end if
  return result
end function

struct Recognizer
  module
  exports
  handle

  static function open(folder)
    if not installed(folder) then return error(NEMOTRON_ERROR, "Nemotron fehlt. Führe scripts/windows/install-nemotron.ps1 aus.") end if
    // Resolve dependencies only from the DLL's own directory and System32.
    module = _load(paths.join(folder, "sherpa-onnx-c-api.dll"), 0, 0x900)
    if module == 0 then return error(NEMOTRON_ERROR, "Die sherpa-onnx-Laufzeit konnte nicht geladen werden.") end if
    exports = map.HashMap.new()
    for each name in ["GetVersionStr", "CreateOnlineRecognizer", "DestroyOnlineRecognizer", "CreateOnlineStream", "DestroyOnlineStream", "OnlineStreamAcceptWaveform", "OnlineStreamInputFinished", "IsOnlineStreamReady", "DecodeOnlineStream", "GetOnlineStreamResult", "DestroyOnlineRecognizerResult"]
      address = _symbol(module, "SherpaOnnx" + name)
      if address == 0 then
        _free(module)
        return error(NEMOTRON_ERROR, "Die sherpa-onnx-Laufzeit ist unvollständig (" + name + ").")
      end if
      exports.set(name, address)
    end for
    handle = try(_open(folder, exports))
    if typeof(handle) == "error" then _free(module) return handle end if
    return Recognizer(module, exports, handle)
  end function

  function stream()
    handle = _call(this.exports.get("CreateOnlineStream"), [VT_UI8], [this.handle], VT_UI8)
    if handle == 0 then return error(NEMOTRON_ERROR, "Der Nemotron-Stream konnte nicht gestartet werden.") end if
    return Stream(this, handle, "")
  end function

  function close()
    if this.handle != 0 then
      result = try(_call(this.exports.get("DestroyOnlineRecognizer"), [VT_UI8], [this.handle], VT_EMPTY))
      this.handle = 0
      _free(this.module)
    end if
  end function
end struct

struct Stream
  recognizer
  handle
  text

  function _accept(samples)
    packed = tensor.packFloat32(samples)
    return _call(this.recognizer.exports.get("OnlineStreamAcceptWaveform"), [VT_UI8, VT_I4, VT_UI8, VT_I4], [this.handle, SAMPLE_RATE, nativeBytesPtr(packed), len(samples)], VT_EMPTY)
  end function

  function accept(samples)
    if len(samples) > 0 then this._accept(samples) end if
    return this._decode()
  end function

  function finish()
    this._accept(array(4800, 0.0))
    _call(this.recognizer.exports.get("OnlineStreamInputFinished"), [VT_UI8], [this.handle], VT_EMPTY)
    return this._decode()
  end function

  function _decode()
    exports = this.recognizer.exports
    arguments = [this.recognizer.handle, this.handle]
    signature = [VT_UI8, VT_UI8]
    updated = false
    while _call(exports.get("IsOnlineStreamReady"), signature, arguments, VT_I4) != 0
      _call(exports.get("DecodeOnlineStream"), signature, arguments, VT_EMPTY)
      updated = true
    end while
    if not updated then return this.text end if
    result = _call(exports.get("GetOnlineStreamResult"), signature, arguments, VT_UI8)
    if result == 0 then return error(NEMOTRON_ERROR, "sherpa-onnx lieferte kein Transkript.") end if
    textPointer = bytes(8)
    _copy(nativeBytesPtr(textPointer), result, 8)
    value = try(_text(_pointer(textPointer, 0)))
    _call(exports.get("DestroyOnlineRecognizerResult"), [VT_UI8], [result], VT_EMPTY)
    if typeof(value) == "error" then return value end if
    this.text = strings.trim(value)
    return this.text
  end function

  function close()
    if this.handle != 0 then
      _call(this.recognizer.exports.get("DestroyOnlineStream"), [VT_UI8], [this.handle], VT_EMPTY)
      this.handle = 0
    end if
  end function
end struct
