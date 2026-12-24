// SPDX-License-Identifier: Apache-2.0
// Per-chat tool permissions and bounded access to explicitly selected folders.
package std.llm_access

import std.llm_tool_plugins as plugins

import std.llm_json as json
import std.string as strings
import std.path as paths
import std.fs as fs
import std.io.file as files
import std.uuid as uuid

extern function _accessOpen(path as wstr, access as u32, sharing as u32, security as ptr, creation as u32, flags as u32, template as ptr) from "kernel32.dll" symbol "CreateFileW" returns ptr
extern function _accessFinalPath(handle as ptr, output as bytes, capacity as u32, flags as u32) from "kernel32.dll" symbol "GetFinalPathNameByHandleW" returns u32
extern function _accessClose(handle as ptr) from "kernel32.dll" symbol "CloseHandle" returns bool
extern function _accessCompare(left as wstr, leftCount as i32, right as wstr, rightCount as i32, ignoreCase as bool) from "kernel32.dll" symbol "CompareStringOrdinal" returns i32

const ACCESS_ERROR = 1788
const DIRECTORY_FLAG = 0x02000000

function _bad(message)
  return error(ACCESS_ERROR, message)
end function

function knownTool(name)
  return name == "list_project_files" or name == "read_project_file" or name == "write_project_file" or name == "search_project_chats" or name == "read_project_memory" or name == "write_project_memory" or name == "list_allowed_files" or name == "read_allowed_file" or name == "write_allowed_file" or name == "add_numbers"
end function

function _identifier(value)
  if typeof(value) != "string" or len(value) < 1 or len(value) > 64 then return false end if
  for i = 0 to len(value) - 1
    c = value[i]
    if not strings.contains("abcdefghijklmnopqrstuvwxyz0123456789_-", c) then return false end if
  end for
  return true
end function

function _canonical(path)
  handle = _accessOpen(path, 0x80, 7, 0, 3, DIRECTORY_FLAG, 0)
  if handle == -1 or handle == 0 then return _bad("Pfad kann nicht geöffnet werden: " + path) end if
  output = bytes(65536, 0)
  count = _accessFinalPath(handle, output, 32768, 0)
  _accessClose(handle)
  if count == 0 or count >= 32768 then return _bad("Pfad kann nicht aufgelöst werden.") end if
  result = decode16Z(output)
  if typeof(result) != "string" then return _bad("Pfad ist ungültig.") end if
  return result
end function

function _inside(root, candidate)
  if _accessCompare(root, -1, candidate, -1, true) == 2 then return true end if
  prefix = root
  if not strings.endsWith(prefix, "\\") then prefix = prefix + "\\" end if
  if len(candidate) < len(prefix) then return false end if
  return _accessCompare(prefix, -1, strings.substr(candidate, 0, len(prefix)), -1, true) == 2
end function

function _relative(value)
  if typeof(value) != "string" or len(value) < 1 or len(value) > 2048 or paths.isAbsolute(value) or strings.contains(value, ":") then return false end if
  normalized = strings.replaceAll(value, "\\", "/")
  segments = strings.split(normalized, "/")
  for i = 0 to len(segments) - 1
    if segments[i] == "" or segments[i] == "." or segments[i] == ".." then return false end if
    name = strings.toLowerAscii(segments[i])
    dot = strings.indexOf(name, ".", 0)
    if dot >= 0 then name = strings.substr(name, 0, dot) end if
    if name == "con" or name == "prn" or name == "aux" or name == "nul" or name == "com1" or name == "com2" or name == "com3" or name == "com4" or name == "com5" or name == "com6" or name == "com7" or name == "com8" or name == "com9" or name == "lpt1" or name == "lpt2" or name == "lpt3" or name == "lpt4" or name == "lpt5" or name == "lpt6" or name == "lpt7" or name == "lpt8" or name == "lpt9" then return false end if
    if strings.endsWith(segments[i], ".") or strings.endsWith(segments[i], " ") then return false end if
    if strings.contains(segments[i], "<") or strings.contains(segments[i], ">") or strings.contains(segments[i], "|") or strings.contains(segments[i], "?") or strings.contains(segments[i], "*") or strings.contains(segments[i], "\"") then return false end if
  end for
  return true
end function

struct FolderGrant
  path
  canRead
  canWrite

  function toJsonValue()
    return json.object(["path", "read", "write"], [json.string(this.path), json.bool(this.canRead), json.bool(this.canWrite)])
  end function
end struct

struct Policy
  tools
  folders
  modules
  plugins = ["project_files"]
  remoteTools = false

  static function defaults()
    return Policy(["list_project_files", "read_project_file", "search_project_chats", "read_project_memory"], [], [])
  end function

  function copy()
    tools = []
    if len(this.tools) > 0 then
      for i = 0 to len(this.tools) - 1
        tools = tools + [this.tools[i]]
      end for
    end if
    folders = []
    if len(this.folders) > 0 then
      for i = 0 to len(this.folders) - 1
        item = this.folders[i]
        folders = folders + [FolderGrant(item.path, item.canRead, item.canWrite)]
      end for
    end if
    modules = []
    if len(this.modules) > 0 then
      for i = 0 to len(this.modules) - 1
        modules = modules + [this.modules[i]]
      end for
    end if
    return Policy(tools, folders, modules, this.plugins, this.remoteTools)
  end function

  function allows(name)
    if len(this.tools) > 0 then
      for i = 0 to len(this.tools) - 1
        if this.tools[i] == name then return true end if
      end for
    end if
    return false
  end function

  function pluginEnabled(id)
    for each enabled in this.plugins
      if enabled == id then return true end if
    end for
    return false
  end function

  function setPlugin(id, enabled)
    if not plugins.known(id) or typeof(enabled) != "bool" then return _bad("Ungültiges Werkzeug-Plugin.") end if
    active = []
    for each previous in this.plugins
      if previous != id then active = active + [previous] end if
    end for
    if enabled then active = active + [id] end if
    this.plugins = active
    return true
  end function

  function allowsBuiltin(name)
    id = plugins.group(name)
    if id == "" then return this.allows(name) end if
    if not this.pluginEnabled(id) then return false end if
    if id == plugins.FILES then return this.allows(name) end if
    if name == "preview_project_edit" or name == "check_project_file" then return this.allowsBuiltin("read_project_file") end if
    if name == "apply_project_edit" then return this.allowsBuiltin("read_project_file") and this.allowsBuiltin("write_project_file") end if
    return true
  end function

  function setTool(name, enabled)
    if not knownTool(name) and not strings.startsWith(name, "module_") then return _bad("Unbekanntes Werkzeug: " + name) end if
    if typeof(enabled) != "bool" then return _bad("Werkzeugrecht muss boolesch sein.") end if
    if enabled and not this.allows(name) then this.tools = this.tools + [name] end if
    if not enabled then
      kept = []
      if len(this.tools) > 0 then
        for i = 0 to len(this.tools) - 1
          if this.tools[i] != name then kept = kept + [this.tools[i]] end if
        end for
      end if
      this.tools = kept
    end if
    return true
  end function

  function addFolder(path, canRead, canWrite)
    if typeof(path) != "string" or not fs.isDir(path) then return _bad("Freigabeordner existiert nicht.") end if
    if typeof(canRead) != "bool" or typeof(canWrite) != "bool" or not canRead and not canWrite then return _bad("Lesen oder Schreiben muss erlaubt sein.") end if
    if len(this.folders) >= 16 then return _bad("Höchstens 16 freigegebene Ordner.") end if
    canonical = try(_canonical(path))
    if typeof(canonical) == "error" then return canonical end if
    if len(this.folders) > 0 then
      for i = 0 to len(this.folders) - 1
        if _accessCompare(this.folders[i].path, -1, canonical, -1, true) == 2 then return _bad("Ordner ist bereits freigegeben.") end if
      end for
    end if
    this.folders = this.folders + [FolderGrant(canonical, canRead, canWrite)]
    return true
  end function

  function removeFolder(index)
    if typeof(index) != "int" or index < 0 or index >= len(this.folders) then return _bad("Freigabeordner nicht gefunden.") end if
    kept = []
    for i = 0 to len(this.folders) - 1
      if i != index then kept = kept + [this.folders[i]] end if
    end for
    this.folders = kept
    return true
  end function

  function allowsModule(id)
    if len(this.modules) > 0 then
      for i = 0 to len(this.modules) - 1
        if this.modules[i] == id then return true end if
      end for
    end if
    return false
  end function

  function setModule(id, enabled)
    if not _identifier(id) or typeof(enabled) != "bool" then return _bad("Ungültiges Modulrecht.") end if
    if enabled and not this.allowsModule(id) then this.modules = this.modules + [id] end if
    if not enabled then
      kept = []
      if len(this.modules) > 0 then
        for i = 0 to len(this.modules) - 1
          if this.modules[i] != id then kept = kept + [this.modules[i]] end if
        end for
      end if
      this.modules = kept
    end if
    return true
  end function

  function allowsModuleTool(id, revision, tool)
    grant = id + ":" + revision + ":" + tool
    if len(this.modules) > 0 then
      for i = 0 to len(this.modules) - 1
        if this.modules[i] == grant then return true end if
      end for
    end if
    return false
  end function

  function setModuleTool(id, revision, tool, enabled)
    if not _identifier(id) or (revision != "legacy" and not uuid.isValid(revision)) or not _identifier(tool) or not strings.startsWith(tool, "module_" + id + "_") or typeof(enabled) != "bool" then return _bad("Ungültiges Modulwerkzeugrecht.") end if
    prefix = id + ":"
    revisionPrefix = prefix + revision + ":"
    grant = revisionPrefix + tool
    kept = []
    if len(this.modules) > 0 then
      for i = 0 to len(this.modules) - 1
        existing = this.modules[i]
        if existing != id and existing != grant and (not strings.startsWith(existing, prefix) or strings.startsWith(existing, revisionPrefix)) then kept = kept + [existing] end if
      end for
    end if
    if enabled then
      if len(kept) >= 64 then return _bad("Höchstens 64 Modulfreigaben pro Chat.") end if
      kept = kept + [grant]
    end if
    this.modules = kept
    return true
  end function

  function resolveFolderFile(index, relative, writing)
    if typeof(index) != "int" or index < 0 or index >= len(this.folders) then return _bad("Freigabeordner nicht gefunden.") end if
    grant = this.folders[index]
    if writing and not grant.canWrite then return _bad("Schreiben ist für diesen Ordner gesperrt.") end if
    if not writing and not grant.canRead then return _bad("Lesen ist für diesen Ordner gesperrt.") end if
    if not _relative(relative) then return _bad("Nur einfache relative Pfade sind erlaubt.") end if
    candidate = paths.join(grant.path, strings.replaceAll(relative, "\\", "/"))
    root = try(_canonical(grant.path))
    if typeof(root) == "error" then return root end if
    if fs.exists(candidate) then
      resolved = try(_canonical(candidate))
      if typeof(resolved) == "error" then return resolved end if
      if not _inside(root, resolved) then return _bad("Pfad verlässt den freigegebenen Ordner.") end if
    else
      if not writing then return _bad("Datei oder Ordner nicht gefunden.") end if
      parent = try(_canonical(paths.directoryName(candidate)))
      if typeof(parent) == "error" then return parent end if
      if not _inside(root, parent) then return _bad("Pfad verlässt den freigegebenen Ordner.") end if
    end if
    return candidate
  end function

  function listFolder(index, relative)
    if typeof(index) != "int" or index < 0 or index >= len(this.folders) then return _bad("Freigabeordner nicht gefunden.") end if
    grant = this.folders[index]
    if not grant.canRead then return _bad("Lesen ist für diesen Ordner gesperrt.") end if
    folder = grant.path
    if relative != "" then
      folder = try(this.resolveFolderFile(index, relative, false))
      if typeof(folder) == "error" then return folder end if
    end if
    if not fs.isDir(folder) then return _bad("Freigabepfad ist kein Ordner.") end if
    names = try(fs.listDir(folder))
    if typeof(names) == "error" then return names end if
    output = ""
    if len(names) > 0 then
      limit = len(names)
      if limit > 100 then limit = 100 end if
      for i = 0 to limit - 1
        child = names[i]
        if relative != "" then child = relative + "/" + child end if
        checked = this.resolveFolderFile(index, child, false)
        if typeof(checked) == "string" then
          kind = "DATEI"
          if fs.isDir(checked) then kind = "ORDNER" end if
          output = output + kind + " " + child + "\n"
        end if
      end for
    end if
    if output == "" then return "Keine lesbaren Einträge." end if
    return output
  end function

  function readFolderFile(index, relative)
    location = try(this.resolveFolderFile(index, relative, false))
    if typeof(location) == "error" then return location end if
    if not fs.isFile(location) then return _bad("Freigegebene Datei nicht gefunden.") end if
    return files.readAllText(location, 65536)
  end function

  function writeFolderFile(index, relative, content)
    if typeof(content) != "string" or len(content) > 65536 then return _bad("Dateiinhalt darf höchstens 64 KB enthalten.") end if
    location = try(this.resolveFolderFile(index, relative, true))
    if typeof(location) == "error" then return location end if
    if fs.isDir(location) then return _bad("Ziel ist ein Ordner.") end if
    id = try(uuid.v4())
    if typeof(id) == "error" then return id end if
    temporary = location + ".minillm-" + id + ".tmp"
    written = try(fs.writeAllText(temporary, content))
    if typeof(written) == "error" then return written end if
    moved = try(files.atomicMove(temporary, location, true))
    if typeof(moved) == "error" then return moved end if
    return "Datei gespeichert: " + relative
  end function

  function toJsonValue()
    toolValues = []
    if len(this.tools) > 0 then
      for i = 0 to len(this.tools) - 1
        toolValues = toolValues + [json.string(this.tools[i])]
      end for
    end if
    folderValues = []
    if len(this.folders) > 0 then
      for i = 0 to len(this.folders) - 1
        folderValues = folderValues + [this.folders[i].toJsonValue()]
      end for
    end if
    moduleValues = []
    if len(this.modules) > 0 then
      for i = 0 to len(this.modules) - 1
        moduleValues = moduleValues + [json.string(this.modules[i])]
      end for
    end if
    pluginValues = []
    for each id in this.plugins
      pluginValues = pluginValues + [json.string(id)]
    end for
    return json.object(["tools", "folders", "modules", "plugins", "remoteTools"], [json.array(toolValues), json.array(folderValues), json.array(moduleValues), json.array(pluginValues), json.bool(this.remoteTools)])
  end function

  static function fromJsonValue(value)
    if value is void then return Policy.defaults() end if
    if value.kind != "object" then return _bad("Chatrechte sind beschädigt.") end if
    policy = Policy([], [], [])
    groups = json.get(value, "plugins")
    if groups is not void then
      if groups.kind != "array" or len(groups.arrayItems) > 3 then return _bad("Werkzeug-Plugin-Rechte sind beschädigt.") end if
      policy.plugins = []
      for each entry in groups.arrayItems
        if entry.kind != "string" then return _bad("Werkzeug-Plugin-Recht ist ungültig.") end if
        enabled = try(policy.setPlugin(entry.stringValue, true))
        if typeof(enabled) == "error" then return enabled end if
      end for
    end if
    remote = json.get(value, "remoteTools")
    if remote is not void then
      if remote.kind != "bool" then return _bad("Remote-Werkzeugrecht ist ungültig.") end if
      policy.remoteTools = remote.boolValue
    end if
    tools = json.get(value, "tools")
    if tools is void or tools.kind != "array" or len(tools.arrayItems) > 64 then return _bad("Werkzeugrechte sind beschädigt.") end if
    if len(tools.arrayItems) > 0 then
      for i = 0 to len(tools.arrayItems) - 1
        item = tools.arrayItems[i]
        if item.kind != "string" then return _bad("Werkzeugrecht ist ungültig.") end if
        enabled = try(policy.setTool(item.stringValue, true))
        if typeof(enabled) == "error" then return enabled end if
      end for
    end if
    folders = json.get(value, "folders")
    if folders is not void then
      if folders.kind != "array" or len(folders.arrayItems) > 16 then return _bad("Ordnerrechte sind beschädigt.") end if
      if len(folders.arrayItems) > 0 then
        for i = 0 to len(folders.arrayItems) - 1
          item = folders.arrayItems[i]
          path = json.get(item, "path")
          read = json.get(item, "read")
          write = json.get(item, "write")
          if path is void or read is void or write is void or path.kind != "string" or read.kind != "bool" or write.kind != "bool" then return _bad("Ordnerrecht ist ungültig.") end if
          if fs.isDir(path.stringValue) then
            added = try(policy.addFolder(path.stringValue, read.boolValue, write.boolValue))
            if typeof(added) == "error" then return added end if
          end if
        end for
      end if
    end if
    modules = json.get(value, "modules")
    if modules is not void then
      if modules.kind != "array" or len(modules.arrayItems) > 64 then return _bad("Modulrechte sind beschädigt.") end if
      if len(modules.arrayItems) > 0 then
        for i = 0 to len(modules.arrayItems) - 1
          item = modules.arrayItems[i]
          if item.kind != "string" then return _bad("Modulrecht ist ungültig.") end if
          parts = strings.split(item.stringValue, ":")
          enabled = void
          if len(parts) == 1 then enabled = try(policy.setModule(item.stringValue, true))
          else if len(parts) == 3 then enabled = try(policy.setModuleTool(parts[0], parts[1], parts[2], true))
          else return _bad("Modulrecht ist ungültig.") end if
          if typeof(enabled) == "error" then return enabled end if
        end for
      end if
    end if
    return policy
  end function
end struct
