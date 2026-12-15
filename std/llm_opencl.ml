// SPDX-License-Identifier: Apache-2.0
package std.llm_opencl

import std.bytes as raw
import std.llm_device_compute as nativeGpu
#if defined(MLLM_MINILANG_OPENCL)
import std.llm_device_source as chatKernels
#endif
import std.math as math
import std.process as process

#if TARGET_OS == "windows"
extern function _platforms(count as u32, platforms as ptr, returned as ptr) from "OpenCL.dll" symbol "clGetPlatformIDs" returns i32
extern function _devices(platform as ptr, flags as u64, count as u32, devices as ptr, returned as ptr) from "OpenCL.dll" symbol "clGetDeviceIDs" returns i32
extern function _deviceInfo(device as ptr, key as u32, size as u64, result as bytes, returned as ptr) from "OpenCL.dll" symbol "clGetDeviceInfo" returns i32
extern function _context(properties as ptr, count as u32, devices as bytes, notify as ptr, user as ptr, code as bytes) from "OpenCL.dll" symbol "clCreateContext" returns ptr
extern function _queue(context as ptr, device as ptr, properties as u64, code as bytes) from "OpenCL.dll" symbol "clCreateCommandQueue" returns ptr
extern function _source(context as ptr, count as u32, strings as bytes, lengths as bytes, code as bytes) from "OpenCL.dll" symbol "clCreateProgramWithSource" returns ptr
extern function _build(program as ptr, count as u32, devices as bytes, options as cstr, notify as ptr, user as ptr) from "OpenCL.dll" symbol "clBuildProgram" returns i32
extern function _buildInfo(program as ptr, device as ptr, key as u32, size as u64, result as ptr, returned as ptr) from "OpenCL.dll" symbol "clGetProgramBuildInfo" returns i32
extern function _kernel(program as ptr, name as cstr, code as bytes) from "OpenCL.dll" symbol "clCreateKernel" returns ptr
extern function _buffer(context as ptr, flags as u64, size as u64, data as ptr, code as bytes) from "OpenCL.dll" symbol "clCreateBuffer" returns ptr
extern function _write(queue as ptr, buffer as ptr, blocking as u32, offset as u64, size as u64, data as ptr, n as u32, events as ptr, result as ptr) from "OpenCL.dll" symbol "clEnqueueWriteBuffer" returns i32
extern function _read(queue as ptr, buffer as ptr, blocking as u32, offset as u64, size as u64, data as bytes, n as u32, events as ptr, result as ptr) from "OpenCL.dll" symbol "clEnqueueReadBuffer" returns i32
extern function _zero(queue as ptr, buffer as ptr, value as bytes, valueSize as u64, offset as u64, size as u64, n as u32, events as ptr, result as ptr) from "OpenCL.dll" symbol "clEnqueueFillBuffer" returns i32
extern function _copy(queue as ptr, fromBuffer as ptr, toBuffer as ptr, source as u64, destination as u64, size as u64, n as u32, events as ptr, result as ptr) from "OpenCL.dll" symbol "clEnqueueCopyBuffer" returns i32
extern function _argument(kernel as ptr, index as u32, size as u64, value as ptr) from "OpenCL.dll" symbol "clSetKernelArg" returns i32
extern function _enqueue(queue as ptr, kernel as ptr, dimensions as u32, offset as ptr, globalSize as bytes, localSize as bytes, n as u32, events as ptr, result as ptr) from "OpenCL.dll" symbol "clEnqueueNDRangeKernel" returns i32
extern function _finish(queue as ptr) from "OpenCL.dll" symbol "clFinish" returns i32
extern function _releaseContext(handle as ptr) from "OpenCL.dll" symbol "clReleaseContext" returns i32
extern function _releaseCommandQueue(handle as ptr) from "OpenCL.dll" symbol "clReleaseCommandQueue" returns i32
extern function _releaseProgram(handle as ptr) from "OpenCL.dll" symbol "clReleaseProgram" returns i32
extern function _releaseKernel(handle as ptr) from "OpenCL.dll" symbol "clReleaseKernel" returns i32
extern function _releaseMemObject(handle as ptr) from "OpenCL.dll" symbol "clReleaseMemObject" returns i32
#else
extern function _platforms(count as u32, platforms as ptr, returned as ptr) from "libOpenCL.so.1" symbol "clGetPlatformIDs" returns i32
extern function _devices(platform as ptr, flags as u64, count as u32, devices as ptr, returned as ptr) from "libOpenCL.so.1" symbol "clGetDeviceIDs" returns i32
extern function _deviceInfo(device as ptr, key as u32, size as u64, result as bytes, returned as ptr) from "libOpenCL.so.1" symbol "clGetDeviceInfo" returns i32
extern function _context(properties as ptr, count as u32, devices as bytes, notify as ptr, user as ptr, code as bytes) from "libOpenCL.so.1" symbol "clCreateContext" returns ptr
extern function _queue(context as ptr, device as ptr, properties as u64, code as bytes) from "libOpenCL.so.1" symbol "clCreateCommandQueue" returns ptr
extern function _source(context as ptr, count as u32, strings as bytes, lengths as bytes, code as bytes) from "libOpenCL.so.1" symbol "clCreateProgramWithSource" returns ptr
extern function _build(program as ptr, count as u32, devices as bytes, options as cstr, notify as ptr, user as ptr) from "libOpenCL.so.1" symbol "clBuildProgram" returns i32
extern function _buildInfo(program as ptr, device as ptr, key as u32, size as u64, result as ptr, returned as ptr) from "libOpenCL.so.1" symbol "clGetProgramBuildInfo" returns i32
extern function _kernel(program as ptr, name as cstr, code as bytes) from "libOpenCL.so.1" symbol "clCreateKernel" returns ptr
extern function _buffer(context as ptr, flags as u64, size as u64, data as ptr, code as bytes) from "libOpenCL.so.1" symbol "clCreateBuffer" returns ptr
extern function _write(queue as ptr, buffer as ptr, blocking as u32, offset as u64, size as u64, data as ptr, n as u32, events as ptr, result as ptr) from "libOpenCL.so.1" symbol "clEnqueueWriteBuffer" returns i32
extern function _read(queue as ptr, buffer as ptr, blocking as u32, offset as u64, size as u64, data as bytes, n as u32, events as ptr, result as ptr) from "libOpenCL.so.1" symbol "clEnqueueReadBuffer" returns i32
extern function _zero(queue as ptr, buffer as ptr, value as bytes, valueSize as u64, offset as u64, size as u64, n as u32, events as ptr, result as ptr) from "libOpenCL.so.1" symbol "clEnqueueFillBuffer" returns i32
extern function _copy(queue as ptr, fromBuffer as ptr, toBuffer as ptr, source as u64, destination as u64, size as u64, n as u32, events as ptr, result as ptr) from "libOpenCL.so.1" symbol "clEnqueueCopyBuffer" returns i32
extern function _argument(kernel as ptr, index as u32, size as u64, value as ptr) from "libOpenCL.so.1" symbol "clSetKernelArg" returns i32
extern function _enqueue(queue as ptr, kernel as ptr, dimensions as u32, offset as ptr, globalSize as bytes, localSize as bytes, n as u32, events as ptr, result as ptr) from "libOpenCL.so.1" symbol "clEnqueueNDRangeKernel" returns i32
extern function _finish(queue as ptr) from "libOpenCL.so.1" symbol "clFinish" returns i32
extern function _releaseContext(handle as ptr) from "libOpenCL.so.1" symbol "clReleaseContext" returns i32
extern function _releaseCommandQueue(handle as ptr) from "libOpenCL.so.1" symbol "clReleaseCommandQueue" returns i32
extern function _releaseProgram(handle as ptr) from "libOpenCL.so.1" symbol "clReleaseProgram" returns i32
extern function _releaseKernel(handle as ptr) from "libOpenCL.so.1" symbol "clReleaseKernel" returns i32
extern function _releaseMemObject(handle as ptr) from "libOpenCL.so.1" symbol "clReleaseMemObject" returns i32
#endif

struct Driver
  context
  queue
  program
  args
  globalSize
  localSize

  function enter() return true end function

  function allocate(size)
    code = bytes(4)
    buffer = _buffer(this.context, 1, size, 0, code)
    checked = nativeGpu.status(raw.readU32LE(code, 0), "clCreateBuffer")
    return buffer
  end function

  function release(handle) _releaseMemObject(handle) end function

  function write(handle, offset, pointer, size)
    return nativeGpu.status(_write(this.queue, handle, 1, offset, size, pointer, 0, 0, 0), "clEnqueueWriteBuffer")
  end function

  function read(handle, offset, data, size)
    return nativeGpu.status(_read(this.queue, handle, 1, offset, size, data, 0, 0, 0), "clEnqueueReadBuffer")
  end function

  function copy(handle, destination, source, size)
    return nativeGpu.status(_copy(this.queue, handle, handle, source, destination, size, 0, 0, 0), "clEnqueueCopyBuffer")
  end function

  function transfer(source, destination, size)
    return nativeGpu.status(_copy(this.queue, source, destination, 0, 0, size, 0, 0, 0), "clEnqueueCopyBuffer prefix")
  end function

  function zero(handle, size)
    return nativeGpu.status(_zero(this.queue, handle, bytes(4), 4, 0, size, 0, 0, 0), "clEnqueueFillBuffer")
  end function

  function kernel(name)
    code = bytes(4)
    handle = _kernel(this.program, name, code)
    checked = nativeGpu.status(raw.readU32LE(code, 0), "clCreateKernel " + name)
    return handle
  end function

  function releaseKernel(handle) _releaseKernel(handle) end function

  function bind(kernel, backing, arena, parameters)
    nativeGpu.writePointer(this.args, 0, backing)
    nativeGpu.writePointer(this.args, 8, arena)
    pointer = nativeBytesPtr(this.args)
    checked = nativeGpu.status(_argument(kernel, 0, 8, pointer), "clSetKernelArg backing")
    checked = nativeGpu.status(_argument(kernel, 1, 8, pointer + 8), "clSetKernelArg arena")
    return nativeGpu.status(_argument(kernel, 2, 64, nativeBytesPtr(parameters)), "clSetKernelArg parameters")
  end function

  function launch(kernel, backing, arena, parameters, x, y, z, localX, localY)
    bound = this.bind(kernel, backing, arena, parameters)
    return this.launchBound(kernel, x, y, z, localX, localY)
  end function

  function launchBound(kernel, x, y, z, localX, localY)
    nativeGpu.writePointer(this.globalSize, 0, x * localX)
    nativeGpu.writePointer(this.globalSize, 8, y * localY)
    nativeGpu.writePointer(this.globalSize, 16, z)
    nativeGpu.writePointer(this.localSize, 0, localX)
    nativeGpu.writePointer(this.localSize, 8, localY)
    nativeGpu.writePointer(this.localSize, 16, 1)
    return nativeGpu.status(_enqueue(this.queue, kernel, 3, 0, this.globalSize, this.localSize, 0, 0, 0), "clEnqueueNDRangeKernel")
  end function

  // Static bindings and dispatch sizes can be reused for each audio frame.
  function replay(kernel, parameters, grid, group)
    if parameters is not void then
      checked = nativeGpu.status(_argument(kernel, 2, 64, nativeBytesPtr(parameters)), "clSetKernelArg replay")
    end if
    return nativeGpu.status(_enqueue(this.queue, kernel, 3, 0, grid, group, 0, 0, 0), "clEnqueueNDRangeKernel replay")
  end function

  function finish() return nativeGpu.status(_finish(this.queue), "clFinish") end function

  function close()
    if this.program != 0 then _releaseProgram(this.program) end if
    if this.queue != 0 then _releaseCommandQueue(this.queue) end if
    if this.context != 0 then _releaseContext(this.context) end if
  end function
end struct

function _property(device, key, size)
  data = bytes(size)
  checked = nativeGpu.status(_deviceInfo(device, key, size, data, 0), "clGetDeviceInfo " + str(key))
  if size == 4 then return raw.readU32LE(data, 0) end if
  return nativeGpu.readPointer(data)
end function

function _select(minimumGroup)
  count = bytes(4)
  checked = nativeGpu.status(_platforms(0, 0, nativeBytesPtr(count)), "clGetPlatformIDs")
  platforms = raw.readU32LE(count, 0)
  handles = bytes(platforms * 8)
  checked = nativeGpu.status(_platforms(platforms, nativeBytesPtr(handles), 0), "clGetPlatformIDs")
  requested = process.environment("MINILLM_GPU_DEVICE")
  if requested is not void and requested != "" then
    requested = toNumber(requested)
    if typeof(requested) != "int" or requested < 0 then return error(nativeGpu.DEVICE_ERROR, "MINILLM_GPU_DEVICE must be a non-negative integer") end if
  else requested = -1 end if
  selected = 0
  index = 0
  best = -1
  for i = 0 to platforms - 1
    platform = nativeGpu.readPointer(handles, i * 8)
    code = _devices(platform, 4, 0, 0, nativeBytesPtr(count))
    if code == -1 then continue end if // CL_DEVICE_NOT_FOUND
    checked = nativeGpu.status(code, "clGetDeviceIDs")
    size = raw.readU32LE(count, 0)
    devices = bytes(size * 8)
    checked = nativeGpu.status(_devices(platform, 4, size, nativeBytesPtr(devices), 0), "clGetDeviceIDs")
    for j = 0 to size - 1
      device = nativeGpu.readPointer(devices, j * 8)
      available = _property(device, 0x1027, 4)
      compiler = _property(device, 0x1028, 4)
      littleEndian = _property(device, 0x1026, 4)
      group = _property(device, 0x1004, 8)
      if available == 0 or compiler == 0 or littleEndian == 0 or group < minimumGroup then continue end if
      if requested == index then return device end if
      index = index + 1
      unified = _property(device, 0x1035, 4)
      memory = _property(device, 0x101F, 8)
      score = memory + (1 - unified) * 1099511627776
      if score > best then best = score selected = device end if
    end for
  end for
  if requested >= 0 or selected == 0 then return error(nativeGpu.DEVICE_ERROR, "no matching OpenCL GPU with a device compiler") end if
  return selected
end function

function _initialize(driver, device, programText)
  slot = bytes(8)
  code = bytes(4)
  nativeGpu.writePointer(slot, 0, device)
  driver.context = _context(0, 1, slot, 0, 0, code)
  checked = nativeGpu.status(raw.readU32LE(code, 0), "clCreateContext")
  driver.queue = _queue(driver.context, device, 0, code)
  checked = nativeGpu.status(raw.readU32LE(code, 0), "clCreateCommandQueue")

  source = bytes(programText)
  pointer = bytes(8)
  size = bytes(8)
  nativeGpu.writePointer(pointer, 0, nativeBytesPtr(source))
  nativeGpu.writePointer(size, 0, len(source))
  driver.program = _source(driver.context, 1, pointer, size, code)
  checked = nativeGpu.status(raw.readU32LE(code, 0), "clCreateProgramWithSource")
  built = _build(driver.program, 1, slot, "-cl-std=CL1.2", 0, 0)
  if built == 0 then return true end if
  logged = _buildInfo(driver.program, device, 0x1183, 0, 0, nativeBytesPtr(size))
  log = bytes(math.min(nativeGpu.readPointer(size), 1048576))
  logged = _buildInfo(driver.program, device, 0x1183, len(log), nativeBytesPtr(log), 0)
  return error(nativeGpu.DEVICE_ERROR, "OpenCL kernel build failed (" + str(built) + "): " + raw.decodeUtf8Z(log))
end function

function compileProgram(programText, minimumGroup = 128, allowMma = false, requireInt8 = false)
  device = _select(minimumGroup)
  name = bytes(256)
  checked = nativeGpu.status(_deviceInfo(device, 0x102B, len(name), name, 0), "clGetDeviceInfo device name")
  limit = _property(device, 0x1010, 8)
  memory = _property(device, 0x101F, 8)
  unified = _property(device, 0x1035, 4)
  vendor = bytes(256)
  checked = nativeGpu.status(_deviceInfo(device, 0x102C, len(vendor), vendor, 0), "clGetDeviceInfo vendor")
  // NVIDIA's OpenCL compiler can accept inline PTX. Probe the actual device
  // and still allow the portable program on drivers without that extension.
  mma = false
  if allowMma and process.environment("MINILLM_GENERATION_FP32") != "1" and _property(device, 0x1001, 4) == 0x10DE then
    major = try(_property(device, 0x4000, 4)) // CL_DEVICE_COMPUTE_CAPABILITY_MAJOR_NV
    if typeof(major) == "int" and major >= 8 then mma = true end if
  end if
  if requireInt8 then
    if not mma then return error(nativeGpu.DEVICE_ERROR, "INT8 needs NVIDIA Tensor Cores (compute capability 8.0+) with MINILLM_GENERATION_FP32 unset. Use sd35 or flux3 for portable generation.") end if
    programText = "#define MLLM_INT8 1\n" + programText
  end if
  driver = Driver(0, 0, 0, bytes(16), bytes(24), bytes(24))
  if mma then
    initialized = try(_initialize(driver, device, "#define MLLM_MMA 1\n" + programText))
    if typeof(initialized) != "error" then return [driver, raw.decodeUtf8Z(name), limit, true, memory, unified, raw.decodeUtf8Z(vendor)] end if
    driver.close()
    if requireInt8 then return initialized end if
    driver = Driver(0, 0, 0, bytes(16), bytes(24), bytes(24))
  end if
  initialized = try(_initialize(driver, device, programText))
  if typeof(initialized) == "error" then driver.close() return initialized end if
  return [driver, raw.decodeUtf8Z(name), limit, false, memory, unified, raw.decodeUtf8Z(vendor)]
end function

#if defined(MLLM_MINILANG_OPENCL)
function open()
  compiled = compileProgram(chatKernels.source())
  return nativeGpu.open(compiled[0], compiled[1], math.min(compiled[2], 1073741824))
end function
#endif
