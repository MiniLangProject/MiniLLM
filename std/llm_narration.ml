// SPDX-License-Identifier: Apache-2.0
// Turn a visible assistant reply into short, independent Drama 3 requests.
package std.llm_narration

import std.bytes as raw
import std.concurrent.channel as channels
import std.ds.list as lists
import std.llm_generation as generation
import std.string as strings

function _omit(text, opening, closing)
  pos = 0
  result = ""
  while true
    start = strings.indexOf(text, opening, pos)
    if start < 0 then return result + strings.substr(text, pos, len(text) - pos) end if
    result = result + strings.substr(text, pos, start - pos)
    endAt = strings.indexOf(text, closing, start + len(opening))
    if endAt < 0 then return result end if
    pos = endAt + len(closing)
  end while
end function

function passages(text)
  // Remote models can return inline thinking or tool tags in their text.
  text = _omit(text, "<think>", "</think>")
  text = _omit(text, "<tool_call>", "</tool_call>")
  text = _omit(_omit(text, "```", "```"), "~~~", "~~~")
  text = _omit(text, "](", ")")
  for each marker in ["**", "__", "`", "#", "[", "]", "*", "|"]
    text = strings.replaceAll(text, marker, "")
  end for
  lines = lists.List.new()
  for each line in strings.split(text, "\n")
    line = strings.trim(line)
    if strings.startsWith(line, "- ") or strings.startsWith(line, "> ") then line = strings.substr(line, 2, len(line) - 2) end if
    if line == "" or line == "---" then continue end if
    lines.add(line)
  end for
  // Joining short lines keeps list items and headings in a single request.
  result = lists.List.new()
  data = bytes(strings.join(lines.toArray(), " "))
  pos = 0
  // Prefer a whole sentence, then a word boundary. Never split UTF-8.
  while len(data) - pos > 240
    stop = pos + 240
    while stop > pos and (data[stop] & 192) == 128
      stop -= 1
    end while
    space = 0
    j = stop
    while j > pos
      if data[j] == 32 or data[j] == 9 then
        if space == 0 then space = j end if
        if data[j - 1] == 46 or data[j - 1] == 33 or data[j - 1] == 63 then
          space = j
          break
        end if
      end if
      j -= 1
    end while
    if space > 0 then stop = space end if
    piece = strings.trim(raw.decodeUtf8(slice(data, pos, stop - pos)))
    if piece != "" then result.add(piece) end if
    pos = stop
    while pos < len(data) and (data[pos] == 32 or data[pos] == 9)
      pos += 1
    end while
  end while
  if pos < len(data) then result.add(raw.decodeUtf8(slice(data, pos, len(data) - pos))) end if
  return result.toArray()
end function

function speak(session, chunks, voice, sink, stopSignal, reserved = -1)
  if len(chunks) == 0 then return error(1802, "Kein vorlesbarer Text in dieser Antwort.") end if
  for each part in chunks
    if stopSignal is not void and stopSignal.tryWait() then return error(1802, "Generation cancelled") end if
    job = generation.Request.create("drama3", part, "")
    job.voice = voice
    job.reservedBytes = reserved
    job.runWithOutput(session, sink, stopSignal)
  end for
  return true
end function

// Scan the unspoken suffix only. A complete sentence can be submitted
// on the punctuation token itself. Keep ambiguous numeric periods and
// common abbreviations until there is enough context.
function _abbreviation(text, start, dot)
  token = strings.toLowerAscii(strings.substr(text, start, dot - start))
  if len(token) == 1 and strings.contains("abcdefghijklmnopqrstuvwxyz1234567890", token) then return true end if
  for each short in ["dr", "prof", "dipl", "hr", "fr", "bzw", "ca", "vgl", "nr", "str", "inkl", "ggf", "usw", "z.b", "d.h", "u.a", "sog", "mr", "mrs", "ms", "e.g", "i.e", "www"]
    if token == short then return true end if
  end for
  return false
end function

function _space(c)
  return c == 32 or c == 9 or c == 10 or c == 13
end function

function _boundary(text)
  data = bytes(text)
  size = len(data)
  i = 0
  word = 0
  while i < size
    c = data[i]
    if _space(c) then word = i + 1 end if
    // Do not hand a partial hidden block to the next sentence. Its
    // closing marker may arrive in a completely different token.
    if c == 60 or c == 96 or c == 126 or c == 93 then
      matched = false
      for each pair in [["<think>", "</think>"], ["<tool_call>", "</tool_call>"], ["```", "```"], ["~~~", "~~~"], ["`", "`"], ["](", ")"]]
        if i + len(pair[0]) > size or strings.substr(text, i, len(pair[0])) != pair[0] then continue end if
        stop = strings.indexOf(text, pair[1], i + len(pair[0]))
        if stop < 0 then return 0 end if
        i = stop + len(pair[1])
        word = i
        matched = true
        break
      end for
      if matched then continue end if
    end if
    if c == 46 or c == 33 or c == 63 or (c == 226 and i + 2 < size and data[i+1] == 128 and data[i+2] == 166) then
      j = i + 1
      if c == 226 then j = i + 3 end if
      while j < size
        b = data[j]
        if b == 46 or b == 33 or b == 63 or b == 34 or b == 39 or b == 41 or b == 42 or b == 95 or b == 93 then j += 1
        else if b == 226 and j + 2 < size and data[j+1] == 128 and (data[j+2] == 156 or data[j+2] == 157 or data[j+2] == 153) then j += 3
        else break end if
      end while
      if j == size or _space(data[j]) then
        if c != 46 or j != i+1 then return j end if
        number = i > 0 and data[i-1] >= 48 and data[i-1] <= 57
        if not (number and j == size) and not _abbreviation(text, word, i) then return j end if
      end if
      i = j
    else i += 1 end if
  end while
  return 0
end function

struct Sentences
  tail

  static function create()
    return Sentences("")
  end function

  function push(piece)
    this.tail = this.tail + piece
    terminal = strings.endsWith(piece, ".") or strings.endsWith(piece, "?") or strings.endsWith(piece, "!") or strings.endsWith(piece, "…")
    if not terminal and not strings.contains(piece, " ") and not strings.contains(piece, "\n") and not strings.contains(piece, "\r") and not strings.contains(piece, "\t") then return [] end if
    result = lists.List.new()
    while true
      stop = _boundary(this.tail)
      if stop <= 0 then break end if
      part = strings.substr(this.tail, 0, stop)
      this.tail = strings.substr(this.tail, stop, len(this.tail) - stop)
      for each chunk in passages(part)
        if chunk != "." and chunk != "!" and chunk != "?" and chunk != "…" then result.add(chunk) end if
      end for
    end while
    return result.toArray()
  end function

  function finish()
    remaining = passages(this.tail)
    this.tail = ""
    return remaining
  end function
end struct

// The audio thread owns the OpenCL session and the player until join.
// Only immutable strings cross the queue. The chat can keep decoding even
// when the synthesizer is still loading or several sentences behind.
function _consume(reader)
  if reader.signal.tryWait() then return false end if
  generation.primeVoice(reader.session, reader.voice, reader.reserved, reader.signal)
  while not reader.signal.tryWait()
    // A remote model may pause between tokens. Stop still has to reset
    // the audio device even if the producer has not yet returned.
    item = reader.queue.receiveFor(40)
    if not item.received then continue end if
    if item.value == "" or reader.signal.tryWait() then break end if
    speak(reader.session, passages(item.value), reader.voice, reader.sink, reader.signal, reader.reserved)
  end while
  return true
end function

function _audioThread(reader)
  result = try(_consume(reader))
  reader.player.close(typeof(result) == "error" or reader.signal.tryWait(), reader.signal)
  if typeof(result) != "error" and reader.player.failure != "" then return error(1802, reader.player.failure) end if
  return result
end function

struct LiveReader
  session
  voice
  reserved
  signal
  player
  sink
  queue
  worker
  sentences
  pending
  submitted

  static function start(conversation, session, voice, signal, player, sink)
    reserved = 0
    if conversation.profile != "remote" then
      compute = conversation.model.handle.compute
      if compute is not void then reserved = compute.residentBytes end if
    end if
    player.required = true
    queue = channels.Channel.new(32)
    worker = Thread(_audioThread, "MiniLLM-narration")
    reader = LiveReader(session, voice, reserved, signal, player, sink, queue, worker, Sentences.create(), "", 0)
    if not worker.Start(reader) then
      queue.close()
      queue.Dispose()
      return error(1802, "Sprachausgabe konnte nicht starten.")
    end if
    return reader
  end function

  function _send(parts)
    for each part in parts
      if this.pending != "" then this.pending = this.pending + " " end if
      this.pending = this.pending + part
      if this.queue.trySend(this.pending) then
        this.pending = ""
        this.submitted = this.submitted + 1
      end if
    end for
  end function

  function push(piece)
    this._send(this.sentences.push(piece))
  end function

  function finish(success)
    if not success then this.signal.set() end if
    if not this.signal.tryWait() then
      this._send(this.sentences.finish())
      // An empty string marks the end. Use timed sends so that failure
      // or cancellation while a full queue is draining cannot deadlock.
      for each item in [this.pending, ""]
        while this.worker.IsAlive() and not this.signal.tryWait()
          if this.queue.sendFor(item, 25) then break end if
        end while
        if item == "" then break end if
      end for
    end if
    this.queue.close()
    this.worker.Join()
    result = try(this.worker.Result())
    this.worker.Close()
    // Cancellation or a failed device may have left unconsumed text.
    while this.queue.tryReceive().received
    end while
    this.queue.Dispose()
    return result
  end function
end struct
