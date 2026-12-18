// SPDX-License-Identifier: Apache-2.0
package std.llm_gui_chat_menu_windows

import MiniGuiLib.minigui as gui
import std.bytes as raw
import std.llm_gui_strings as locale
import std.string as strings

extern function ScreenToClient(hwnd as ptr, point as bytes) from "user32.dll" returns bool
extern function GetSubMenu(menu as ptr, index as i32) from "user32.dll" returns ptr
extern function GetMenuItemID(menu as ptr, index as i32) from "user32.dll" returns u32

const OPEN = 301
const RENAME = 302
const EXPORT = 303
const DELETE = 304
const PROJECT = 1000
const MF_GRAYED = 1
const MF_CHECKED = 8
const MF_POPUP = 0x10
const MF_SEPARATOR = 0x800
const TPM_CHAT_MENU = 0x182
const LB_GETITEMRECT = 0x198
const LB_ITEMFROMPOINT = 0x1A9

function _signedCoordinate(value, sign)
  if value >= sign then return value - sign * 2 end if
  return value
end function

function target(chatList, chatIds, position)
  listHandle = chatList.handle
  bounds = bytes(16)
  point = bytes(8)
  keyboard = (position & 0xFFFFFFFF) == 0xFFFFFFFF
  index = -1
  x = 0
  y = 0
  if keyboard then index = gui.Control.getSelectedIndex(chatList)
  else
    x = _signedCoordinate(position & 65535, 32768)
    y = _signedCoordinate((position >> 16) & 65535, 32768)
    raw.writeU32LE(point, 0, x & 0xFFFFFFFF)
    raw.writeU32LE(point, 4, y & 0xFFFFFFFF)
    if not ScreenToClient(listHandle, point) then return end if
    px = raw.readU32LE(point, 0)
    py = raw.readU32LE(point, 4)
    if px > 32767 or py > 32767 then return end if
    hit = gui.SendMessageW(listHandle, LB_ITEMFROMPOINT, 0, px | (py << 16))
    if (hit >> 16) != 0 then return end if
    index = hit & 65535
  end if
  if index < 0 or index >= len(chatIds) or chatIds[index] == "" then return end if
  if gui.SendMessageW(listHandle, LB_GETITEMRECT, index, nativeBytesPtr(bounds)) == -1 then return end if
  if keyboard then
    raw.writeU32LE(point, 0, raw.readU32LE(bounds, 0) + 10)
    raw.writeU32LE(point, 4, raw.readU32LE(bounds, 12))
    if not gui.ClientToScreen(listHandle, point) then return end if
    x = _signedCoordinate(raw.readU32LE(point, 0), 0x80000000)
    y = _signedCoordinate(raw.readU32LE(point, 4), 0x80000000)
  else
    px = raw.readU32LE(point, 0)
    py = raw.readU32LE(point, 4)
    top = _signedCoordinate(raw.readU32LE(bounds, 4), 0x80000000)
    bottom = _signedCoordinate(raw.readU32LE(bounds, 12), 0x80000000)
    if px >= raw.readU32LE(bounds, 8) or py < top or py >= bottom then return end if
  end if
  return [chatIds[index], x, y]
end function

function _popup(record, activeChatId, projects, turnActive, language)
  // MiniGui's ContextMenu is flat. Keep the project's submenu and disabled entries.
  menu = gui.CreatePopupMenu()
  if menu == 0 then return 0 end if
  destinations = gui.CreatePopupMenu()
  if destinations == 0 then gui.DestroyMenu(menu) return 0 end if
  withoutProject = 0
  if record.projectId == "" then withoutProject = MF_CHECKED | MF_GRAYED end if
  gui.AppendMenuW(destinations, withoutProject, PROJECT, locale.choose(language, "&No project", "&Ohne Projekt"))
  if len(projects) > 0 then
    for i = 0 to len(projects) - 1
      project = projects[i]
      flags = 0
      if project.id == record.projectId then flags = MF_CHECKED | MF_GRAYED end if
      gui.AppendMenuW(destinations, flags, PROJECT + i + 1, "&" + strings.replaceAll(project.name, "&", "&&"))
    end for
  end if
  openFlags = 0
  if record.id == activeChatId then openFlags = MF_GRAYED end if
  gui.AppendMenuW(menu, openFlags, OPEN, locale.choose(language, "&Open", "&Öffnen"))
  gui.AppendMenuW(menu, 0, RENAME, locale.choose(language, "&Rename…", "&Umbenennen…"))
  moveFlags = MF_POPUP
  locked = 0
  if turnActive then locked = MF_GRAYED end if
  if len(projects) == 0 or locked != 0 then moveFlags = moveFlags | MF_GRAYED end if
  if not gui.AppendMenuW(menu, moveFlags, destinations, locale.choose(language, "&Move to", "&Verschieben nach")) then gui.DestroyMenu(destinations) end if
  gui.AppendMenuW(menu, locked, EXPORT, locale.choose(language, "&Export…", "&Exportieren…"))
  gui.AppendMenuW(menu, MF_SEPARATOR, 0, "")
  gui.AppendMenuW(menu, locked, DELETE, locale.choose(language, "&Delete…", "&Löschen…"))
  return menu
end function

function show(owner, record, activeChatId, projects, turnActive, x, y, language = "en")
  menu = _popup(record, activeChatId, projects, turnActive, language)
  if menu == 0 then return 0 end if
  action = gui.TrackPopupMenuEx(menu, TPM_CHAT_MENU, x, y, owner, 0)
  gui.DestroyMenu(menu)
  return action
end function

function rowPosition(chatList, index)
  bounds = bytes(16)
  listHandle = chatList.handle
  if gui.SendMessageW(listHandle, LB_GETITEMRECT, index, nativeBytesPtr(bounds)) == -1 then return end if
  point = bytes(8)
  raw.writeU32LE(point, 0, 10)
  raw.writeU32LE(point, 4, raw.readU32LE(bounds, 4) + 2)
  if not gui.ClientToScreen(listHandle, point) then return end if
  return (raw.readU32LE(point, 0) & 65535) | ((raw.readU32LE(point, 4) & 65535) << 16)
end function

function moveActions(record, activeChatId, projects, index, language = "en")
  menu = _popup(record, activeChatId, projects, false, language)
  if menu == 0 then return end if
  destinations = GetSubMenu(menu, 2)
  actions = [GetMenuItemID(destinations, 0), GetMenuItemID(destinations, index)]
  gui.DestroyMenu(menu)
  return actions
end function
