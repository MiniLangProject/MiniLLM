// SPDX-License-Identifier: Apache-2.0
// Build-only device compiler. MiniLLM applications embed the resulting PTX.
import std.bytes as raw
import std.fs as fs
import std.llm_json as json
import std.string as strings

#if TARGET_OS == "windows"
extern function _create(result as bytes, source as cstr, name as cstr, headers as i32, headerSources as ptr, headerNames as ptr) from "nvrtc64_120_0.dll" symbol "nvrtcCreateProgram" returns i32
extern function _nvrtcCompile(program as ptr, count as i32, args as bytes) from "nvrtc64_120_0.dll" symbol "nvrtcCompileProgram" returns i32
extern function _logSize(program as ptr, size as bytes) from "nvrtc64_120_0.dll" symbol "nvrtcGetProgramLogSize" returns i32
extern function _log(program as ptr, result as bytes) from "nvrtc64_120_0.dll" symbol "nvrtcGetProgramLog" returns i32
extern function _ptxSize(program as ptr, size as bytes) from "nvrtc64_120_0.dll" symbol "nvrtcGetPTXSize" returns i32
extern function _ptx(program as ptr, result as bytes) from "nvrtc64_120_0.dll" symbol "nvrtcGetPTX" returns i32
extern function _destroy(program as bytes) from "nvrtc64_120_0.dll" symbol "nvrtcDestroyProgram" returns i32
#else
extern function _create(result as bytes, source as cstr, name as cstr, headers as i32, headerSources as ptr, headerNames as ptr) from "libnvrtc.so.12" symbol "nvrtcCreateProgram" returns i32
extern function _nvrtcCompile(program as ptr, count as i32, args as bytes) from "libnvrtc.so.12" symbol "nvrtcCompileProgram" returns i32
extern function _logSize(program as ptr, size as bytes) from "libnvrtc.so.12" symbol "nvrtcGetProgramLogSize" returns i32
extern function _log(program as ptr, result as bytes) from "libnvrtc.so.12" symbol "nvrtcGetProgramLog" returns i32
extern function _ptxSize(program as ptr, size as bytes) from "libnvrtc.so.12" symbol "nvrtcGetPTXSize" returns i32
extern function _ptx(program as ptr, result as bytes) from "libnvrtc.so.12" symbol "nvrtcGetPTX" returns i32
extern function _destroy(program as bytes) from "libnvrtc.so.12" symbol "nvrtcDestroyProgram" returns i32
#endif

function _pointer(data, offset, value)
  raw.writeU32LE(data, offset, value & 0xFFFFFFFF)
  raw.writeU32LE(data, offset + 4, (value >> 32) & 0xFFFFFFFF)
end function

function _compile(program, architecture)
  option = bytes("--gpu-architecture=" + architecture) + bytes(1)
  flags = bytes(8)
  _pointer(flags, 0, nativeBytesPtr(option))
  status = _nvrtcCompile(program, 1, flags)
  size = bytes(8)
  if status != 0 then
    checked = _logSize(program, size)
    log = bytes(raw.readU32LE(size, 0))
    checked = _log(program, log)
    return error(1, raw.decodeUtf8Z(log))
  end if
  if _ptxSize(program, size) != 0 then return error(1, "nvrtcGetPTXSize failed") end if
  ptx = bytes(raw.readU32LE(size, 0))
  if _ptx(program, ptx) != 0 then return error(1, "nvrtcGetPTX failed") end if
  return raw.decodeUtf8Z(ptx)
end function

function main(args)
  if len(args) != 3 then print "usage: compile_cuda DECODER.cl OUTPUT.ml compute_52" return 2 end if
  source = fs.readAllText(args[0])
  slot = bytes(8)
  status = _create(slot, source, "decoder.cu", 0, 0, 0)
  if status != 0 then print "nvrtcCreateProgram failed: " + str(status) return 1 end if
  program = raw.readU32LE(slot, 0) | (raw.readU32LE(slot, 4) << 32)
  compiled = try(_compile(program, args[2]))
  capability = toNumber(strings.substr(args[2], 8, len(args[2]) - 8))
  tuned = compiled
  if capability < 61 and typeof(compiled) != "error" then
    tuned = try(_compile(program, "compute_61"))
  end if
  status = _destroy(slot)
  if typeof(compiled) == "error" then print compiled.message return 1 end if
  if typeof(tuned) == "error" then print tuned.message return 1 end if
  literal = json.stringify(json.string(compiled))
  packed = "source()"
  if capability < 61 then
    capability = 61
    packed = json.stringify(json.string(tuned))
  end if
  written = fs.writeAllText(args[1], "package std.llm_cuda_program\nfunction source() return " + literal + " end function\n" +
    "function packedSource() return " + packed + " end function\nfunction packedCapability() return " + str(capability) + " end function\n")
  return 0
end function
