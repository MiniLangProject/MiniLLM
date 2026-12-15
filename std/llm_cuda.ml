// SPDX-License-Identifier: Apache-2.0
package std.llm_cuda

import std.bytes as raw
import std.llm_device_compute as nativeGpu
import std.llm_cuda_program as ptx
import std.process as process

#if TARGET_OS == "windows"
extern function _init(flags as u32) from "nvcuda.dll" symbol "cuInit" returns i32
extern function _deviceCount(count as bytes) from "nvcuda.dll" symbol "cuDeviceGetCount" returns i32
extern function _deviceGet(result as bytes, ordinal as i32) from "nvcuda.dll" symbol "cuDeviceGet" returns i32
extern function _deviceName(result as bytes, length as i32, device as i32) from "nvcuda.dll" symbol "cuDeviceGetName" returns i32
extern function _deviceMemory(result as bytes, device as i32) from "nvcuda.dll" symbol "cuDeviceTotalMem_v2" returns i32
extern function _attribute(result as bytes, attribute as i32, device as i32) from "nvcuda.dll" symbol "cuDeviceGetAttribute" returns i32
extern function _createContext(result as bytes, flags as u32, device as i32) from "nvcuda.dll" symbol "cuCtxCreate_v2" returns i32
extern function _setContext(context as ptr) from "nvcuda.dll" symbol "cuCtxSetCurrent" returns i32
extern function _destroyContext(context as ptr) from "nvcuda.dll" symbol "cuCtxDestroy_v2" returns i32
extern function _finish() from "nvcuda.dll" symbol "cuCtxSynchronize" returns i32
extern function _load(result as bytes, ptx as cstr) from "nvcuda.dll" symbol "cuModuleLoadData" returns i32
extern function _unload(module as ptr) from "nvcuda.dll" symbol "cuModuleUnload" returns i32
extern function _function(result as bytes, module as ptr, name as cstr) from "nvcuda.dll" symbol "cuModuleGetFunction" returns i32
extern function _allocate(result as bytes, size as u64) from "nvcuda.dll" symbol "cuMemAlloc_v2" returns i32
extern function _free(handle as u64) from "nvcuda.dll" symbol "cuMemFree_v2" returns i32
extern function _write(destination as u64, source as ptr, size as u64) from "nvcuda.dll" symbol "cuMemcpyHtoD_v2" returns i32
extern function _read(destination as bytes, source as u64, size as u64) from "nvcuda.dll" symbol "cuMemcpyDtoH_v2" returns i32
extern function _copy(destination as u64, source as u64, size as u64, stream as ptr) from "nvcuda.dll" symbol "cuMemcpyDtoDAsync_v2" returns i32
extern function _zero(destination as u64, value as u32, count as u64) from "nvcuda.dll" symbol "cuMemsetD32_v2" returns i32
extern function _launch(kernel as ptr, x as u32, y as u32, z as u32, blockX as u32, blockY as u32, blockZ as u32, shared as u32, stream as ptr, parameters as bytes, extra as ptr) from "nvcuda.dll" symbol "cuLaunchKernel" returns i32
extern function _streamCreate(result as bytes, flags as u32) from "nvcuda.dll" symbol "cuStreamCreate" returns i32
extern function _streamDestroy(stream as ptr) from "nvcuda.dll" symbol "cuStreamDestroy_v2" returns i32
extern function _captureBegin(stream as ptr, mode as u32) from "nvcuda.dll" symbol "cuStreamBeginCapture_v2" returns i32
extern function _captureEnd(stream as ptr, result as bytes) from "nvcuda.dll" symbol "cuStreamEndCapture" returns i32
extern function _instantiate(result as bytes, graph as ptr, flags as u64) from "nvcuda.dll" symbol "cuGraphInstantiateWithFlags" returns i32
extern function _destroyGraph(graph as ptr) from "nvcuda.dll" symbol "cuGraphDestroy" returns i32
extern function _destroyExec(executable as ptr) from "nvcuda.dll" symbol "cuGraphExecDestroy" returns i32
extern function _launchGraph(executable as ptr, stream as ptr) from "nvcuda.dll" symbol "cuGraphLaunch" returns i32
#else
extern function _init(flags as u32) from "libcuda.so.1" symbol "cuInit" returns i32
extern function _deviceCount(count as bytes) from "libcuda.so.1" symbol "cuDeviceGetCount" returns i32
extern function _deviceGet(result as bytes, ordinal as i32) from "libcuda.so.1" symbol "cuDeviceGet" returns i32
extern function _deviceName(result as bytes, length as i32, device as i32) from "libcuda.so.1" symbol "cuDeviceGetName" returns i32
extern function _deviceMemory(result as bytes, device as i32) from "libcuda.so.1" symbol "cuDeviceTotalMem_v2" returns i32
extern function _attribute(result as bytes, attribute as i32, device as i32) from "libcuda.so.1" symbol "cuDeviceGetAttribute" returns i32
extern function _createContext(result as bytes, flags as u32, device as i32) from "libcuda.so.1" symbol "cuCtxCreate_v2" returns i32
extern function _setContext(context as ptr) from "libcuda.so.1" symbol "cuCtxSetCurrent" returns i32
extern function _destroyContext(context as ptr) from "libcuda.so.1" symbol "cuCtxDestroy_v2" returns i32
extern function _finish() from "libcuda.so.1" symbol "cuCtxSynchronize" returns i32
extern function _load(result as bytes, ptx as cstr) from "libcuda.so.1" symbol "cuModuleLoadData" returns i32
extern function _unload(module as ptr) from "libcuda.so.1" symbol "cuModuleUnload" returns i32
extern function _function(result as bytes, module as ptr, name as cstr) from "libcuda.so.1" symbol "cuModuleGetFunction" returns i32
extern function _allocate(result as bytes, size as u64) from "libcuda.so.1" symbol "cuMemAlloc_v2" returns i32
extern function _free(handle as u64) from "libcuda.so.1" symbol "cuMemFree_v2" returns i32
extern function _write(destination as u64, source as ptr, size as u64) from "libcuda.so.1" symbol "cuMemcpyHtoD_v2" returns i32
extern function _read(destination as bytes, source as u64, size as u64) from "libcuda.so.1" symbol "cuMemcpyDtoH_v2" returns i32
extern function _copy(destination as u64, source as u64, size as u64, stream as ptr) from "libcuda.so.1" symbol "cuMemcpyDtoDAsync_v2" returns i32
extern function _zero(destination as u64, value as u32, count as u64) from "libcuda.so.1" symbol "cuMemsetD32_v2" returns i32
extern function _launch(kernel as ptr, x as u32, y as u32, z as u32, blockX as u32, blockY as u32, blockZ as u32, shared as u32, stream as ptr, parameters as bytes, extra as ptr) from "libcuda.so.1" symbol "cuLaunchKernel" returns i32
extern function _streamCreate(result as bytes, flags as u32) from "libcuda.so.1" symbol "cuStreamCreate" returns i32
extern function _streamDestroy(stream as ptr) from "libcuda.so.1" symbol "cuStreamDestroy_v2" returns i32
extern function _captureBegin(stream as ptr, mode as u32) from "libcuda.so.1" symbol "cuStreamBeginCapture_v2" returns i32
extern function _captureEnd(stream as ptr, result as bytes) from "libcuda.so.1" symbol "cuStreamEndCapture" returns i32
extern function _instantiate(result as bytes, graph as ptr, flags as u64) from "libcuda.so.1" symbol "cuGraphInstantiateWithFlags" returns i32
extern function _destroyGraph(graph as ptr) from "libcuda.so.1" symbol "cuGraphDestroy" returns i32
extern function _destroyExec(executable as ptr) from "libcuda.so.1" symbol "cuGraphExecDestroy" returns i32
extern function _launchGraph(executable as ptr, stream as ptr) from "libcuda.so.1" symbol "cuGraphLaunch" returns i32
#endif

struct Driver
  context
  module
  stream
  values
  parameters

  function enter() return nativeGpu.status(_setContext(this.context), "cuCtxSetCurrent") end function

  function allocate(size)
    result = bytes(8)
    checked = nativeGpu.status(_allocate(result, size), "cuMemAlloc")
    return nativeGpu.readPointer(result)
  end function

  function release(handle) _free(handle) end function

  function write(handle, offset, pointer, size)
    return nativeGpu.status(_write(handle + offset, pointer, size), "cuMemcpyHtoD")
  end function

  function read(handle, offset, data, size)
    return nativeGpu.status(_read(data, handle + offset, size), "cuMemcpyDtoH")
  end function

  function copy(handle, destination, source, size)
    return nativeGpu.status(_copy(handle + destination, handle + source, size, this.stream), "cuMemcpyDtoDAsync")
  end function

  function zero(handle, size)
    return nativeGpu.status(_zero(handle, 0, size div 4), "cuMemsetD32")
  end function

  function kernel(name)
    result = bytes(8)
    checked = nativeGpu.status(_function(result, this.module, name), "cuModuleGetFunction " + name)
    return nativeGpu.readPointer(result)
  end function

  function releaseKernel(handle) return true end function

  function launch(kernel, backing, arena, parameters, x, y, z, localX, localY)
    nativeGpu.writePointer(this.values, 0, backing)
    nativeGpu.writePointer(this.values, 8, arena)
    nativeGpu.writePointer(this.parameters, 16, nativeBytesPtr(parameters))
    return nativeGpu.status(_launch(kernel, x, y, z, localX, localY, 1, 0, this.stream, this.parameters, 0), "cuLaunchKernel")
  end function

  function beginSequence()
    // Thread-local capture does not restrict unrelated GPU clients.
    return nativeGpu.status(_captureBegin(this.stream, 1), "cuStreamBeginCapture")
  end function

  function finishSequence(build)
    result = bytes(8)
    ended = nativeGpu.status(_captureEnd(this.stream, result), "cuStreamEndCapture")
    graph = nativeGpu.readPointer(result)
    if not build then
      _destroyGraph(graph)
      return 0
    end if
    instantiated = try(nativeGpu.status(_instantiate(result, graph, 0), "cuGraphInstantiateWithFlags"))
    _destroyGraph(graph)
    if typeof(instantiated) == "error" then return instantiated end if
    return nativeGpu.readPointer(result)
  end function

  function dispatchSequence(executable)
    return nativeGpu.status(_launchGraph(executable, this.stream), "cuGraphLaunch")
  end function

  function releaseSequence(executable) _destroyExec(executable) end function

  function finish() return nativeGpu.status(_finish(), "cuCtxSynchronize") end function

  function close()
    if this.stream != 0 then _streamDestroy(this.stream) end if
    if this.module != 0 then _unload(this.module) end if
    if this.context != 0 then _destroyContext(this.context) end if
  end function
end struct

function _select()
  slot = bytes(8)
  checked = nativeGpu.status(_deviceCount(slot), "cuDeviceGetCount")
  count = raw.readU32LE(slot, 0)
  if count < 1 then return error(nativeGpu.DEVICE_ERROR, "no CUDA GPU found") end if
  ordinal = process.environment("MINILLM_GPU_DEVICE")
  if ordinal is not void and ordinal != "" then
    ordinal = toNumber(ordinal)
    if typeof(ordinal) != "int" or ordinal < 0 or ordinal >= count then
      return error(nativeGpu.DEVICE_ERROR, "MINILLM_GPU_DEVICE does not identify a CUDA device")
    end if
    checked = nativeGpu.status(_deviceGet(slot, ordinal), "cuDeviceGet")
    return raw.readU32LE(slot, 0)
  end if
  best = -1
  selected = 0
  for i = 0 to count - 1
    checked = nativeGpu.status(_deviceGet(slot, i), "cuDeviceGet")
    device = raw.readU32LE(slot, 0)
    checked = nativeGpu.status(_deviceMemory(slot, device), "cuDeviceTotalMem")
    memory = nativeGpu.readPointer(slot)
    if memory > best then best = memory selected = device end if
  end for
  return selected
end function

function _packedCapability(device)
  value = bytes(4)
  if _attribute(value, 75, device) != 0 then return false end if // Compute capability major.
  major = raw.readU32LE(value, 0)
  if _attribute(value, 76, device) != 0 then return false end if // Compute capability minor.
  return major * 10 + raw.readU32LE(value, 0) >= ptx.packedCapability()
end function

function open()
  checked = nativeGpu.status(_init(0), "cuInit")
  device = _select()
  name = bytes(256)
  checked = nativeGpu.status(_deviceName(name, len(name), device), "cuDeviceGetName")
  slot = bytes(8)
  checked = nativeGpu.status(_createContext(slot, 0, device), "cuCtxCreate")
  context = nativeGpu.readPointer(slot)
  packed = _packedCapability(device)
  if packed then packed = _load(slot, ptx.packedSource()) == 0 end if
  loaded = true
  if not packed then loaded = try(nativeGpu.status(_load(slot, ptx.source()), "cuModuleLoadData")) end if
  if typeof(loaded) == "error" then _destroyContext(context) return loaded end if
  values = bytes(16)
  parameters = bytes(24)
  nativeGpu.writePointer(parameters, 0, nativeBytesPtr(values))
  nativeGpu.writePointer(parameters, 8, nativeBytesPtr(values) + 8)
  module = nativeGpu.readPointer(slot)
  created = try(nativeGpu.status(_streamCreate(slot, 0), "cuStreamCreate"))
  if typeof(created) == "error" then _unload(module) _destroyContext(context) return created end if
  driver = Driver(context, module, nativeGpu.readPointer(slot), values, parameters)
  return nativeGpu.open(driver, raw.decodeUtf8Z(name), 1073741824, packed)
end function
