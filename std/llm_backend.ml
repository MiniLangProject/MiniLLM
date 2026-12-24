// SPDX-License-Identifier: Apache-2.0
package std.llm_backend

import std.process as process
import std.string as strings

#if defined(MLLM_MINILANG_CUDA)
import std.llm_cuda as cuda
#endif
#if defined(MLLM_MINILANG_OPENCL)
import std.llm_opencl as cl
#endif
#if defined(MLLM_MINILANG_VULKAN)
import std.llm_vulkan as vk
#endif

struct Device
  id
  backend
  ordinal
  name
  memoryBytes
  discrete

  function displayName()
    if this.backend == "cpu" then return this.name end if
    return label(this.backend) + " · " + this.name
  end function
end struct

struct Discovery
  devices
  unavailable
end struct

function label(backend)
  if backend == "vulkan" then return "Vulkan" end if
  if backend == "cuda" then return "CUDA" end if
  if backend == "opencl" then return "OpenCL" end if
  if backend == "auto" then return "Automatic" end if
  return "CPU"
end function

function valid(backend)
  return backend == "auto" or backend == "cpu" or backend == "vulkan" or backend == "cuda" or backend == "opencl"
end function

function validateDevice(backend, id)
  if typeof(id) != "string" then return error(1793, "device must be a device ID string") end if
  if id == "" or (id == "cpu" and (backend == "auto" or backend == "cpu")) then return true end if
  fields = strings.split(id, ":")
  if len(fields) == 2 and valid(fields[0]) and fields[0] != "cpu" and fields[0] != "auto" then
    ordinal = try(toNumber(fields[1]))
    if (backend == "auto" or backend == fields[0]) and typeof(ordinal) == "int" and ordinal >= 0 and fields[1] == str(ordinal) then return true end if
  end if
  return error(1793, "device does not match the backend. Run --devices for device IDs.")
end function

function _catalog(backend)
#if defined(MLLM_MINILANG_CUDA)
  if backend == "cuda" then return cuda.devices() end if
#endif
#if defined(MLLM_MINILANG_VULKAN)
  if backend == "vulkan" then return vk.devices() end if
#endif
#if defined(MLLM_MINILANG_OPENCL)
  if backend == "opencl" then return cl.devices() end if
#endif
  return error(1793, label(backend) + " is unavailable in this build")
end function

function discover(backend = "auto")
  devices = []
  unavailable = []
  for each candidate in ["cuda", "vulkan", "opencl"]
    if backend != "auto" and backend != candidate then continue end if
    found = try(_catalog(candidate))
    if typeof(found) == "error" then
      unavailable = unavailable + [label(candidate) + ": " + found.message]
    else
      for each entry in found
        devices = devices + [Device(candidate + ":" + str(entry[0]), candidate, entry[0], entry[1], entry[2], entry[3])]
      end for
    end if
  end for
  return Discovery(devices, unavailable)
end function

function candidates(backend, id)
  validated = validateDevice(backend, id)
  if id != "" then
    fields = strings.split(id, ":")
    backend = fields[0]
  end if
  found = discover(backend)
  matching = []
  legacy = process.environment("MINILLM_GPU_DEVICE")
  for each device in found.devices
    if id != "" and device.id != id then continue end if
    if id == "" and legacy is not void and legacy != "" and str(device.ordinal) != legacy then continue end if
    matching = matching + [device]
  end for
  if len(matching) == 0 and len(found.devices) > 0 then
    requested = id
    if requested == "" then requested = legacy end if
    found.unavailable = found.unavailable + ["Requested GPU device " + requested + " is unavailable"]
  end if
  // Prefer dedicated GPUs while retaining the backend preference and native device order.
  ranked = []
  for each discrete in [true, false]
    for each device in matching
      if device.discrete == discrete then ranked = ranked + [device] end if
    end for
  end for
  return Discovery(ranked, found.unavailable)
end function

function devices()
  return [Device("cpu", "cpu", -1, "CPU", 0, false)] + discover().devices
end function

function availableGpu()
  found = candidates("auto", "").devices
  if len(found) > 0 then return found[0].backend end if
  return ""
end function

function open(backend = "auto", ordinal = -1)
  if backend == "auto" then backend = availableGpu() end if
#if defined(MLLM_MINILANG_CUDA)
  if backend == "cuda" then return cuda.open(ordinal) end if
#endif
#if defined(MLLM_MINILANG_VULKAN)
  if backend == "vulkan" then return vk.open(ordinal) end if
#endif
#if defined(MLLM_MINILANG_OPENCL)
  if backend == "opencl" then return cl.open(ordinal) end if
#endif
  return error(1793, "No suitable GPU for " + backend)
end function
