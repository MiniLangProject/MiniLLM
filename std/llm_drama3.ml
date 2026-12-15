// SPDX-License-Identifier: Apache-2.0
package std.llm_drama3

import std.bytes as raw
import std.ds.hashmap as map
import std.llm_dac as dac
import std.llm_generation_compute as op
import std.llm_json as json
import std.llm_tokenizer as bpe
import std.string as strings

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

// Read only the string entries of the ordered BPE tables. Avoid allocating
// a full JSON tree for the embedded 20 MB tokenizer.
struct TableReader
  text
  pos

  function nextString()
    begin = strings.indexOf(this.text, "\"", this.pos)
    if begin < 0 then return op.fail("Invalid embedded tokenizer") end if
    finish = strings.indexOf(this.text, "\"", begin + 1)
    if finish < 0 then return op.fail("Unterminated tokenizer entry") end if
    this.pos = finish + 1
    word = strings.substr(this.text, begin + 1, finish - begin - 1)
    if strings.contains(word, "\\") then
      p = json.parser(this.text)
      p.pos = begin
      word = json.parseStringValue(p).stringValue
      this.pos = p.pos
    end if
    return word
  end function
end struct

function promptIds(text, prompt)
  start = strings.indexOf(text, "\"vocab\": {", 0)
  merges = strings.indexOf(text, "\"merges\": [", 0)
  if start < 0 or merges < 0 then return op.fail("Missing Drama 3 vocabulary") end if
  ids = map.HashMap.new()
  ranks = map.HashMap.new()
  reader = TableReader(text, start + 10)
  for i = 0 to 248043
    ids.set(reader.nextString(), i)
  end for
  reader.pos = merges + 11
  rank = 0
  while strings.indexOf(text, "\"", reader.pos) >= 0
    left = reader.nextString()
    right = reader.nextString()
    ranks.set(left + " " + right, rank)
    rank = rank + 1
  end while
  encoder = bpe.Tokenizer([], ids, ranks, bpe._alphabet(), void, [], void, 0, false, true, true, false, false)
  system = encoder.tokenize("system\n", false) + encoder.tokenize("convert the provided text to speech", false)
  user = encoder.tokenize("user\n", false) + [248083] + encoder.tokenize(" " + prompt, false)
  return [248045] + system + [248046, 198, 248045] + user + [248046, 198, 248045] + encoder.tokenize("assistant\n", false) + [248081]
end function

function _vector(g, x, name, width, outputs, offset = 0)
  key = name + ".weight"
  t = g.model.tensor(key)
  if (t.kind != 1 and t.kind != 8) or t.dimensions[0] != width then return op.fail("Bad projection: " + name) end if
  bytesPerRow = width * 2
  if t.kind == 8 then bytesPerRow = width * 34 div 32 end if
  if (outputs + offset) * bytesPerRow > t.byteCount then return op.fail("Truncated projection: " + name) end if
  dst = g.alloc(outputs)
  handle = 0
  if offset > 0 then
    handle = op.bufferSlice(g, t, offset * bytesPerRow, outputs * bytesPerRow)
  else
    handle = op.buffer(g, key)
  end if
  op.run(g, "matvec", [x, dst, width, outputs, t.kind, 0, 0, 0], outputs, 1, 1, 128, 1, handle)
  return dst
end function

function _rms(g, x, name, rows = 1, width = 2048)
  return op.norm(g, x, rows, width, name + ".weight", 1, 0.000001, 1)
end function

function _ff(g, x, name, dim, hidden, moe)
  gate = "w1"
  up = "w3"
  down = "w2"
  if moe then gate = "gate_proj" up = "up_proj" down = "down_proj" end if
  z = _vector(g, x, name + gate, dim, hidden)
  op.point(g, op.SWIGLU, z, hidden, _vector(g, x, name + up, dim, hidden))
  return _vector(g, z, name + down, hidden, dim)
end function

struct State
  history
  delta
  keys
  values
  cache
  offload
  pos
  seed
end struct

// Stream the gate, up and down projections together. Each ticket denotes
// one complete expert in the circular device buffer. Tickets also identify
// stale entries without a device-to-host lookup or a per-token scan.
struct ExpertCache
  handle
  slots
  next
  tickets
end struct

function _newCache(g, offload)
  if offload == 0 then return end if
  slots = 8
  // Use up to six offloaded layers' worth of storage on 16 GiB cards.
  // Never increase the total expert footprint when raising offload.
  // Lower-memory devices still coalesce the transfers into one write.
  if g.memory >= 15 * 1073741824 and offload > 14 then
    slots = (offload - 14) * 256
    if slots > 1536 then slots = 1536 end if
  end if
  handle = try(g.driver.allocate(slots * 3 * EXPERT_BYTES))
  if typeof(handle) == "error" then
    slots = 8
    handle = g.driver.allocate(slots * 3 * EXPERT_BYTES)
  end if
  g.resident.set("expert-transfer", handle)
  tickets = array(256 * offload)
  for i = 0 to len(tickets) - 1
    tickets[i] = -1
  end for
  return ExpertCache(handle, slots, 0, tickets)
end function

function _expertTensor(g, key)
  t = g.model.tensor(key)
  if t.kind != 10 or t.byteCount != 256 * EXPERT_BYTES then return op.fail("Invalid Drama 3 experts") end if
  return t
end function

function _stageExperts(g, cache, layer, key, selected)
  offsets = []
  for each name in ["gate_proj.weight", "up_proj.weight", "down_proj.weight"]
    t = _expertTensor(g, key + name)
    offsets = offsets + [g.model.tensorOffset(t)]
  end for
  // Reserve eight consecutive slots before checking hits. No slot used by
  // this group can be overwritten by a later miss in the same group.
  first = cache.next % cache.slots
  if first + 8 > cache.slots then
    cache.next = cache.next + cache.slots - first
    first = 0
  end if
  oldest = cache.next + 8 - cache.slots
  locations = array(8)
  count = 0
  for i = 0 to 7
    id = raw.readU32LE(selected, 4 * i)
    if id < 0 or id > 255 then return op.fail("Invalid expert index") end if
    index = layer * 256 + id
    ticket = cache.tickets[index]
    if ticket < 0 or ticket < oldest then
      ticket = cache.next + count
      cache.tickets[index] = ticket
      for j = 0 to 2
        g.model.file.readExactAt(offsets[j] + id * EXPERT_BYTES, g.staging, (3 * count + j) * EXPERT_BYTES, EXPERT_BYTES)
      end for
      count = count + 1
    end if
    locations[i] = (ticket % cache.slots) * 3
  end for
  if count > 0 then
    g.driver.write(cache.handle, first * 3 * EXPERT_BYTES, nativeBytesPtr(g.staging), count * 3 * EXPERT_BYTES)
    cache.next = cache.next + count
  end if
  return locations
end function

function _experts(g, state, x, key, width, outputs, routes, selected, projection)
  dst = g.alloc(8 * outputs)
  stride = 0
  if width == 512 then stride = width end if
  if selected is void then
    t = _expertTensor(g, key)
    op.run(g, "matvec", [x, dst, width, outputs, 10, routes, stride, 0], outputs, 8, 1, 128, 1, op.buffer(g, key))
  else
    op.run(g, "matvec", [x, dst, width, outputs, 10, -1, stride, projection] + selected, outputs, 8, 1, 128, 1, state.cache.handle)
  end if
  return dst
end function

function _moe(g, state, x, z, base, i)
  router = _vector(g, z, base + "gate", 2048, 256)
  routes = g.alloc(16)
  op.run(g, "topEight", [router, routes], 1)
  selected = void
  key = base + "experts."
  if i < state.offload then selected = _stageExperts(g, state.cache, i, key, g.read(routes, 32)) end if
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
  return _rms(g, x, LM + "norm")
end function

function _pick(g, state, logits, n, temperature, probability)
  state.seed = (1664525 * state.seed + 1013904223) & 0xFFFFFFFF
  result = g.alloc(1)
  op.run(g, "sampleToken", [n, logits, 30, state.seed, op.bits(temperature), result, op.bits(probability)], 1)
  return raw.readU32LE(g.read(result, 4), 0)
end function

function _tower(g, state, hidden, frame, last, history)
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
  for i = 0 to 12
    prefix = MTP + ".layers." + str(i - 4) + "."
    name = "codebook_embedding.weight"
    if i < 4 then
      prefix = MTP + "_shared.layers." + str(i) + "."
      name = "semantic_embedding.weight"
    end if
    e = g.alloc(2048)
    if last then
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
    mixed = _rms(g, e, prefix + "enorm")
    h = _rms(g, hidden, prefix + "hnorm")
    if h != mixed + 2048 then return op.fail("Invalid audio projection layout") end if
    x = _vector(g, mixed, prefix + "eh_proj", 4096, 2048)
    layer = prefix + "transformer_layer."
    z = _rms(g, x, layer + "attention_norm")
    op.point(g, op.ADD, x, 2048, _attention(g, state, z, layer + "attention.", 10 + i, true))
    z = _rms(g, x, layer + "ffn_norm")
    op.point(g, op.ADD, x, 2048, _ff(g, z, layer + "feed_forward.", 2048, 6144, false))
    hidden = _rms(g, x, prefix + "final_layernorm")
    if last and i >= 4 then
      logits = _vector(g, hidden, MTP + ".heads." + str(i - 4), 2048, 1024)
      codes = codes + [_pick(g, state, logits, 1024, 0.7, 0.7)]
    end if
  end for
  return codes
end function

function _audible(wave)
  // Sample the signed PCM16 preview every 16 samples. Ignore the noise floor.
  at = 44
  hits = 0
  while at + 1 < len(wave)
    sampleValue = raw.readU16LE(wave, at)
    if sampleValue > 256 and sampleValue < 65280 then hits = hits + 1 end if
    if hits >= 100 then return true end if
    at = at + 32
  end while
  return false
end function

function _frames(g, state, ids, limit)
  g.driver.zero(g.arena, g.top * 4)
  mark = g.top
  frames = []
  frame = void
  token = 0
  while len(frames) < limit and state.pos < MAX_ROWS
    if state.pos < len(ids) then token = ids[state.pos] else token = 248099 + frame[0] end if
    hidden = _backbone(g, state, token, frame)
    last = state.pos >= len(ids) - 1
    next = _tower(g, state, hidden, frame, last, frames)
    if last then
      if next is void then break end if
      frame = next
      frames = frames + [frame]
    end if
    state.pos = state.pos + 1
    g.top = mark
    if len(frames) == 48 then
      audible = _audible(dac.decode(g, frames))
      g.top = mark
      if not audible then return [] end if
    end if
  end while
  if len(frames) > 0 and len(frames) < 48 then
    audible = _audible(dac.decode(g, frames))
    g.top = mark
    if not audible then return [] end if
  end if
  return frames
end function

function sample(g, prompt, seed, offload, limit)
  ids = promptIds(prepare(g.model), prompt)
  if len(ids) >= MAX_ROWS - 32 then return op.fail("Speech prompt too long") end if
  cache = _newCache(g, offload)
  state = State(g.alloc(30 * 24576), g.alloc(30 * 524288), g.alloc(23 * MAX_ROWS * 512), g.alloc(23 * MAX_ROWS * 512), cache, offload, 0, seed)
  // Unconditioned voices can stay silent until the frame limit. Replay
  // from a fresh cache with a deterministic next seed in that case.
  for attempt = 0 to 2
    state.pos = 0
    state.seed = seed + attempt
    frames = _frames(g, state, ids, limit)
    if len(frames) > 0 then
      g.flush()
      g.top = 16
      return frames
    end if
  end for
  return op.fail("Drama 3 returned silence. Try a different prompt or seed.")
end function
