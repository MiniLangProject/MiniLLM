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
  if backends.availableGpu() == "" or backend == "cpu" then return error(ASR_ERROR, "Transkription benötigt einen GPU-Build.") end if
  if not fs.isFile(modelPath) or not fs.isFile(projectorPath) then return error(ASR_ERROR, "ASR-Modell oder Audioprojektor nicht gefunden.") end if
  if typeof(audio) == "string" and not fs.isFile(audio) then return error(ASR_ERROR, "Audiodatei nicht gefunden.") end if
  model = llm.Model.open(modelPath, true, -1, backend)
  result = try(_withModel(model, projectorPath, audio, stopSignal))
  model.close()
  return result
end function

function _withModel(model, projectorPath, audio, stopSignal)
  template = model.chatTemplate()
  if not strings.contains(template, "<asr_text>") then return error(ASR_ERROR, "Qwen3-ASR-Modell erwartet.") end if
  attached = model.attachProjector(projectorPath)
  if not model.supportsAudio() then return error(ASR_ERROR, "Qwen3-ASR-Audioprojektor erwartet.") end if
  if _stopped(stopSignal) then return "" end if
  session = model.newSession(2048)
  result = try(_decode(session, audio, stopSignal))
  session.close()
  return result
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
