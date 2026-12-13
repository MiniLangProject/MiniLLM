// SPDX-License-Identifier: Apache-2.0
import std.llm_gguf as gguf
import std.llm_tensor as tensor
import std.llm_tokenizer as tokenizer

function main(args)
  if len(args) != 1 then return 2 end if
  model = try(gguf.open(args[0]))
  if typeof(model) == "error" then
    print model.message
    return 1
  end if
  architecture = model.scalar("general.architecture", void)
  print "architecture=" + architecture
  print "tensor data offset=" + str(model.dataOffset)
  vocab = tokenizer.load(model)
  prompt = "Grüße, 東京! 2026"
  tokenIds = vocab.tokenize(prompt, false)
  pieces = bytes(0)
  for i = 0 to len(tokenIds) - 1
    piece = vocab.piece(tokenIds[i])
    pieces = pieces + piece
  end for
  if decode(pieces) != prompt then
    print "invalid tokenizer round trip"
    return 1
  end if
  print "tokenizer round trip [OK]"
  if architecture == "qwen35" then
    tokens = model.values("tokenizer.ggml.tokens")
    if len(tokens) < 100000 then return 1 end if
    layerNorm = model.tensor("output_norm.weight")
    values = model.readTensor(layerNorm)
    if layerNorm.kind != gguf.TYPE_F32 or len(values) != layerNorm.dimensions[0] * 4 then return 1 end if
  end if
  width = model.scalar(architecture + ".embedding_length", 0)
  weights = tensor.vector(model, "output_norm.weight", width)
  if len(weights) != width then return 1 end if
  model.close()
  print "GGUF [OK]"
  return 0
end function
