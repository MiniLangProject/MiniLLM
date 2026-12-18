// SPDX-License-Identifier: Apache-2.0
package std.llm_gui_dialogs_windows

import MiniGuiLib.minigui as gui
import std.bytes as raw
import std.llm_gui_strings as locale
import std.string as strings

extern function GetFocus() from "user32.dll" returns ptr
extern function IsChild(parent as ptr, window as ptr) from "user32.dll" returns bool
extern function IsDialogMessageW(hwnd as ptr, message as bytes) from "user32.dll" returns bool

const GWLP_HWNDPARENT = -8
const MB_DEFBUTTON2 = 0x100
const EM_SETSEL = 0xB1
const VK_TAB = 9
const VK_RETURN = 13
const VK_ESCAPE = 27

struct RenameDialog
  windowDialog
  language
end struct

function confirm(app, title, message, warning = true)
  // MiniGui's high-level yes/no helper defaults to Yes.
  icon = gui.MB_ICONWARNING
  if not warning then icon = gui.MB_ICONQUESTION end if
  flags = gui.MB_YESNO | MB_DEFBUTTON2 | icon
  return gui.Dialog.resultName(gui.MessageBoxW(app.startupWindow.handle, message, title, flags)) == "yes"
end function

function _cancelRename(state, event)
  gui.Dialog.close(state.windowDialog, "cancel")
end function

function _closeRename(state, event)
  event.cancel = true
  _cancelRename(state, event)
end function

function _saveRename(state, event)
  dialog = state.windowDialog
  title = strings.trim(gui.Control.getText(dialog.inputBox))
  if title == "" then
    gui.Control.setText(dialog.promptLabel, locale.choose(state.language, "Enter a chat name.", "Bitte gib einen Chatnamen ein."))
    gui.Control.focus(dialog.inputBox)
    return
  end if
  dialog.value = title
  gui.Dialog.close(dialog, "ok")
end function

function _setRenameLanguage(state, language)
  state.language = language
  dialog = state.windowDialog
  gui.Window.setTitle(dialog.window, locale.choose(language, "Rename chat", "Chat umbenennen"))
  gui.Control.setText(dialog.promptLabel, locale.choose(language, "Chat name", "Chatname"))
  gui.Control.setText(dialog.okButton, locale.choose(language, "Save", "Speichern"))
  gui.Control.setText(dialog.cancelButton, locale.choose(language, "Cancel", "Abbrechen"))
end function

function createRename(app, language = "en")
  dialog = gui.Dialog.createCustom(app, "rename-chat", "", 420, 176)
  window = dialog.window
  if window.handle == 0 then return error(1785, locale.choose(language, "Could not open the rename dialog.", "Dialog zum Umbenennen konnte nicht geöffnet werden.")) end if
  gui.SetWindowLongPtrW(window.handle, GWLP_HWNDPARENT, app.startupWindow.handle)
  dialog.promptLabel = gui.Label.create(app, window, "rename-prompt", "", 16, 13, 374, 24)
  dialog.inputBox = gui.TextBox.create(app, window, "rename-title", "", 16, 41, 372, 28)
  dialog.okButton = gui.Button.create(app, window, "rename-save", "", 204, 84, 88, 30)
  dialog.cancelButton = gui.Button.create(app, window, "rename-cancel", "", 300, 84, 88, 30)
  state = RenameDialog(dialog, language)
  _setRenameLanguage(state, language)
  gui.Control.setMaxLength(dialog.inputBox, 120)
  gui.Events.bindClick(app, dialog.okButton, _saveRename, state)
  gui.Events.bindClick(app, dialog.cancelButton, _cancelRename, state)
  gui.Events.bindClose(app, window, _closeRename, state)
  return state
end function

function rename(app, state, current, language = "en")
  dialog = state.windowDialog
  owner = app.startupWindow
  previousFocus = GetFocus()
  _setRenameLanguage(state, language)
  gui.Dialog.setValue(dialog, current)
  dialog.result = ""
  gui.Control.setEnabled(owner, false)
  gui.Window.show(dialog.window)
  gui.Control.focus(dialog.inputBox)
  gui.SendMessageW(dialog.inputBox.handle, EM_SETSEL, 0, -1)
  message = bytes(48, 0)
  while dialog.result == "" and gui.IsWindow(dialog.window.handle)
    received = gui.GetMessageW(message, 0, 0, 0)
    if received <= 0 then
      if received == 0 then gui.PostQuitMessage(raw.readU32LE(message, 16)) end if
      break
    end if
    target = raw.readU32LE(message, 0) | (raw.readU32LE(message, 4) << 32)
    if raw.readU32LE(message, 8) == gui.WM_KEYDOWN and (target == dialog.window.handle or IsChild(dialog.window.handle, target)) then
      key = raw.readU32LE(message, 16)
      if key == VK_ESCAPE then _cancelRename(state, void) continue end if
      if key == VK_RETURN then
        if GetFocus() == dialog.cancelButton.handle then _cancelRename(state, void)
        else _saveRename(state, void) end if
        continue
      end if
      if key == VK_TAB and IsDialogMessageW(dialog.window.handle, message) then continue end if
    end if
    gui.TranslateMessage(message)
    gui.DispatchMessageW(message)
  end while
  if gui.IsWindow(owner.handle) then
    gui.Control.setEnabled(owner, true)
    if previousFocus != 0 and gui.IsWindow(previousFocus) then gui.SetFocus(previousFocus)
    else gui.Control.focus(owner) end if
  end if
  if dialog.result == "ok" then return dialog.value end if
  gui.Dialog.close(dialog, "cancel")
end function
