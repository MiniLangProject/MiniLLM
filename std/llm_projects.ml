// SPDX-License-Identifier: Apache-2.0
// Local MiniLLM projects, chat catalog, memory and bounded project file access.
package std.llm_projects

import std.llm_hub as hub
import std.llm_json as json
import std.uuid as uuid
import std.fs as fs
import std.io.file as files
import std.path as paths
import std.string as strings
import std.llm_access as access

extern function _projectOpen(path as wstr, access as u32, sharing as u32, security as ptr, creation as u32, flags as u32, template as ptr) from "kernel32.dll" symbol "CreateFileW" returns ptr
extern function _projectFinalPath(handle as ptr, output as bytes, capacity as u32, flags as u32) from "kernel32.dll" symbol "GetFinalPathNameByHandleW" returns u32
extern function _projectClose(handle as ptr) from "kernel32.dll" symbol "CloseHandle" returns bool

const PROJECT_ERROR = 1787
const FILE_FLAG_BACKUP_SEMANTICS = 0x02000000

struct Project
  id
  name
  folder
end struct

struct ChatRecord
  id
  title
  projectId
  lastTokensPerSecond
  policy
end struct

struct Workspace
  root
  projects
  chats
  activeProjectId
  activeChatId
  theme
  defaultPolicy

  static function load()
    root = try(hub.appDirectory())
    if typeof(root) == "error" then return root end if
    prepared = try(_prepare(root))
    if typeof(prepared) == "error" then return prepared end if
    workspace = Workspace(root, [], [], "", "", "dark", access.Policy.defaults())
    location = paths.join(root, "workspace.json")
    if not fs.isFile(location) then return workspace end if
    source = try(files.readAllText(location, 1000000))
    if typeof(source) == "error" then return source end if
    document = try(json.parse(source))
    if typeof(document) == "error" or document.kind != "object" then return _bad("Projektindex ist beschädigt.") end if
    version = json.get(document, "version")
    if version is void or version.kind != "number" or version.numberValue != 1 then return _bad("Unbekannte Projektindex-Version.") end if
    theme = json.asString(json.get(document, "theme"), "dark")
    if theme == "light" then workspace.theme = "light" end if
    defaultPolicy = try(access.Policy.fromJsonValue(json.get(document, "defaultPolicy")))
    if typeof(defaultPolicy) == "error" then return defaultPolicy end if
    workspace.defaultPolicy = defaultPolicy
    entries = json.get(document, "projects")
    if entries is not void and entries.kind == "array" and len(entries.arrayItems) > 0 then
      for i = 0 to len(entries.arrayItems) - 1
        item = entries.arrayItems[i]
        id = json.asString(json.get(item, "id"), "")
        name = json.asString(json.get(item, "name"), "")
        folder = json.asString(json.get(item, "folder"), "")
        if uuid.isValid(id) and name != "" and folder != "" then workspace.projects = workspace.projects + [Project(id, name, folder)] end if
      end for
    end if
    entries = json.get(document, "chats")
    if entries is not void and entries.kind == "array" and len(entries.arrayItems) > 0 then
      for i = 0 to len(entries.arrayItems) - 1
        item = entries.arrayItems[i]
        id = json.asString(json.get(item, "id"), "")
        title = json.asString(json.get(item, "title"), "")
        projectId = json.asString(json.get(item, "projectId"), "")
        speed = json.get(item, "lastTokensPerSecond")
        rate = 0.0
        if speed is not void and speed.kind == "number" and speed.numberValue >= 0 and speed.numberValue < 10000 then rate = speed.numberValue end if
        if uuid.isValid(id) and title != "" and (projectId == "" or workspace.findProject(projectId) is not void) then
          policy = try(access.Policy.fromJsonValue(json.get(item, "policy")))
          if typeof(policy) == "error" then return policy end if
          workspace.chats = workspace.chats + [ChatRecord(id, title, projectId, rate, policy)]
        end if
      end for
    end if
    activeProject = json.asString(json.get(document, "activeProjectId"), "")
    activeChat = json.asString(json.get(document, "activeChatId"), "")
    if activeProject != "" and workspace.findProject(activeProject) is not void then workspace.activeProjectId = activeProject end if
    if activeChat != "" and workspace.findChat(activeChat) is not void then workspace.activeChatId = activeChat end if
    return workspace
  end function

  function save()
    projectValues = []
    if len(this.projects) > 0 then
      for i = 0 to len(this.projects) - 1
        item = this.projects[i]
        projectValues = projectValues + [json.object(["id", "name", "folder"], [json.string(item.id), json.string(item.name), json.string(item.folder)])]
      end for
    end if
    chatValues = []
    if len(this.chats) > 0 then
      for i = 0 to len(this.chats) - 1
        item = this.chats[i]
        chatValues = chatValues + [json.object(["id", "title", "projectId", "lastTokensPerSecond", "policy"], [json.string(item.id), json.string(item.title), json.string(item.projectId), json.number(item.lastTokensPerSecond), item.policy.toJsonValue()])]
      end for
    end if
    document = json.object(["version", "theme", "activeProjectId", "activeChatId", "projects", "chats", "defaultPolicy"], [json.number(1), json.string(this.theme), json.string(this.activeProjectId), json.string(this.activeChatId), json.array(projectValues), json.array(chatValues), this.defaultPolicy.toJsonValue()])
    content = try(json.stringify(document))
    if typeof(content) == "error" then return content end if
    temporary = paths.join(this.root, "workspace.json.tmp")
    destination = paths.join(this.root, "workspace.json")
    written = try(fs.writeAllText(temporary, content))
    if typeof(written) == "error" then return written end if
    return files.atomicMove(temporary, destination, true)
  end function

  function findProject(id)
    if len(this.projects) > 0 then
      for i = 0 to len(this.projects) - 1
        if this.projects[i].id == id then return this.projects[i] end if
      end for
    end if
    return
  end function

  function findChat(id)
    if len(this.chats) > 0 then
      for i = 0 to len(this.chats) - 1
        if this.chats[i].id == id then return this.chats[i] end if
      end for
    end if
    return
  end function

  function activePolicy()
    chat = this.findChat(this.activeChatId)
    if chat is void then return this.defaultPolicy end if
    return chat.policy
  end function

  function addProject(folder)
    if typeof(folder) != "string" or not fs.isDir(folder) then return _bad("Projektverzeichnis existiert nicht.") end if
    canonical = try(_canonical(folder))
    if typeof(canonical) == "error" then return canonical end if
    if len(this.projects) > 0 then
      for i = 0 to len(this.projects) - 1
        previous = _canonical(this.projects[i].folder)
        if typeof(previous) == "string" and strings.toLowerAscii(previous) == strings.toLowerAscii(canonical) then return _bad("Dieses Verzeichnis ist bereits ein Projekt.") end if
      end for
    end if
    id = try(uuid.v4())
    if typeof(id) == "error" then return id end if
    name = paths.fileName(folder)
    if name == "" then name = folder end if
    project = Project(id, name, folder)
    created = try(files.createDirectory(paths.join(paths.join(this.root, "Projects"), id)))
    if typeof(created) == "error" then return created end if
    this.projects = this.projects + [project]
    this.activeProjectId = id
    this.activeChatId = ""
    saved = try(this.save())
    if typeof(saved) == "error" then return saved end if
    return project
  end function

  function newChat(title)
    id = try(uuid.v4())
    if typeof(id) == "error" then return id end if
    chat = ChatRecord(id, title, this.activeProjectId, 0.0, this.defaultPolicy.copy())
    this.chats = this.chats + [chat]
    this.activeChatId = id
    saved = try(this.save())
    if typeof(saved) == "error" then return saved end if
    return chat
  end function

  function renameChat(id, title)
    if typeof(title) != "string" or title == "" then return _bad("Chat-Titel fehlt.") end if
    chat = this.findChat(id)
    if chat is void then return _bad("Chat nicht gefunden.") end if
    chat.title = title
    return this.save()
  end function

  function chatPath(id)
    if not uuid.isValid(id) then return _bad("Ungültige Chat-ID.") end if
    return paths.join(paths.join(this.root, "Chats"), id + ".json")
  end function

  function memoryPath(id)
    if not uuid.isValid(id) or this.findProject(id) is void then return _bad("Kein Projekt gewählt.") end if
    return paths.join(paths.join(paths.join(this.root, "Projects"), id), "memory.md")
  end function

  function readMemory(id)
    location = try(this.memoryPath(id))
    if typeof(location) == "error" then return location end if
    if not fs.isFile(location) then return "" end if
    return files.readAllText(location, 16384)
  end function

  function writeMemory(id, content)
    if typeof(content) != "string" or len(content) > 16384 then return _bad("Projektgedächtnis darf höchstens 16 KB enthalten.") end if
    location = try(this.memoryPath(id))
    if typeof(location) == "error" then return location end if
    temporary = location + ".tmp"
    written = try(fs.writeAllText(temporary, content))
    if typeof(written) == "error" then return written end if
    return files.atomicMove(temporary, location, true)
  end function

  function searchChats(projectId, query, excludeChatId)
    if projectId == "" or this.findProject(projectId) is void then return _bad("Kein Projekt gewählt.") end if
    if typeof(query) != "string" or len(query) > 200 then return _bad("Suchbegriff ist ungültig.") end if
    needle = strings.toLowerAscii(query)
    output = ""
    matches = 0
    if len(this.chats) > 0 then
      for i = 0 to len(this.chats) - 1
        record = this.chats[i]
        if record.projectId == projectId and record.id != excludeChatId then
          location = this.chatPath(record.id)
          if typeof(location) == "string" and fs.isFile(location) then
            source = files.readAllText(location, 10000000)
            if typeof(source) == "string" then
              document = json.parse(source)
              if typeof(document) != "error" then
                messages = json.get(document, "messages")
                if messages is not void and messages.kind == "array" and len(messages.arrayItems) > 0 then
                  for j = 0 to len(messages.arrayItems) - 1
                    content = json.asString(json.get(messages.arrayItems[j], "content"), "")
                    position = strings.indexOf(strings.toLowerAscii(content), needle, 0)
                    if needle == "" or position >= 0 then
                      start = position - 80
                      if start < 0 then start = 0 end if
                      count = len(content) - start
                      if count > 260 then count = 260 end if
                      output = output + record.title + " [" + record.id + "]: " + strings.substr(content, start, count) + "\n"
                      matches = matches + 1
                      if matches >= 8 or len(output) > 4000 then return output end if
                    end if
                  end for
                end if
              end if
            end if
          end if
        end if
      end for
    end if
    if output == "" then return "Keine passenden Projektchats gefunden." end if
    return output
  end function

  function fileInProject(projectId, relative)
    project = this.findProject(projectId)
    if project is void then return _bad("Kein Projekt gewählt.") end if
    if typeof(relative) != "string" or len(relative) > 2048 or paths.isAbsolute(relative) or strings.contains(relative, ":") then return _bad("Nur relative Projektpfade sind erlaubt.") end if
    normalized = strings.replaceAll(relative, "\\", "/")
    if normalized != "" then
      segments = strings.split(normalized, "/")
      for i = 0 to len(segments) - 1
        if segments[i] == "" or segments[i] == "." or segments[i] == ".." then return _bad("Ungültiger relativer Projektpfad.") end if
      end for
    end if
    candidate = paths.join(project.folder, normalized)
    rootFinal = try(_canonical(project.folder))
    if typeof(rootFinal) == "error" then return rootFinal end if
    targetFinal = try(_canonical(candidate))
    if typeof(targetFinal) == "error" then return targetFinal end if
    rootLower = strings.toLowerAscii(rootFinal)
    targetLower = strings.toLowerAscii(targetFinal)
    separator = "\\"
    if strings.endsWith(rootLower, "\\") then separator = "" end if
    if targetLower != rootLower and not strings.startsWith(targetLower, rootLower + separator) then return _bad("Pfad liegt außerhalb des Projektverzeichnisses.") end if
    return candidate
  end function

  function listProjectFiles(projectId, relative)
    folder = try(this.fileInProject(projectId, relative))
    if typeof(folder) == "error" then return folder end if
    if not fs.isDir(folder) then return _bad("Projektpfad ist kein Verzeichnis.") end if
    names = try(fs.listDir(folder))
    if typeof(names) == "error" then return names end if
    output = ""
    if len(names) > 0 then
      limit = len(names)
      if limit > 100 then limit = 100 end if
      for i = 0 to limit - 1
        childRelative = names[i]
        if relative != "" then childRelative = relative + "/" + names[i] end if
        checked = this.fileInProject(projectId, childRelative)
        if typeof(checked) == "string" then
          kind = "DATEI"
          if fs.isDir(checked) then kind = "ORDNER" end if
          output = output + kind + " " + childRelative + "\n"
        end if
      end for
    end if
    if output == "" then return "Keine lesbaren Einträge." end if
    return output
  end function

  function readProjectFile(projectId, relative)
    location = try(this.fileInProject(projectId, relative))
    if typeof(location) == "error" then return location end if
    if not fs.isFile(location) then return _bad("Projektdatei nicht gefunden.") end if
    return files.readAllText(location, 65536)
  end function

  function writeProjectFile(projectId, relative, content)
    project = this.findProject(projectId)
    if project is void then return _bad("Kein Projekt gewählt.") end if
    policy = access.Policy([], [access.FolderGrant(project.folder, true, true)], [])
    return policy.writeFolderFile(0, relative, content)
  end function
end struct

function _bad(message)
  return error(PROJECT_ERROR, message)
end function

function _prepare(root)
  created = try(files.createDirectory(root))
  if typeof(created) == "error" then return created end if
  created = try(files.createDirectory(paths.join(root, "Projects")))
  if typeof(created) == "error" then return created end if
  created = try(files.createDirectory(paths.join(root, "Chats")))
  if typeof(created) == "error" then return created end if
  return true
end function

function _canonical(location)
  handle = _projectOpen(location, 0x80, 7, 0, 3, FILE_FLAG_BACKUP_SEMANTICS, 0)
  if handle == -1 or handle == 0 then return _bad("Projektpfad kann nicht geöffnet werden: " + location) end if
  buffer = bytes(65536, 0)
  count = _projectFinalPath(handle, buffer, 32768, 0)
  _projectClose(handle)
  if count == 0 or count >= 32768 then return _bad("Projektpfad kann nicht aufgelöst werden.") end if
  value = decode16Z(buffer)
  if typeof(value) != "string" then return _bad("Projektpfad ist ungültig.") end if
  return value
end function
