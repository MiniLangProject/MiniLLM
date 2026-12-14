// SPDX-License-Identifier: Apache-2.0
package std.llm_backend

#if defined(MLLM_MINILANG_VULKAN)
import std.llm_vulkan as driver
#elif defined(MLLM_MINILANG_CUDA)
import std.llm_cuda as driver
#elif defined(MLLM_MINILANG_OPENCL)
import std.llm_opencl as driver
#endif

function availableGpu()
#if defined(MLLM_MINILANG_VULKAN)
  return "vulkan"
#elif defined(MLLM_MINILANG_CUDA)
  return "cuda"
#elif defined(MLLM_MINILANG_OPENCL)
  return "opencl"
#else
  return ""
#endif
end function

function label(backend)
  if backend == "vulkan" then return "Vulkan" end if
  if backend == "cuda" then return "CUDA" end if
  if backend == "opencl" then return "OpenCL" end if
  return "CPU"
end function

function valid(backend)
  return backend == "auto" or backend == "cpu" or backend == "vulkan" or backend == "cuda" or backend == "opencl"
end function

function open()
#if defined(MLLM_MINILANG_VULKAN) or defined(MLLM_MINILANG_CUDA) or defined(MLLM_MINILANG_OPENCL)
  return driver.open()
#else
  return error(1793, "this build supports CPU inference")
#endif
end function
