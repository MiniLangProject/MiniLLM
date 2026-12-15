// SPDX-License-Identifier: Apache-2.0
package std.llm_sd_text

import std.ds.hashmap as map
import std.ds.list as lists
import std.fs as fs
import std.llm_generation_compute as op
import std.llm_json as json
import std.llm_tokenizer as bpe
import std.llm_unicode as unicode
import std.math as math
import std.string as strings

function clipIds(path, prompt)
  alphabet = bpe._alphabet()
  ids = map.HashMap.new()
  ranks = map.HashMap.new()
  index = 0
  for pass = 0 to 1
    for i = 0 to 255
      visible = (i >= 33 and i <= 126) or (i >= 161 and i <= 172) or i >= 174
      if visible == (pass == 0) then
        ids.set(alphabet[i], index)
        ids.set(alphabet[i] + "</w>", index + 256)
        index = index + 1
      end if
    end for
  end for
  lines = fs.readAllLines(path)
  if len(lines) < 48895 then return op.fail("Invalid CLIP merge table") end if
  for i = 1 to 48894
    pair = strings.trim(lines[i])
    ranks.set(pair, i)
    ids.set(strings.replaceAll(pair, " ", ""), i + 511)
  end for
  encoder = bpe.Tokenizer([], ids, ranks, alphabet, void, [], void, 0, false, false, false, false, false)
  text = strings.toLowerAscii(strings.trim(prompt))
  data = bytes(text)
  starts = array(len(data))
  ends = array(len(data))
  kinds = array(len(data))
  count = bpe._classes(data, starts, ends, kinds, false, false)
  result = lists.List.new()
  result.add(49406)
  at = 0
  while at < count
    kind = kinds[at]
    if kind == unicode.SPACE or kind == unicode.NEWLINE then at = at + 1 continue end if
    next = at + 1
    if kind != unicode.NUMBER then
      while next < count and kinds[next] == kind
        next = next + 1
      end while
    end if
    encoder.encodeSegment(data, starts[at], ends[next - 1] - starts[at], result, "</w>")
    at = next
  end while
  tokens = result.toArray()
  if len(tokens) > 76 then tokens = slice(tokens, 0, 76) end if
  return tokens + [49407]
end function

// SentencePiece unigram segmentation by maximum cumulative log likelihood.
function t5Ids(path, prompt)
  data = json.parse(fs.readAllText(path))
  vocab = json.get(json.get(data, "model"), "vocab").arrayItems
  table = map.HashMap.new()
  for i = 3 to len(vocab) - 1
    entry = vocab[i].arrayItems
    table.set(entry[0].stringValue, [i, entry[1].numberValue])
  end for
  text = strings.replaceAll(strings.replaceAll(prompt, "\n", " "), "\t", " ")
  tokens = []
  for each word in strings.split(text, " ")
    if word == "" then continue end if
    word = "▁" + word
    n = len(word)
    buf = bytes(word)
    best = array(n + 1)
    best[0] = [0, -1, 0]
    for i = 0 to n - 1
      if best[i] is void then continue end if
      next = i + bpe._codePoint(buf, i)[1]
      j = next
      while j <= n and j <= i + 64
        token = table.get(strings.substr(word, i, j - i))
        if token is void and j == next then token = [2, -100.0] end if
        if token is not void then
          score = best[i][0] + token[1]
          if best[j] is void or score > best[j][0] then best[j] = [score, i, token[0]] end if
        end if
        if j == n then break end if
        j = j + bpe._codePoint(buf, j)[1]
      end while
    end for
    parts = []
    while n > 0
      parts = [best[n][2]] + parts
      n = best[n][1]
    end while
    tokens = tokens + parts
    if len(tokens) >= 255 then tokens = slice(tokens, 0, 255) break end if
  end for
  return tokens + [1]
end function

function _clip(g, tokens, context, pool, large)
  base = "text_encoders.clip_l.transformer."
  dim = 768
  depth = 12
  pad = 49407
  activation = op.QUICK_GELU
  if large then
    base = "text_encoders.clip_g.transformer."
    dim = 1280
    depth = 32
    pad = 0
    activation = op.GELU
  end if
  text = base + "text_model."
  eos = len(tokens) - 1
  while len(tokens) < 77
    tokens = tokens + [pad]
  end while
  start = g.top
  size = 77 * dim
  x = op.embed(g, text + "embeddings.token_embedding.weight", tokens, dim)
  op.point(g, op.ADD, x, size, op.weight(g, text + "embeddings.position_embedding.weight", size))
  mark = g.top
  for i = 0 to depth - 1
    layer = text + "encoder.layers." + str(i) + "."
    z = op.norm(g, x, 77, dim, layer + "layer_norm1.weight", 0, 0.00001)
    attn = layer + "self_attn."
    q = op.linear(g, z, 77, attn + "q_proj", dim, dim)
    k = op.linear(g, z, 77, attn + "k_proj", dim, dim)
    v = op.linear(g, z, 77, attn + "v_proj", dim, dim)
    h = op.attention(g, q, k, v, 77, 64, dim div 64, dim div 64, 77)
    op.point(g, op.ADD, x, size, op.linear(g, h, 77, attn + "out_proj", dim, dim))
    z = op.norm(g, x, 77, dim, layer + "layer_norm2.weight", 0, 0.00001)
    up = op.linear(g, z, 77, layer + "mlp.fc1", dim, dim * 4)
    op.point(g, activation, up, size * 4)
    op.point(g, op.ADD, x, size, op.linear(g, up, 77, layer + "mlp.fc2", dim * 4, dim))
    if i == depth - 2 then op.move(g, context, x, dim, 77, 4096) end if
    g.top = mark
  end for
  z = op.norm(g, x + eos * dim, 1, dim, text + "final_layer_norm.weight", 0, 0.00001)
  if large then z = op.linear(g, z, 1, base + "text_projection", dim, dim) end if
  op.move(g, pool, z, dim)
  g.top = start
end function

function _t5(g, ids, dst)
  base = "text_encoders.t5xxl.transformer."
  start = g.top
  n = len(ids)
  x = op.embed(g, base + "shared.weight", ids, 4096)
  block = base + "encoder.block."
  rel = op.weight(g, block + "0.layer.0.SelfAttention.relative_attention_bias.weight", 2048)
  bias = g.alloc(n * n * 64)
  op.eachOp(g, "relativeBias", [n * n * 64, bias, rel, n])
  mark = g.top
  for i = 0 to 23
    layer = block + str(i) + ".layer."
    z = op.norm(g, x, n, 4096, layer + "0.layer_norm.weight")
    attn = layer + "0.SelfAttention."
    q = op.linear(g, z, n, attn + "q", 4096, 4096)
    k = op.linear(g, z, n, attn + "k", 4096, 4096)
    v = op.linear(g, z, n, attn + "v", 4096, 4096)
    h = op.attention(g, q, k, v, n, 64, 64, 64, 0, bias)
    op.point(g, op.ADD, x, n * 4096, op.linear(g, h, n, attn + "o", 4096, 4096))
    z = op.norm(g, x, n, 4096, layer + "1.layer_norm.weight")
    mlp = layer + "1.DenseReluDense."
    gate = op.linear(g, z, n, mlp + "wi_0", 4096, 10240)
    up = op.linear(g, z, n, mlp + "wi_1", 4096, 10240)
    op.point(g, op.GELU_TANH, gate, n * 10240)
    op.point(g, op.MUL, gate, n * 10240, up)
    op.point(g, op.ADD, x, n * 4096, op.linear(g, gate, n, mlp + "wo", 10240, 4096))
    g.top = mark
  end for
  op.move(g, dst, op.norm(g, x, n, 4096, base + "encoder.final_layer_norm.weight"), n * 4096)
  g.top = start
end function

function encode(g, merges, tokenizer, prompt)
  clip = [49406, 49407]
  t5 = [1]
  if prompt != "" then
    clip = clipIds(merges, prompt)
    t5 = t5Ids(tokenizer, prompt)
  end if
  while len(t5) < 77
    t5 = t5 + [0]
  end while
  n = 77 + len(t5)
  context = g.alloc(n * 4096)
  op.point(g, op.ZERO, context, n * 4096)
  pool = g.alloc(2048)
  _clip(g, clip, context, pool, false)
  _clip(g, clip, context + 768, pool + 768, true)
  _t5(g, t5, context + 77 * 4096)
  return [context, pool, n]
end function
