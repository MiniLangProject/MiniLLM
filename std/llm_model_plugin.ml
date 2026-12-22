// SPDX-License-Identifier: Apache-2.0
package std.llm_model_plugin

import std.fs as fs
import std.path as paths

const API_VERSION = 1

// Model-specific hooks are shared by GGUF preview and actual inference.
struct Loader
  architecture
  name
  recognize
  readDecoder
  openGraph
  recurrent
  media
  projectorKey
  projectorFlag
  projectorType
  projectorDimension
  openProjector
end struct

function textLoader(architecture, name, decoder, graph = void, recurrent = false)
  return Loader(architecture, name, void, decoder, graph, recurrent, "", "", "", "", "", void)
end function

struct Preset
  title
  repo
  filename
  projector
  revision
  textTests
  projectorTests
  order
  compatibility = false

  function downloadUrl()
    return this._url(this.filename)
  end function

  function projectorUrl()
    if this.projector == "" then return "" end if
    return this._url(this.projector)
  end function

  function _url(filename)
    return "https://huggingface.co/" + this.repo + "/resolve/" + this.revision + "/" + filename
  end function
end struct

struct Generator
  key
  name
  extension
  weights
  steps
  int8
  recycleGraph
  infer
  assets
  order

  function usesInt8()
    return this.int8
  end function

  function isFlux()
    return this.recycleGraph
  end function

  function missing(root)
    for each name in this.weights
      path = paths.join(root, name)
      if not fs.isFile(path) then return path end if
    end for
    return ""
  end function
end struct

struct Asset
  filename
  url
  sha256
end struct

struct StreamingSpeech
  name
  platform
  directory
  installed
  open
  assets
end struct

struct Plugin
  api
  id
  loaders
  presets
  generators
  speech
end struct

function decoder(id, loader, presets)
  return Plugin(API_VERSION, id, [loader], presets, [], void)
end function

function generator(id, generators)
  return Plugin(API_VERSION, id, [], [], generators, void)
end function

function speech(id, name, platform, directory, installed, open, assets)
  return Plugin(API_VERSION, id, [], [], [], StreamingSpeech(name, platform, directory, installed, open, assets))
end function
