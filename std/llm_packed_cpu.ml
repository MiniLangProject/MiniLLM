// SPDX-License-Identifier: Apache-2.0
package std.llm_packed_cpu

import std.llm_gguf as gguf
import std.llm_tensor as tensor
import std.math as math
import std.time as clock

extern function _best(values as bytes, count as u64) from "MiniLLMCpu.dll" symbol "CpuBest" returns u64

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
  tasks = array(parts)
  for i = 0 to parts - 1
    first = i * m.rows div parts
    tasks[i] = Work(m, input, output, first, (i+1) * m.rows div parts - first, batch)
  end for
  _parallel(pool, _rows, tasks)
  return output
end function

// Keep all shared buffers alive until the last worker has finished, including
// on submission failure. Each task writes an independent slice of the output.
function _parallel(pool, action, tasks)
  jobs = array(len(tasks))
  failure = void
  for i = 0 to len(tasks) - 1
    work = tasks[i]
    job = try(pool.submit(action, work))
    if typeof(job) == "error" or job is void then
      completed = try(action(work))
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
  return true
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

// Packed storage is private to the text-only Qwen3.5 CPU session.
// Retain the scalar decoder for other architectures, formats and projectors.
struct LayerState
  norm
  ffnNorm
  qNorm
  kNorm
  taps
  history
  recurrent
  keys
  values
end struct

function _scalar(value)
  return tensor.packFloat32([value,0.0,0.0,0.0])
end function

function _snapshot(data)
  result = bytes(len(data))
  _copy(nativeBytesPtr(result),nativeBytesPtr(data),len(data))
  return result
end function

function accepts(model)
  if ready() != 1 or model.moe or not model.recurrent or model.width % 32 != 0 then return false end if
  if model.headWidth % 8 != 0 or len(model.rope) < 8 or len(model.rope) % 8 != 0 then return false end if
  if not supported(model.embedding) or not supported(model.output) then return false end if
  for each layer in model.layers
    for each m in layer.projections()
      if not supported(m) then return false end if
    end for
    a = layer.attention
    if layer.linear then
      if a.fusedBA is not void or not a.tiled or a.convWidth != 4 or a.headWidth % 8 != 0 then return false end if
    else if not a.gated then
      return false
    end if
  end for
  return true
end function

function create(model, context)
  if context < 1 or context > model.contextLimit then return error(1794,"invalid Qwen context size") end if
  layers = array(len(model.layers))
  for i = 0 to len(layers)-1
    layer = model.layers[i]
    a = layer.attention
    state = LayerState(tensor.packFloat32(layer.attentionNorm),tensor.packFloat32(layer.feedForwardNorm),void,void,void,void,void,void,void)
    if layer.linear then
      taps = array(len(a.convolution))
      channels = a.qkv.rows
      for j = 0 to channels-1
        for t = 0 to 3
          taps[t*channels+j] = a.convolution[j*4+t]
        end for
      end for
      state.taps = tensor.packFloat32(taps)
      state.history = bytes(channels*12)
      state.recurrent = bytes(a.valueHeads*a.headWidth*a.headWidth*4)
      state.qNorm = tensor.packFloat32(a.norm)
    else
      state.qNorm = tensor.packFloat32(a.queryNorm)
      state.kNorm = tensor.packFloat32(a.keyNorm)
      state.keys = bytes(context*a.key.rows*4)
      state.values = bytes(context*a.value.rows*4)
    end if
    layers[i] = state
  end for
  return Session(model,layers,context,0,void,_scalar(model.epsilon),tensor.packFloat32(model.finalNorm),_scalar(1.0/math.sqrt(model.headWidth)),[],false,false)
end function

function _delta(a,state,input,pool,batch,eps)
  mixed = project(a.qkv,input,pool)
  gates = project(a.gate,input,pool)
  alphas = tensor.unpackFloat32(project(a.alpha,input,pool))
  betas = tensor.unpackFloat32(project(a.beta,input,pool))
  stride = a.headWidth*4
  keySize = stride*a.keyHeads
  valueSize = stride*a.valueHeads
  scale = 1.0/math.sqrt(a.headWidth)
  attended = bytes(len(gates))
  data = bytes(a.qkv.rows*4)
  base = nativeBytesPtr(data)
  for t = 0 to batch-1
    _conv(nativeBytesPtr(mixed)+t*len(data),state.history,state.taps,data,len(data))
    _gate(base,0,base,len(data),3)
    _norm(base,0,base,stride,a.keyHeads*2,eps)
    dst = nativeBytesPtr(attended)+t*valueSize
    for head = 0 to a.valueHeads-1
      index = t*a.valueHeads+head
      alpha = alphas[index]+a.dt[head]
      if alpha <= 20.0 then alpha = math.ln1p(math.exp(alpha)) end if
      decay = math.exp(a.decay[head]*alpha)
      rate = 0.0
      if betas[index] >= -80.0 then rate = 1.0/(1.0+math.exp(-betas[index])) end if
      factors = tensor.packFloat32([decay,rate,scale,0.0])
      query = base+(head%a.keyHeads)*stride
      _update(nativeBytesPtr(state.recurrent)+head*stride*a.headWidth,query,query+keySize,base+2*keySize+head*stride,dst+head*stride,stride,factors)
    end for
    _norm(dst,nativeBytesPtr(state.qNorm),dst,stride,a.valueHeads,eps)
  end for
  return gated(gates,attended,0)
end function

function _angles(rope,position)
  n = len(rope)
  angles = array(n*2)
  for i = 0 to n-1
    angle = position*rope[i]
    angles[i] = math.cos(angle)
    angles[i+n] = math.sin(angle)
  end for
  return tensor.packFloat32(angles)
end function

struct AttentionWork
  queries
  keys
  values
  output
  scores
  scale
  stride
  capacity
  position
  heads
  group
  first
  limit
end struct

function _attention(work)
  stride = work.stride
  for i = work.first to work.limit-1
    offset = ((i % work.heads) div work.group)*work.capacity*stride
    // Future batch tokens are already in memory. Apply the causal boundary
    // separately for each query, including the first token after a rewind.
    count = work.position+(i div work.heads)+1
    _attend(nativeBytesPtr(work.queries)+i*stride,nativeBytesPtr(work.keys)+offset,nativeBytesPtr(work.values)+offset,nativeBytesPtr(work.output)+i*stride,work.scores,count,stride,stride,work.scale)
  end for
  return true
end function

function _dense(session,a,state,input,batch,rotations)
  model = session.model
  queries = project(a.queryGate,input,session.pool)
  keys = project(a.key,input,session.pool)
  values = project(a.value,input,session.pool)
  stride = model.headWidth*4
  kv = stride*model.kvHeadCount
  size = stride*model.headCount
  group = model.headCount div model.kvHeadCount
  query = bytes(batch*size)
  gate = bytes(batch*size)
  output = bytes(batch*size)
  _norm(nativeBytesPtr(keys),nativeBytesPtr(state.kNorm),nativeBytesPtr(keys),stride,batch*model.kvHeadCount,session.eps)
  for t = 0 to batch-1
    position = session.position+t
    q = nativeBytesPtr(query)+t*size
    g = nativeBytesPtr(gate)+t*size
    source = nativeBytesPtr(queries)+2*t*size
    for head = 0 to model.headCount-1
      _copy(q+head*stride,source+2*head*stride,stride)
      _copy(g+head*stride,source+(2*head+1)*stride,stride)
    end for
    _norm(q,nativeBytesPtr(state.qNorm),q,stride,model.headCount,session.eps)
    angles = rotations[t]
    _rotate(q,angles,stride,len(angles) div 2,model.headCount)
    k = nativeBytesPtr(keys)+t*kv
    _rotate(k,angles,stride,len(angles) div 2,model.kvHeadCount)
    // Keep consecutive positions of a KV head contiguous for long scans.
    for head = 0 to model.kvHeadCount-1
      offset = (head*session.capacity+position)*stride
      _copy(nativeBytesPtr(state.keys)+offset,k+head*stride,stride)
      _copy(nativeBytesPtr(state.values)+offset,nativeBytesPtr(values)+t*kv+head*stride,stride)
    end for
  end for
  rows = batch*model.headCount
  parts = 1
  if session.pool is not void and rows*(session.position+batch)*stride >= 262144 then
    parts = math.min(rows,session.pool.workerCount())
  end if
  tasks = array(parts)
  for i = 0 to parts-1
    if len(session.scores) <= i then session.scores = session.scores + [bytes((session.capacity+7)*4)] end if
    tasks[i] = AttentionWork(query,state.keys,state.values,output,session.scores[i],session.scale,stride,session.capacity,session.position,model.headCount,group,i*rows div parts,(i+1)*rows div parts)
  end for
  if parts == 1 then _attention(tasks[0])
  else _parallel(session.pool,_attention,tasks) end if
  return gated(gate,output,1)
end function

struct Session
  model
  states
  capacity
  position
  pool
  eps
  finalNorm
  scale
  scores
  greedy
  dirty

  function forward(token,wantLogits)
    return this.run([token],0,1,0,wantLogits)
  end function

  function prefill(tokens,start,count,deadline)
    return this.run(tokens,start,count,deadline,false)
  end function

  function run(tokens,start,count,deadline,wantLogits)
    model = this.model
    if count < 1 or this.position+count > this.capacity then return error(1794,"Qwen context is full") end if
    this.dirty = true
    hidden = bytes(model.width*count*4)
    rotations = array(count)
    for t = 0 to count-1
      rotations[t] = _angles(model.rope,this.position+t)
      values = embed(model.embedding,tokens[start+t])
      _copy(nativeBytesPtr(hidden)+t*len(values),nativeBytesPtr(values),len(values))
    end for
    for i = 0 to len(model.layers)-1
      if deadline != 0 and clock.ticks() >= deadline then return false end if
      layer = model.layers[i]
      state = this.states[i]
      input = normalize(hidden,state.norm,this.eps)
      attended = void
      if layer.linear then
        attended = _delta(layer.attention,state,input,this.pool,count,this.eps)
      else
        attended = _dense(this,layer.attention,state,input,count,rotations)
      end if
      gated(hidden,project(layer.attention.output,attended,this.pool),2)
      input = normalize(hidden,state.ffnNorm,this.eps)
      gate = project(layer.gate,input,this.pool)
      up = project(layer.up,input,this.pool)
      gated(hidden,project(layer.down,gated(gate,up,0),this.pool),2)
    end for
    this.position = this.position+count
    if not wantLogits then return true end if
    logits = project(model.output,normalize(hidden,this.finalNorm,this.eps),this.pool)
    if this.greedy then return _best(logits,model.output.rows) end if
    return tensor.unpackFloat32(logits)
  end function

  function reset()
    if this.dirty then
      this.dirty = false
      for each state in this.states
        if state.recurrent is not void then
          state.recurrent = bytes(len(state.recurrent))
          state.history = bytes(len(state.history))
        end if
      end for
    end if
    this.position = 0
    return true
  end function

  function canRewind()
    return false
  end function

  function checkpoint()
    copy = array(len(this.states))
    for i = 0 to len(copy)-1
      state = this.states[i]
      if state.recurrent is not void then copy[i] = [_snapshot(state.history),_snapshot(state.recurrent)] end if
    end for
    return copy
  end function

  function rewind(position,saved)
    for i = 0 to len(this.states)-1
      state = this.states[i]
      if state.recurrent is not void then
        state.history = _snapshot(saved[i][0])
        state.recurrent = _snapshot(saved[i][1])
      end if
    end for
    this.dirty = true
    this.position = position
    return true
  end function

  function close()
    this.states = []
    return true
  end function
end struct
