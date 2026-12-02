// A manifest-installed MiniLang module runs through the bounded process protocol.
import std.llm_modules as modules
import std.string as strings

function main(args)
  if len(args) != 1 then return 2 end if
  installed = try(modules.install(args[0]))
  if typeof(installed) == "error" then print(installed.message) return 1 end if
  discovered = try(modules.loadInstalled())
  if typeof(discovered) == "error" or len(discovered) != 1 then return error(1789, "module discovery failed") end if
  if discovered[0].id != "text_stats" or discovered[0].tool("module_text_stats_analyze") is void then return error(1789, "module manifest failed") end if
  result = try(modules.run(discovered[0], "module_text_stats_analyze", "{\"text\":\"one two three\"}"))
  if typeof(result) == "error" then print(result.message) return 1 end if
  if not strings.contains(result, "Wörter: 3") or not strings.contains(result, "Zeichen: 13") then return error(1789, "module result failed") end if
  print "modules ok"
  return 0
end function
