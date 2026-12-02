// Chat permissions must survive JSON and keep paths within selected folders.
import std.llm_access as access
import std.llm_json as json
import std.fs as fs

function main(args)
  if len(args) != 1 then return 2 end if
  policy = access.Policy.defaults()
  if not policy.allows("read_project_file") or policy.allows("write_project_file") then return error(1788, "unsafe defaults") end if
  denied = try(policy.resolveFolderFile(0, "notes.txt", false))
  if typeof(denied) != "error" then return error(1788, "outside access without grant") end if
  added = try(policy.addFolder(args[0], true, false))
  if typeof(added) == "error" then return added end if
  enabledModule = try(policy.setModule("text_stats", true))
  if typeof(enabledModule) == "error" or not policy.allowsModule("text_stats") then return error(1788, "module permission failed") end if
  enabledTool = try(policy.setTool("module_text_stats_analyze", true))
  if typeof(enabledTool) == "error" or not policy.allows("module_text_stats_analyze") then return error(1788, "module tool permission failed") end if
  location = try(policy.resolveFolderFile(0, "notes.txt", false))
  if typeof(location) != "string" or not fs.isFile(location) then return error(1788, "allowed file inaccessible") end if
  escaped = try(policy.resolveFolderFile(0, "../secret.txt", false))
  if typeof(escaped) != "error" then return error(1788, "path traversal allowed") end if
  write = try(policy.resolveFolderFile(0, "notes.txt", true))
  if typeof(write) != "error" then return error(1788, "write without grant") end if
  if typeof(try(policy.resolveFolderFile(0, "CON.txt", false))) != "error" then return error(1788, "device name allowed") end if
  listed = try(policy.listFolder(0, ""))
  if typeof(listed) != "string" then return error(1788, "folder listing failed") end if
  serialized = try(json.stringify(policy.toJsonValue()))
  if typeof(serialized) == "error" then return serialized end if
  document = try(json.parse(serialized))
  restored = try(access.Policy.fromJsonValue(document))
  if typeof(restored) == "error" then return restored end if
  if not restored.allows("read_project_file") or restored.allows("write_project_file") or len(restored.folders) != 1 or not restored.allowsModule("text_stats") or not restored.allows("module_text_stats_analyze") then return error(1788, "permission restore failed") end if
  writable = access.Policy([], [], [])
  added = try(writable.addFolder(args[0], true, true))
  if typeof(added) == "error" then return added end if
  written = try(writable.writeFolderFile(0, "created.txt", "Created by MiniLLM"))
  if typeof(written) == "error" or writable.readFolderFile(0, "created.txt") != "Created by MiniLLM" then return error(1788, "allowed write failed") end if
  print "access ok"
  return 0
end function
