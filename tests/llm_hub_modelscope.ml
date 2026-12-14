// SPDX-License-Identifier: Apache-2.0
import std.llm_hub as hub

function main(args)
  repo = "unsloth/SmolLM2-135M-Instruct-GGUF"
  filename = "SmolLM2-135M-Instruct-Q2_K.gguf"
  models = hub.searchModels(repo, "lastModified", 10, hub.MODEL_SCOPE)
  selected = void
  for each model in models
    if model.repo == repo then selected = model break end if
  end for
  if selected is void or selected.source != hub.MODEL_SCOPE then return error(1, "ModelScope search did not return the expected public model") end if

  files = hub.catalogFiles(repo, selected.revision, selected.source)
  variant = void
  for each file in files
    if file.name == filename then variant = file break end if
  end for
  if variant is void or variant.projector or variant.size <= 0 or variant.revision == selected.revision then return error(1, "ModelScope file list did not return a pinned GGUF variant") end if
  if hub.modelPath(repo, filename, selected.source) == hub.modelPath(repo, filename) then return error(1, "model sources share a download path") end if

  preview = hub.inspect(repo, filename, variant.revision, "", 4096, selected.source)
  if preview.report.fileBytes != variant.size then return error(1, "ModelScope GGUF preview size differs from the catalog") end if
  print "MODELSCOPE CATALOG [OK]"
  return 0
end function
