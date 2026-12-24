// Offline coverage of revision-specific cache paths and legacy model discovery.
import std.llm_hub as hub
import std.fs as fs
import std.io.file as files
import std.path as paths

function main(args)
  models = hub.ensureDirectories()
  repo = "audit/example"
  filename = "example.gguf"
  first = hub.modelPath(repo, filename, hub.HUGGING_FACE, "release-A")
  second = hub.modelPath(repo, filename, hub.HUGGING_FACE, "release-a")
  if first == second then return error(1786, "different revisions share a cache path") end if
  legacy = paths.join(models, "audit--example")
  files.createDirectory(legacy)
  fs.writeAllText(paths.join(legacy, filename), "legacy fixture")
  variants = [first, second]
  for i = 0 to len(variants) - 1
    files.createDirectory(paths.directoryName(variants[i]))
    fs.writeAllText(variants[i], "revision fixture " + str(i))
  end for
  if hub.download(repo, filename, "release-A", void) != first or hub.download(repo, filename, "release-a", void) != second then return error(1786, "download did not select the requested revision") end if
  projector = paths.join(paths.directoryName(second), "mmproj-test.gguf")
  fs.writeAllText(projector, "projector fixture")
  hub.linkProjector(first, projector)
  if hub.installedProjector(first) != projector then return error(1786, "projector from another revision was not found") end if
  if len(hub.installed()) != 3 then return error(1786, "model discovery omitted a cached or legacy model") end if
  print "Hub cache ok"
  return 0
end function
