// SPDX-License-Identifier: Apache-2.0
package std.llm_model_profiles

import std.llm_json as json
import std.llm_settings as cfg
import std.io.file as files
import std.fs as fs
import std.path as paths

struct ModelProfile
  id
  name
  settings
end struct

struct ModelProfiles
  path
  defaultId
  entries

  static function load(root, legacy)
    path = paths.join(root, "model-profiles.json")
    store = ModelProfiles(path, "", [])
    if not fs.isFile(path) then
      if legacy.modelPath != "" then
        profile = ModelProfile("legacy", "Standardmodell", legacy)
        store.entries = [profile]
        store.defaultId = profile.id
      end if
      return store
    end if
    content = try(fs.readAllText(path))
    if typeof(content) == "error" then return content end if
    document = try(json.parse(content))
    if typeof(document) == "error" then return document end if
    version = json.get(document, "version")
    selected = json.get(document, "defaultId")
    entries = json.get(document, "profiles")
    if version is void or version.kind != "number" or version.numberValue != 1 or selected is void or selected.kind != "string" or entries is void or entries.kind != "array" then return error(1784, "Ungültige Modellprofile.") end if
    for each item in entries.arrayItems
      id = json.get(item, "id")
      name = json.get(item, "name")
      settings = json.get(item, "settings")
      if id is void or id.kind != "string" or id.stringValue == "" or name is void or name.kind != "string" or name.stringValue == "" or settings is void or settings.kind != "object" then return error(1784, "Ungültiges Modellprofil.") end if
      if store.find(id.stringValue) is not void then return error(1784, "Doppelte Modellprofil-ID.") end if
      parsed = try(cfg.Settings.fromJson(json.stringify(settings)))
      if typeof(parsed) == "error" then return parsed end if
      store.entries = store.entries + [ModelProfile(id.stringValue, name.stringValue, parsed)]
    end for
    if selected.stringValue != "" and store.find(selected.stringValue) is void then return error(1784, "Standardmodell fehlt.") end if
    store.defaultId = selected.stringValue
    return store
  end function

  function find(id)
    for each profile in this.entries
      if profile.id == id then return profile end if
    end for
  end function

  function save()
    entries = []
    for each profile in this.entries
      settings = try(json.parse(profile.settings.toJson()))
      if typeof(settings) == "error" then return settings end if
      item = json.object(["id", "name", "settings"], [json.string(profile.id), json.string(profile.name), settings])
      entries = entries + [item]
    end for
    body = try(json.stringify(json.object(["version", "defaultId", "profiles"], [json.number(1), json.string(this.defaultId), json.array(entries)])))
    if typeof(body) == "error" then return body end if
    pending = this.path + ".tmp"
    written = try(fs.writeAllText(pending, body))
    if typeof(written) == "error" then return written end if
    return files.atomicMove(pending, this.path, true)
  end function

  function put(profile, makeDefault)
    oldEntries = this.entries
    oldDefault = this.defaultId
    updated = []
    found = false
    for each entry in oldEntries
      if entry.id == profile.id then
        updated = updated + [profile]
        found = true
      else updated = updated + [entry] end if
    end for
    if not found then updated = updated + [profile] end if
    this.entries = updated
    if makeDefault or this.defaultId == "" then this.defaultId = profile.id end if
    saved = try(this.save())
    if typeof(saved) == "error" then
      this.entries = oldEntries
      this.defaultId = oldDefault
      return saved
    end if
    return true
  end function
end struct
