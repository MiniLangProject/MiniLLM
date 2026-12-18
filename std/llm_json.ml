// SPDX-License-Identifier: Apache-2.0
// Adapted from MiniXTerminators/src/json.ml for std.llm settings and tool schemas.

//! Provides LLM JSON facilities for this project.

package std.llm_json

import std.ds.list as list
import std.string as str
import std.bytes as raw
import std.string_builder as sb

/// Represents the json value data used by the LLM JSON module.
struct JsonValue
  /// Stores the kind value associated with json value.
  kind
  /// Stores the string value value associated with json value.
  stringValue
  /// Stores the number value value associated with json value.
  numberValue
  /// Stores the bool value value associated with json value.
  boolValue
  /// Stores the array items value associated with json value.
  arrayItems
  /// Stores the object keys value associated with json value.
  objectKeys
  /// Stores the object values value associated with json value.
  objectValues
end struct

/// Represents the parser data used by the LLM JSON module.
struct Parser
  /// Stores the text value associated with parser.
  text
  /// Stores the pos value associated with parser.
  pos
  /// Stores the failed value associated with parser.
  failed
  /// Stores the message value associated with parser.
  message
  sourceBytes
end struct

/// Performs the value operation for the LLM JSON module.
/// @param kind kind value consumed by this operation.
/// @param s s value consumed by this operation.
/// @param n n value consumed by this operation.
/// @param b b value consumed by this operation.
/// @param items Items consumed or updated by the operation.
/// @param keys keys value consumed by this operation.
/// @param vals vals value consumed by this operation.
function value(kind, s, n, b, items, keys, vals)
  return JsonValue(kind, s, n, b, items, keys, vals)
end function

/// Performs the null operation for the LLM JSON module.
function null() return value("null", "", 0, false, [], [], []) end function
/// Performs the string operation for the LLM JSON module.
/// @param s s value consumed by this operation.
function string(s) return value("string", s, 0, false, [], [], []) end function
/// Performs the number operation for the LLM JSON module.
/// @param n n value consumed by this operation.
function number(n) return value("number", "", n, false, [], [], []) end function
/// Performs the bool operation for the LLM JSON module.
/// @param v v value consumed by this operation.
function bool(v) return value("bool", "", 0, v, [], [], []) end function
/// Performs the array operation for the LLM JSON module.
/// @param items Items consumed or updated by the operation.
function array(items) return value("array", "", 0, false, items, [], []) end function
/// Performs the object operation for the LLM JSON module.
/// @param keys keys value consumed by this operation.
/// @param vals vals value consumed by this operation.
function object(keys, vals) return value("object", "", 0, false, [], keys, vals) end function

/// Performs the parser operation for the LLM JSON module.
/// @param text Text consumed by the operation.
function parser(text)
  return Parser(text, 0, false, "", bytes(text))
end function

/// Returns whether digit satisfies the required condition.
/// @param ch ch value consumed by this operation.
function isDigit(ch)
  return str.contains("0123456789", ch)
end function

/// Returns whether hex satisfies the required condition.
/// @param ch ch value consumed by this operation.
function isHex(ch)
  return str.contains("0123456789abcdefABCDEF", ch)
end function

/// Performs the atEnd operation for the LLM JSON module.
/// @param p p value consumed by this operation.
function atEnd(p)
  return p.pos >= len(p.text)
end function

/// Performs the peek operation for the LLM JSON module.
/// @param p p value consumed by this operation.
function peek(p)
  if atEnd(p) then return "" end if
  return p.text[p.pos]
end function

/// Performs the advance operation for the LLM JSON module.
/// @param p p value consumed by this operation.
function advance(p)
  ch = peek(p)
  p.pos = p.pos + 1
  return ch
end function

/// Updates error maintained by the LLM JSON module.
/// @param p p value consumed by this operation.
/// @param msg msg value consumed by this operation.
function setError(p, msg)
  if p.failed == false then
    p.failed = true
    p.message = msg
  end if
  return
end function

/// Performs the skipWhitespace operation for the LLM JSON module.
/// @param p p value consumed by this operation.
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

/// Performs the lineCol operation for the LLM JSON module.
/// @param text Text consumed by the operation.
/// @param pos pos value consumed by this operation.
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

/// Parses error for the LLM JSON workflow.
/// @param p p value consumed by this operation.
function parseError(p)
  return error(9100, p.message + " at " + lineCol(p.text, p.pos))
end function

/// Performs the expect operation for the LLM JSON module.
/// @param p p value consumed by this operation.
/// @param ch ch value consumed by this operation.
/// @param msg msg value consumed by this operation.
function expect(p, ch, msg)
  if peek(p) != ch then
    setError(p, msg)
    return false
  end if
  p.pos = p.pos + 1
  return true
end function

function _hexEscape(p)
  if p.pos + 4 > len(p.text) then return -1 end if
  scalar = 0
  for i = 0 to 3
    digit = str.indexOf("0123456789abcdef", str.toLowerAscii(advance(p)), 0)
    if digit < 0 then return -1 end if
    scalar = scalar * 16 + digit
  end for
  return scalar
end function

function _escapedScalar(p)
  scalar = _hexEscape(p)
  if scalar < 0 then return -1 end if
  if scalar >= 0xD800 and scalar <= 0xDBFF then
    if advance(p) != "\\" or advance(p) != "u" then return -1 end if
    low = _hexEscape(p)
    if low < 0xDC00 or low > 0xDFFF then return -1 end if
    return 0x10000 + (scalar - 0xD800) * 1024 + low - 0xDC00
  end if
  if scalar >= 0xDC00 and scalar <= 0xDFFF then return -1 end if
  return scalar
end function

function _scalarText(scalar)
  value = bytes(4)
  size = 1
  if scalar <= 0x7F then value[0] = scalar
  else if scalar <= 0x7FF then
    value[0] = 0xC0 | (scalar >> 6)
    value[1] = 0x80 | (scalar & 63)
    size = 2
  else if scalar <= 0xFFFF then
    value[0] = 0xE0 | (scalar >> 12)
    value[1] = 0x80 | ((scalar >> 6) & 63)
    value[2] = 0x80 | (scalar & 63)
    size = 3
  else
    value[0] = 0xF0 | (scalar >> 18)
    value[1] = 0x80 | ((scalar >> 12) & 63)
    value[2] = 0x80 | ((scalar >> 6) & 63)
    value[3] = 0x80 | (scalar & 63)
    size = 4
  end if
  return raw.decodeUtf8(slice(value, 0, size))
end function

/// Parses string value for the LLM JSON workflow.
/// @param p p value consumed by this operation.
function parseStringValue(p)
  if expect(p, "\"", "expected string") == false then return end if
  result = sb.StringBuilder.withCapacity(32)
  while atEnd(p) == false
    ch = advance(p)
    if ch == "\"" then
      return string(result.toString())
    end if
    if ch == "\\" then
      if atEnd(p) then
        setError(p, "unterminated escape sequence")
        return
      end if
      esc = advance(p)
      if esc == "\"" then result.appendString("\"")
      else if esc == "\\" then result.appendString("\\")
      else if esc == "/" then result.appendString("/")
      else if esc == "b" then result.appendString(_scalarText(8))
      else if esc == "f" then result.appendString(_scalarText(12))
      else if esc == "n" then result.appendString("\n")
      else if esc == "r" then result.appendString("\r")
      else if esc == "t" then result.appendString("\t")
      else if esc == "u" then
        scalar = _escapedScalar(p)
        if scalar < 0 then setError(p, "invalid Unicode escape") return end if
        result.appendString(_scalarText(scalar))
      else
        setError(p, "invalid escape sequence")
        return
      end if
    else
      if p.sourceBytes[p.pos - 1] < 32 then
        setError(p, "unescaped control character")
        return
      end if
      result.appendString(ch)
    end if
  end while
  setError(p, "unterminated string")
  return
end function

/// Performs the matchLiteral operation for the LLM JSON module.
/// @param p p value consumed by this operation.
/// @param lit lit value consumed by this operation.
function matchLiteral(p, lit)
  n = len(lit)
  if p.pos + n > len(p.text) then return false end if
  if str.substr(p.text, p.pos, n) != lit then return false end if
  p.pos = p.pos + n
  return true
end function

/// Parses number value for the LLM JSON workflow.
/// @param p p value consumed by this operation.
function parseNumberValue(p)
  start = p.pos
  if peek(p) == "-" then p.pos = p.pos + 1 end if
  digits = 0
  while atEnd(p) == false and isDigit(peek(p))
    p.pos = p.pos + 1
    digits = digits + 1
  end while
  if digits == 0 then
    setError(p, "expected number digits")
    return
  end if
  if peek(p) == "." then
    p.pos = p.pos + 1
    frac = 0
    while atEnd(p) == false and isDigit(peek(p))
      p.pos = p.pos + 1
      frac = frac + 1
    end while
    if frac == 0 then
      setError(p, "expected fractional digits")
      return
    end if
  end if
  ch = peek(p)
  if ch == "e" or ch == "E" then
    p.pos = p.pos + 1
    sign = peek(p)
    if sign == "+" or sign == "-" then p.pos = p.pos + 1 end if
    exp = 0
    while atEnd(p) == false and isDigit(peek(p))
      p.pos = p.pos + 1
      exp = exp + 1
    end while
    if exp == 0 then
      setError(p, "expected exponent digits")
      return
    end if
  end if
  raw = str.substr(p.text, start, p.pos - start)
  n = toNumber(raw)
  if typeof(n) == "void" then
    setError(p, "invalid number")
    return
  end if
  return number(n)
end function

/// Parses array value for the LLM JSON workflow.
/// @param p p value consumed by this operation.
function parseArrayValue(p, depth = 0)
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

/// Parses object value for the LLM JSON workflow.
/// @param p p value consumed by this operation.
function parseObjectValue(p, depth = 0)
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

/// Parses value for the LLM JSON workflow.
/// @param p p value consumed by this operation.
function parseValue(p, depth = 0)
  if depth > 64 then
    setError(p, "JSON nesting exceeds 64 levels")
    return
  end if
  skipWhitespace(p)
  ch = peek(p)
  if ch == "\"" then return parseStringValue(p) end if
  if ch == "{" then return parseObjectValue(p, depth) end if
  if ch == "[" then return parseArrayValue(p, depth) end if
  if ch == "-" or isDigit(ch) then return parseNumberValue(p) end if
  if matchLiteral(p, "true") then return bool(true) end if
  if matchLiteral(p, "false") then return bool(false) end if
  if matchLiteral(p, "null") then return null() end if
  setError(p, "expected JSON value")
  return
end function

/// Parses parse for the LLM JSON workflow.
/// @param text Text consumed by the operation.
function parse(text)
  if typeof(text) != "string" then return error(9100, "parse: expected string") end if
  p = parser(text)
  v = parseValue(p)
  if p.failed then return parseError(p) end if
  skipWhitespace(p)
  if p.pos != len(p.text) then
    setError(p, "unexpected trailing characters")
    return parseError(p)
  end if
  return v
end function

/// Returns get maintained by the LLM JSON module.
/// @param obj obj value consumed by this operation.
/// @param key key value consumed by this operation.
function get(obj, key)
  if obj is not JsonValue then return end if
  if obj.kind != "object" then return end if
  if len(obj.objectKeys) <= 0 then return end if
  for i = 0 to len(obj.objectKeys) - 1
    if obj.objectKeys[i] == key then return obj.objectValues[i] end if
  end for
  return
end function

/// Returns whether has is available.
/// @param obj obj value consumed by this operation.
/// @param key key value consumed by this operation.
function has(obj, key)
  return typeof(get(obj, key)) != "void"
end function

/// Performs the at operation for the LLM JSON module.
/// @param v v value consumed by this operation.
/// @param index Zero-based index of the affected item.
function at(v, index)
  if v is not JsonValue then return end if
  if v.kind != "array" then return end if
  if index < 0 or index >= len(v.arrayItems) then return end if
  return v.arrayItems[index]
end function

/// Performs the asString operation for the LLM JSON module.
/// @param v v value consumed by this operation.
/// @param fallback Value returned when no explicit result is available.
function asString(v, fallback)
  if v is JsonValue and v.kind == "string" then return v.stringValue end if
  return fallback
end function

/// Performs the asNumber operation for the LLM JSON module.
/// @param v v value consumed by this operation.
/// @param fallback Value returned when no explicit result is available.
function asNumber(v, fallback)
  if v is JsonValue and v.kind == "number" then return v.numberValue end if
  return fallback
end function

/// Performs the asBool operation for the LLM JSON module.
/// @param v v value consumed by this operation.
/// @param fallback Value returned when no explicit result is available.
function asBool(v, fallback)
  if v is JsonValue and v.kind == "bool" then return v.boolValue end if
  return fallback
end function

/// Performs the lenOf operation for the LLM JSON module.
/// @param v v value consumed by this operation.
function lenOf(v)
  if v is not JsonValue then return 0 end if
  if v.kind == "array" then return len(v.arrayItems) end if
  if v.kind == "object" then return len(v.objectKeys) end if
  return 0
end function

/// Serialize JsonValue objects used by chat persistence and tool arguments.
function stringify(v)
  if v is not JsonValue then return error(9100, "stringify: expected JsonValue") end if
  if v.kind == "null" then return "null" end if
  if v.kind == "bool" then
    if v.boolValue then return "true" end if
    return "false"
  end if
  if v.kind == "number" then
    output = str(v.numberValue)
    if str.endsWith(output, ".") then output = output + "0" end if
    return output
  end if
  if v.kind == "string" then return quote(v.stringValue) end if
  if v.kind == "array" then
    output = "["
    if len(v.arrayItems) > 0 then
      for i = 0 to len(v.arrayItems) - 1
        if i > 0 then output = output + "," end if
        item = try(stringify(v.arrayItems[i]))
        if typeof(item) == "error" then return item end if
        output = output + item
      end for
    end if
    return output + "]"
  end if
  if v.kind == "object" then
    output = "{"
    if len(v.objectKeys) > 0 then
      for i = 0 to len(v.objectKeys) - 1
        if i > 0 then output = output + "," end if
        item = try(stringify(v.objectValues[i]))
        if typeof(item) == "error" then return item end if
        output = output + quote(v.objectKeys[i]) + ":" + item
      end for
    end if
    return output + "}"
  end if
  return error(9100, "stringify: unknown JSON kind")
end function

function quote(value)
  if typeof(value) != "string" then return error(9100, "quote: expected string") end if
  output = sb.StringBuilder.new()
  output.appendString("\"")
  data = bytes(value)
  if len(value) > 0 then
  for i = 0 to len(value) - 1
    ch = value[i]
    if ch == "\"" then output.appendString("\\\"")
    else if ch == "\\" then output.appendString("\\\\")
    else if ch == "\n" then output.appendString("\\n")
    else if ch == "\r" then output.appendString("\\r")
    else if ch == "\t" then output.appendString("\\t")
    else if data[i] < 32 then
      hex = "0123456789abcdef"
      output.appendString("\\u00" + hex[data[i] >> 4] + hex[data[i] & 15])
    else output.appendString(ch)
    end if
  end for
  end if
  output.appendString("\"")
  return output.toString()
end function
