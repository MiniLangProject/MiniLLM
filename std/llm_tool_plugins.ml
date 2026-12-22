// SPDX-License-Identifier: Apache-2.0
package std.llm_tool_plugins

import std.string as strings

const WEB = "web_research"
const FILES = "project_files"
const WORK = "project_work"

function builtins()
  return [[WEB, "Webrecherche"], [FILES, "Projektdateien und Projektwissen"], [WORK, "Agentische Projektarbeit"]]
end function

function known(id)
  return id == WEB or id == FILES or id == WORK
end function

function group(tool)
  if tool == "web_search" or tool == "web_read" then return WEB end if
  if tool == "update_work_plan" or tool == "preview_project_edit" or tool == "apply_project_edit" or tool == "check_project_file" then return WORK end if
  if strings.startsWith(tool, "module_") or tool == "add_numbers" then return "" end if
  return FILES
end function
