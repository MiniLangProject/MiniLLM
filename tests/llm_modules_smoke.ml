// A manifest-installed MiniLang module runs through the bounded process protocol.
import std.llm_modules as modules
import std.llm_access as access
import std.llm_json as json
import std.string as strings

function main(args)
  if len(args) != 1 then return 2 end if
  installed = try(modules.install(args[0]))
  if typeof(installed) == "error" then print(installed.message) return 1 end if
  discovered = try(modules.loadInstalled())
  if typeof(discovered) == "error" or len(discovered) != 1 then return error(1789, "module discovery failed") end if
  if discovered[0].id != "text_stats" or discovered[0].tool("module_text_stats_analyze") is void then return error(1789, "module manifest failed") end if
  tool = "module_text_stats_analyze"
  policy = access.Policy.defaults()
  policy.setModule(installed.id, true)
  policy.setTool(tool, true)
  if policy.allowsModuleTool(installed.id, installed.revision, tool) then return error(1789, "legacy grant authorized a new installation") end if
  policy.setModuleTool(installed.id, installed.revision, tool, true)
  restored = access.Policy.fromJsonValue(json.parse(json.stringify(policy.toJsonValue())))
  if not restored.allowsModuleTool(installed.id, installed.revision, tool) then return error(1789, "versioned grant was not restored") end if
  replaced = modules.install(args[0])
  discovered = modules.loadInstalled()
  if len(discovered) != 1 or discovered[0].revision != replaced.revision or replaced.revision == installed.revision then return error(1789, "replacement did not publish a new revision") end if
  if restored.allowsModuleTool(replaced.id, replaced.revision, tool) then return error(1789, "replacement inherited the old grant") end if
  restored.setModuleTool(replaced.id, replaced.revision, tool, true)
  if not restored.allowsModuleTool(replaced.id, replaced.revision, tool) or restored.allowsModuleTool(installed.id, installed.revision, tool) then return error(1789, "replacement could not be approved independently") end if
  result = try(modules.run(discovered[0], tool, "{\"text\":\"one two three\"}"))
  if typeof(result) == "error" then print(result.message) return 1 end if
  if not strings.contains(result, "Wörter: 3") or not strings.contains(result, "Zeichen: 13") then return error(1789, "module result failed") end if
  print "modules ok"
  return 0
end function
