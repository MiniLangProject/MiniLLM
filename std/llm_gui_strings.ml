// SPDX-License-Identifier: Apache-2.0
package std.llm_gui_strings

function choose(language, english, german)
  if language == "de" then return german end if
  return english
end function
