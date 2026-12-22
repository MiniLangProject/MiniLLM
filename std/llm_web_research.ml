// SPDX-License-Identifier: Apache-2.0
package std.llm_web_research

import std.llm_remote as transport
import std.llm_json as json
import std.bytes as raw
import std.string as strings
import std.process as process
import std.math as math

function _bad(message)
  return error(1805, message)
end function

function _request(route, request)
  key = process.environment("TAVILY_API_KEY")
  if typeof(key) != "string" or strings.trim(key) == "" then return _bad("Webrecherche benötigt TAVILY_API_KEY.") end if
  for i = 0 to len(key) - 1
    if not strings.contains("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_-", key[i]) then return _bad("Ungültiger Tavily-API-Schlüssel.") end if
  end for
  payload = try(json.stringify(request))
  if typeof(payload) == "error" then return payload end if
  client = transport.RemoteSession.create()
  defer client.close()
  client.configure(15000, [])
  // Both operations use the configured search service. Never connect to a
  // model-supplied host or forward the service key to a result URL.
  started = try(client.postJson(transport.Endpoint("api.tavily.com", 443, route, true), key, payload, "application/json"))
  if typeof(started) == "error" then return started end if
  body = try(client.readBody(524288))
  if typeof(body) == "error" then return body end if
  document = try(json.parse(body))
  if typeof(document) == "error" then return document end if
  results = json.get(document, "results")
  if results is void or results.kind != "array" then return _bad("Die Websuche lieferte keine gültigen Treffer.") end if
  return results.arrayItems
end function

function search(query)
  if typeof(query) != "string" or len(strings.trim(query)) == 0 or len(query) > 400 then return _bad("Bitte eine Suchanfrage mit 1 bis 400 Zeichen angeben.") end if
  return _request("/search", json.object(["query", "max_results", "search_depth"], [json.string(query), json.number(4), json.string("basic")]))
end function

function read(url)
  return _request("/extract", json.object(["urls", "format"], [json.array([json.string(url)]), json.string("text")]))
end function

function field(record, key)
  value = json.get(record, key)
  if value is void or value.kind != "string" then return "" end if
  return value.stringValue
end function

function excerpt(value, maximum)
  if len(value) <= maximum then return value end if
  data = bytes(value)
  endAt = math.min(maximum, len(data) - 1)
  while endAt > 0 and (data[endAt] & 192) == 128
    endAt -= 1
  end while
  return raw.decodeUtf8OrError(slice(data, 0, endAt))
end function
