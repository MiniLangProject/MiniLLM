// SPDX-License-Identifier: Apache-2.0
package std.llm_setup

import std.llm_generation as generation
import std.llm_asset_download as assets

function install(key, events = void, stop = void)
  model = generation.find(key)
  if model is void or len(model.assets) == 0 then return error(1807, "Modell-Plugin ohne Downloadangaben: " + key) end if
  folder = generation.directory()
  for each asset in model.assets
    installed = try(assets.download(asset, folder, events, stop))
    if typeof(installed) == "error" then return installed end if
  end for
  return folder
end function
