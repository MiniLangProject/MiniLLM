// SPDX-License-Identifier: Apache-2.0
package std.llm_model_plugins

import std.llm_model_plugin as contract
import std.llm_model_plugin_services as services
import std.llm_json as json
import std.reflect.discovery as discovery
import std.reflect.shared as shared
import std.threading as threads
import std.process as process
import std.path as paths
import std.fs as fs
import std.sort as sorting
import std.string as strings
import std.ds.hashmap as maps
import minillm_plugin_abi as abi

struct Registry
  byId
  loaders
  presets
  generators
  failures
end struct

cached = void
lock = threads.Lock.new()

function _bad(message)
  return error(1808, message)
end function

function _segment(value)
  if typeof(value) != "string" or value == "" or len(value) > 160 or value == "." or value == ".." then return false end if
  allowed = "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_."
  for i = 0 to len(value) - 1
    if not strings.contains(allowed, value[i]) then return false end if
  end for
  return not strings.endsWith(value, ".")
end function

function _gguf(filename)
  return _segment(filename) and strings.endsWith(strings.toLowerAscii(filename), ".gguf")
end function

function _validPreset(preset)
  if preset is not contract.Preset or typeof(preset.title) != "string" or preset.title == "" or typeof(preset.repo) != "string" then return false end if
  parts = strings.split(preset.repo, "/")
  return len(parts) == 2 and _segment(parts[0]) and _segment(parts[1]) and _gguf(preset.filename) and
    _segment(preset.revision) and (preset.projector == "" or _gguf(preset.projector)) and typeof(preset.order) == "int" and
    typeof(preset.textTests) == "string" and typeof(preset.projectorTests) == "string"
end function

function _identity(path)
  module = discovery.inspectLibrary(path)
  for each declaration in module.attributedFunctions
    if declaration.name != module.sharedFactory then continue end if
    for each attribute in declaration.attributes
      if attribute.name != "MiniLLM.ModelPlugin" then continue end if
      arguments = attribute.arguments
      if len(arguments) != 2 or arguments[0] != abi.version() or not _segment(arguments[1]) then
        return _bad("Unsupported model plugin API or invalid plugin ID.")
      end if
      return arguments[1]
    end for
  end for
  return _bad("Missing MiniLLM.ModelPlugin metadata on createPlugin.")
end function

function _read(path, registry)
  id = _identity(path)
  if registry.byId.has(id) then return _bad("Duplicate model plugin: " + id) end if
  library = shared.loadLibrary(path)
  describe = library.create()
  if typeof(describe) != "function" then return _bad("Model plugin factory must return a descriptor function.") end if
  item = describe(services.lookup)
  if item is not contract.Plugin or item.api != contract.API_VERSION or item.id != id then return _bad("Invalid model plugin descriptor.") end if
  for each preset in item.presets
    if not _validPreset(preset) then return _bad("Invalid model download in plugin " + id) end if
  end for
  for each loader in item.loaders
    if loader is not contract.Loader or not _segment(loader.architecture) or typeof(loader.readDecoder) != "function" then
      return _bad("Invalid decoder in plugin " + id)
    end if
    for each existing in registry.loaders
      if existing.architecture == loader.architecture and existing.recognize is void and loader.recognize is void then
        return _bad("Duplicate default decoder for " + loader.architecture)
      end if
    end for
  end for
  for each generator in item.generators
    if generator is not contract.Generator or not _segment(generator.key) or (generator.extension != ".png" and generator.extension != ".wav") then
      return _bad("Invalid generator in plugin " + id)
    end if
    for each existing in registry.generators
      if existing.key == generator.key then return _bad("Duplicate generator: " + generator.key) end if
    end for
  end for
  registry.byId.set(id, item)
  registry.loaders = registry.loaders + item.loaders
  registry.presets = registry.presets + item.presets
  registry.generators = registry.generators + item.generators
  return true
end function

function _text(object, key)
  value = json.get(object, key)
  if value is not void and value.kind == "string" then return value.stringValue end if
  return ""
end function

function _readCatalog(path, registry)
  if fs.fileSize(path) > 262144 then return _bad("Model catalog exceeds 256 KiB.") end if
  document = json.parse(fs.readAllText(path))
  version = json.get(document, "version")
  id = _text(document, "plugin")
  models = json.get(document, "models")
  if version is void or version.kind != "number" or version.numberValue != 1 or not registry.byId.has(id) or
      models is void or models.kind != "array" then return _bad("Invalid model catalog or missing model plugin.") end if
  additions = []
  for each row in models.arrayItems
    preset = contract.Preset(_text(row, "title"), _text(row, "repo"), _text(row, "filename"), _text(row, "projector"),
      _text(row, "revision"), "", "", 1000)
    if not _validPreset(preset) then return _bad("Invalid model download in catalog.") end if
    additions = additions + [preset]
  end for
  registry.presets = registry.presets + additions
  return true
end function

function _directories()
  bundled = paths.join(paths.directoryName(process.executablePath()), "model-plugins")
  extra = process.environment("MINILLM_MODEL_PLUGIN_DIR")
  if typeof(extra) == "string" and paths.isAbsolute(extra) and extra != bundled then return [bundled, extra] end if
  return [bundled]
end function

function _filenameOrder(a, b)
  return bytesCompare(bytes(a), bytes(b)) < 0
end function

function _catalogOrder(a, b)
  return a.order < b.order
end function

function _load()
  registry = Registry(maps.HashMap.new(), [], [], [], [])
  catalogs = []
#if TARGET_OS == "windows"
  suffix = ".dll"
#else
  suffix = ".so"
#endif
  for each directory in _directories()
    if not fs.isDir(directory) then
      registry.failures = registry.failures + [directory + ": model plugin directory not found"]
      continue
    end if
    entries = try(fs.listDir(directory))
    if typeof(entries) == "error" then
      registry.failures = registry.failures + [directory + ": " + entries.message]
      continue
    end if
    for each name in sorting.sortBy(entries, _filenameOrder)
      path = paths.join(directory, name)
      if not fs.isFile(path) then continue end if
      if strings.endsWith(name, ".models.json") then catalogs = catalogs + [path] end if
      if not strings.startsWith(name, "minillm-model-") or not strings.endsWith(name, suffix) then continue end if
      result = try(_read(path, registry))
      if typeof(result) == "error" then registry.failures = registry.failures + [path + ": " + result.message] end if
    end for
  end for
  for each catalog in catalogs
    result = try(_readCatalog(catalog, registry))
    if typeof(result) == "error" then registry.failures = registry.failures + [catalog + ": " + result.message] end if
  end for
  registry.presets = sorting.sortBy(registry.presets, _catalogOrder)
  registry.generators = sorting.sortBy(registry.generators, _catalogOrder)
  return registry
end function

// Catalog preview and inference may first touch the registry on different
// threads. Loaded libraries and their callbacks remain valid until exit.
function installed()
  global cached, lock
  lock.acquire()
  defer lock.release()
  if cached is void then cached = _load() end if
  return cached
end function

function compatibilityPreset(path)
  filename = strings.toLowerAscii(paths.fileName(path))
  for each preset in installed().presets
    if preset.compatibility and strings.toLowerAscii(preset.filename) == filename then return preset end if
  end for
end function

function streamingSpeech(id)
  model = installed().byId.get(id)
  if model is not void then return model.speech end if
end function
