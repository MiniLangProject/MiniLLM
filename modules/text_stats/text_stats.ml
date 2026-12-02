// SPDX-License-Identifier: Apache-2.0
// Example native MiniLLM module. Usage: text_stats.exe request.json response.json
import std.llm_json as json
import std.fs as fs

function main(args)
  if len(args) != 2 then return 2 end if
  source = try(fs.readAllText(args[0]))
  if typeof(source) == "error" then return 1 end if
  request = try(json.parse(source))
  if typeof(request) == "error" or request.kind != "object" then return 1 end if
  tool = json.get(request, "tool")
  arguments = json.get(request, "arguments")
  if tool is void or tool.kind != "string" or tool.stringValue != "module_text_stats_analyze" or arguments is void or arguments.kind != "object" then return 1 end if
  value = json.get(arguments, "text")
  if value is void or value.kind != "string" then return 1 end if
  content = value.stringValue
  words = 0
  inside = false
  if len(content) > 0 then
    for i = 0 to len(content) - 1
      c = content[i]
      space = c == " " or c == "\t" or c == "\r" or c == "\n"
      if space then inside = false
      else
        if not inside then words = words + 1 end if
        inside = true
      end if
    end for
  end if
  result = "Wörter: " + str(words) + "; Zeichen: " + str(len(content))
  output = try(json.stringify(json.object(["result"], [json.string(result)])))
  if typeof(output) == "error" then return 1 end if
  written = try(fs.writeAllText(args[1], output))
  if typeof(written) == "error" then return 1 end if
  return 0
end function
