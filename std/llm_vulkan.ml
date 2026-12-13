// SPDX-License-Identifier: Apache-2.0
// Native Vulkan compute. Layouts follow the 64-bit Vulkan C ABI.
package std.llm_vulkan

import std.bytes as raw
import std.ds.hashmap as map
import std.llm_gguf as gguf
import std.llm_spirv as spirv
import std.process as process
import std.threading as threads

#if TARGET_OS == "windows"
extern function _createInstance(info as bytes, allocator as ptr, instance as bytes) from "vulkan-1.dll" symbol "vkCreateInstance" returns i32
extern function _destroyInstance(instance as ptr, allocator as ptr) from "vulkan-1.dll" symbol "vkDestroyInstance" returns void
extern function _devices(instance as ptr, count as bytes, devices as bytes) from "vulkan-1.dll" symbol "vkEnumeratePhysicalDevices" returns i32
extern function _queueFamilies(physical as ptr, count as bytes, props as bytes) from "vulkan-1.dll" symbol "vkGetPhysicalDeviceQueueFamilyProperties" returns void
extern function _properties(physical as ptr, props as bytes) from "vulkan-1.dll" symbol "vkGetPhysicalDeviceProperties" returns void
extern function _memoryProperties(physical as ptr, props as bytes) from "vulkan-1.dll" symbol "vkGetPhysicalDeviceMemoryProperties" returns void
extern function _createDevice(physical as ptr, info as bytes, allocator as ptr, device as bytes) from "vulkan-1.dll" symbol "vkCreateDevice" returns i32
extern function _destroyDevice(device as ptr, allocator as ptr) from "vulkan-1.dll" symbol "vkDestroyDevice" returns void
extern function _deviceQueue(device as ptr, family as u32, index as u32, queue as bytes) from "vulkan-1.dll" symbol "vkGetDeviceQueue" returns void
extern function _createBuffer(device as ptr, info as bytes, allocator as ptr, buffer as bytes) from "vulkan-1.dll" symbol "vkCreateBuffer" returns i32
extern function _destroyBuffer(device as ptr, buffer as ptr, allocator as ptr) from "vulkan-1.dll" symbol "vkDestroyBuffer" returns void
extern function _bufferRequirements(device as ptr, buffer as ptr, req as bytes) from "vulkan-1.dll" symbol "vkGetBufferMemoryRequirements" returns void
extern function _allocMemory(device as ptr, info as bytes, allocator as ptr, mem as bytes) from "vulkan-1.dll" symbol "vkAllocateMemory" returns i32
extern function _freeMemory(device as ptr, mem as ptr, allocator as ptr) from "vulkan-1.dll" symbol "vkFreeMemory" returns void
extern function _bindMemory(device as ptr, buffer as ptr, mem as ptr, offset as u64) from "vulkan-1.dll" symbol "vkBindBufferMemory" returns i32
extern function _mapMemory(device as ptr, mem as ptr, offset as u64, size as u64, flags as u32, address as bytes) from "vulkan-1.dll" symbol "vkMapMemory" returns i32
extern function _unmapMemory(device as ptr, mem as ptr) from "vulkan-1.dll" symbol "vkUnmapMemory" returns void
extern function _descriptorLayout(device as ptr, info as bytes, allocator as ptr, result as bytes) from "vulkan-1.dll" symbol "vkCreateDescriptorSetLayout" returns i32
extern function _destroyDescriptorLayout(device as ptr, handle as ptr, allocator as ptr) from "vulkan-1.dll" symbol "vkDestroyDescriptorSetLayout" returns void
extern function _descriptorPool(device as ptr, info as bytes, allocator as ptr, result as bytes) from "vulkan-1.dll" symbol "vkCreateDescriptorPool" returns i32
extern function _destroyDescriptorPool(device as ptr, handle as ptr, allocator as ptr) from "vulkan-1.dll" symbol "vkDestroyDescriptorPool" returns void
extern function _allocateDescriptors(device as ptr, info as bytes, result as bytes) from "vulkan-1.dll" symbol "vkAllocateDescriptorSets" returns i32
extern function _updateDescriptors(device as ptr, count as u32, writes as bytes, copyCount as u32, copies as ptr) from "vulkan-1.dll" symbol "vkUpdateDescriptorSets" returns void
extern function _shader(device as ptr, info as bytes, allocator as ptr, result as bytes) from "vulkan-1.dll" symbol "vkCreateShaderModule" returns i32
extern function _destroyShader(device as ptr, handle as ptr, allocator as ptr) from "vulkan-1.dll" symbol "vkDestroyShaderModule" returns void
extern function _pipelineLayout(device as ptr, info as bytes, allocator as ptr, result as bytes) from "vulkan-1.dll" symbol "vkCreatePipelineLayout" returns i32
extern function _destroyPipelineLayout(device as ptr, handle as ptr, allocator as ptr) from "vulkan-1.dll" symbol "vkDestroyPipelineLayout" returns void
extern function _computePipeline(device as ptr, cache as ptr, count as u32, info as bytes, allocator as ptr, result as bytes) from "vulkan-1.dll" symbol "vkCreateComputePipelines" returns i32
extern function _destroyPipeline(device as ptr, handle as ptr, allocator as ptr) from "vulkan-1.dll" symbol "vkDestroyPipeline" returns void
extern function _commandPool(device as ptr, info as bytes, allocator as ptr, result as bytes) from "vulkan-1.dll" symbol "vkCreateCommandPool" returns i32
extern function _destroyCommandPool(device as ptr, handle as ptr, allocator as ptr) from "vulkan-1.dll" symbol "vkDestroyCommandPool" returns void
extern function _allocateCommand(device as ptr, info as bytes, result as bytes) from "vulkan-1.dll" symbol "vkAllocateCommandBuffers" returns i32
extern function _beginCommand(command as ptr, info as bytes) from "vulkan-1.dll" symbol "vkBeginCommandBuffer" returns i32
extern function _endCommand(command as ptr) from "vulkan-1.dll" symbol "vkEndCommandBuffer" returns i32
extern function _bindPipeline(command as ptr, bindPoint as u32, pipeline as ptr) from "vulkan-1.dll" symbol "vkCmdBindPipeline" returns void
extern function _bindSets(command as ptr, bindPoint as u32, layout as ptr, first as u32, count as u32, sets as bytes, n as u32, offsets as ptr) from "vulkan-1.dll" symbol "vkCmdBindDescriptorSets" returns void
extern function _push(command as ptr, layout as ptr, stages as u32, offset as u32, size as u32, values as bytes) from "vulkan-1.dll" symbol "vkCmdPushConstants" returns void
extern function _dispatch(command as ptr, x as u32, y as u32, z as u32) from "vulkan-1.dll" symbol "vkCmdDispatch" returns void
extern function _dispatchIndirect(command as ptr, buffer as ptr, offset as u64) from "vulkan-1.dll" symbol "vkCmdDispatchIndirect" returns void
extern function _copyBuffer(command as ptr, source as ptr, destination as ptr, count as u32, regions as bytes) from "vulkan-1.dll" symbol "vkCmdCopyBuffer" returns void
extern function _barrier(command as ptr, source as u32, destination as u32, flags as u32, count as u32, barriers as bytes, bufferCount as u32, buffers as ptr, imageCount as u32, images as ptr) from "vulkan-1.dll" symbol "vkCmdPipelineBarrier" returns void
extern function _submit(queue as ptr, count as u32, info as bytes, fence as ptr) from "vulkan-1.dll" symbol "vkQueueSubmit" returns i32
extern function _wait(queue as ptr) from "vulkan-1.dll" symbol "vkQueueWaitIdle" returns i32
extern function _copyTo(address as ptr, source as bytes, count as u64) from "kernel32.dll" symbol "RtlMoveMemory" returns ptr
extern function _copyFrom(destination as bytes, address as ptr, count as u64) from "kernel32.dll" symbol "RtlMoveMemory" returns ptr
#else
extern function _createInstance(info as bytes, allocator as ptr, instance as bytes) from "libvulkan.so.1" symbol "vkCreateInstance" returns i32
extern function _destroyInstance(instance as ptr, allocator as ptr) from "libvulkan.so.1" symbol "vkDestroyInstance" returns void
extern function _devices(instance as ptr, count as bytes, devices as bytes) from "libvulkan.so.1" symbol "vkEnumeratePhysicalDevices" returns i32
extern function _queueFamilies(physical as ptr, count as bytes, props as bytes) from "libvulkan.so.1" symbol "vkGetPhysicalDeviceQueueFamilyProperties" returns void
extern function _properties(physical as ptr, props as bytes) from "libvulkan.so.1" symbol "vkGetPhysicalDeviceProperties" returns void
extern function _memoryProperties(physical as ptr, props as bytes) from "libvulkan.so.1" symbol "vkGetPhysicalDeviceMemoryProperties" returns void
extern function _createDevice(physical as ptr, info as bytes, allocator as ptr, device as bytes) from "libvulkan.so.1" symbol "vkCreateDevice" returns i32
extern function _destroyDevice(device as ptr, allocator as ptr) from "libvulkan.so.1" symbol "vkDestroyDevice" returns void
extern function _deviceQueue(device as ptr, family as u32, index as u32, queue as bytes) from "libvulkan.so.1" symbol "vkGetDeviceQueue" returns void
extern function _createBuffer(device as ptr, info as bytes, allocator as ptr, buffer as bytes) from "libvulkan.so.1" symbol "vkCreateBuffer" returns i32
extern function _destroyBuffer(device as ptr, buffer as ptr, allocator as ptr) from "libvulkan.so.1" symbol "vkDestroyBuffer" returns void
extern function _bufferRequirements(device as ptr, buffer as ptr, req as bytes) from "libvulkan.so.1" symbol "vkGetBufferMemoryRequirements" returns void
extern function _allocMemory(device as ptr, info as bytes, allocator as ptr, mem as bytes) from "libvulkan.so.1" symbol "vkAllocateMemory" returns i32
extern function _freeMemory(device as ptr, mem as ptr, allocator as ptr) from "libvulkan.so.1" symbol "vkFreeMemory" returns void
extern function _bindMemory(device as ptr, buffer as ptr, mem as ptr, offset as u64) from "libvulkan.so.1" symbol "vkBindBufferMemory" returns i32
extern function _mapMemory(device as ptr, mem as ptr, offset as u64, size as u64, flags as u32, address as bytes) from "libvulkan.so.1" symbol "vkMapMemory" returns i32
extern function _unmapMemory(device as ptr, mem as ptr) from "libvulkan.so.1" symbol "vkUnmapMemory" returns void
extern function _descriptorLayout(device as ptr, info as bytes, allocator as ptr, result as bytes) from "libvulkan.so.1" symbol "vkCreateDescriptorSetLayout" returns i32
extern function _destroyDescriptorLayout(device as ptr, handle as ptr, allocator as ptr) from "libvulkan.so.1" symbol "vkDestroyDescriptorSetLayout" returns void
extern function _descriptorPool(device as ptr, info as bytes, allocator as ptr, result as bytes) from "libvulkan.so.1" symbol "vkCreateDescriptorPool" returns i32
extern function _destroyDescriptorPool(device as ptr, handle as ptr, allocator as ptr) from "libvulkan.so.1" symbol "vkDestroyDescriptorPool" returns void
extern function _allocateDescriptors(device as ptr, info as bytes, result as bytes) from "libvulkan.so.1" symbol "vkAllocateDescriptorSets" returns i32
extern function _updateDescriptors(device as ptr, count as u32, writes as bytes, copyCount as u32, copies as ptr) from "libvulkan.so.1" symbol "vkUpdateDescriptorSets" returns void
extern function _shader(device as ptr, info as bytes, allocator as ptr, result as bytes) from "libvulkan.so.1" symbol "vkCreateShaderModule" returns i32
extern function _destroyShader(device as ptr, handle as ptr, allocator as ptr) from "libvulkan.so.1" symbol "vkDestroyShaderModule" returns void
extern function _pipelineLayout(device as ptr, info as bytes, allocator as ptr, result as bytes) from "libvulkan.so.1" symbol "vkCreatePipelineLayout" returns i32
extern function _destroyPipelineLayout(device as ptr, handle as ptr, allocator as ptr) from "libvulkan.so.1" symbol "vkDestroyPipelineLayout" returns void
extern function _computePipeline(device as ptr, cache as ptr, count as u32, info as bytes, allocator as ptr, result as bytes) from "libvulkan.so.1" symbol "vkCreateComputePipelines" returns i32
extern function _destroyPipeline(device as ptr, handle as ptr, allocator as ptr) from "libvulkan.so.1" symbol "vkDestroyPipeline" returns void
extern function _commandPool(device as ptr, info as bytes, allocator as ptr, result as bytes) from "libvulkan.so.1" symbol "vkCreateCommandPool" returns i32
extern function _destroyCommandPool(device as ptr, handle as ptr, allocator as ptr) from "libvulkan.so.1" symbol "vkDestroyCommandPool" returns void
extern function _allocateCommand(device as ptr, info as bytes, result as bytes) from "libvulkan.so.1" symbol "vkAllocateCommandBuffers" returns i32
extern function _beginCommand(command as ptr, info as bytes) from "libvulkan.so.1" symbol "vkBeginCommandBuffer" returns i32
extern function _endCommand(command as ptr) from "libvulkan.so.1" symbol "vkEndCommandBuffer" returns i32
extern function _bindPipeline(command as ptr, bindPoint as u32, pipeline as ptr) from "libvulkan.so.1" symbol "vkCmdBindPipeline" returns void
extern function _bindSets(command as ptr, bindPoint as u32, layout as ptr, first as u32, count as u32, sets as bytes, n as u32, offsets as ptr) from "libvulkan.so.1" symbol "vkCmdBindDescriptorSets" returns void
extern function _push(command as ptr, layout as ptr, stages as u32, offset as u32, size as u32, values as bytes) from "libvulkan.so.1" symbol "vkCmdPushConstants" returns void
extern function _dispatch(command as ptr, x as u32, y as u32, z as u32) from "libvulkan.so.1" symbol "vkCmdDispatch" returns void
extern function _dispatchIndirect(command as ptr, buffer as ptr, offset as u64) from "libvulkan.so.1" symbol "vkCmdDispatchIndirect" returns void
extern function _copyBuffer(command as ptr, source as ptr, destination as ptr, count as u32, regions as bytes) from "libvulkan.so.1" symbol "vkCmdCopyBuffer" returns void
extern function _barrier(command as ptr, source as u32, destination as u32, flags as u32, count as u32, barriers as bytes, bufferCount as u32, buffers as ptr, imageCount as u32, images as ptr) from "libvulkan.so.1" symbol "vkCmdPipelineBarrier" returns void
extern function _submit(queue as ptr, count as u32, info as bytes, fence as ptr) from "libvulkan.so.1" symbol "vkQueueSubmit" returns i32
extern function _wait(queue as ptr) from "libvulkan.so.1" symbol "vkQueueWaitIdle" returns i32
extern function _copyTo(address as ptr, source as bytes, count as u64) from "libc.so.6" symbol "memmove" returns ptr
extern function _copyFrom(destination as bytes, address as ptr, count as u64) from "libc.so.6" symbol "memmove" returns ptr
#endif

const VULKAN_ERROR = 1795
const STORAGE_BUFFER = 7
const COMPUTE_STAGE = 32
const MAX_STORAGE_BYTES = 134217728
const STORAGE_USAGE = 0x20
const INDIRECT_USAGE = 0x100
const TRANSFER_SRC_USAGE = 1
const TRANSFER_DST_USAGE = 2

function _structure(size, kind)
  data = bytes(size)
  raw.writeU32LE(data, 0, kind)
  return data
end function

function _get(data, offset)
  return raw.readU32LE(data, offset) | (raw.readU32LE(data, offset + 4) << 32)
end function

function _put(data, offset, value)
  raw.writeU32LE(data, offset, value & 0xFFFFFFFF)
  raw.writeU32LE(data, offset + 4, (value >> 32) & 0xFFFFFFFF)
end function

function _check(status, operation)
  if status != 0 then return error(VULKAN_ERROR, operation + " failed with VkResult " + str(status)) end if
end function

struct Buffer
  handle
  memory
  size
  address

  function close(device)
    if this.address != 0 then _unmapMemory(device, this.memory) end if
    if this.handle != 0 then _destroyBuffer(device, this.handle, 0) end if
    if this.memory != 0 then _freeMemory(device, this.memory, 0) end if
  end function
end struct

struct Compute
  instance
  device
  queue
  name
  family
  memory
  jobs
  programs
  mutex
  residentBytes

  function close()
    if this.device != 0 then
      for each job in this.jobs
        job.close()
      end for
      for each kind in this.programs.keysArray()
        program = this.programs.get(kind)
        program.close()
      end for
      _destroyDevice(this.device, 0)
      this.device = 0
      this.jobs = []
      this.mutex.close()
    end if
    if this.instance != 0 then
      _destroyInstance(this.instance, 0)
      this.instance = 0
    end if
  end function

  function matrixVector(weights, input, width, rows, kind)
    matrix = this.prepare(weights, width, rows, kind)
    return matrix.multiplyBytes(input)
  end function

  function prepare(weights, width, rows, kind)
    if this.device == 0 then return error(VULKAN_ERROR, "Vulkan compute is closed") end if
    layout = gguf.tensorLayout(kind)
    if layout is void then return error(VULKAN_ERROR, "unsupported Vulkan tensor format") end if
    if typeof(weights) != "bytes" or typeof(width) != "int" or typeof(rows) != "int" or width < 1 or rows < 1 or width > 32768 or width % layout[0] != 0 then return error(VULKAN_ERROR, "invalid Vulkan matrix shape") end if
    rowBytes = (width div layout[0]) * layout[1]
    if rows > 4194240 or len(weights) != rowBytes * rows then return error(VULKAN_ERROR, "invalid Vulkan matrix data") end if
    if not this.mutex.acquire() then return error(VULKAN_ERROR, "could not lock Vulkan device") end if
    prepared = try(_prepare(this, weights, width, rows, rowBytes, kind, width * 4))
    this.mutex.release()
    return prepared
  end function

  function prepareDelta(width, heads)
    if this.device == 0 then return error(VULKAN_ERROR, "Vulkan compute is closed") end if
    rows = width * heads
    size = width * rows * 4
    if width < 1 or heads < 1 or size >= MAX_STORAGE_BYTES then return error(VULKAN_ERROR, "invalid recurrent state shape") end if
    payload = bytes(size)
    if not this.mutex.acquire() then return error(VULKAN_ERROR, "could not lock Vulkan device") end if
    prepared = try(_prepare(this, payload, width, rows, width * 4, spirv.DELTA_STATE, (rows * 3 + heads * 2) * 4))
    this.mutex.release()
    return prepared
  end function

  function prepareAttention(width, heads, kvHeads, context, scale)
    if this.device == 0 then return error(VULKAN_ERROR, "Vulkan compute is closed") end if
    if width < 1 or heads < 1 or kvHeads < 1 or heads % kvHeads != 0 or context < 1 or len(scale) != 4 then
      return error(VULKAN_ERROR, "invalid Vulkan attention shape")
    end if
    cacheBytes = context * kvHeads * width * 8
    scratchBytes = (heads * (width + context + 1)) * 4
    if cacheBytes > MAX_STORAGE_BYTES or scratchBytes > MAX_STORAGE_BYTES then return end if
    if not this.mutex.acquire() then return error(VULKAN_ERROR, "could not lock Vulkan device") end if
    prepared = try(_prepareAttention(this, width, heads, kvHeads, context, scale, cacheBytes, scratchBytes))
    this.mutex.release()
    return prepared
  end function
end struct

struct ResidentMatrix
  compute
  parts
  inputBytes
  rows

  function multiplyBytes(input)
    if typeof(input) != "bytes" or len(input) != this.inputBytes then
      return error(VULKAN_ERROR, "invalid Vulkan vector shape")
    end if
    if this.compute.device == 0 or len(this.parts) == 0 then return error(VULKAN_ERROR, "Vulkan matrix is closed") end if
    if not this.compute.mutex.acquire() then return error(VULKAN_ERROR, "could not lock Vulkan device") end if
    output = try(_multiply(this, input))
    this.compute.mutex.release()
    return output
  end function

  function close()
    if len(this.parts) == 0 or this.compute.device == 0 then return true end if
    if not this.compute.mutex.acquire() then return error(VULKAN_ERROR, "could not lock Vulkan device") end if
    _freeJobs(this.compute, this.parts)
    this.parts = []
    this.compute.mutex.release()
    return true
  end function

  function snapshot()
    if len(this.parts) != 1 or this.compute.device == 0 then return error(VULKAN_ERROR, "invalid recurrent GPU state") end if
    state = this.parts[0].buffers[0]
    copy = bytes(state.size)
    if not this.compute.mutex.acquire() then return error(VULKAN_ERROR, "could not lock Vulkan device") end if
    _copyFrom(copy, state.address, state.size)
    this.compute.mutex.release()
    return copy
  end function

  function restore(copy)
    if len(this.parts) != 1 or this.compute.device == 0 then return error(VULKAN_ERROR, "invalid recurrent GPU state") end if
    state = this.parts[0].buffers[0]
    if typeof(copy) != "bytes" or len(copy) != state.size then return error(VULKAN_ERROR, "invalid recurrent GPU checkpoint") end if
    if not this.compute.mutex.acquire() then return error(VULKAN_ERROR, "could not lock Vulkan device") end if
    _copyTo(state.address, copy, state.size)
    this.compute.mutex.release()
    return true
  end function
end struct

struct ResidentAttention
  compute
  job
  parameters
  dispatchSize
  queryBytes
  rowBytes
  context

  function attend(position, query, key, value)
    if this.job is void or this.compute.device == 0 then return error(VULKAN_ERROR, "Vulkan attention is closed") end if
    if position < 0 or position >= this.context or len(query) != this.queryBytes or len(key) != this.rowBytes or len(value) != this.rowBytes then
      return error(VULKAN_ERROR, "invalid Vulkan attention input")
    end if
    if not this.compute.mutex.acquire() then return error(VULKAN_ERROR, "could not lock Vulkan device") end if
    result = try(_attend(this, position, query, key, value))
    this.compute.mutex.release()
    return result
  end function

  function close()
    if this.job is void or this.compute.device == 0 then return true end if
    if not this.compute.mutex.acquire() then return error(VULKAN_ERROR, "could not lock Vulkan device") end if
    _freeJobs(this.compute, [this.job])
    this.job = void
    this.compute.mutex.release()
    return true
  end function
end struct

function _freeJobs(compute, jobs)
  for each job in jobs
    job.close()
  end for
  active = []
  for each job in compute.jobs
    if job.device != 0 then active = active + [job] end if
  end for
  compute.jobs = active
end function

function _selectDevice(instance, allowSoftware)
  count = bytes(4)
  checked = _check(_devices(instance, count, void), "vkEnumeratePhysicalDevices")
  entries = raw.readU32LE(count, 0)
  if entries == 0 or entries > 128 then return error(VULKAN_ERROR, "no Vulkan device available") end if
  handles = bytes(entries * 8)
  checked = _check(_devices(instance, count, handles), "vkEnumeratePhysicalDevices")
  selected = void
  highest = 0
  for i = 0 to raw.readU32LE(count, 0) - 1
    physical = _get(handles, i * 8)
    props = bytes(1024)
    _properties(physical, props)
    kind = raw.readU32LE(props, 16)
    if kind == 4 and not allowSoftware then continue end if
    familyCount = bytes(4)
    _queueFamilies(physical, familyCount, void)
    limit = raw.readU32LE(familyCount, 0)
    if limit < 1 or limit > 256 then continue end if
    families = bytes(limit * 24)
    _queueFamilies(physical, familyCount, families)
    rank = 2
    if kind == 4 then rank = 1 end if
    if kind == 2 then rank = 3 end if // prefer discrete GPU
    for j = 0 to raw.readU32LE(familyCount, 0) - 1
      if rank > highest and (raw.readU32LE(families, j * 24) & 2) != 0 and raw.readU32LE(families, j * 24 + 4) > 0 then
        highest = rank
        selected = [physical, j, raw.decodeUtf8Z(slice(props, 20, 256))]
      end if
    end for
  end for
  if selected is void then
    if allowSoftware then return error(VULKAN_ERROR, "no Vulkan compute queue available") end if
    return error(VULKAN_ERROR, "no hardware Vulkan compute queue available")
  end if
  return selected
end function

function _openDevice(instance, allowSoftware)
  selected = _selectDevice(instance, allowSoftware)
  physical = selected[0]
  family = selected[1]
  priority = bytes(4)
  raw.writeU32LE(priority, 0, 0x3f800000) // 1.0f
  queueInfo = _structure(40, 2)
  raw.writeU32LE(queueInfo, 20, family)
  raw.writeU32LE(queueInfo, 24, 1)
  _put(queueInfo, 32, nativeBytesPtr(priority))
  info = _structure(72, 3)
  raw.writeU32LE(info, 20, 1)
  _put(info, 24, nativeBytesPtr(queueInfo))
  slot = bytes(8)
  checked = _check(_createDevice(physical, info, 0, slot), "vkCreateDevice")
  device = _get(slot, 0)
  _deviceQueue(device, family, 0, slot)
  memory = bytes(520)
  _memoryProperties(physical, memory)
  mutex = try(threads.Lock.new())
  if typeof(mutex) == "error" then
    _destroyDevice(device, 0)
    return mutex
  end if
  return Compute(instance, device, _get(slot, 0), selected[2], family, memory, [], map.HashMap.new(), mutex, 0)
end function

function open()
  slot = bytes(8)
  checked = _check(_createInstance(_structure(64, 1), 0, slot), "vkCreateInstance")
  instance = _get(slot, 0)
  allowSoftware = process.environment("MLLM_VULKAN_ALLOW_SOFTWARE") == "1"
  result = try(_openDevice(instance, allowSoftware))
  if typeof(result) == "error" then _destroyInstance(instance, 0) end if
  return result
end function

struct Program
  device
  descriptors
  layout
  shader
  pipeline

  function close()
    device = this.device
    if device == 0 then return true end if
    if this.pipeline != 0 then _destroyPipeline(device, this.pipeline, 0) end if
    if this.shader != 0 then _destroyShader(device, this.shader, 0) end if
    if this.layout != 0 then _destroyPipelineLayout(device, this.layout, 0) end if
    if this.descriptors != 0 then _destroyDescriptorLayout(device, this.descriptors, 0) end if
  end function
end struct

struct Job
  device
  buffers
  descriptorPool
  commands
  submission
  commandSlot
  hostOutput

  function close()
    device = this.device
    if this.commands != 0 then _destroyCommandPool(device, this.commands, 0) end if
    if this.descriptorPool != 0 then _destroyDescriptorPool(device, this.descriptorPool, 0) end if
    for each buffer in this.buffers
      buffer.close(device)
    end for
    this.device = 0
    this.buffers = []
    this.hostOutput = void
  end function
end struct

function _buffer(compute, job, size, localMemory, usage = STORAGE_USAGE, mapped = true)
  device = compute.device
  slot = bytes(8)
  info = _structure(56, 12)
  _put(info, 24, size)
  raw.writeU32LE(info, 32, usage)
  checked = _check(_createBuffer(device, info, 0, slot), "vkCreateBuffer")
  buffer = Buffer(_get(slot, 0), 0, size, 0)
  job.buffers = job.buffers + [buffer]
  req = bytes(24)
  _bufferRequirements(device, buffer.handle, req)
  valid = raw.readU32LE(req, 16)
  memory = compute.memory
  index = -1
  for i = 0 to raw.readU32LE(memory, 0) - 1
    flags = raw.readU32LE(memory, 4 + i * 8)
    if (valid & (1 << i)) != 0 and (not mapped or (flags & 6) == 6) then // HOST_VISIBLE and HOST_COHERENT
      if index < 0 and not localMemory then index = i end if
      if (flags & 1) != 0 then index = i break end if // Prefer DEVICE_LOCAL
    end if
  end for
  if index < 0 then return error(VULKAN_ERROR, "no compatible Vulkan memory for buffer") end if
  allocation = _structure(32, 5)
  allocationSize = _get(req, 0)
  _put(allocation, 16, allocationSize)
  raw.writeU32LE(allocation, 24, index)
  checked = _check(_allocMemory(device, allocation, 0, slot), "vkAllocateMemory")
  buffer.memory = _get(slot, 0)
  checked = _check(_bindMemory(device, buffer.handle, buffer.memory, 0), "vkBindBufferMemory")
  if mapped then
    checked = _check(_mapMemory(device, buffer.memory, 0, allocationSize, 0, slot), "vkMapMemory")
    buffer.address = _get(slot, 0)
  end if
  return buffer
end function

function _bindings(program, slot)
  device = program.device
  bindings = bytes(72)
  for i = 0 to 2
    raw.writeU32LE(bindings, i * 24, i)
    raw.writeU32LE(bindings, i * 24 + 4, STORAGE_BUFFER)
    raw.writeU32LE(bindings, i * 24 + 8, 1)
    raw.writeU32LE(bindings, i * 24 + 12, COMPUTE_STAGE)
  end for
  info = _structure(32, 32)
  raw.writeU32LE(info, 20, 3)
  _put(info, 24, nativeBytesPtr(bindings))
  checked = _check(_descriptorLayout(device, info, 0, slot), "vkCreateDescriptorSetLayout")
  program.descriptors = _get(slot, 0)
end function

function _sets(job, descriptors, slot)
  device = job.device
  layoutSlot = bytes(8)
  _put(layoutSlot, 0, descriptors)
  poolSize = bytes(8)
  raw.writeU32LE(poolSize, 0, STORAGE_BUFFER)
  raw.writeU32LE(poolSize, 4, 3)
  poolInfo = _structure(40, 33)
  raw.writeU32LE(poolInfo, 20, 1)
  raw.writeU32LE(poolInfo, 24, 1)
  _put(poolInfo, 32, nativeBytesPtr(poolSize))
  checked = _check(_descriptorPool(device, poolInfo, 0, slot), "vkCreateDescriptorPool")
  job.descriptorPool = _get(slot, 0)
  alloc = _structure(40, 34)
  _put(alloc, 16, job.descriptorPool)
  raw.writeU32LE(alloc, 24, 1)
  _put(alloc, 32, nativeBytesPtr(layoutSlot))
  setSlot = bytes(8)
  checked = _check(_allocateDescriptors(device, alloc, setSlot), "vkAllocateDescriptorSets")
  infos = bytes(72)
  writes = bytes(192)
  for i = 0 to 2
    buffer = job.buffers[i]
    _put(infos, i * 24, buffer.handle)
    _put(infos, i * 24 + 16, buffer.size)
    base = i * 64
    raw.writeU32LE(writes, base, 35)
    _put(writes, base + 16, _get(setSlot, 0))
    raw.writeU32LE(writes, base + 24, i)
    raw.writeU32LE(writes, base + 32, 1)
    raw.writeU32LE(writes, base + 36, STORAGE_BUFFER)
    _put(writes, base + 48, nativeBytesPtr(infos) + i * 24)
  end for
  _updateDescriptors(device, 3, writes, 0, 0)
  return setSlot
end function

function _pipeline(program, slot, kind)
  device = program.device
  _bindings(program, slot)
  range = bytes(12)
  raw.writeU32LE(range, 0, COMPUTE_STAGE)
  raw.writeU32LE(range, 8, 8)
  layoutSlot = bytes(8)
  _put(layoutSlot, 0, program.descriptors)
  info = _structure(48, 30)
  raw.writeU32LE(info, 20, 1)
  _put(info, 24, nativeBytesPtr(layoutSlot))
  raw.writeU32LE(info, 32, 1)
  _put(info, 40, nativeBytesPtr(range))
  checked = _check(_pipelineLayout(device, info, 0, slot), "vkCreatePipelineLayout")
  program.layout = _get(slot, 0)

  code = void
  if kind <= spirv.ATTENTION_SCORES then code = spirv.attention(kind)
  else code = spirv.matrixVector(kind) end if
  moduleInfo = _structure(40, 16)
  _put(moduleInfo, 24, len(code))
  _put(moduleInfo, 32, nativeBytesPtr(code))
  checked = _check(_shader(device, moduleInfo, 0, slot), "vkCreateShaderModule")
  program.shader = _get(slot, 0)
  mainName = bytes("main") + bytes(1)
  pipelineInfo = _structure(96, 29)
  raw.writeU32LE(pipelineInfo, 24, 18)
  raw.writeU32LE(pipelineInfo, 44, COMPUTE_STAGE)
  _put(pipelineInfo, 48, program.shader)
  _put(pipelineInfo, 56, nativeBytesPtr(mainName))
  _put(pipelineInfo, 72, program.layout)
  raw.writeU32LE(pipelineInfo, 88, 0xffffffff)
  checked = _check(_computePipeline(device, 0, 1, pipelineInfo, 0, slot), "vkCreateComputePipelines")
  program.pipeline = _get(slot, 0)
end function

function _startCommand(compute, job, slot)
  device = job.device
  info = _structure(24, 39)
  raw.writeU32LE(info, 20, compute.family)
  checked = _check(_commandPool(device, info, 0, slot), "vkCreateCommandPool")
  job.commands = _get(slot, 0)
  alloc = _structure(32, 40)
  _put(alloc, 16, job.commands)
  raw.writeU32LE(alloc, 28, 1)
  checked = _check(_allocateCommand(device, alloc, slot), "vkAllocateCommandBuffers")
  command = _get(slot, 0)
  begin = _structure(32, 42)
  checked = _check(_beginCommand(command, begin), "vkBeginCommandBuffer")
  return command
end function

function _bindProgram(command, program, setSlot)
  _bindPipeline(command, 1, program.pipeline)
  _bindSets(command, 1, program.layout, 0, 1, setSlot, 0, 0)
end function

function _record(compute, job, program, setSlot, slot, width, rows)
  command = _startCommand(compute, job, slot)
  _bindProgram(command, program, setSlot)
  constants = bytes(8)
  raw.writeU32LE(constants, 0, width)
  raw.writeU32LE(constants, 4, rows)
  _push(command, program.layout, COMPUTE_STAGE, 0, 8, constants)
  _dispatch(command, (rows + 63) div 64, 1, 1)
  _finishCommand(job, command, slot)
end function

function _shaderBarrier(command, stages, access)
  memoryBarrier = _structure(24, 46)
  raw.writeU32LE(memoryBarrier, 16, 0x40) // shader write
  raw.writeU32LE(memoryBarrier, 20, access)
  _barrier(command, 0x800, stages, 0, 1, memoryBarrier, 0, 0, 0, 0)
end function

function _finishCommand(job, command, slot)
  // Make shader writes available to the host and to a subsequent
  // submission that reads or updates the same recurrent state.
  _shaderBarrier(command, 0x4800, 0x2060) // compute/host, shader read/write and host read
  _endJob(job, command, slot)
end function

function _endJob(job, command, slot)
  checked = _check(_endCommand(command), "vkEndCommandBuffer")
  submission = _structure(72, 4)
  raw.writeU32LE(submission, 40, 1)
  job.commandSlot = slot
  job.submission = submission
end function

function _createPart(compute, program, weights, offset, length, width, rows, inputBytes, mutable)
  paddedSize = ((length + 3) div 4) * 4
  job = Job(compute.device, [], 0, 0, void, void, bytes(rows * 4))
  initialized = try(_upload(compute, job, program, weights, offset, length, paddedSize, width, rows, inputBytes, mutable))
  if typeof(initialized) == "error" then
    job.close()
    return initialized
  end if
  return job
end function

function _upload(compute, job, program, weights, offset, length, paddedSize, width, rows, inputBytes, mutable)
  matrix = void
  if mutable then matrix = _buffer(compute, job, paddedSize, false)
  else matrix = _buffer(compute, job, paddedSize, true, STORAGE_USAGE | TRANSFER_DST_USAGE, false) end if
  vector = _buffer(compute, job, inputBytes, false)
  product = _buffer(compute, job, rows * 4, false)
  payload = bytes(paddedSize)
  copyBytes(payload, 0, weights, offset, length)
  if mutable then _copyTo(matrix.address, payload, paddedSize)
  else uploaded = _stageWeights(compute, matrix, payload) end if
  slot = bytes(8)
  setSlot = _sets(job, program.descriptors, slot)
  _record(compute, job, program, setSlot, slot, width, rows)
end function

function _program(compute, kind)
  program = compute.programs.get(kind)
  if program is void then
    program = Program(compute.device, 0, 0, 0, 0)
    created = try(_pipeline(program, bytes(8), kind))
    if typeof(created) == "error" then program.close() return created end if
    compute.programs.set(kind, program)
  end if
  return program
end function

function _prepare(compute, weights, width, rows, rowBytes, kind, inputBytes)
  program = _program(compute, kind)
  chunkRows = (MAX_STORAGE_BYTES - 4) div rowBytes
  parts = []
  offset = 0
  remaining = rows
  while remaining > 0
    count = remaining
    if count > chunkRows then count = chunkRows end if
    length = count * rowBytes
    job = try(_createPart(compute, program, weights, offset, length, width, count, inputBytes, kind == spirv.DELTA_STATE))
    if typeof(job) == "error" then
      for each part in parts
        part.close()
      end for
      return job
    end if
    parts = parts + [job]
    offset = offset + length
    remaining = remaining - count
  end while
  compute.jobs = compute.jobs + parts
  if kind != spirv.DELTA_STATE then
    for each job in parts
      compute.residentBytes = compute.residentBytes + job.buffers[0].size
    end for
  end if
  return ResidentMatrix(compute, parts, inputBytes, rows)
end function

function _stageWeights(compute, matrix, payload)
  job = Job(compute.device, [], 0, 0, void, void, void)
  copied = try(_uploadOnce(compute, job, matrix, payload))
  job.close()
  return copied
end function

function _uploadOnce(compute, job, matrix, payload)
  source = _buffer(compute, job, matrix.size, false, TRANSFER_SRC_USAGE, true)
  _copyTo(source.address, payload, matrix.size)
  slot = bytes(8)
  command = _startCommand(compute, job, slot)
  region = bytes(24)
  _put(region, 16, matrix.size)
  _copyBuffer(command, source.handle, matrix.handle, 1, region)
  memory = _structure(24, 46)
  raw.writeU32LE(memory, 16, 0x1000) // transfer write
  raw.writeU32LE(memory, 20, 0x20) // shader read
  _barrier(command, 0x1000, 0x800, 0, 1, memory, 0, 0, 0, 0)
  _endJob(job, command, slot)
  return _runJob(compute, job)
end function

function _runJob(compute, job)
  _put(job.submission, 48, nativeBytesPtr(job.commandSlot))
  checked = _check(_submit(compute.queue, 1, job.submission, 0), "vkQueueSubmit")
  return _check(_wait(compute.queue), "vkQueueWaitIdle")
end function

function _multiply(matrix, input)
  result = bytes(matrix.rows * 4)
  offset = 0
  for each job in matrix.parts
    _copyTo(job.buffers[1].address, input, len(input))
    checked = _runJob(matrix.compute, job)
    count = job.buffers[2].size
    _copyFrom(job.hostOutput, job.buffers[2].address, count)
    copyBytes(result, offset, job.hostOutput, 0, count)
    offset = offset + count
  end for
  return result
end function

function _prepareAttention(compute, width, heads, kvHeads, context, scale, cacheBytes, scratchBytes)
  queryBytes = width * heads * 4
  rowBytes = width * kvHeads * 4
  parameters = bytes(spirv.ATTENTION_INPUT_WORDS * 4)
  raw.writeU32LE(parameters, 4, width)
  raw.writeU32LE(parameters, 8, heads)
  raw.writeU32LE(parameters, 12, heads div kvHeads)
  raw.writeU32LE(parameters, 16, width * kvHeads)
  copyBytes(parameters, 20, scale, 0, 4)
  dispatchSize = bytes(12)
  raw.writeU32LE(dispatchSize, 4, heads)
  raw.writeU32LE(dispatchSize, 8, 1)
  job = Job(compute.device, [], 0, 0, void, void, void)
  initialized = try(_recordAttention(compute, job, heads, len(parameters) + queryBytes + rowBytes * 2, cacheBytes, scratchBytes, queryBytes, rowBytes))
  if typeof(initialized) == "error" then job.close() return initialized end if
  compute.jobs = compute.jobs + [job]
  return ResidentAttention(compute, job, parameters, dispatchSize, queryBytes, rowBytes, context)
end function

function _recordAttention(compute, job, heads, dispatchOffset, cacheBytes, scratchBytes, queryBytes, rowBytes)
  append = _program(compute, spirv.ATTENTION_APPEND)
  score = _program(compute, spirv.ATTENTION_SCORES)
  softmax = _program(compute, spirv.ATTENTION_SOFTMAX)
  value = _program(compute, spirv.ATTENTION_VALUES)
  cacheBuffer = _buffer(compute, job, cacheBytes, true, STORAGE_USAGE, false)
  inputBuffer = _buffer(compute, job, dispatchOffset + 12, false, STORAGE_USAGE | INDIRECT_USAGE)
  scratch = _buffer(compute, job, scratchBytes, false)
  slot = bytes(8)
  setSlot = _sets(job, score.descriptors, slot)
  command = _startCommand(compute, job, slot)
  _bindProgram(command, append, setSlot)
  _dispatch(command, ((rowBytes div 2) + 63) div 64, 1, 1)
  _shaderBarrier(command, 0x800, 0x60)
  _bindProgram(command, score, setSlot)
  _dispatchIndirect(command, inputBuffer.handle, dispatchOffset)
  _shaderBarrier(command, 0x800, 0x60)
  _bindProgram(command, softmax, setSlot)
  _dispatch(command, (heads + 63) div 64, 1, 1)
  _shaderBarrier(command, 0x800, 0x60)
  _bindProgram(command, value, setSlot)
  _dispatch(command, ((queryBytes div 4) + 63) div 64, 1, 1)
  _finishCommand(job, command, slot)
end function

function _attend(state, position, query, key, value)
  job = state.job
  input = job.buffers[1].address
  headerBytes = len(state.parameters)
  raw.writeU32LE(state.parameters, 0, position + 1)
  raw.writeU32LE(state.dispatchSize, 0, (position + 64) div 64)
  _copyTo(input, state.parameters, headerBytes)
  _copyTo(input + headerBytes, query, state.queryBytes)
  rows = input + headerBytes + state.queryBytes
  _copyTo(rows, key, state.rowBytes)
  _copyTo(rows + state.rowBytes, value, state.rowBytes)
  _copyTo(rows + state.rowBytes * 2, state.dispatchSize, 12)
  checked = _runJob(state.compute, job)
  output = bytes(state.queryBytes)
  _copyFrom(output, job.buffers[2].address, state.queryBytes)
  return output
end function
