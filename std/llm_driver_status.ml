// SPDX-License-Identifier: Apache-2.0
package std.llm_driver_status

#if TARGET_OS == "windows"
extern function _status(backend as i32) from "MiniLLMDrivers.dll" symbol "MiniLLMDriverStatus" returns i32
#else
extern function _status(backend as i32) from "$ORIGIN/libminillm_drivers.so" symbol "MiniLLMDriverStatus" returns i32
#endif

function require(backend, label)
  status = _status(backend)
  if status == 0 then return error(1793, label + " driver library could not be loaded") end if
  if status != 1 then return error(1793, label + " driver is missing required functions") end if
  return true
end function
