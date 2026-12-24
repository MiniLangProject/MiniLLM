// SPDX-License-Identifier: Apache-2.0
// Native module manifests and a bounded file-based process protocol.
package std.llm_modules

import std.llm_hub as hub
import std.llm_json as json
import std.string as strings
import std.path as paths
import std.fs as fs
import std.io.file as files
import std.uuid as uuid
import std.bytes as rawbytes

extern function _moduleCreateProcess(application as wstr, commandLine as wstr, processAttributes as ptr, threadAttributes as ptr, inheritHandles as bool, flags as u32, environment as ptr, directory as wstr, startup as bytes, information as bytes) from "kernel32.dll" symbol "CreateProcessW" returns bool
extern function _moduleWait(handle as ptr, milliseconds as u32) from "kernel32.dll" symbol "WaitForSingleObject" returns u32
extern function _moduleTerminate(handle as ptr, code as u32) from "kernel32.dll" symbol "TerminateProcess" returns bool
extern function _moduleExitCode(handle as ptr, output as bytes) from "kernel32.dll" symbol "GetExitCodeProcess" returns bool
extern function _moduleClose(handle as ptr) from "kernel32.dll" symbol "CloseHandle" returns bool

const MODULE_ERROR = 1789

function _bad(message)
  return error(MODULE_ERROR, message)
end function

function _identifier(value)
  if typeof(value) != "string" or len(value) < 1 or len(value) > 24 then return false end if
  for i = 0 to len(value) - 1
    if not strings.contains("abcdefghijklmnopqrstuvwxyz0123456789_", value[i]) then return false end if
  end for
  return true
end function

function _requiredString(object, key)
  item = json.get(object, key)
  if item is void or item.kind != "string" or item.stringValue == "" then return _bad("Modulfeld fehlt: " + key) end if
  return item.stringValue
end function

struct ModuleParameter
  name
  description
  required
  type
end struct

struct ModuleTool
  name
  description
  parameters
end struct

struct Module
  id
  name
  description
  executable
  tools
  revision

  function tool(name)
    if len(this.tools) > 0 then
      for i = 0 to len(this.tools) - 1
        if this.tools[i].name == name then return this.tools[i] end if
      end for
    end if
    return
  end function
end struct

function modulesDirectory()
  prepared = try(hub.ensureDirectories())
  if typeof(prepared) == "error" then return prepared end if
  root = try(hub.appDirectory())
  if typeof(root) == "error" then return root end if
  return paths.join(root, "Modules")
end function

function _moduleFromManifest(location, revision = "legacy")
  source = try(files.readAllText(location, 131072))
  if typeof(source) == "error" then return source end if
  doc = try(json.parse(source))
  if typeof(doc) == "error" or doc.kind != "object" then return _bad("Modulmanifest ist kein JSON-Objekt.") end if
  id = try(_requiredString(doc, "id"))
  if typeof(id) == "error" then return id end if
  if not _identifier(id) then return _bad("Modul-ID muss aus Kleinbuchstaben, Zahlen und _ bestehen.") end if
  name = try(_requiredString(doc, "name"))
  description = try(_requiredString(doc, "description"))
  executableName = try(_requiredString(doc, "executable"))
  if typeof(name) == "error" then return name end if
  if typeof(description) == "error" then return description end if
  if typeof(executableName) == "error" then return executableName end if
  if len(name) > 80 or len(description) > 500 then return _bad("Modulname oder Beschreibung zu lang.") end if
  if paths.fileName(executableName) != executableName or not strings.endsWith(strings.toLowerAscii(executableName), ".exe") or len(executableName) > 100 then return _bad("Modulprogramm muss eine EXE im Modulordner sein.") end if
  exe = paths.join(paths.directoryName(location), executableName)
  if not fs.isFile(exe) then return _bad("Modulprogramm fehlt: " + executableName) end if
  entries = json.get(doc, "tools")
  if entries is void or entries.kind != "array" or len(entries.arrayItems) < 1 or len(entries.arrayItems) > 16 then return _bad("Modul braucht 1 bis 16 Werkzeuge.") end if
  tools = []
  for i = 0 to len(entries.arrayItems) - 1
    entry = entries.arrayItems[i]
    if entry.kind != "object" then return _bad("Werkzeugdefinition ist ungültig.") end if
    shortName = try(_requiredString(entry, "name"))
    text = try(_requiredString(entry, "description"))
    if typeof(shortName) == "error" then return shortName end if
    if typeof(text) == "error" then return text end if
    if not _identifier(shortName) or len(text) > 500 then return _bad("Werkzeugname oder Beschreibung ist ungültig.") end if
    fullName = "module_" + id + "_" + shortName
    if len(fullName) > 64 then return _bad("Werkzeugname ist zu lang.") end if
    if len(tools) > 0 then
      for j = 0 to len(tools) - 1
        if tools[j].name == fullName then return _bad("Doppelter Werkzeugname.") end if
      end for
    end if
    parameters = []
    parameterEntries = json.get(entry, "parameters")
    if parameterEntries is not void then
      if parameterEntries.kind != "array" or len(parameterEntries.arrayItems) > 16 then return _bad("Werkzeugparameter sind ungültig.") end if
      if len(parameterEntries.arrayItems) > 0 then
        for j = 0 to len(parameterEntries.arrayItems) - 1
          parameter = parameterEntries.arrayItems[j]
          paramName = try(_requiredString(parameter, "name"))
          paramDescription = try(_requiredString(parameter, "description"))
          typeValue = try(_requiredString(parameter, "type"))
          requiredValue = json.get(parameter, "required")
          if typeof(paramName) == "error" then return paramName end if
          if typeof(paramDescription) == "error" then return paramDescription end if
          if typeof(typeValue) == "error" then return typeValue end if
          if not _identifier(paramName) or len(paramDescription) > 200 or requiredValue is void or requiredValue.kind != "bool" then return _bad("Werkzeugparameter ist ungültig.") end if
          if typeValue != "string" and typeValue != "number" and typeValue != "integer" and typeValue != "boolean" then return _bad("Parametertyp wird nicht unterstützt.") end if
          parameters = parameters + [ModuleParameter(paramName, paramDescription, requiredValue.boolValue, typeValue)]
        end for
      end if
    end if
    tools = tools + [ModuleTool(fullName, text, parameters)]
  end for
  return Module(id, name, description, exe, tools, revision)
end function

function _loadInstalledModule(folder)
  marker = paths.join(folder, "current")
  if not fs.isFile(marker) then return _moduleFromManifest(paths.join(folder, "module.json")) end if
  revision = files.readAllText(marker, 36)
  if not uuid.isValid(revision) then return _bad("Installationskennung ist ungültig.") end if
  return _moduleFromManifest(paths.join(paths.join(folder, revision), "module.json"), revision)
end function

function loadInstalled()
  root = try(modulesDirectory())
  if typeof(root) == "error" then return root end if
  created = try(files.createDirectory(root))
  if typeof(created) == "error" then return created end if
  names = try(fs.listDir(root))
  if typeof(names) == "error" then return names end if
  modules = []
  if len(names) > 0 then
    for i = 0 to len(names) - 1
      if _identifier(names[i]) then
        folder = paths.join(root, names[i])
        loaded = try(_loadInstalledModule(folder))
        if loaded is Module and loaded.id == names[i] then modules = modules + [loaded] end if
      end if
    end for
  end if
  return modules
end function

function install(manifestPath)
  if paths.fileName(manifestPath) != "module.json" then return _bad("Bitte module.json auswählen.") end if
  module = try(_moduleFromManifest(manifestPath))
  if typeof(module) == "error" then return module end if
  root = try(modulesDirectory())
  if typeof(root) == "error" then return root end if
  created = try(files.createDirectory(root))
  if typeof(created) == "error" then return created end if
  folder = paths.join(root, module.id)
  files.createDirectory(folder)
  revision = uuid.v4()
  destination = paths.join(folder, revision)
  files.createDirectory(destination)
  executable = paths.join(destination, paths.fileName(module.executable))
  manifest = paths.join(destination, "module.json")
  temporary = paths.join(folder, revision + ".tmp")
  installed = try(_publishModule(module, manifestPath, executable, manifest, temporary, paths.join(folder, "current"), revision))
  if typeof(installed) == "error" then
    if fs.isFile(temporary) then fs.delete(temporary) end if
    if fs.isFile(manifest) then fs.delete(manifest) end if
    if fs.isFile(executable) then fs.delete(executable) end if
    ignored = try(files.removeDirectory(destination))
  end if
  return installed
end function

function _publishModule(module, manifestPath, executable, manifest, temporary, marker, revision)
  // Publish only after staging and validating a complete, immutable installation.
  fs.copyFile(module.executable, executable, false)
  fs.copyFile(manifestPath, manifest, false)
  installed = _moduleFromManifest(manifest, revision)
  if installed.id != module.id or installed.executable != executable then return _bad("Modulmanifest wurde während der Installation geändert.") end if
  fs.writeAllText(temporary, revision)
  files.atomicMove(temporary, marker, true)
  return installed
end function

function _pointer(value, offset)
  return rawbytes.readU32LE(value, offset) | (rawbytes.readU32LE(value, offset + 4) << 32)
end function

function run(module, toolName, argumentsJson)
  if module is not Module or module.tool(toolName) is void then return _bad("Modulwerkzeug nicht gefunden.") end if
  if typeof(argumentsJson) != "string" or len(argumentsJson) > 16384 then return _bad("Modulargumente zu lang.") end if
  root = try(hub.appDirectory())
  if typeof(root) == "error" then return root end if
  runRoot = paths.join(root, "ModuleRuns")
  created = try(files.createDirectory(runRoot))
  if typeof(created) == "error" then return created end if
  id = try(uuid.v4())
  if typeof(id) == "error" then return id end if
  requestPath = paths.join(runRoot, id + ".request.json")
  responsePath = paths.join(runRoot, id + ".response.json")
  arguments = try(json.parse(argumentsJson))
  if typeof(arguments) == "error" or arguments.kind != "object" then return _bad("Modulargumente müssen ein JSON-Objekt sein.") end if
  request = json.object(["tool", "arguments"], [json.string(toolName), arguments])
  encoded = try(json.stringify(request))
  if typeof(encoded) == "error" then return encoded end if
  written = try(fs.writeAllText(requestPath, encoded))
  if typeof(written) == "error" then return written end if
  startup = bytes(104, 0)
  rawbytes.writeU32LE(startup, 0, 104)
  rawbytes.writeU32LE(startup, 60, 1)
  information = bytes(24, 0)
  command = "\"" + module.executable + "\" \"" + requestPath + "\" \"" + responsePath + "\""
  started = _moduleCreateProcess(module.executable, command, 0, 0, false, 0x08000000, 0, paths.directoryName(module.executable), startup, information)
  if not started then fs.delete(requestPath) return _bad("Modul konnte nicht gestartet werden.") end if
  process = _pointer(information, 0)
  thread = _pointer(information, 8)
  waited = _moduleWait(process, 30000)
  if waited != 0 then _moduleTerminate(process, 1) _moduleWait(process, 5000) end if
  exitSlot = bytes(4, 0)
  exitOk = _moduleExitCode(process, exitSlot)
  _moduleClose(thread)
  _moduleClose(process)
  fs.delete(requestPath)
  if waited != 0 then fs.delete(responsePath) return _bad("Modul hat das Zeitlimit von 30 Sekunden überschritten.") end if
  if not exitOk or rawbytes.readU32LE(exitSlot, 0) != 0 then fs.delete(responsePath) return _bad("Modul wurde mit Fehler beendet.") end if
  source = try(files.readAllText(responsePath, 65536))
  fs.delete(responsePath)
  if typeof(source) == "error" then return source end if
  response = try(json.parse(source))
  if typeof(response) == "error" or response.kind != "object" then return _bad("Modulantwort ist kein JSON-Objekt.") end if
  failure = json.get(response, "error")
  if failure is not void then
    if failure.kind != "string" then return _bad("Modulfehler ist ungültig.") end if
    return _bad(failure.stringValue)
  end if
  result = json.get(response, "result")
  if result is void or result.kind != "string" or len(result.stringValue) > 32768 then return _bad("Modulergebnis ist ungültig oder zu groß.") end if
  return result.stringValue
end function
