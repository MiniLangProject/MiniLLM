// SPDX-License-Identifier: Apache-2.0
// Run with a small supported text GGUF, followed by one or more IDs from --devices.
import std.llm as llm

function check(condition, message)
  if not condition then return error(1, message) end if
  return true
end function

function turn(model)
  session = model.newSession(256)
  output = try(session.generate("<|im_start|>user\nSay hello.<|im_end|>\n<|im_start|>assistant\n", 8))
  used = session.executionBackend()
  session.close()
  if typeof(output) == "error" then return output end if
  print model.execution().deviceId + " " + used + " " + output
  return check(len(output) > 0, "Empty generation")
end function

function run(args)
  model = llm.Model.open(args[0], false, -1, "cpu")
  result = turn(model)
  if len(args) > 1 then
    for i = 1 to len(args) - 1
      selected = model.selectDevice("auto", args[i])
      valid = check(selected.deviceId == args[i] and selected.fallbackReason == "", "Explicit device was replaced")
      previous = model.handle
      repeated = model.selectDevice("auto", args[i])
      valid = check(model.handle == previous, "Unchanged selection reloaded the model")
      result = turn(model)
      selected = model.selectDevice("cpu", "")
      valid = check(selected.backend == "cpu", "Switch back to CPU failed")
      result = turn(model)
    end for
  end if
  unsupported = try(model.selectDevice("vulkan", "vulkan:999999"))
  valid = check(typeof(unsupported) == "error" and model.execution().backend == "cpu", "Invalid explicit selection modified the model")
  model.close()
  automatic = llm.Model.open(args[0])
  state = automatic.execution()
  print "auto " + state.deviceId + " " + state.fallbackReason
  result = turn(automatic)
  automatic.close()
  return true
end function

function main(args)
  if len(args) == 0 then print "Expected a GGUF path and optional GPU device IDs" return 2 end if
  result = try(run(args))
  if typeof(result) == "error" then print result.message return 1 end if
  return 0
end function
