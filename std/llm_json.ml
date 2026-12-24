// SPDX-License-Identifier: Apache-2.0
// Adapted from MiniXTerminators/src/json.ml for std.llm settings and tool schemas.


package std.llm_json

import std.ds.list as list
import std.json as strict
import std.string as str
import std.string_builder as sb

// Retain object order and duplicate keys so tool argument validation can reject duplicates.
struct JsonValue
  kind
  stringValue
  numberValue
  boolValue
  arrayItems
  objectKeys
  objectValues
end struct

const MAX_DEPTH = 128

struct Parser
  text
  raw
  pos
  failed
  message
end struct

function value(kind, s, n, b, items, keys, vals)
  return JsonValue(kind, s, n, b, items, keys, vals)
end function

function null() return value("null", "", 0, false, [], [], []) end function
function string(s) return value("string", s, 0, false, [], [], []) end function
function number(n) return value("number", "", n, false, [], [], []) end function
function bool(v) return value("bool", "", 0, v, [], [], []) end function
function array(items) return value("array", "", 0, false, items, [], []) end function
function object(keys, vals) return value("object", "", 0, false, [], keys, vals) end function

function parser(text)
  return Parser(text, bytes(text), 0, false, "")
end function

function isDigit(ch)
  return str.contains("0123456789", ch)
end function

function atEnd(p)
  return p.pos >= len(p.text)
end function

function peek(p)
  if atEnd(p) then return "" end if
  return p.text[p.pos]
end function

function setError(p, msg)
  if p.failed == false then
    p.failed = true
    p.message = msg
  end if
  return
end function

function skipWhitespace(p)
  while atEnd(p) == false
    ch = peek(p)
    if ch == " " or ch == "\t" or ch == "\r" or ch == "\n" then
      p.pos = p.pos + 1
    else
      return
    end if
  end while
end function

function lineCol(text, pos)
  line = 1
  col = 1
  i = 0
  while i < pos and i < len(text)
    if text[i] == "\n" then
      line = line + 1
      col = 1
    else
      col = col + 1
    end if
    i = i + 1
  end while
  return "line " + line + ", col " + col
end function

function parseError(p)
  return error(9100, p.message + " at " + lineCol(p.text, p.pos))
end function

function expect(p, ch, msg)
  if peek(p) != ch then
    setError(p, msg)
    return false
  end if
  p.pos = p.pos + 1
  return true
end function

function parseStringValue(p)
  start = p.pos
  if not expect(p, "\"", "expected string") then return end if
  needsDecoding = false
  while not atEnd(p)
    code = p.raw[p.pos]
    p.pos = p.pos + 1
    if code == 34 then
      if not needsDecoding then return string(str.substr(p.text, start + 1, p.pos - start - 2)) end if
      decoded = try(strict.parse(str.substr(p.text, start, p.pos - start)))
      if typeof(decoded) == "error" then setError(p, decoded.message) return end if
      return string(decoded)
    end if
    if code < 32 then setError(p, "control character in string") return end if
    if code == 92 then
      needsDecoding = true
      if not atEnd(p) then p.pos = p.pos + 1 end if
    else if code >= 128 then needsDecoding = true end if
  end while
  setError(p, "unterminated string")
end function

function matchLiteral(p, lit)
  n = len(lit)
  if p.pos + n > len(p.text) then return false end if
  if str.substr(p.text, p.pos, n) != lit then return false end if
  p.pos = p.pos + n
  return true
end function

function parseNumberValue(p)
  start = p.pos
  while not atEnd(p) and str.contains("0123456789.eE+-", peek(p))
    p.pos = p.pos + 1
  end while
  decoded = try(strict.parse(str.substr(p.text, start, p.pos - start)))
  if typeof(decoded) == "error" then setError(p, decoded.message) return end if
  return number(decoded)
end function

function parseArrayValue(p, depth)
  expect(p, "[", "expected array")
  items = list.List.new()
  skipWhitespace(p)
  if peek(p) == "]" then
    p.pos = p.pos + 1
    return array(items.toArray())
  end if
  while p.failed == false
    item = parseValue(p, depth + 1)
    if p.failed then return end if
    items.add(item)
    skipWhitespace(p)
    ch = peek(p)
    if ch == "]" then
      p.pos = p.pos + 1
      return array(items.toArray())
    end if
    if ch != "," then
      setError(p, "expected ',' or ']'")
      return
    end if
    p.pos = p.pos + 1
    skipWhitespace(p)
  end while
  return
end function

function parseObjectValue(p, depth)
  expect(p, "{", "expected object")
  keys = list.List.new()
  vals = list.List.new()
  skipWhitespace(p)
  if peek(p) == "}" then
    p.pos = p.pos + 1
    return object(keys.toArray(), vals.toArray())
  end if
  while p.failed == false
    key = parseStringValue(p)
    if p.failed then return end if
    skipWhitespace(p)
    if expect(p, ":", "expected ':' after object key") == false then return end if
    skipWhitespace(p)
    val = parseValue(p, depth + 1)
    if p.failed then return end if
    keys.add(key.stringValue)
    vals.add(val)
    skipWhitespace(p)
    ch = peek(p)
    if ch == "}" then
      p.pos = p.pos + 1
      return object(keys.toArray(), vals.toArray())
    end if
    if ch != "," then
      setError(p, "expected ',' or '}'")
      return
    end if
    p.pos = p.pos + 1
    skipWhitespace(p)
  end while
  return
end function

function parseValue(p, depth)
  skipWhitespace(p)
  ch = peek(p)
  if ch == "\"" then return parseStringValue(p) end if
  if ch == "{" or ch == "[" then
    if depth >= MAX_DEPTH then setError(p, "maximum JSON nesting depth exceeded") return end if
    if ch == "{" then return parseObjectValue(p, depth) end if
    return parseArrayValue(p, depth)
  end if
  if ch == "-" or isDigit(ch) then return parseNumberValue(p) end if
  if matchLiteral(p, "true") then return bool(true) end if
  if matchLiteral(p, "false") then return bool(false) end if
  if matchLiteral(p, "null") then return null() end if
  setError(p, "expected JSON value")
  return
end function

function parse(text)
  if typeof(text) != "string" then return error(9100, "parse: expected string") end if
  p = parser(text)
  v = parseValue(p, 0)
  if p.failed then return parseError(p) end if
  skipWhitespace(p)
  if p.pos != len(p.text) then
    setError(p, "unexpected trailing characters")
    return parseError(p)
  end if
  return v
end function

function get(obj, key)
  if obj is not JsonValue then return end if
  if obj.kind != "object" then return end if
  if len(obj.objectKeys) <= 0 then return end if
  for i = 0 to len(obj.objectKeys) - 1
    if obj.objectKeys[i] == key then return obj.objectValues[i] end if
  end for
  return
end function

function has(obj, key)
  return typeof(get(obj, key)) != "void"
end function

function at(v, index)
  if v is not JsonValue then return end if
  if v.kind != "array" then return end if
  if index < 0 or index >= len(v.arrayItems) then return end if
  return v.arrayItems[index]
end function

function asString(v, fallback)
  if v is JsonValue and v.kind == "string" then return v.stringValue end if
  return fallback
end function

function asNumber(v, fallback)
  if v is JsonValue and v.kind == "number" then return v.numberValue end if
  return fallback
end function

function asBool(v, fallback)
  if v is JsonValue and v.kind == "bool" then return v.boolValue end if
  return fallback
end function

function lenOf(v)
  if v is not JsonValue then return 0 end if
  if v.kind == "array" then return len(v.arrayItems) end if
  if v.kind == "object" then return len(v.objectKeys) end if
  return 0
end function

function stringify(v)
  output = sb.StringBuilder.new()
  _writeValue(output, v, 0)
  return output.toString()
end function

function _writeValue(output, v, depth)
  if v is not JsonValue then return error(9100, "stringify: expected JsonValue") end if
  if v.kind == "null" then output.appendString("null") return end if
  if v.kind == "bool" then output.appendString(strict.stringify(v.boolValue)) return end if
  if v.kind == "number" then output.appendString(strict.stringify(v.numberValue)) return end if
  if v.kind == "string" then output.appendString(quote(v.stringValue)) return end if
  if depth >= MAX_DEPTH then return error(9100, "maximum JSON nesting depth exceeded") end if
  if v.kind == "array" then
    output.appendString("[")
    if len(v.arrayItems) > 0 then
      for i = 0 to len(v.arrayItems) - 1
        if i > 0 then output.appendString(",") end if
        _writeValue(output, v.arrayItems[i], depth + 1)
      end for
    end if
    output.appendString("]")
    return
  end if
  if v.kind == "object" then
    output.appendString("{")
    if len(v.objectKeys) > 0 then
      for i = 0 to len(v.objectKeys) - 1
        if i > 0 then output.appendString(",") end if
        output.appendString(quote(v.objectKeys[i]))
        output.appendString(":")
        _writeValue(output, v.objectValues[i], depth + 1)
      end for
    end if
    output.appendString("}")
    return
  end if
  return error(9100, "stringify: unknown JSON kind")
end function

function quote(value)
  if typeof(value) != "string" then return error(9100, "quote: expected string") end if
  return strict.stringify(value)
end function
