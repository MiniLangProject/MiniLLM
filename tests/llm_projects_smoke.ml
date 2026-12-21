// SPDX-License-Identifier: Apache-2.0
import std.llm_projects as projects
import std.fs as fs
import std.io.file as files
import std.path as paths
import std.string as strings

function main(args)
  if len(args) != 1 then return 2 end if
  folder = args[0]
  workspace = try(projects.Workspace.load())
  if typeof(workspace) == "error" then print(workspace.message) return 1 end if
  if len(workspace.projects) == 0 then
    emptySaved = try(workspace.save())
    if typeof(emptySaved) == "error" then return 1 end if
    emptyLoaded = try(projects.Workspace.load())
    if typeof(emptyLoaded) == "error" or len(emptyLoaded.projects) != 0 or len(emptyLoaded.chats) != 0 then return 1 end if
  end if
  project = try(workspace.addProject(folder))
  if typeof(project) == "error" then print(project.message) return 1 end if
  stored = try(workspace.writeMemory(project.id, "A project note"))
  if typeof(stored) == "error" then print(stored.message) return 1 end if
  if workspace.readMemory(project.id) != "A project note" then return 1 end if
  file = try(workspace.readProjectFile(project.id, "notes.txt"))
  if typeof(file) == "error" or file != "Project file" then return 1 end if
  escaped = try(workspace.readProjectFile(project.id, "../outside.txt"))
  if typeof(escaped) != "error" then return 1 end if
  writtenFile = try(workspace.writeProjectFile(project.id, "created.txt", "Hello project"))
  if typeof(writtenFile) == "error" or workspace.readProjectFile(project.id, "created.txt") != "Hello project" then return 1 end if
  defaultRight = try(workspace.defaultPolicy.setTool("write_project_file", true))
  if typeof(defaultRight) == "error" then return 1 end if
  chat = try(workspace.newChat("Erster Chat", ""))
  if typeof(chat) == "error" then return 1 end if
  if chat.lastGenerationMs != -1 or chat.lastVoiceReplyMs != -1 then return 1 end if
  if not chat.policy.allows("write_project_file") then return 1 end if
  chat.policy.setTool("write_project_file", false)
  if not workspace.defaultPolicy.allows("write_project_file") then return 1 end if
  chat.lastTokensPerSecond = 37.5
  chat.lastGenerationMs = 2437
  chat.lastVoiceReplyMs = 754
  updated = try(workspace.save())
  if typeof(updated) == "error" then return 1 end if
  location = try(workspace.chatPath(chat.id))
  if typeof(location) == "error" then return 1 end if
  fs.writeAllText(location, "{\"version\":1,\"messages\":[{\"role\":\"user\",\"content\":\"Projekt Alpha\",\"mediaPaths\":[]}]}")
  found = workspace.searchChats(project.id, "Alpha", "")
  if typeof(found) == "error" or not strings.contains(found, "Projekt Alpha") then return 1 end if
  foundAgain = workspace.searchChats(project.id, "alpha", "")
  if foundAgain != found or workspace.searchCache.size != 1 then return error(1787, "search results were not cached") end if
  fs.writeAllText(location, "{\"version\":1,\"messages\":[{\"role\":\"user\",\"content\":\"Projekt Beta geändert\",\"mediaPaths\":[]}]}")
  updated = workspace.searchChats(project.id, "Beta", "")
  if not strings.contains(updated, "Projekt Beta geändert") or strings.contains(workspace.searchChats(project.id, "Alpha", ""), "Projekt Alpha") then return error(1787, "search cache did not observe a file change") end if
  fs.writeAllText(location, "{\"version\":1,\"messages\":[{\"role\":\"user\",\"content\":\"Projekt Alpha\",\"mediaPaths\":[]}]}")
  loaded = try(projects.Workspace.load())
  if typeof(loaded) == "error" or len(loaded.projects) != 1 or len(loaded.chats) != 1 then return 1 end if
  if loaded.chats[0].lastTokensPerSecond != 37.5 or loaded.chats[0].lastGenerationMs != 2437 or loaded.chats[0].lastVoiceReplyMs != 754 then return 1 end if
  if loaded.chats[0].policy.allows("write_project_file") or not loaded.defaultPolicy.allows("write_project_file") then return 1 end if
  if loaded.theme != "dark" or loaded.activeProjectId != project.id or loaded.activeChatId != chat.id then return 1 end if

  folderB = paths.join(folder, "Zielprojekt")
  made = files.createDirectory(folderB)
  other = workspace.addProject(folderB)
  workspace.activeProjectId = project.id
  workspace.activeChatId = chat.id
  renamed = workspace.renameChat(chat.id, "  Grüße aus dem Projekt  ")
  moved = workspace.moveChat(chat.id, other.id)
  if workspace.activeProjectId != other.id or workspace.activeChatId != chat.id then return 1 end if
  if strings.contains(workspace.searchChats(project.id, "Alpha", ""), "Projekt Alpha") then return 1 end if
  found = workspace.searchChats(other.id, "Alpha", "")
  if not strings.contains(found, "Grüße aus dem Projekt") or not strings.contains(found, "Projekt Alpha") then return 1 end if
  loaded = projects.Workspace.load()
  entry = loaded.findChat(chat.id)
  if entry.projectId != other.id or entry.lastTokensPerSecond != 37.5 or entry.lastGenerationMs != 2437 or entry.policy.allows("write_project_file") then return 1 end if

  staged = location + ".deleting"
  parked = files.atomicMove(location, staged, false)
  loaded = projects.Workspace.load()
  if not fs.isFile(location) or fs.exists(staged) or loaded.findChat(chat.id) is void then return 1 end if

  blocker = paths.join(workspace.root, "workspace.json.tmp")
  made = files.createDirectory(blocker)
  rejectedRename = try(workspace.renameChat(chat.id, "Should not persist"))
  rejectedMove = try(workspace.moveChat(chat.id, project.id))
  rejectedDelete = try(workspace.deleteChat(chat.id))
  cleared = files.removeDirectory(blocker)
  if typeof(rejectedRename) != "error" or typeof(rejectedMove) != "error" or typeof(rejectedDelete) != "error" then return 1 end if
  entry = workspace.findChat(chat.id)
  if entry.title != "Grüße aus dem Projekt" or entry.projectId != other.id or workspace.activeChatId != chat.id or not fs.isFile(location) or fs.exists(staged) then return 1 end if

  removedAssignment = workspace.moveChat(chat.id, "")
  if workspace.activeProjectId != "" or workspace.findChat(chat.id).projectId != "" then return 1 end if
  kept = workspace.newChat("Bleibt erhalten", "")
  deleted = workspace.deleteChat(chat.id)
  if fs.exists(location) or fs.exists(staged) or workspace.findChat(chat.id) is not void or workspace.activeChatId != kept.id then return 1 end if
  reloaded = projects.Workspace.load()
  if reloaded.findChat(chat.id) is not void or reloaded.activeChatId != kept.id then return 1 end if
  deleted = workspace.deleteChat(kept.id)
  if workspace.activeChatId != "" or len(workspace.chats) != 0 then return 1 end if
  print("projects ok")
  return 0
end function
