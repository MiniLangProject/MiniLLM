// SPDX-License-Identifier: Apache-2.0
// Offline Windows regression for WinHTTP input buffers and DPAPI key bytes.
import std.llm_remote as remote
import std.bytes as raw
import std.string as strings

function main(args)
  first = remote._httpText("X-Test: Grüße 😀")
  second = remote._httpText("POST")
  if raw.decodeUtf16Z(first) != "X-Test: Grüße 😀" or raw.decodeUtf16Z(second) != "POST" then return error(9101, "WinHTTP text changed") end if
  if len(second) != 10 or raw.readU16LE(second, 8) != 0 then return error(9101, "Missing terminator") end if
  invalid = "X-Test: value" + decode(bytes(1, 0)) + "hidden"
  if typeof(remote._httpText(invalid)) == "bytes" then return error(9101, "Embedded zero accepted") end if
  if typeof(try(remote.protectKey(invalid))) != "error" then return error(9101, "Invalid key accepted") end if
  sample = "dummy-ä-😀"
  if remote._unprotectKey(remote.protectKey(sample)) != sample then return error(9101, "Key changed") end if
  if raw.decodeUtf8(remote._utf8(sample, 2048)) != sample then return error(9101, "Wrong payload bytes") end if
  if typeof(try(remote.protectKey(strings.repeat("x", 2048)))) != "error" then return error(9101, "Oversize key accepted") end if
  print "Remote text and key round-trip passed"
  return 0
end function
