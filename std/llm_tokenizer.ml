// SPDX-License-Identifier: Apache-2.0
package std.llm_tokenizer

import std.ds.hashmap as map
import std.ds.list as lists
import std.llm_unicode as unicode
import std.string as strings
import std.time as clock

const TOKENIZER_ERROR = 1792
const MAX_PIECE_BYTES = 4096
const UPPER = 6
const LOWER = 7

// GPT-2 BPE represents each byte by a reversible Unicode character. Printable
// byte values retain their Latin-1 code point. The others are mapped from U+0100.
function _alphabet()
  alphabet = array(256)
  next = 256
  for i = 0 to 255
    code = i
    if not ((i >= 33 and i <= 126) or (i >= 161 and i <= 172) or i >= 174) then
      code = next
      next = next + 1
    end if
    encoded = bytes(1, code)
    if code >= 128 then
      encoded = bytes(2)
      encoded[0] = 192 | (code >> 6)
      encoded[1] = 128 | (code & 63)
    end if
    alphabet[i] = decode(encoded)
  end for
  return alphabet
end function

function _codePoint(data, at)
  first = data[at]
  if first < 128 then return [first, 1] end if
  if first < 224 then return [((first & 31) << 6) | (data[at + 1] & 63), 2] end if
  if first < 240 then return [((first & 15) << 12) | ((data[at + 1] & 63) << 6) | (data[at + 2] & 63), 3] end if
  return [((first & 7) << 18) | ((data[at + 1] & 63) << 12) | ((data[at + 2] & 63) << 6) | (data[at + 3] & 63), 4]
end function

function _classes(data, starts, ends, kinds, includeMarks, harmony)
  count = 0
  at = 0
  while at < len(data)
    unit = _codePoint(data, at)
    starts[count] = at
    at = at + unit[1]
    ends[count] = at
    kind = unicode.category(unit[0])
    if kind == unicode.MARK then
      kind = unicode.OTHER
      if includeMarks then kind = unicode.LETTER end if
    end if
    if harmony and kind == unicode.LETTER then
      casing = unicode.letterCase(unit[0])
      if casing != 0 then kind = casing end if
    end if
    kinds[count] = kind
    count = count + 1
  end while
  return count
end function

// o200k and Tekken split cased runs before uppercase words.
function _casedEnd(data, starts, kinds, begin, count, numberLimit, contractions)
  first = begin
  kind = kinds[first]
  if kind != unicode.LETTER and kind != UPPER and kind != LOWER and kind != unicode.NEWLINE and kind != unicode.NUMBER then first += 1 end if
  lastMixed = -1
  next = first
  while next < count and (kinds[next] == UPPER or kinds[next] == unicode.LETTER)
    if kinds[next] == unicode.LETTER then lastMixed = next end if
    next += 1
  end while
  tail = next
  while tail < count and (kinds[tail] == LOWER or kinds[tail] == unicode.LETTER)
    tail += 1
  end while
  if tail > next then next = tail
  else if lastMixed >= first then next = lastMixed + 1 end if
  if next > first then
    if contractions and next < count then next += _contraction(data, starts[next]) end if
    return next
  end if
  if kind == unicode.OTHER or (data[starts[begin]] == 32 and begin + 1 < count and kinds[begin + 1] == unicode.OTHER) then
    next = begin + 1
    while next < count and kinds[next] == unicode.OTHER
      next += 1
    end while
    while next < count and (kinds[next] == unicode.NEWLINE or data[starts[next]] == 47)
      next += 1
    end while
    return next
  end if
  return _endOfPiece(data, starts, kinds, begin, count, numberLimit)
end function

function _contraction(data, at)
  if data[at] != 39 or at + 1 >= len(data) then return 0 end if
  first = data[at + 1] | 32
  if first == 100 or first == 109 or first == 115 or first == 116 then return 2 end if
  if at + 2 >= len(data) then return 0 end if
  second = data[at + 2] | 32
  if ((first == 114 or first == 118) and second == 101) or (first == 108 and second == 108) then return 3 end if
  return 0
end function

// Equivalent to the ordered Llama 3 / Qwen 3.5 pre-tokenization rules.
function _endOfPiece(data, starts, kinds, begin, count, numberLimit)
  contraction = _contraction(data, starts[begin])
  if contraction != 0 then return begin + contraction end if
  kind = kinds[begin]
  next = begin + 1
  if kind == unicode.LETTER or (kind != unicode.NUMBER and kind != unicode.NEWLINE and next < count and kinds[next] == unicode.LETTER) then
    while next < count and kinds[next] == unicode.LETTER
      next = next + 1
    end while
    return next
  end if
  if kind == unicode.NUMBER then
    while next < count and next - begin < numberLimit and kinds[next] == unicode.NUMBER
      next = next + 1
    end while
    return next
  end if
  if kind == unicode.OTHER or (data[starts[begin]] == 32 and next < count and kinds[next] == unicode.OTHER) then
    while next < count and kinds[next] == unicode.OTHER
      next = next + 1
    end while
    while next < count and kinds[next] == unicode.NEWLINE
      next = next + 1
    end while
    return next
  end if
  next = begin
  newline = -1
  while next < count and (kinds[next] == unicode.SPACE or kinds[next] == unicode.NEWLINE)
    if kinds[next] == unicode.NEWLINE then newline = next end if
    next = next + 1
  end while
  if newline >= begin then return newline + 1 end if
  if next < count and next > begin + 1 then return next - 1 end if
  return next
end function

function _tokenizationInterrupted(deadline)
  if deadline is void then return false end if
  return threadStopRequested() or (deadline != 0 and clock.ticks() >= deadline)
end function

struct Tokenizer
  tokens
  ids
  merges
  alphabet
  decodedBytes
  special
  ending
  bos
  addBos
  qwen
  combiningMarks
  harmony
  tekken

  function isEnding(id)
    return this.ending.has(id)
  end function

  function piece(id)
    if typeof(id) != "int" or id < 0 or id >= len(this.tokens) then
      return error(TOKENIZER_ERROR, "invalid token id")
    end if
    data = this.tokens[id]
    encoded = bytes(data)
    at = 0
    result = bytes(len(encoded))
    count = 0
    while at < len(encoded)
      unit = _codePoint(encoded, at)
      byte = this.decodedBytes.get(unit[0])
      if byte is void then return bytes(data) end if
      result[count] = byte
      count = count + 1
      at = at + unit[1]
    end while
    return slice(result, 0, count)
  end function

  function encodeSegment(data, offset, length, output, suffix)
    return this._encodeSegment(data, offset, length, output, suffix, void)
  end function

  function _encodeSegment(data, offset, length, output, suffix, deadline)
    if length > MAX_PIECE_BYTES then return error(TOKENIZER_ERROR, "BPE segment exceeds 4096 bytes") end if
    symbols = array(length)
    for i = 0 to length - 1
      symbols[i] = this.alphabet[data[offset + i]]
    end for
    if suffix != "" then symbols[length - 1] = symbols[length - 1] + suffix end if
    count = length
    while count > 1
      if _tokenizationInterrupted(deadline) then return false end if
      best = -1
      bestRank = 2147483647
      for i = 0 to count - 2
        rank = this.merges.get(symbols[i] + " " + symbols[i + 1])
        if rank is not void and rank < bestRank then
          best = i
          bestRank = rank
        end if
      end for
      if best < 0 then break end if
      symbols[best] = symbols[best] + symbols[best + 1]
      j = best + 1
      while j + 1 < count
        symbols[j] = symbols[j + 1]
        j = j + 1
      end while
      count = count - 1
    end while
    for i = 0 to count - 1
      id = this.ids.get(symbols[i])
      if id is void then return error(TOKENIZER_ERROR, "missing BPE vocabulary entry") end if
      output.add(id)
    end for
    return true
  end function

  function _text(text, output, deadline)
    if _tokenizationInterrupted(deadline) then return false end if
    if text == "" then return true end if
    data = bytes(text)
    starts = array(len(data))
    ends = array(len(data))
    kinds = array(len(data))
    count = _classes(data, starts, ends, kinds, this.combiningMarks, this.harmony or this.tekken)
    numberLimit = 3
    if this.qwen then numberLimit = 1 end if
    at = 0
    while at < count
      if _tokenizationInterrupted(deadline) then return false end if
      next = 0
      if this.harmony then next = _casedEnd(data, starts, kinds, at, count, 3, true)
      else if this.tekken then next = _casedEnd(data, starts, kinds, at, count, 1, false)
      else next = _endOfPiece(data, starts, kinds, at, count, numberLimit) end if
      if next <= at or next > count then return error(TOKENIZER_ERROR, "invalid UTF-8 token boundary") end if
      if not this._encodeSegment(data, starts[at], ends[next - 1] - starts[at], output, "", deadline) then return false end if
      at = next
    end while
    return true
  end function

  function tokenize(text, addSpecial)
    return this.tokenizeForPrompt(text, addSpecial, void)
  end function

  function tokenizeForPrompt(text, addSpecial, deadline)
    if typeof(text) != "string" then return error(TOKENIZER_ERROR, "prompt must be a string") end if
    if _tokenizationInterrupted(deadline) then return end if
    result = lists.List.new()
    if addSpecial and this.addBos and this.bos >= 0 then result.add(this.bos) end if
    if not addSpecial then
      if not this._text(text, result, deadline) then return end if
      return result.toArray()
    end if
    at = 0
    start = 0
    while at < len(text)
      if at % 256 == 0 and _tokenizationInterrupted(deadline) then return end if
      if text[at] == "<" or (this.tekken and text[at] == "[") then
        best = ""
        for each token in this.special
          if len(token) > len(best) and at + len(token) <= len(text) and strings.substr(text, at, len(token)) == token then best = token end if
        end for
        if best != "" then
          if at > start and not this._text(strings.substr(text, start, at - start), result, deadline) then return end if
          if at != 0 or not this.addBos or this.ids.get(best) != this.bos then result.add(this.ids.get(best)) end if
          at = at + len(best)
          start = at
        else
          at = at + 1
        end if
      else
        at = at + 1
      end if
    end while
    if start < len(text) and not this._text(strings.substr(text, start, len(text) - start), result, deadline) then return end if
    return result.toArray()
  end function
end struct

function _supports(kind, pre)
  return kind == "gpt2" and (pre == "llama-bpe" or pre == "llama3" or pre == "llama4" or pre == "qwen35" or pre == "qwen2" or pre == "gpt-4o" or pre == "tekken" or pre == "lfm2")
end function

function supports(model)
  return _supports(model.scalar("tokenizer.ggml.model", ""), model.scalar("tokenizer.ggml.pre", ""))
end function

function load(model)
  kind = model.scalar("tokenizer.ggml.model", "")
  pre = model.scalar("tokenizer.ggml.pre", "")
  if not _supports(kind, pre) then
    return error(TOKENIZER_ERROR, "unsupported tokenizer: " + kind + "/" + pre)
  end if
  tokens = model.values("tokenizer.ggml.tokens")
  types = model.values("tokenizer.ggml.token_type")
  rules = model.values("tokenizer.ggml.merges")
  if len(tokens) == 0 or len(types) != len(tokens) then return error(TOKENIZER_ERROR, "invalid GGUF vocabulary") end if
  ids = map.HashMap.new()
  ranks = map.HashMap.new()
  special = lists.List.new()
  tekken = pre == "tekken"
  for i = 0 to len(tokens) - 1
    token = tokens[i]
    ids.set(token, i)
    if (types[i] == 3 or types[i] == 4) and (strings.startsWith(token, "<") or (tekken and strings.startsWith(token, "["))) then
      special.add(token)
    end if
  end for
  rank = 0
  for each rule in rules
    if not ranks.has(rule) then ranks.set(rule, rank) end if
    rank = rank + 1
  end for
  alphabet = _alphabet()
  decoded = map.HashMap.new()
  for i = 0 to 255
    value = _codePoint(bytes(alphabet[i]), 0)
    decoded.set(value[0], i)
  end for
  ending = map.HashMap.new()
  keys = ["eos_token_id", "eot_token_id", "eom_token_id"]
  for i = 0 to len(keys) - 1
    id = model.scalar("tokenizer.ggml." + keys[i], -1)
    if id >= 0 and id < len(tokens) then ending.set(id, true) end if
  end for
  specials = ["<|end_of_text|>", "<|eot_id|>", "<|eom_id|>", "<|endoftext|>", "<|im_end|>"]
  if pre == "llama4" then specials = specials + ["<|eot|>"] end if
  harmony = pre == "gpt-4o"
  if harmony then specials = specials + ["<|return|>", "<|call|>"] end if
  for i = 0 to len(specials) - 1
    id = ids.get(specials[i])
    if id is not void then ending.set(id, true) end if
  end for
  bos = model.scalar("tokenizer.ggml.bos_token_id", -1)
  qwen = pre == "qwen35" or pre == "qwen2"
  addBos = model.scalar("tokenizer.ggml.add_bos_token", not qwen and not harmony)
  return Tokenizer(tokens, ids, ranks, alphabet, decoded, special.toArray(), ending, bos, addBos, qwen, pre == "qwen35" or harmony or tekken, harmony, tekken)
end function
