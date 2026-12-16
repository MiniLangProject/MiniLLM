// SPDX-License-Identifier: Apache-2.0
package std.llm_transcription

import std.llm as llm
import std.llm_backend as backends
import std.llm_chat as chat
import std.fs as fs
import std.string as strings

const ASR_ERROR = 1797
const PROMPT = "<|im_start|>user\n<__media__>\nTranscribe this audio.<|im_end|>\n<|im_start|>assistant\n"

function transcribe(modelPath, projectorPath, audio, backend = "auto", stopSignal = void)
  if typeof(audio) == "string" and not fs.isFile(audio) then return error(ASR_ERROR, "Audiodatei nicht gefunden.") end if
  recognizer = Recognizer.open(modelPath, projectorPath, backend)
  result = try(recognizer.recognize(audio, stopSignal))
  recognizer.close()
  return result
end function

struct Recognizer
  model
  session
  modelPath
  projectorPath

  static function open(modelPath, projectorPath, backend = "auto")
    if backends.availableGpu() == "" or backend == "cpu" then return error(ASR_ERROR, "Transkription benötigt einen GPU-Build.") end if
    if not fs.isFile(modelPath) or not fs.isFile(projectorPath) then return error(ASR_ERROR, "ASR-Modell oder Audioprojektor nicht gefunden.") end if
    model = llm.Model.open(modelPath, true, -1, backend)
    session = try(_openSession(model, projectorPath))
    if typeof(session) == "error" then
      model.close()
      return session
    end if
    return Recognizer(model, session, modelPath, projectorPath)
  end function

  function recognize(audio, stopSignal)
    if _stopped(stopSignal) then return "" end if
    result = try(_decode(this.session, audio, stopSignal))
    this.session.clearMedia()
    return result
  end function

  function close()
    this.session.close()
    this.model.close()
  end function
end struct

function _openSession(model, projectorPath)
  template = model.chatTemplate()
  if not strings.contains(template, "<asr_text>") then return error(ASR_ERROR, "Qwen3-ASR-Modell erwartet.") end if
  attached = model.attachProjector(projectorPath)
  if not model.supportsAudio() then return error(ASR_ERROR, "Qwen3-ASR-Audioprojektor erwartet.") end if
  return model.newSession(2048)
end function

function _decode(session, audio, stopSignal)
  if typeof(audio) == "string" then session.addMedia(audio)
  else session.addAudioSamples(audio) end if
  session.begin(PROMPT, 512)
  while not _stopped(stopSignal)
    piece = session.nextPiece()
    if piece is void then return chat._visible(session.resultText(), "qwen3asr") end if
  end while
  session.cancel()
  return ""
end function

function _stopped(signal)
  return signal is not void and signal.tryWait()
end function
