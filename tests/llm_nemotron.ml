// Opt-in Windows integration test with the installed multilingual Nemotron model.
import std.llm_audio_windows as audio
import std.llm_capture_windows as capture
import std.llm_nemotron as nemotron
import std.bytes as raw
import std.math as math
import std.string as strings

function main(args)
  if len(args) != 4 then return error(1797, "expected Nemotron folder, German WAV, English WAV and expected German phrase") end if
  _testCapture()
  recognizer = nemotron.Recognizer.open(args[0])
  for i = 1 to 2
    stream = recognizer.stream()
    samples = audio.load(args[i])
    size = 3200
    if i == 2 then size = 1973 end if
    offset = 0
    partial = ""
    while offset < len(samples)
      count = math.min(size, len(samples) - offset)
      chunk = array(count)
      for j = 0 to count - 1
        chunk[j] = samples[offset + j]
      end for
      text = stream.accept(chunk)
      offset += count
      if text != "" and offset < len(samples) and partial == "" then
        partial = text
        print "partial at " + str(offset div 16) + " ms of audio=" + partial
      end if
    end while
    text = stream.finish()
    if stream.finish() != text then return error(1797, "Nemotron finish changed an already completed transcript") end if
    stream.close()
    expected = args[3]
    if i == 2 then expected = "the quick brown fox" end if
    if partial == "" or not strings.contains(strings.toLowerAscii(text), strings.toLowerAscii(expected)) then
      recognizer.close()
      return error(1797, "unexpected Nemotron partial or final transcript: " + text)
    end if
    print "final=" + text
  end for
  recognizer.close()
  print "NEMOTRON STREAMING [OK]"
end function

function _testCapture()
  headers = bytes(3 * capture.HEADER_SIZE)
  recorder = capture.Recorder(0, headers, fromHex("0102030405060708090a0b0c"), 3, 4, 3, 0)
  raw.writeU32LE(headers, 12, 4)
  raw.writeU32LE(headers, 24, 1)
  if hex(recorder.read()) != "01020304" or len(recorder.read()) != 0 then return error(1797, "capture consumed an unfinished block") end if
  raw.writeU32LE(headers, capture.HEADER_SIZE + 12, 4)
  raw.writeU32LE(headers, capture.HEADER_SIZE + 24, 1)
  raw.writeU32LE(headers, 2 * capture.HEADER_SIZE + 12, 2)
  raw.writeU32LE(headers, 2 * capture.HEADER_SIZE + 24, 1)
  if not recorder.full() or hex(recorder.read()) != "05060708090a" or len(recorder.read()) != 0 then
    return error(1797, "capture dropped or duplicated its partial final block")
  end if
  return true
end function
