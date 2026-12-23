// SPDX-License-Identifier: Apache-2.0
package std.llm_packed_cpu

import std.llm_gguf as gguf
import std.llm_tensor as tensor
import std.math as math

extern function ready() from "MiniLLMCpu.dll" symbol "CpuReady" returns i32
extern function _project(weights as ptr, inputs as ptr, outputs as ptr, scratch as bytes, kind as u64, vectorBytes as u64, stride as u64, rows as u64, batch as u64) from "MiniLLMCpu.dll" symbol "CpuProject" returns void
extern function _norm(input as ptr, weights as ptr, output as ptr, vectorBytes as u64, heads as u64, epsilon as bytes) from "MiniLLMCpu.dll" symbol "CpuNorm" returns void
extern function _gate(input as ptr, other as ptr, output as ptr, size as u64, op as u64) from "MiniLLMCpu.dll" symbol "CpuGate" returns void
extern function _conv(input as ptr, history as bytes, taps as bytes, output as bytes, size as u64) from "MiniLLMCpu.dll" symbol "CpuConv" returns void
extern function _update(state as ptr, query as ptr, key as ptr, value as ptr, result as ptr, size as u64, factors as bytes) from "MiniLLMCpu.dll" symbol "CpuRankUpdate" returns void
extern function _rotate(input as ptr, angles as bytes, stride as u64, pairs as u64, heads as u64) from "MiniLLMCpu.dll" symbol "CpuRotate" returns void
extern function _attend(query as ptr, keys as ptr, values as ptr, output as ptr, scores as bytes, count as u64, width as u64, stepBytes as u64, scale as bytes) from "MiniLLMCpu.dll" symbol "CpuAttend" returns void
extern function _copy(dst as ptr, src as ptr, size as u64) from "kernel32.dll" symbol "RtlMoveMemory" returns void

// The CPU decoder validates every matrix at session creation. Work items keep
// the original buffers rooted and write disjoint rows of a token-major batch.
function supported(matrix)
  if matrix.width < 32 or matrix.width % 32 != 0 or matrix.rows < 1 then return false end if
  kind = matrix.kind
  if kind != gguf.TYPE_F32 and kind != gguf.TYPE_Q4_K and kind != gguf.TYPE_Q5_K and kind != gguf.TYPE_Q6_K and kind != gguf.TYPE_Q8_0 then return false end if
  layout = gguf.tensorLayout(kind)
  if matrix.width % layout[0] != 0 or matrix.rowBytes != matrix.width div layout[0] * layout[1] then return false end if
  return typeof(matrix.data) == "bytes" and len(matrix.data) == matrix.rowBytes * matrix.rows
end function

struct Work
  matrix
  input
  output
  first
  rows
  batch
end struct

function _rows(work)
  m = work.matrix
  scratch = bytes(m.width * 4)
  _project(nativeBytesPtr(m.data) + work.first * m.rowBytes, nativeBytesPtr(work.input), nativeBytesPtr(work.output) + work.first * 4, scratch, m.kind, m.width * 4, m.rows * 4, work.rows, work.batch)
  return true
end function

function project(m, input, pool)
  width = m.width * 4
  batch = len(input) div width
  if batch < 1 or len(input) != batch * width then return error(1791, "invalid packed projection shape") end if
  output = bytes(batch * m.rows * 4)
  parts = 1
  if pool is not void then parts = math.min(pool.workerCount(), m.rows div 128) end if
  if parts < 2 then
    _rows(Work(m, input, output, 0, m.rows, batch))
    return output
  end if
  jobs = array(parts)
  failure = void
  for i = 0 to parts - 1
    first = i * m.rows div parts
    work = Work(m, input, output, first, (i+1) * m.rows div parts - first, batch)
    job = try(pool.submit(_rows, work))
    if typeof(job) == "error" or job is void then
      completed = try(_rows(work))
      if typeof(completed) == "error" then failure = completed end if
    else
      jobs[i] = job
    end if
  end for
  for each job in jobs
    if job is not void then
      job.wait()
      result = try(job.getResult())
      job.close()
      if typeof(result) == "error" then failure = result end if
    end if
  end for
  if failure is not void then return failure end if
  return output
end function

function embed(matrix, index)
  if typeof(index) != "int" or index < 0 or index >= matrix.rows then return error(1791, "invalid CPU embedding index") end if
  output = bytes(matrix.width * 4)
  _project(nativeBytesPtr(matrix.data) + index * matrix.rowBytes, 0, 0, output, matrix.kind, len(output), 0, 1, 0)
  return output
end function

function normalize(input, weights, epsilon)
  output = bytes(len(input))
  _norm(nativeBytesPtr(input), nativeBytesPtr(weights), nativeBytesPtr(output), len(weights), len(input) div len(weights), epsilon)
  return output
end function

function gated(input, other, op)
  _gate(nativeBytesPtr(input), nativeBytesPtr(other), nativeBytesPtr(input), len(input), op)
  return input
end function
