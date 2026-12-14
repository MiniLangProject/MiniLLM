// SPDX-License-Identifier: Apache-2.0
// Render chat Markdown as native Rich Edit paragraphs and tables.
package std.llm_markdown_rtf

import std.bytes as raw
import std.ds.list as lists
import std.math as math
import std.string as strings
import std.string_builder as builders

extern function _wide(codePage as u32, flags as u32, source as bytes, sourceSize as i32, target as bytes, capacity as i32) from "kernel32.dll" symbol "MultiByteToWideChar" returns i32

const NORMAL = "\\pard\\plain\\f0\\fs26 "
const CELL_BORDER = "\\brdrs\\brdrw10\\brdrcf1"
const FENCE = "```"

function _text(builder, value)
  if value == "" then return end if
  data = bytes(value)
  units = bytes(len(data) * 2)
  count = _wide(65001, 0, data, len(data), units, len(data))
  for i = 0 to count - 1
    code = raw.readU16LE(units, i * 2)
    if code == 9 then builder.appendString("\\tab ")
    else if code == 92 or code == 123 or code == 125 then builder.appendString("\\" + decode(bytes(1, code)))
    else if code >= 32 and code < 127 then builder.appendString(decode(bytes(1, code)))
    else if code >= 127 then
      if code > 32767 then code = code - 65536 end if
      builder.appendString("\\u" + str(code) + "?")
    end if
  end for
end function

function _inline(builder, value, depth)
  if depth >= 8 then _text(builder, value) return false end if
  markers = ["***", "**", "__", "~~", "*", "_", "`"]
  styles = ["\\b\\i", "\\b", "\\b", "\\strike", "\\i", "\\i", "\\f1"]
  n = len(value)
  i = 0
  start = 0
  changed = false
  while i < n
    if value[i] == "\\" and i + 1 < n and strings.contains("\\`*_{}[]()#+-.!|~>", value[i + 1]) then
      _text(builder, strings.substr(value, start, i - start))
      _text(builder, value[i + 1])
      i = i + 2
      start = i
      changed = true
      continue
    end if
    chosen = -1
    ending = -1
    if value[i] == "*" or value[i] == "_" or value[i] == "~" or value[i] == "`" then
      for j = 0 to len(markers) - 1
        mark = markers[j]
        size = len(mark)
        if strings.substr(value, i, size) != mark or i + size >= n then continue end if
        if value[i] == "_" and i > 0 and not strings.contains(" ([{", value[i - 1]) then continue end if
        next = strings.indexOf(value, mark, i + size)
        while next > i + size and value[next - 1] == "\\" and mark != "`"
          next = strings.indexOf(value, mark, next + size)
        end while
        if next <= i + size then continue end if
        content = strings.substr(value, i + size, next - i - size)
        if mark != "`" and strings.trim(content) != content then continue end if
        chosen = j
        ending = next
        break
      end for
    end if
    if chosen >= 0 then
      size = len(markers[chosen])
      _text(builder, strings.substr(value, start, i - start))
      inner = strings.substr(value, i + size, ending - i - size)
      builder.appendString("{" + styles[chosen] + " ")
      if markers[chosen] == "`" then _text(builder, inner)
      else _inline(builder, inner, depth + 1) end if
      builder.appendString("}")
      changed = true
      i = ending + size
      start = i
    else i = i + 1 end if
  end while
  _text(builder, strings.substr(value, start, n - start))
  return changed
end function

function _cells(text)
  text = strings.trim(text)
  size = len(text)
  if size == 0 then return end if
  result = lists.List.new()
  start = 0
  found = false
  if text[0] == "|" then
    start = 1
    found = true
  end if
  i = start
  code = false
  while i < size
    ch = text[i]
    if ch == "\\" and i + 1 < size then
      i = i + 2
      continue
    end if
    if ch == "`" then code = not code end if
    if ch == "|" and not code then
      result.add(strings.trim(strings.substr(text, start, i - start)))
      found = true
      start = i + 1
    end if
    i = i + 1
  end while
  if not found then return end if
  if start < size then result.add(strings.trim(strings.substr(text, start, size - start))) end if
  return result.toArray()
end function

function _alignment(cell)
  left = strings.startsWith(cell, ":")
  right = strings.endsWith(cell, ":")
  start = 0
  size = len(cell)
  if left then start = 1 end if
  if right then size = size - 1 end if
  if size <= start then return end if
  for i = start to size - 1
    if cell[i] != "-" then return end if
  end for
  if left and right then return "\\qc" end if
  if right then return "\\qr" end if
  return "\\ql"
end function

function _table(builder, lines, start, width)
  if start + 1 >= len(lines) then return start end if
  header = _cells(lines[start])
  if header is void or len(header) == 0 then return start end if
  rule = _cells(lines[start + 1])
  if rule is void or len(rule) != len(header) then return start end if
  cols = len(header)
  align = array(cols)
  weights = array(cols)
  for col = 0 to cols - 1
    align[col] = _alignment(rule[col])
    if align[col] is void then return start end if
    weights[col] = math.max(9, math.min(40, len(header[col])))
  end for
  rows = lists.List.new()
  rows.add(header)
  i = start + 2
  while i < len(lines)
    data = _cells(lines[i])
    if data is void or len(data) == 0 then break end if
    row = array(cols, "")
    for col = 0 to len(data) - 1
      if col < cols then row[col] = data[col]
      else row[cols - 1] = row[cols - 1] + " | " + data[col] end if
    end for
    for col = 0 to cols - 1
      weights[col] = math.max(weights[col], math.min(40, len(row[col])))
    end for
    rows.add(row)
    i = i + 1
  end while
  total = 0
  for col = 0 to cols - 1
    total = total + weights[col]
  end for
  bounds = array(cols)
  pos = 0
  // Leave room for cell padding even when the chat pane is narrow.
  width = math.max(cols * 600, width)
  for col = 0 to cols - 1
    pos = pos + weights[col]
    bounds[col] = (pos * width) div total
  end for
  for r = 0 to rows.len() - 1
    row = rows.get(r)
    builder.appendString("\\trowd\\trgaph105\\trleft0")
    for col = 0 to cols - 1
      builder.appendString("\\clbrdrt" + CELL_BORDER + "\\clbrdrl" + CELL_BORDER + "\\clbrdrb" + CELL_BORDER + "\\clbrdrr" + CELL_BORDER)
      builder.appendString("\\cellx" + str(bounds[col]))
    end for
    for col = 0 to cols - 1
      builder.appendString(NORMAL + "\\intbl" + align[col] + " ")
      if r == 0 then builder.appendString("{\\b ") end if
      _inline(builder, row[col], 0)
      if r == 0 then builder.appendString("}") end if
      builder.appendString("\\cell ")
    end for
    builder.appendString("\\row ")
  end for
  builder.appendString(NORMAL)
  return i
end function

function _heading(line)
  count = 0
  while count < len(line) and line[count] == "#" and count < 6
    count = count + 1
  end while
  if count > 0 and count < len(line) and line[count] == " " then return count end if
  return 0
end function

// Return void for plain text so the already streamed answer can stay in place.
function render(text, width)
  if text == "" then return end if
  clean = strings.replaceAll(strings.replaceAll(text, "\r\n", "\n"), "\r", "\n")
  lines = strings.split(clean, "\n")
  builder = builders.StringBuilder.withCapacity(len(text) + 256)
  builder.appendString("{\\rtf1\\ansi\\uc1\\deff0{\\fonttbl{\\f0 Segoe UI;}{\\f1 Consolas;}}{\\colortbl;\\red112\\green117\\blue123;}" + NORMAL)
  formatted = false
  inCode = false
  i = 0
  while i < len(lines)
    line = lines[i]
    trimmed = strings.trim(line)
    if strings.startsWith(trimmed, FENCE) then
      inCode = not inCode
      formatted = true
      i = i + 1
      continue
    end if
    if inCode then
      builder.appendString("{\\f1 ")
      _text(builder, line)
      builder.appendString("}")
    else
      next = _table(builder, lines, i, width)
      if next > i then
        formatted = true
        i = next
        continue
      end if
      h = _heading(trimmed)
      if h > 0 then
        builder.appendString("{\\b\\fs" + str(math.max(26, 42 - h * 3)) + " ")
        _inline(builder, strings.trim(strings.substr(trimmed, h, len(trimmed) - h)), 0)
        builder.appendString("}")
        formatted = true
      else if strings.startsWith(trimmed, "> ") then
        builder.appendString("{\\i\\li240 ")
        _inline(builder, strings.substr(trimmed, 2, len(trimmed) - 2), 0)
        builder.appendString("}")
        formatted = true
      else if strings.startsWith(trimmed, "- ") or strings.startsWith(trimmed, "* ") or strings.startsWith(trimmed, "+ ") then
        builder.appendString("\\u8226?  ")
        _inline(builder, strings.substr(trimmed, 2, len(trimmed) - 2), 0)
        formatted = true
      else
        changed = _inline(builder, line, 0)
        formatted = formatted or changed
      end if
    end if
    if i + 1 < len(lines) then builder.appendString("\\par " + NORMAL) end if
    i = i + 1
  end while
  if not formatted then return end if
  builder.appendString("}")
  return builder.toString()
end function
