// JSON interoperability and the ordered tool-argument representation.
import std.llm_json as json
import std.string as strings

function main(args)
  document = json.parse("{\"title\":\"caf\\u00e9 \\ud83d\\ude00\",\"controls\":\"\\b\\f\\u0000\",\"repeat\":1,\"repeat\":2}")
  if json.get(document, "title").stringValue != "café 😀" then return error(9100, "Unicode escapes were decoded incorrectly") end if
  controls = bytes(json.get(document, "controls").stringValue)
  if len(controls) != 3 or controls[0] != 8 or controls[1] != 12 or controls[2] != 0 then return error(9100, "control escapes were decoded incorrectly") end if
  encoded = json.stringify(document)
  roundTrip = json.parse(encoded)
  if len(roundTrip.objectKeys) != 4 or roundTrip.objectValues[2].numberValue != 1 or roundTrip.objectValues[3].numberValue != 2 then return error(9100, "object order or duplicate keys were lost") end if
  if json.get(roundTrip, "controls").stringValue != json.get(document, "controls").stringValue then return error(9100, "control characters did not round-trip") end if
  malformed = ["\"\\ud800\"", "\"raw\tcontrol\"", "01", "1e", strings.repeat("[", 129) + "0" + strings.repeat("]", 129)]
  for i = 0 to len(malformed) - 1
    result = try(json.parse(malformed[i]))
    if typeof(result) != "error" then return error(9100, "malformed JSON was accepted") end if
  end for
  print "JSON round-trip ok"
  return 0
end function
