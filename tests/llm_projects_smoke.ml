// SPDX-License-Identifier: Apache-2.0
import std.llm_projects as projects
import std.fs as fs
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
  chat = try(workspace.newChat("Erster Chat"))
  if typeof(chat) == "error" then return 1 end if
  if not chat.policy.allows("write_project_file") then return 1 end if
  chat.policy.setTool("write_project_file", false)
  if not workspace.defaultPolicy.allows("write_project_file") then return 1 end if
  chat.lastTokensPerSecond = 37.5
  updated = try(workspace.save())
  if typeof(updated) == "error" then return 1 end if
  location = try(workspace.chatPath(chat.id))
  if typeof(location) == "error" then return 1 end if
  fs.writeAllText(location, "{\"version\":1,\"messages\":[{\"role\":\"user\",\"content\":\"Projekt Alpha\",\"mediaPaths\":[]}]}")
  found = workspace.searchChats(project.id, "Alpha", "")
  if typeof(found) == "error" or not strings.contains(found, "Projekt Alpha") then return 1 end if
  loaded = try(projects.Workspace.load())
  if typeof(loaded) == "error" or len(loaded.projects) != 1 or len(loaded.chats) != 1 then return 1 end if
  if loaded.chats[0].lastTokensPerSecond != 37.5 then return 1 end if
  if loaded.chats[0].policy.allows("write_project_file") or not loaded.defaultPolicy.allows("write_project_file") then return 1 end if
  if loaded.theme != "dark" or loaded.activeProjectId != project.id or loaded.activeChatId != chat.id then return 1 end if
  print("projects ok")
  return 0
end function
