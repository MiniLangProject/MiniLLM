// SPDX-License-Identifier: Apache-2.0
package std.llm_drama3

import std.bytes as raw
import std.ds.hashmap as map
import std.ds.list as lists
import std.llm_dac as dac
import std.llm_voice_data as voiceData
import std.llm_generation_compute as op
import std.llm_json as json
import std.llm_tokenizer as bpe
import std.llm_generation_media as generatedMedia
import std.time as clock
import std.math as math

const LM = "model_weights/model.language_model."
const MTP = "model_weights/audio_decoder_mtp"
const EXPERT_BYTES = 344064
const MAX_ROWS = 1024

// The checkpoint includes the original long tensor names and tokenizer.
// The converter's prefix is part of the GGUF metadata schema.
function prepare(model)
  names = model.values("audiocpp.tensor_names")
  for i = 0 to len(names) - 1
    t = model.tensors.get("_audiocpp." + str(i))
    if t is not void then model.tensors.set(names[i], t) end if
  end for
  files = model.values("audiocpp.embedded_files.names")
  offsets = model.values("audiocpp.embedded_files.offsets")
  data = model.metadata.get("audiocpp.embedded_files.data")
  for i = 0 to len(files) - 1
    if files[i] == "tokenizer.json" and i + 1 < len(offsets) and offsets[i + 1] <= data.count then
      start = data.offset + offsets[i]
      return raw.decodeUtf8(slice(model.index, start, offsets[i + 1] - offsets[i]))
    end if
  end for
  return op.fail("Drama 3 tokenizer missing")
end function

// The embedded tokenizer stores one ordered merge per JSON array.
// Offsets preserve the rank ordering without materializing either table.
struct TokenTable
  text
  start
  stop
  merges
  cache

  function get(key)
    value = this.cache.get(key)
    if value is not void then
      if value < 0 then return end if
      return value
    end if
    needle = ""
    if this.merges then
      sep = stringIndexOf(key, " ", 0)
      needle = "\n        " + json.quote(stringSlice(key, 0, sep)) + ",\n        " + json.quote(stringSlice(key, sep + 1, len(key) - sep - 1)) + "\n"
    else
      needle = "\n      " + json.quote(key) + ": "
    end if
    at = stringIndexOf(this.text, needle, this.start)
    if at < 0 or at >= this.stop then
      this.cache.set(key, -1)
      return
    end if
    value = at
    if not this.merges then
      begin = at + len(needle)
      finish = stringIndexOf(this.text, "\n", begin)
      if finish < begin then return op.fail("Invalid Drama 3 vocabulary") end if
      if this.text[finish - 1] == "," then finish -= 1 end if
      value = toNumber(stringSlice(this.text, begin, finish - begin))
      if typeof(value) != "int" or value < 0 or value >= 248044 then return op.fail("Invalid Drama 3 token") end if
    end if
    this.cache.set(key, value)
    return value
  end function
end struct

function _template(text, voice = "random")
  start = stringIndexOf(text, "\"vocab\": {", 0)
  merges = stringIndexOf(text, "\"merges\": [", 0)
  if start < 0 or merges < start then return op.fail("Missing Drama 3 vocabulary") end if
  if stringIndexOf(text, "\"merges\": [\n      [\n        \"", merges) != merges then
    return op.fail("Unsupported Drama 3 tokenizer layout")
  end if
  ids = TokenTable(text, start, merges, false, map.HashMap.new())
  ranks = TokenTable(text, merges, len(text), true, map.HashMap.new())
  encoder = bpe.Tokenizer([], ids, ranks, bpe._alphabet(), void, [], void, 0, false, true, true, false, false)
  prefix = [248045] + encoder.tokenize("system\n", false)
  frames = []
  first = 0
  if voice == "random" then
    prefix = prefix + encoder.tokenize("convert the provided text to speech", false)
  else
    // Encode the synthetic speaker example in the system turn, including
    // the dedicated speaker token. Its audio must never be played back.
    sample = voiceData.reference(voice)
    prefix = prefix + encoder.tokenize("convert the provided text to speech reference to the following:", false)
    prefix = prefix + encoder.tokenize("\n\n[Reference 1]\nText: ", false) + [248083]
    prefix = prefix + encoder.tokenize(" " + sample[0] + "\nSpeech: ", false)
    first = len(prefix)
    data = sample[1]
    frames = array(len(data) div 20)
    semantics = array(len(frames))
    for i = 0 to len(frames) - 1
      row = array(10)
      for j = 0 to 9
        row[j] = raw.readU16LE(data, i * 20 + j * 2)
      end for
      frames[i] = row
      semantics[i] = 248099 + row[0]
    end for
    prefix = prefix + semantics
  end if
  prefix = prefix + [248046, 198, 248045] + encoder.tokenize("user\n", false) + [248083]
  tail = [248046, 198, 248045] + encoder.tokenize("assistant\n", false) + [248081]
  return [prefix, tail, encoder, first, frames]
end function

function promptIds(text, prompt)
  template = _template(text)
  return template[0] + template[2].tokenize(" " + prompt, false) + template[1]
end function

function _matvec(g, args, groups, handle)
  if g.mma then return op.run(g, "speechVector", args, args[3], groups, 1, 32, 1, handle) end if
  return op.run(g, "matvec", args, args[3], groups, 1, 128, 1, handle)
end function

function _vector(g, x, name, width, outputs, offset = 0, gate = 0)
  key = name + ".weight"
  t = g.model.tensor(key)
  if (t.kind != 1 and t.kind != 8) or t.dimensions[0] != width then return op.fail("Bad projection: " + name) end if
  bytesPerRow = width * 2
  if t.kind == 8 then bytesPerRow = width * 34 div 32 end if
  if (outputs + offset) * bytesPerRow > t.byteCount then return op.fail("Truncated projection: " + name) end if
  dst = gate
  if gate == 0 then dst = g.alloc(outputs) end if
  handle = 0
  if offset > 0 then
    handle = op.bufferSlice(g, t, offset * bytesPerRow, outputs * bytesPerRow)
  else
    handle = op.buffer(g, key)
  end if
  _matvec(g, [x, dst, width, outputs, t.kind, 0, gate, 0], 1, handle)
  return dst
end function

function _rms(g, x, name, rows = 1, width = 2048)
  key = name + ".weight"
  t = g.model.tensor(key)
  if (t.kind == 0 or t.kind == 1) and len(t.dimensions) == 1 and t.dimensions[0] == width and not g.model.tensors.has(name + ".bias") then
    dst = g.alloc(width * rows)
    op.run(g, "speechRms", [width, x, dst, t.kind, 1], rows, 1, 1, 128, 1, op.buffer(g, key))
    return dst
  end if
  return op.norm(g, x, rows, width, key, 1, 0.000001, 1)
end function

function _ff(g, x, name, dim, hidden, moe)
  gate = "w1"
  up = "w3"
  down = "w2"
  if moe then gate = "gate_proj" up = "up_proj" down = "down_proj" end if
  z = _vector(g, x, name + gate, dim, hidden)
  if g.mma then _vector(g, x, name + up, dim, hidden, 0, z)
  else op.point(g, op.SWIGLU, z, hidden, _vector(g, x, name + up, dim, hidden)) end if
  return _vector(g, z, name + down, hidden, dim)
end function

// A backbone pass and each of the 13 audio decoder layers have fixed
// tensor layouts. Record the first pass, then update only per-token fields.
// The plan belongs to one graph and its resident weight buffers.
const FIXED = 0
const ROTARY = 1
const KV_WRITE = 2
const SCORES = 3
const KEY_COUNT = 4
const EXPERT_SLOTS = 5
const ROUTE = 6

struct Command
  kind
  kernel
  params
  grid
  group
  base
end struct

struct Plan
  steps
  start
  finish
  output

  function capture(name, kernel, args, driver, parameters)
    kind = FIXED
    base = 0
    // Only the two K/V copies move exactly 512 floats in these plans.
    if name == "partialRope" then kind = ROTARY
    else if name == "moveRows" and args[0] == 512 then kind = KV_WRITE base = args[1]
    else if name == "scores" then kind = SCORES
    else if name == "values" or name == "softmax" then kind = KEY_COUNT
    else if (name == "matvec" or name == "speechVector") and args[5] < 0 then kind = EXPERT_SLOTS
    end if
    params = void
    if kind != FIXED then params = slice(parameters, 0, 64) end if
    this.steps.add(Command(kind, kernel, params, slice(driver.globalSize, 0, 24), slice(driver.localSize, 0, 24), base))
  end function

  function stage(layer, offsets, routes)
    this.steps.add(Command(ROUTE, void, void, void, void, [layer, offsets, routes]))
  end function

  function play(g, state)
    if g.top != this.start then return op.fail("Invalid Drama 3 replay layout") end if
    pos = state.pos
    slots = bytes(32)
    for each step in this.steps
      kind = step.kind
      p = step.params
      if kind == ROUTE then
        g.check()
        layer = step.base[0]
        selected = _stageExperts(g, state.cache[layer div 20], layer, step.base[1], g.read(step.base[2], 32))
        for j = 0 to 7
          raw.writeU32LE(slots, j * 4, selected[j])
        end for
        continue
      end if
      if kind == ROTARY then raw.writeU32LE(p, 8, pos)
      else if kind == KV_WRITE then raw.writeU32LE(p, 4, step.base + pos * 512)
      else if kind == SCORES then
        raw.writeU32LE(p, 0, pos + 1)
        raw.writeU32LE(step.grid, 0, (pos div 128 + 1) * 128)
      else if kind == KEY_COUNT then raw.writeU32LE(p, 0, pos + 1)
      else if kind == EXPERT_SLOTS then copyBytes(p, 32, slots, 0, 32)
      end if
      g.driver.replay(step.kernel, p, step.grid, step.group)
    end for
    g.top = this.finish
    return this.output
  end function
end struct

function _record(g, state, slot)
  g.recording = Plan(lists.List.new(), g.top, 0, 0)
  state.plans[slot] = g.recording
end function

function _finish(g, output)
  plan = g.recording
  g.recording = void
  plan.steps = plan.steps.toArray()
  plan.finish = g.top
  plan.output = output
  return output
end function

struct State
  plans
  history
  delta
  keys
  values
  cache
  offload
  pos
  seed
  current
  template
  top
  prefixState
end struct

// Stream the gate, up and down projections together. The clock eviction
// policy protects recently used slots and reserves all hits before eviction.
struct ExpertCache
  handle
  slots
  uploads
  tickets
  owner
  lastUse
  step
  cursor
end struct

function _newCache(g, offload, bankSlots)
  if offload == 0 then return end if
  slots = 8
  if bankSlots > 0 then slots = bankSlots
  else if g.memory >= 15 * 1073741824 and offload > 14 then
    slots = (offload - 14) * 256
    if slots > 1536 then slots = 1536 end if
  end if
  handle = try(g.driver.allocate(slots * 3 * EXPERT_BYTES))
  if typeof(handle) == "error" then
    slots = 8
    handle = g.driver.allocate(slots * 3 * EXPERT_BYTES)
  end if
  g.resident.set("expert-transfer" + str(handle), handle)
  return _cache(handle, slots)
end function

function _cache(handle, slots)
  return ExpertCache(handle, slots, 0, array(256 * 40, -1), array(slots, -1), array(slots, -slots), 0, 0)
end function

function _expertTensor(g, key)
  t = g.model.tensor(key)
  if t.kind != 10 or t.byteCount != 256 * EXPERT_BYTES then return op.fail("Invalid Drama 3 experts") end if
  return t
end function

function _offsets(g, key)
  offsets = []
  for each name in ["gate_proj.weight", "up_proj.weight", "down_proj.weight"]
    t = _expertTensor(g, key + name)
    offsets = offsets + [g.model.tensorOffset(t)]
  end for
  return offsets
end function

function _reserve(cache, count)
  if cache.slots == 8 then return 0 end if
  // Prefer one contiguous transfer. After one pass any slot except a hit
  // from the current group can be evicted.
  start = cache.cursor
  cutoff = cache.step - cache.slots div 8
  scanned = 0
  while true
    if start + count > cache.slots then start = 0 end if
    skip = 0
    for j = 0 to count - 1
      if cache.lastUse[start + j] >= cutoff then skip = j + 1 end if
    end for
    if skip == 0 then
      cache.cursor = start + count
      return start
    end if
    start += skip
    scanned += skip
    if scanned >= cache.slots then cutoff = cache.step end if
    if scanned > 2 * cache.slots then return -1 end if
  end while
end function

function _stageExperts(g, cache, layer, offsets, selected)
  cache.step = cache.step + 1
  locations = array(8)
  count = 0
  for i = 0 to 7
    id = raw.readU32LE(selected, 4 * i)
    if id < 0 or id > 255 then return op.fail("Invalid expert index") end if
    index = layer * 256 + id
    slot = cache.tickets[index]
    if slot < 0 or cache.slots == 8 then
      locations[i] = -index - 1
      count += 1
    else
      locations[i] = slot * 3
      cache.lastUse[slot] = cache.step
    end if
  end for
  if count == 0 then return locations end if
  first = _reserve(cache, count)
  if first < 0 then
    // Fragmented small cache. Reload all eight without evicting any
    // selected row before its data has been accounted for.
    first = 0
    count = 8
    for i = 0 to 7
      locations[i] = -1 - (layer * 256 + raw.readU32LE(selected, 4 * i))
    end for
  end if
  at = 0
  for i = 0 to 7
    if locations[i] < 0 then
      index = -1 - locations[i]
      slot = first + at
      old = cache.owner[slot]
      if old >= 0 and cache.tickets[old] == slot then cache.tickets[old] = -1 end if
      cache.tickets[index] = slot
      cache.owner[slot] = index
      cache.lastUse[slot] = cache.step
      for j = 0 to 2
        g.model.file.readExactAt(offsets[j] + (index % 256) * EXPERT_BYTES, g.staging, (3 * at + j) * EXPERT_BYTES, EXPERT_BYTES)
      end for
      locations[i] = slot * 3
      at += 1
    end if
  end for
  g.driver.write(cache.handle, first * 3 * EXPERT_BYTES, nativeBytesPtr(g.staging), count * 3 * EXPERT_BYTES)
  cache.uploads = cache.uploads + count
  return locations
end function

function _experts(g, state, x, key, width, outputs, routes, selected, projection)
  dst = g.alloc(8 * outputs)
  stride = 0
  if width == 512 then stride = width end if
  if selected is void then
    t = _expertTensor(g, key)
    _matvec(g, [x, dst, width, outputs, 10, routes, stride, 0], 8, op.buffer(g, key))
  else
    _matvec(g, [x, dst, width, outputs, 10, -1, stride, projection] + selected, 8, state.current.handle)
  end if
  return dst
end function

function _moe(g, state, x, z, base, i)
  router = _vector(g, z, base + "gate", 2048, 256)
  routes = g.alloc(16)
  op.run(g, "topEight", [router, routes], 1)
  selected = void
  key = base + "experts."
  state.current = state.cache[i div 20]
  if i < state.offload then
    offsets = _offsets(g, key)
    g.recording.stage(i, offsets, routes)
    selected = _stageExperts(g, state.current, i, offsets, g.read(routes, 32))
  end if
  shared = _ff(g, z, base + "shared_expert.", 2048, 512, true)
  weight = _vector(g, z, base + "shared_expert_gate", 2048, 1)
  gate = _experts(g, state, z, key + "gate_proj.weight", 2048, 512, routes, selected, 0)
  up = _experts(g, state, z, key + "up_proj.weight", 2048, 512, routes, selected, 1)
  op.point(g, op.SWIGLU, gate, 4096, up)
  y = _experts(g, state, gate, key + "down_proj.weight", 512, 2048, routes, selected, 2)
  op.eachOp(g, "mixture", [2048, x, y, shared, weight, routes])
end function

function _delta(g, state, z, base, i)
  qkv = _vector(g, z, base + "in_proj_qkv", 2048, 8192)
  gate = _vector(g, z, base + "in_proj_z", 2048, 4096)
  a = _vector(g, z, base + "in_proj_a", 2048, 32)
  b = _vector(g, z, base + "in_proj_b", 2048, 32)
  bias = op.weight(g, base + "dt_bias", 32)
  decay = op.weight(g, base + "A_log", 32)
  op.eachOp(g, "causalFour", [8192, qkv, state.history + i * 24576], op.packedBuffer(g, base + "conv1d.weight", 1, 8192 * 4 * 2))
  core = g.alloc(4096)
  op.run(g, "delta", [qkv, state.delta + i * 524288, a, b, bias, decay, core], 32)
  h = op.norm(g, core, 32, 128, base + "norm.weight")
  op.point(g, op.SWIGLU, gate, 4096, h)
  return _vector(g, gate, base + "out_proj", 4096, 2048)
end function

function _attention(g, state, z, base, slot, tower)
  q = 0 k = 0 v = 0 gate = 0
  interleaved = 0
  output = "o_proj"
  if tower then
    q = _vector(g, z, base + "wqkv", 2048, 9216)
    gate = q + 4096
    k = q + 8192
    v = q + 8704
    interleaved = 1
    output = "wo"
  else
    both = _vector(g, z, base + "q_proj", 2048, 8192)
    q = op.move(g, g.alloc(4096), both, 256, 16, 256, 512)
    gate = op.move(g, g.alloc(4096), both + 256, 256, 16, 256, 512)
    k = _vector(g, z, base + "k_proj", 2048, 512)
    v = _vector(g, z, base + "v_proj", 2048, 512)
  end if
  q = _rms(g, q, base + "q_norm", 16, 256)
  k = _rms(g, k, base + "k_norm", 2, 256)
  op.eachOp(g, "partialRope", [512, q, state.pos, interleaved, 256, 16, op.bits(10000000)])
  op.eachOp(g, "partialRope", [64, k, state.pos, interleaved, 256, 2, op.bits(10000000)])
  keys = state.keys + slot * MAX_ROWS * 512
  values = state.values + slot * MAX_ROWS * 512
  op.move(g, keys + state.pos * 512, k, 512)
  op.move(g, values + state.pos * 512, v, 512)
  h = op.attention(g, q, keys, values, 1, 256, 16, 2, 0, 0, state.pos + 1)
  op.point(g, op.SIGMOID_GATE, h, 4096, gate)
  return _vector(g, h, base + output, 4096, 2048)
end function

// Only prompt tokens and the semantic band are read. Keep these rows
// instead of uploading the entire 252k-token input vocabulary.
function _embedding(g, token)
  key = LM + "embed_tokens.weight"
  t = g.model.tensor(key)
  if t.kind != 8 or t.dimensions[0] != 2048 then return op.weight(g, key, 2048, token * 2048) end if
  first = token
  count = 1
  if token >= 248099 and token < 248099 + 4096 then
    first = 248099
    count = 4096
  end if
  bytesPerRow = 2048 * 34 div 32
  handle = op.bufferSlice(g, t, first * bytesPerRow, count * bytesPerRow)
  dst = g.alloc(2048)
  op.eachOp(g, "decode", [2048, dst, 8, (token - first) * 2048, 0, 0, 1065353216], handle)
  return dst
end function

function _backbone(g, state, token, frame)
  x = _embedding(g, token)
  if frame is not void then
    extra = op.weight(g, "model_weights/audio_decoder.codebook_embeddings.weight", 2048, (4096 + frame[1]) * 2048)
    op.point(g, op.ADD, x, 2048, extra)
    op.point(g, op.AFFINE, x, 2048, 0, 0, 1, op.bits(0.70710678118))
  end if
  g.top = x + 2048
  if state.plans[0] is not void then return state.plans[0].play(g, state) end if
  _record(g, state, 0)
  mark = g.top
  for i = 0 to 39
    layer = LM + "layers." + str(i) + "."
    z = _rms(g, x, layer + "input_layernorm")
    h = 0
    if i % 4 == 3 then
      h = _attention(g, state, z, layer + "self_attn.", i div 4, false)
    else
      h = _delta(g, state, z, layer + "linear_attn.", i - i div 4)
    end if
    op.point(g, op.ADD, x, 2048, h)
    _moe(g, state, x, _rms(g, x, layer + "post_attention_layernorm"), layer + "mlp.", i)
    g.top = mark
  end for
  return _finish(g, _rms(g, x, LM + "norm"))
end function

function _pick(g, state, logits, n, temperature, probability)
  state.seed = (1664525 * state.seed + 1013904223) & 0xFFFFFFFF
  result = g.alloc(1)
  op.run(g, "sampleToken", [n, logits, 30, state.seed, op.bits(temperature), result, op.bits(probability)], 1)
  return raw.readU32LE(g.read(result, 4), 0)
end function

function _tower(g, state, hidden, frame, last, history, label)
  mark = g.top
  codes = []
  semantic = 0
  if last then
    // Only the semantic band and end-of-message are valid next tokens.
    logits = _vector(g, hidden, "model_weights/lm_head", 2048, 4096, 248099)
    eos = _vector(g, hidden, "model_weights/lm_head", 2048, 1, 248046)
    if eos != logits + 4096 then return op.fail("Invalid semantic logits layout") end if
    // Repetition-aware sampling. The sampler consumes its logits, so keep
    // an untouched copy for a wider second draw on a recent semantic code.
    saved = op.move(g, g.alloc(4097), logits, 4097)
    semantic = _pick(g, state, logits, 4097, 0.7, 0.7)
    start = len(history) - 16
    if start < 0 then start = 0 end if
    while start < len(history)
      if semantic == history[start][0] then
        semantic = _pick(g, state, saved, 4097, 1.0, 0.95)
        break
      end if
      start = start + 1
    end while
    if semantic == 4096 then return end if
    codes = [semantic]
  end if
  // Reference rows condition the tower on the next known codebook frame.
  if label is not void then codes = label semantic = label[0] end if
  for i = 0 to 12
    prefix = MTP + ".layers." + str(i - 4) + "."
    name = "codebook_embedding.weight"
    if i < 4 then
      prefix = MTP + "_shared.layers." + str(i) + "."
      name = "semantic_embedding.weight"
    end if
    g.top = mark
    e = g.alloc(2048)
    if last or label is not void then
      code = semantic
      if i >= 4 then code = codes[i - 4] end if
      op.move(g, e, op.weight(g, prefix + name, 2048, code * 2048), 2048)
    else
      op.point(g, op.ZERO, e, 2048)
    end if
    if i == 0 and frame is not void then
      for j = 2 to 9
        extra = op.weight(g, "model_weights/audio_decoder.codebook_embeddings.weight", 2048, (j * 4096 + frame[j]) * 2048)
        op.point(g, op.ADD, e, 2048, extra)
      end for
    end if
    g.top = e + 2048
    if state.plans[i + 1] is not void then
      state.plans[i + 1].play(g, state)
    else
      _record(g, state, i + 1)
      mixed = _rms(g, e, prefix + "enorm")
      h = _rms(g, hidden, prefix + "hnorm")
      if h != mixed + 2048 then return op.fail("Invalid audio projection layout") end if
      x = _vector(g, mixed, prefix + "eh_proj", 4096, 2048)
      layer = prefix + "transformer_layer."
      z = _rms(g, x, layer + "attention_norm")
      op.point(g, op.ADD, x, 2048, _attention(g, state, z, layer + "attention.", 10 + i, true))
      z = _rms(g, x, layer + "ffn_norm")
      op.point(g, op.ADD, x, 2048, _ff(g, z, layer + "feed_forward.", 2048, 6144, false))
      op.move(g, hidden, _rms(g, x, prefix + "final_layernorm"), 2048)
      _finish(g, hidden)
    end if
    if last and i >= 4 then
      logits = _vector(g, hidden, MTP + ".heads." + str(i - 4), 2048, 1024)
      codes = codes + [_pick(g, state, logits, 1024, 0.7, 0.7)]
    end if
  end for
  return codes
end function

// Keep the codec in its original precision, including the silence check.
function _decode(g, frames)
  fast = g.mma
  g.mma = false
  wave = dac.decode(g, frames)
  g.mma = fast
  return wave
end function

function _audible(wave, at = 44)
  // Sample the signed PCM16 preview every 16 samples. Ignore the noise floor.
  hits = 0
  while at + 1 < len(wave)
    sampleValue = raw.readU16LE(wave, at)
    if sampleValue > 256 and sampleValue < 65280 then hits = hits + 1 end if
    if hits >= 100 then return true end if
    at = at + 32
  end while
  return false
end function

// Hold back a silent beginning until the retry decision is final.
// The same PCM is queued for playback and saved, with no second decode.
struct LiveSpeech
  sink
  pcm
  decoded
  sent

  function emit(g, frames)
    if this.decoded == len(frames) then return end if
    fast = g.mma
    g.mma = false
    block = dac.decodeChunk(g, frames, this.decoded)
    g.mma = fast
    copyBytes(this.pcm, this.decoded * 4096, block, 0, len(block))
    this.decoded = len(frames)
    if this.sent == 0 then
      block = slice(this.pcm, 0, this.decoded * 4096)
      if not _audible(block, 0) then return end if
    end if
    g.check()
    this.sink.push(block)
    this.sent = this.decoded
  end function
end struct

function _frames(g, state, ids, limit, live, progress = void, estimate = 0)
  prefix = len(state.template[0])
  if state.prefixState != 0 then
    g.driver.transfer(state.prefixState, g.arena, state.top * 4)
    state.pos = prefix
  else
    g.driver.zero(g.arena, g.top * 4)
  end if
  mark = g.top
  frames = []
  frame = void
  token = 0
  audioStart = 0
  lead = 8
  while (len(frames) < limit or (limit == 0 and state.pos < prefix)) and state.pos < MAX_ROWS
    if state.pos < len(ids) then token = ids[state.pos] else token = 248099 + frame[0] end if
    input = frame
    label = void
    at = state.pos - state.template[3]
    reference = state.template[4]
    if at >= 0 and at < len(reference) then input = reference[at] end if
    if at >= -1 and at + 1 < len(reference) then label = reference[at + 1] end if
    hidden = _backbone(g, state, token, input)
    last = state.pos >= len(ids) - 1
    next = _tower(g, state, hidden, input, last, frames, label)
    if last then
      if next is void then break end if
      frame = next
      frames = frames + [frame]
      if progress is not void and len(frames) % 8 == 0 then
        progress.update(math.min(94, 20 + len(frames) * 70 div estimate), "Audio erzeugen · " + str(len(frames) * 4096 div 88200) + " sek (Schätzung)")
      end if
    end if
    state.pos = state.pos + 1
    g.top = mark
    // Reuse only the fixed voice and role tokens before the user text.
    if state.pos == prefix and g.keepSpeech and state.prefixState == 0 then
      snapshot = try(g.driver.allocate(state.top * 4))
      if typeof(snapshot) != "error" then
        g.resident.set("speech-prefix", snapshot)
        g.driver.transfer(g.arena, snapshot, state.top * 4)
        state.prefixState = snapshot
      end if
    end if
    if live is not void then
      // Eight frames play for 372 ms. Measure frame generation separately
      // from prompt loading and allow extra lead if sampling starts slowly.
      n = len(frames)
      if n == 1 then audioStart = clock.ticks() end if
      if n == 8 and clock.ticks() - audioStart > 215 then lead = 16 end if
      if n == 16 and live.sent == 0 and clock.ticks() - audioStart > 1000 then lead = 24 end if
      if n >= lead and (n % 16 == 0 or (n < 48 and n % 8 == 0)) then live.emit(g, frames) end if
      if n == 48 and live.sent == 0 then return [] end if
    else if len(frames) == 48 then
      audible = _audible(_decode(g, frames))
      g.top = mark
      if not audible then return [] end if
    end if
  end while
  return frames
end function

function synthesize(g, prompt, seed, offload, limit, sink = void, voice = "random", reservedBytes = -1, progress = void)
  state = g.speech
  if state is void then
    template = _template(prepare(g.model), voice)
    // On 16 GiB devices the default budget holds 26 layers' worth of
    // experts. Share it across both halves of the model on demand.
    bankSlots = 0
    if g.memory >= 15 * 1073741824 and offload == 20 then bankSlots = 3328 end if
    if reservedBytes >= 0 then
      // Leave space for the resident decoder, KV cache, codec, driver
      // and the desktop. Stage experts from all 40 layers on demand.
      budget = g.memory - reservedBytes - 8 * 1073741824
      if budget < 0 then return op.fail("Zu wenig Grafikspeicher für gleichzeitiges Vorlesen.") end if
      bankSlots = budget div (6 * EXPERT_BYTES * 8) * 8
      if bankSlots < 8 then bankSlots = 8 end if
      if bankSlots > 3328 then bankSlots = 3328 end if
    end if
    first = _newCache(g, offload, bankSlots)
    second = first
    if bankSlots > 0 then
      second = _newCache(g, offload, bankSlots)
      offload = 40
    end if
    history = g.alloc(30 * 24576)
    delta = g.alloc(30 * 524288)
    keys = g.alloc(23 * MAX_ROWS * 512)
    values = g.alloc(23 * MAX_ROWS * 512)
    state = State(array(14, void), history, delta, keys, values, [first, second], offload, 0, seed, void, template, g.top, 0)
    g.speech = state
  end if
  // A zero frame limit processes only the fixed prompt and speaker codes.
  // Leave the user tokens and the first draw for the first real sentence.
  if prompt == "" and reservedBytes >= 0 then
    _frames(g, state, state.template[0] + state.template[1], 0, void)
    return true
  end if
  encoder = state.template[2]
  // Discard lookup results specific to the last message.
  encoder.ids.cache = map.HashMap.new()
  encoder.merges.cache = map.HashMap.new()
  ids = state.template[0] + encoder.tokenize(" " + prompt, false) + state.template[1]
  if len(ids) >= MAX_ROWS - 32 then return op.fail("Speech prompt too long") end if
  estimate = math.max(48, math.min(limit, len(prompt)))
  // Unconditioned voices can stay silent. Restore the initial state and
  // retry with a deterministic next seed if the preview is silent.
  for attempt = 0 to 2
    if progress is not void then progress.update(20, "Audio erzeugen (Schätzung)") end if
    g.top = state.top
    state.pos = 0
    state.seed = seed + attempt
    live = void
    if sink is not void then live = LiveSpeech(sink, bytes(limit * 4096), 0, 0) end if
    frames = _frames(g, state, ids, limit, live, progress, estimate)
    if len(frames) > 0 and live is not void then
      live.emit(g, frames)
      if live.sent > 0 then return generatedMedia.wav(44100, slice(live.pcm, 0, live.sent * 4096)) end if
    else if len(frames) > 0 then
      // A short clip can use its final decode for the silence check.
      if len(frames) >= 48 and g.memory < 15 * 1073741824 then g.flush() end if
      g.top = 16
      wave = _decode(g, frames)
      if len(frames) >= 48 or _audible(wave) then return wave end if
    end if
  end for
  return op.fail("Drama 3 returned silence. Try a different prompt or seed.")
end function
