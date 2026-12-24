// SPDX-License-Identifier: Apache-2.0
// Win32 rendering and Rich Edit extensions for MiniLLM's MiniGui window.
package std.llm_gui_windows

import MiniGuiLib.minigui as gui
import std.llm_gui_strings as locale
import std.bytes as rawbytes
import std.io.file as files
import std.math as math

extern function GetWindowTextW(hwnd as ptr, text as bytes, capacity as i32) from "user32.dll" returns i32
extern function GetWindowTextLengthW(hwnd as ptr) from "user32.dll" returns i32
extern function CreateWindowExW(exStyle as u32, className as wstr, title as wstr, style as u32, left as i32, top as i32, width as i32, height as i32, parent as ptr, controlId as ptr, instance as ptr, parameter as ptr) from "user32.dll" returns ptr
extern function GetComboBoxInfo(hwnd as ptr, info as bytes) from "user32.dll" returns bool
extern function GetWindowLongW(hwnd as ptr, index as i32) from "user32.dll" returns i32
extern function SetWindowLongW(hwnd as ptr, index as i32, value as i32) from "user32.dll" returns i32
extern function SetWindowLongPtrW(hwnd as ptr, index as i32, value as ptr) from "user32.dll" returns ptr
extern function SetWindowPos(hwnd as ptr, after as ptr, x as i32, y as i32, width as i32, height as i32, flags as u32) from "user32.dll" returns bool
extern function CallWindowProcW(procedure as ptr, hwnd as ptr, message as u32, wParam as ptr, lParam as ptr) from "user32.dll" returns ptr
extern function DefWindowProcW(hwnd as ptr, message as u32, wParam as ptr, lParam as ptr) from "user32.dll" returns ptr
extern function SetTimer(hwnd as ptr, id as ptr, interval as u32, callback as ptr) from "user32.dll" returns ptr
extern function KillTimer(hwnd as ptr, id as ptr) from "user32.dll" returns bool
extern function GetKeyState(key as i32) from "user32.dll" returns i32
extern function IsWindowVisible(hwnd as ptr) from "user32.dll" returns bool
extern function UpdateWindow(hwnd as ptr) from "user32.dll" returns bool
extern function InvalidateRect(hwnd as ptr, rect as ptr, erase as bool) from "user32.dll" returns bool
extern function GetWindowRect(hwnd as ptr, rect as bytes) from "user32.dll" returns bool
extern function GetScrollInfo(hwnd as ptr, bar as i32, info as bytes) from "user32.dll" returns bool
extern function ShellExecuteW(hwnd as ptr, operation as wstr, file as wstr, parameters as ptr, directory as ptr, show as i32) from "shell32.dll" returns ptr
extern function SendMessageW(hwnd as ptr, message as u32, wParam as ptr, lParam as ptr) from "user32.dll" returns ptr
extern function SendMessageTextW(hwnd as ptr, message as u32, wParam as ptr, lParam as wstr) from "user32.dll" symbol "SendMessageW" returns ptr
extern function SendMessageBufferW(hwnd as ptr, message as u32, wParam as ptr, lParam as bytes) from "user32.dll" symbol "SendMessageW" returns ptr
extern function GetStockObject(index as i32) from "gdi32.dll" returns ptr
extern function BeginPaint(hwnd as ptr, paint as bytes) from "user32.dll" returns ptr
extern function EndPaint(hwnd as ptr, paint as bytes) from "user32.dll" returns bool
extern function FillRect(hdc as ptr, rect as bytes, brush as ptr) from "user32.dll" returns i32
extern function DrawTextW(hdc as ptr, value as wstr, count as i32, rect as bytes, format as u32) from "user32.dll" returns i32
extern function CreateSolidBrush(color as u32) from "gdi32.dll" returns ptr
extern function CreateFontW(height as i32, width as i32, escapement as i32, orientation as i32, weight as i32, italic as u32, underline as u32, strikeOut as u32, charSet as u32, outputPrecision as u32, clipPrecision as u32, quality as u32, pitchAndFamily as u32, face as wstr) from "gdi32.dll" returns ptr
extern function SelectObject(hdc as ptr, object as ptr) from "gdi32.dll" returns ptr
extern function SaveDC(hdc as ptr) from "gdi32.dll" returns i32
extern function RestoreDC(hdc as ptr, level as i32) from "gdi32.dll" returns bool
extern function DeleteObject(object as ptr) from "gdi32.dll" returns bool
extern function SetTextColor(hdc as ptr, color as u32) from "gdi32.dll" returns u32
extern function SetBkMode(hdc as ptr, mode as i32) from "gdi32.dll" returns i32
extern function RoundRect(hdc as ptr, left as i32, top as i32, right as i32, bottom as i32, width as i32, height as i32) from "gdi32.dll" returns bool
extern function CreateCompatibleDC(hdc as ptr) from "gdi32.dll" returns ptr
extern function CreateCompatibleBitmap(hdc as ptr, width as i32, height as i32) from "gdi32.dll" returns ptr
extern function BitBlt(destination as ptr, x as i32, y as i32, width as i32, height as i32, source as ptr, sourceX as i32, sourceY as i32, operation as u32) from "gdi32.dll" returns bool
extern function DeleteDC(hdc as ptr) from "gdi32.dll" returns bool
extern function MoveNativeBytes(destination as bytes, source as ptr, count as u64) from "kernel32.dll" symbol "RtlMoveMemory" returns void
extern function CopyNativeBytes(destination as ptr, source as bytes, count as u64) from "kernel32.dll" symbol "RtlMoveMemory" returns void
extern function DwmSetWindowAttribute(hwnd as ptr, attribute as u32, value as bytes, size as u32) from "dwmapi.dll" returns i32
extern function LoadLibraryW(name as wstr) from "kernel32.dll" returns ptr
extern function _wideSize(codepage as u32, flags as u32, text as cstr, length as i32, output as ptr, capacity as i32) from "kernel32.dll" symbol "MultiByteToWideChar" returns i32
extern function _wideBytes(codepage as u32, flags as u32, text as cstr, length as i32, output as bytes, capacity as i32) from "kernel32.dll" symbol "MultiByteToWideChar" returns i32
extern function GetTempPathW(capacity as u32, buffer as bytes) from "kernel32.dll" returns u32
extern function GetCurrentProcessId() from "kernel32.dll" returns u32
extern function DeleteFileW(path as wstr) from "kernel32.dll" returns bool
extern function GdiplusStartup(token as bytes, input as bytes, output as ptr) from "gdiplus.dll" returns i32
extern function GdiplusShutdown(token as ptr) from "gdiplus.dll" returns void
extern function GdipLoadImageFromFile(path as wstr, image as bytes) from "gdiplus.dll" returns i32
extern function GdipGetImageWidth(image as ptr, width as bytes) from "gdiplus.dll" returns i32
extern function GdipGetImageHeight(image as ptr, height as bytes) from "gdiplus.dll" returns i32
extern function GdipGetImageThumbnail(image as ptr, width as u32, height as u32, thumbnail as bytes, callback as ptr, data as ptr) from "gdiplus.dll" returns i32
extern function GdipSaveImageToFile(image as ptr, path as wstr, encoder as bytes, parameters as ptr) from "gdiplus.dll" returns i32
extern function GdipDisposeImage(image as ptr) from "gdiplus.dll" returns i32

const WM_SETFONT = 0x30
const WM_VSCROLL = 0x115
const EM_SETSEL = 0xB1
const EM_LINESCROLL = 0xB6
const EM_LINEINDEX = 0xBB
const EM_POSFROMCHAR = 0xD6
const EM_REPLACESEL = 0xC2
const EM_SETREADONLY = 0xCF
const EM_SETMARGINS = 0xD3
const EM_EXGETSEL = 0x434
const EM_EXLINEFROMCHAR = 0x436
const EM_SETTEXTEX = 0x461
const EM_EXSETSEL = 0x437
const EM_EXLIMITTEXT = 0x435
const EM_SETBKGNDCOLOR = 0x443
const EM_SETCHARFORMAT = 0x444
const EM_GETCHARFORMAT = 0x43A
const EM_FINDTEXTEXW = 0x47C
const EM_GETTEXTLENGTHEX = 0x45F
const GTL_NUMCHARS = 0x8
const EM_GETFIRSTVISIBLELINE = 0xCE
const SB_BOTTOM = 7
const LB_GETTEXT = 0x189
const LB_GETTEXTLEN = 0x18A
const CB_GETLBTEXT = 0x148
const CB_GETLBTEXTLEN = 0x149
const DT_CENTER = 0x0001
const DT_VCENTER = 0x0004
const DT_SINGLELINE = 0x0020
const DT_END_ELLIPSIS = 0x00008000
const DT_NOPREFIX = 0x00000800
const COLOR_CANVAS = 0x0023211F
const COLOR_SIDEBAR = 0x001B1917
const COLOR_PANEL = 0x00312D2A
const COLOR_INPUT = 0x0036312E
const COLOR_TEXT = 0x00F5F3F1
const COLOR_MUTED = 0x00B4ABA3
const COLOR_ACCENT = 0x00B9D64B
const COLOR_BORDER = 0x0045403A
const COMPOSER_TOP_OFFSET = 180
const WS_CHILD = 0x40000000
const WS_VISIBLE = 0x10000000
const WS_BORDER = 0x00800000
const WS_TABSTOP = 0x00010000
const WS_VSCROLL = 0x00200000
const WS_CLIPCHILDREN = 0x02000000
const ES_MULTILINE = 0x0004
const ES_AUTOVSCROLL = 0x0040
const ES_READONLY = 0x0800
const SS_TYPEMASK = 0x1F
const SS_RIGHT = 2
const LBS_NOTIFY = 1
const LBS_OWNERDRAWFIXED = 0x10
const LBS_HASSTRINGS = 0x40
const CBS_DROPDOWNLIST = 3
const CBS_OWNERDRAWFIXED = 0x10
const CBS_HASSTRINGS = 0x0200
const BS_TYPEMASK = 0xF
const BS_OWNERDRAW = 0xB
const GWL_STYLE = -16
const GWLP_WNDPROC = -4
const SWP_REFRESH_FRAME = 0x37
const WM_CHAR = 0x102
const WM_DESTROY = 2
const WM_PAINT = 0xF
const WM_ERASEBKGND = 0x14
const WM_DRAWITEM = 0x2B
const WM_MEASUREITEM = 0x2C
const WM_CONTEXTMENU = 0x7B
const WM_NCDESTROY = 0x82
const VK_RETURN = 13
const VK_SHIFT = 16
const POLLING_TIMER_ID = 2

struct EnterBinding
  hwnd
  previous
  callback
  shiftedEnter
end struct

struct Presentation
  paint
  drawItem
  contextMenu
  closed
end struct

struct ComboPopup
  handle
end struct

_richEditModule = 0
_enterBindings = []
_enterProcedure = 0
_pollCallback = void
_pollProcedure = 0
_presentation = void

function installPresentation(window, paint, drawItem, contextMenu, closed)
  global _presentation
  callback = nativeCallback(_presentationProc, "wndproc")
  if callback == 0 then return false end if
  if not gui.Window.installProc(window, callback) then return false end if
  _presentation = Presentation(paint, drawItem, contextMenu, closed)
  clipChildren(window.handle)
  return true
end function

function _presentationProc(hwnd, message, wParam, lParam)
  global _presentation
  if message == WM_PAINT then
    paint = _presentation.paint
    paint()
    return 0
  end if
  if message == WM_ERASEBKGND then return 1 end if
  if message == WM_DRAWITEM then
    drawItem = _presentation.drawItem
    drawItem(lParam)
    return 1
  end if
  if message == WM_MEASUREITEM then measureItem(lParam) return 1 end if
  if message == WM_CONTEXTMENU then
    contextMenu = _presentation.contextMenu
    if contextMenu(wParam, lParam) then return 0 end if
  end if
  if message == WM_DESTROY then
    stopPolling(hwnd)
    closed = _presentation.closed
    closed()
  end if
  return gui.Application.windowProc(hwnd, message, wParam, lParam)
end function

function openDocument(hwnd, path)
  return ShellExecuteW(hwnd, "open", path, 0, 0, 1) > 32
end function

// These controls require creation styles that MiniGui's Windows constructors
// cannot express. Register the HWND with MiniGui for bounds, state and events.
function _createControl(app, parent, id, kind, nativeClass, title, style, x, y, width, height)
  nid = app.nextNativeId
  app.nextNativeId = nid + 1
  hwnd = CreateWindowExW(0, nativeClass, title, WS_CHILD | WS_VISIBLE | style, x, y, width, height, parent.handle, nid, 0, 0)
  if hwnd == 0 then return error(700, "Steuerelement konnte nicht erstellt werden: " + kind) end if
  control = gui.NativeControl(id, kind, hwnd, nid, title, x, y, width, height, true, true, title, -1, 0, 100, 0, 1, 10, x, y, width, height, 0, 0, parent, parent.width, parent.height)
  return gui.Application.addControl(app, control)
end function

function createRichText(app, parent, id, x, y, width, height, scroll)
  global _richEditModule
  if _richEditModule == 0 then _richEditModule = LoadLibraryW("Msftedit.dll") end if
  if _richEditModule == 0 then return error(700, "Windows Rich Edit konnte nicht geladen werden.") end if
  style = ES_MULTILINE | ES_READONLY
  if scroll then style = style | WS_VSCROLL | ES_AUTOVSCROLL end if
  return _createControl(app, parent, id, "RichTextBox", "RICHEDIT50W", "", style, x, y, width, height)
end function

function createOwnerDrawCombo(app, parent, id, title, x, y, width, height)
  style = WS_TABSTOP | WS_VSCROLL | CBS_DROPDOWNLIST | CBS_OWNERDRAWFIXED | CBS_HASSTRINGS
  return _createControl(app, parent, id, "ComboBox", "COMBOBOX", title, style, x, y, width, height)
end function

function styleComboPopup(control, foreground, background)
  // The list is a separate HWND. Register its palette with MiniGui too.
  info = bytes(64, 0)
  rawbytes.writeU32LE(info, 0, len(info))
  if not GetComboBoxInfo(control.handle, info) then return end if
  listHandle = _readPointer(info, 56)
  if listHandle == 0 then return end if
  popup = ComboPopup(listHandle)
  gui.Control.setForeground(popup, foreground)
  gui.Control.setBackground(popup, background)
end function

function createOwnerDrawList(app, parent, id, title, x, y, width, height)
  style = WS_TABSTOP | WS_VSCROLL | LBS_NOTIFY | LBS_OWNERDRAWFIXED | LBS_HASSTRINGS
  return _createControl(app, parent, id, "ListBox", "LISTBOX", title, style, x, y, width, height)
end function

function makeOwnerDrawButton(hwnd)
  style = GetWindowLongW(hwnd, GWL_STYLE)
  SetWindowLongW(hwnd, GWL_STYLE, (style & ~BS_TYPEMASK) | BS_OWNERDRAW)
end function

function configureControl(control, kind)
  hwnd = control.handle
  if hwnd == 0 then return end if
  if kind == "RightLabel" then
    style = GetWindowLongW(hwnd, GWL_STYLE)
    SetWindowLongW(hwnd, GWL_STYLE, (style & ~SS_TYPEMASK) | SS_RIGHT)
    return
  end if
  if kind != "TextBox" and kind != "TextArea" and kind != "ReadOnlyTextArea" and kind != "Composer" and kind != "PasswordBox" and kind != "NumberBox" and kind != "ReadOnlyTextBox" and kind != "ReadOnlyPath" then return end if
  original = GetWindowLongW(hwnd, GWL_STYLE)
  style = original & ~WS_BORDER
  if kind == "Composer" then style = style & ~WS_VSCROLL end if
  if kind == "ReadOnlyPath" then style = style & ~WS_TABSTOP end if
  if style != original then
    SetWindowLongW(hwnd, GWL_STYLE, style)
    SetWindowPos(hwnd, 0, 0, 0, 0, 0, SWP_REFRESH_FRAME)
  end if
end function

function clipChildren(hwnd)
  style = GetWindowLongW(hwnd, GWL_STYLE)
  SetWindowLongW(hwnd, GWL_STYLE, style | WS_CLIPCHILDREN)
end function

function bindEnter(control, callback)
  global _enterBindings, _enterProcedure
  for each binding in _enterBindings
    if binding.hwnd == control.handle then binding.callback = callback return true end if
  end for
  if _enterProcedure == 0 then _enterProcedure = nativeCallback(_enterProc, "wndproc") end if
  if _enterProcedure == 0 then return false end if
  previous = SetWindowLongPtrW(control.handle, GWLP_WNDPROC, _enterProcedure)
  if previous == 0 then return false end if
  _enterBindings = _enterBindings + [EnterBinding(control.handle, previous, callback, void)]
  return true
end function

function _enterProc(hwnd, message, wParam, lParam)
  global _enterBindings
  for each binding in _enterBindings
    if binding.hwnd == hwnd then
      if message == gui.WM_KEYDOWN and wParam == VK_RETURN then
        binding.shiftedEnter = (GetKeyState(VK_SHIFT) & 0x8000) != 0
      else if message == WM_CHAR and wParam == VK_RETURN then
        shifted = binding.shiftedEnter
        if shifted is void then shifted = (GetKeyState(VK_SHIFT) & 0x8000) != 0 end if
        binding.shiftedEnter = void
        if not shifted then
          callback = binding.callback
          callback()
          return 0
        end if
      end if
      if message == WM_NCDESTROY then
        retained = []
        for each entry in _enterBindings
          if entry.hwnd != hwnd then retained = retained + [entry] end if
        end for
        _enterBindings = retained
      end if
      return CallWindowProcW(binding.previous, hwnd, message, wParam, lParam)
    end if
  end for
  return DefWindowProcW(hwnd, message, wParam, lParam)
end function

function startPolling(hwnd, callback)
  global _pollCallback, _pollProcedure
  if _pollProcedure == 0 then _pollProcedure = nativeCallback(_pollProc, "wndproc") end if
  if _pollProcedure == 0 or SetTimer(hwnd, POLLING_TIMER_ID, 40, _pollProcedure) == 0 then return false end if
  _pollCallback = callback
  return true
end function

function _pollProc(hwnd, message, id, ticks)
  global _pollCallback
  callback = _pollCallback
  if callback is not void then callback() end if
  return 0
end function

function stopPolling(hwnd)
  global _pollCallback
  KillTimer(hwnd, POLLING_TIMER_ID)
  _pollCallback = void
end function

function isVisible(hwnd)
  return IsWindowVisible(hwnd)
end function

function refresh(hwnd)
  return UpdateWindow(hwnd)
end function

function invalidate(hwnd, erase = false)
  return InvalidateRect(hwnd, 0, erase)
end function

function windowRect(hwnd)
  rect = bytes(16, 0)
  if not GetWindowRect(hwnd, rect) then return end if
  return [_readSigned32(rect, 0), _readSigned32(rect, 4), _readSigned32(rect, 8), _readSigned32(rect, 12)]
end function

function _readSigned32(data, offset)
  value = rawbytes.readU32LE(data, offset)
  if value >= 0x80000000 then return value - 0x100000000 end if
  return value
end function

function setListItemHeight(hwnd, height)
  SendMessageW(hwnd, 0x01A0, 0, height)
end function

function firstVisibleLine(hwnd)
  return SendMessageW(hwnd, EM_GETFIRSTVISIBLELINE, 0, 0)
end function

function scrollAtBottom(hwnd)
  info = bytes(28, 0)
  rawbytes.writeU32LE(info, 0, 28)
  rawbytes.writeU32LE(info, 4, 0x07)
  if not GetScrollInfo(hwnd, 1, info) then return true end if
  maximum = rawbytes.readU32LE(info, 12)
  page = rawbytes.readU32LE(info, 16)
  position = rawbytes.readU32LE(info, 20)
  return position + page >= maximum
end function

// Keep the first visible character as the anchor when word wrapping changes.
function scrollAnchor(hwnd)
  if scrollAtBottom(hwnd) then return -1 end if
  return SendMessageW(hwnd, EM_LINEINDEX, firstVisibleLine(hwnd), 0)
end function

function restoreScroll(hwnd, anchor)
  if anchor < 0 then scrollToEnd(hwnd) return end if
  line = SendMessageW(hwnd, EM_EXLINEFROMCHAR, 0, anchor)
  offset = line - firstVisibleLine(hwnd)
  if offset != 0 then SendMessageW(hwnd, EM_LINESCROLL, 0, offset) end if
end function

struct RichTextView
  anchor
  selection
end struct

function captureRichTextView(hwnd)
  selection = bytes(8)
  SendMessageBufferW(hwnd, EM_EXGETSEL, 0, selection)
  return RichTextView(scrollAnchor(hwnd), selection)
end function

function restoreRichTextView(hwnd, view)
  SendMessageBufferW(hwnd, EM_EXSETSEL, 0, view.selection)
  restoreScroll(hwnd, view.anchor)
end function

struct Palette
  canvas
  sidebar
  panel
  input
  text
  muted
  accent
  border
  button
end struct

function palette(theme)
  if theme == "light" then return Palette(0x00FCFAF8, 0x00F9F5F1, 0x00FFFFFF, 0x00FAF7F5, 0x002D2117, 0x00796559, 0x00EB6325, 0x00EAE0D8, 0x00F5EEE9) end if
  return Palette(COLOR_CANVAS, COLOR_SIDEBAR, COLOR_PANEL, COLOR_INPUT, COLOR_TEXT, COLOR_MUTED, COLOR_ACCENT, COLOR_BORDER, 0x003A3531)
end function

function colorHex(color)
  rgb = bytes(3, 0)
  rgb[0] = color & 255
  rgb[1] = (color >> 8) & 255
  rgb[2] = (color >> 16) & 255
  return "#" + rawbytes.toHex(rgb)
end function

function _putPointer(buffer, offset, value)
  rawbytes.writeU32LE(buffer, offset, value & 0xFFFFFFFF)
  rawbytes.writeU32LE(buffer, offset + 4, (value >> 32) & 0xFFFFFFFF)
end function

function _readPointer(value, offset)
  return rawbytes.readU32LE(value, offset) | (rawbytes.readU32LE(value, offset + 4) << 32)
end function

function _rect(left, top, right, bottom)
  value = bytes(16, 0)
  rawbytes.writeU32LE(value, 0, left)
  rawbytes.writeU32LE(value, 4, top)
  rawbytes.writeU32LE(value, 8, right)
  rawbytes.writeU32LE(value, 12, bottom)
  return value
end function

function _drawText(hdc, value, left, top, right, bottom, font, color, flags)
  SelectObject(hdc, font)
  SetTextColor(hdc, color)
  SetBkMode(hdc, 1)
  DrawTextW(hdc, value, -1, _rect(left, top, right, bottom), flags | DT_NOPREFIX)
end function

function _readText(hwnd)
  size = GetWindowTextLengthW(hwnd)
  if size < 0 or size > 1000000 then return "" end if
  data = bytes((size + 1) * 2, 0)
  GetWindowTextW(hwnd, data, size + 1)
  text = decode16Z(data)
  if typeof(text) != "string" then return "" end if
  return text
end function

struct Skin
  normalFont
  smallFont
  titleFont
  strongFont
  canvasBrush
  sidebarBrush
  panelBrush
  inputBrush
  accentBrush
  buttonBrush
  borderBrush

  static function create(palette)
    skin = Skin(
      CreateFontW(-18, 0, 0, 0, 400, 0, 0, 0, 1, 0, 0, 5, 0, "Segoe UI"),
      CreateFontW(-14, 0, 0, 0, 400, 0, 0, 0, 1, 0, 0, 5, 0, "Segoe UI"),
      CreateFontW(-26, 0, 0, 0, 600, 0, 0, 0, 1, 0, 0, 5, 0, "Segoe UI"),
      CreateFontW(-16, 0, 0, 0, 600, 0, 0, 0, 1, 0, 0, 5, 0, "Segoe UI"),
      0, 0, 0, 0, 0, 0, 0
    )
    skin.setPalette(palette)
    return skin
  end function

  function setPalette(palette)
    if this.canvasBrush != 0 then DeleteObject(this.canvasBrush) end if
    if this.sidebarBrush != 0 then DeleteObject(this.sidebarBrush) end if
    if this.panelBrush != 0 then DeleteObject(this.panelBrush) end if
    if this.inputBrush != 0 then DeleteObject(this.inputBrush) end if
    if this.accentBrush != 0 then DeleteObject(this.accentBrush) end if
    if this.buttonBrush != 0 then DeleteObject(this.buttonBrush) end if
    if this.borderBrush != 0 then DeleteObject(this.borderBrush) end if
    this.canvasBrush = CreateSolidBrush(palette.canvas)
    this.sidebarBrush = CreateSolidBrush(palette.sidebar)
    this.panelBrush = CreateSolidBrush(palette.panel)
    this.inputBrush = CreateSolidBrush(palette.input)
    this.accentBrush = CreateSolidBrush(palette.accent)
    this.buttonBrush = CreateSolidBrush(palette.button)
    this.borderBrush = CreateSolidBrush(palette.border)
  end function

  function setFont(hwnd, kind)
    font = this.normalFont
    if kind == "Label" then font = this.smallFont end if
    if kind == "Button" or kind == "CheckBox" then font = this.strongFont end if
    SendMessageW(hwnd, WM_SETFONT, font, 1)
  end function

  function close()
    for each resource in [this.normalFont, this.smallFont, this.titleFont, this.strongFont, this.canvasBrush, this.sidebarBrush, this.panelBrush, this.inputBrush, this.accentBrush, this.buttonBrush, this.borderBrush]
      if resource != 0 then DeleteObject(resource) end if
    end for
  end function
end struct

function setDarkFrame(hwnd, dark)
  value = bytes(4, 0)
  if dark then rawbytes.writeU32LE(value, 0, 1) end if
  DwmSetWindowAttribute(hwnd, 20, value, 4)
end function

const CHAT_METRICS_WIDTH = 350

function paint(hwnd, skin, palette, width, height, drawerPage, title, detail, heading, hint, language = "en", loadText = "", loadPercent = -1, composerOffset = COMPOSER_TOP_OFFSET)
  paint = bytes(72, 0)
  target = BeginPaint(hwnd, paint)
  if target == 0 then return end if
  if width <= 0 or height <= 0 then EndPaint(hwnd, paint) return end if
  memoryDC = CreateCompatibleDC(target)
  bitmap = CreateCompatibleBitmap(target, width, height)
  if memoryDC == 0 or bitmap == 0 then
    if bitmap != 0 then DeleteObject(bitmap) end if
    if memoryDC != 0 then DeleteDC(memoryDC) end if
    EndPaint(hwnd, paint)
    return
  end if
  oldBitmap = SelectObject(memoryDC, bitmap)
  hdc = memoryDC
  FillRect(hdc, _rect(0, 0, width, height), skin.canvasBrush)
  if drawerPage != 0 then
    _paintSettings(hdc, skin, palette, width, height, title, detail, language)
  else
    FillRect(hdc, _rect(0, 0, 246, height), skin.sidebarBrush)
    FillRect(hdc, _rect(246, 0, 247, height), skin.borderBrush)
    FillRect(hdc, _rect(247, 91, width, 92), skin.borderBrush)
    SelectObject(hdc, skin.accentBrush)
    SelectObject(hdc, GetStockObject(8))
    brandTop = 23
    brandBottom = 61
    RoundRect(hdc, 20, brandTop, 58, brandBottom, 14, 14)
    _drawText(hdc, "M", 20, brandTop, 58, brandBottom, skin.strongFont, palette.sidebar, DT_CENTER | DT_VCENTER | DT_SINGLELINE)
    _drawText(hdc, "MiniLLM", 70, brandTop, 226, brandBottom, skin.titleFont, palette.text, DT_VCENTER | DT_SINGLELINE)
    _drawText(hdc, locale.choose(language, "PROJECTS", "PROJEKTE"), 24, 79, 220, 99, skin.smallFont, palette.muted, DT_SINGLELINE)
    _drawText(hdc, "CHATS", 24, 240, 220, 263, skin.smallFont, palette.muted, DT_SINGLELINE)
    _drawText(hdc, locale.choose(language, "MODEL", "MODELL"), 24, height - 121, 220, height - 101, skin.smallFont, palette.muted, DT_SINGLELINE)
    SelectObject(hdc, skin.panelBrush)
    RoundRect(hdc, 16, height - 98, 229, height - 28, 18, 18)
    _drawText(hdc, detail, 29, height - 59, 215, height - 35, skin.smallFont, palette.muted, DT_SINGLELINE | DT_END_ELLIPSIS)
    mainRight = width
    _drawText(hdc, title, 278, 22, mainRight - CHAT_METRICS_WIDTH - 32, 58, skin.titleFont, palette.text, DT_SINGLELINE | DT_END_ELLIPSIS)
    if loadText != "" then
      centerY = 130 + ((height - 330) >> 1)
      centerX = 247 + ((mainRight - 247) >> 1)
      left = centerX - 160
      right = centerX + 160
      _drawText(hdc, loadText, 278, centerY - 38, mainRight - 24, centerY - 6, skin.normalFont, palette.muted, DT_CENTER | DT_VCENTER | DT_SINGLELINE | DT_END_ELLIPSIS)
      if loadPercent >= 0 and loadPercent <= 100 then
        FillRect(hdc, _rect(left, centerY, right, centerY + 6), skin.borderBrush)
        FillRect(hdc, _rect(left, centerY, left + ((right - left) * loadPercent div 100), centerY + 6), skin.accentBrush)
      end if
    else if heading != "" then
      centerY = 130 + ((height - 330) >> 1)
      _drawText(hdc, heading, 278, centerY - 45, mainRight - 24, centerY + 5, skin.titleFont, palette.text, DT_CENTER | DT_VCENTER | DT_SINGLELINE)
      _drawText(hdc, hint, 278, centerY + 13, mainRight - 24, centerY + 43, skin.normalFont, palette.muted, DT_CENTER | DT_VCENTER | DT_SINGLELINE)
    end if
    chatWidth = mainRight - 247 - 56
    chatLeft = 247 + ((mainRight - 247 - chatWidth) >> 1)
    SelectObject(hdc, skin.inputBrush)
    RoundRect(hdc, chatLeft, height - composerOffset, chatLeft + chatWidth, height - 55, 22, 22)
  end if
  BitBlt(target, 0, 0, width, height, memoryDC, 0, 0, 0x00CC0020)
  SelectObject(memoryDC, oldBitmap)
  DeleteObject(bitmap)
  DeleteDC(memoryDC)
  EndPaint(hwnd, paint)
end function

function _paintSettings(hdc, skin, palette, width, height, title, detail, language)
  FillRect(hdc, _rect(0, 0, 247, height), skin.sidebarBrush)
  FillRect(hdc, _rect(247, 0, 248, height), skin.borderBrush)
  FillRect(hdc, _rect(248, 83, width, 84), skin.borderBrush)
  _drawText(hdc, locale.choose(language, "Settings", "Einstellungen"), 22, 24, 229, 59, skin.titleFont, palette.text, DT_SINGLELINE)
  _drawText(hdc, title, 279, 22, width - 24, 55, skin.titleFont, palette.text, DT_SINGLELINE)
  _drawText(hdc, detail, 280, 56, width - 24, 79, skin.smallFont, palette.muted, DT_SINGLELINE | DT_END_ELLIPSIS)
end function

function drawItem(pointer, skin, palette, buttonStyle, listRow)
  item = bytes(64, 0)
  MoveNativeBytes(item, pointer, 64)
  kind = rawbytes.readU32LE(item, 0)
  dc = _readPointer(item, 32)
  saved = SaveDC(dc)
  if kind == 3 then _drawCombo(item, skin, palette)
  else if kind == 2 then _drawList(item, skin, palette, listRow)
  else if kind == 4 then _drawButton(item, skin, palette, buttonStyle) end if
  if saved != 0 then RestoreDC(dc, saved) end if
end function

function _drawButton(item, skin, palette, buttonStyle)
  id = rawbytes.readU32LE(item, 4)
  state = rawbytes.readU32LE(item, 16)
  hwnd = _readPointer(item, 24)
  hdc = _readPointer(item, 32)
  left = rawbytes.readU32LE(item, 40)
  top = rawbytes.readU32LE(item, 44)
  right = rawbytes.readU32LE(item, 48)
  bottom = rawbytes.readU32LE(item, 52)
  style = buttonStyle(hwnd, id)
  primaryNav = style[0]
  backgroundBrush = skin.canvasBrush
  if primaryNav then backgroundBrush = skin.sidebarBrush end if
  FillRect(hdc, _rect(left, top, right, bottom), backgroundBrush)
  brush = skin.buttonBrush
  textColor = palette.text
  if style[1] then brush = skin.accentBrush textColor = palette.sidebar end if
  if style[2] then brush = skin.inputBrush textColor = palette.muted end if
  if (state & 4) != 0 then brush = skin.panelBrush textColor = palette.muted end if
  if (state & 1) != 0 then brush = skin.borderBrush textColor = palette.text end if
  SelectObject(hdc, brush)
  SelectObject(hdc, GetStockObject(8))
  RoundRect(hdc, left, top, right, bottom, 16, 16)
  label = _readText(hwnd)
  font = skin.strongFont
  if primaryNav then
    _drawText(hdc, label, left + 16, top, right - 6, bottom, font, textColor, DT_VCENTER | DT_SINGLELINE)
  else
    _drawText(hdc, label, left + 4, top, right - 4, bottom, font, textColor, DT_CENTER | DT_VCENTER | DT_SINGLELINE)
  end if
end function

function _drawCombo(item, skin, palette)
  index = rawbytes.readU32LE(item, 8)
  state = rawbytes.readU32LE(item, 16)
  hwnd = _readPointer(item, 24)
  hdc = _readPointer(item, 32)
  left = rawbytes.readU32LE(item, 40)
  top = rawbytes.readU32LE(item, 44)
  right = rawbytes.readU32LE(item, 48)
  bottom = rawbytes.readU32LE(item, 52)
  brush = skin.inputBrush
  color = palette.text
  if (state & 1) != 0 then brush = skin.accentBrush color = palette.sidebar end if
  FillRect(hdc, _rect(left, top, right, bottom), brush)
  if index == 0xFFFFFFFF then return end if
  length = SendMessageW(hwnd, CB_GETLBTEXTLEN, index, 0)
  if length < 0 or length > 1024 then return end if
  buffer = bytes((length + 1) * 2, 0)
  SendMessageBufferW(hwnd, CB_GETLBTEXT, index, buffer)
  label = decode16Z(buffer)
  if typeof(label) == "string" then _drawText(hdc, label, left + 6, top, right - 4, bottom, skin.normalFont, color, DT_VCENTER | DT_SINGLELINE | DT_END_ELLIPSIS) end if
end function

function _drawList(item, skin, palette, listRow)
  index = rawbytes.readU32LE(item, 8)
  state = rawbytes.readU32LE(item, 16)
  hwnd = _readPointer(item, 24)
  hdc = _readPointer(item, 32)
  left = rawbytes.readU32LE(item, 40)
  top = rawbytes.readU32LE(item, 44)
  right = rawbytes.readU32LE(item, 48)
  bottom = rawbytes.readU32LE(item, 52)
  brush = skin.sidebarBrush
  color = palette.text
  row = void
  if index != 0xFFFFFFFF then row = listRow(hwnd, index) end if
  heading = row is not void and row[0]
  font = skin.normalFont
  if heading then
    color = palette.muted
    font = skin.smallFont
  else if (state & 1) != 0 then brush = skin.buttonBrush end if
  FillRect(hdc, _rect(left, top, right, bottom), brush)
  if index == 0xFFFFFFFF then return end if
  if row is not void and row[2] != "" then
    _drawText(hdc, row[1], left + 10, top + 3, right - 6, top + 24, skin.strongFont, color, DT_VCENTER | DT_SINGLELINE | DT_END_ELLIPSIS)
    _drawText(hdc, row[2], left + 10, top + 25, right - 6, bottom - 3, skin.smallFont, palette.muted, DT_VCENTER | DT_SINGLELINE | DT_END_ELLIPSIS)
    return
  end if
  if row is not void and row[1] != "" then
    _drawText(hdc, row[1], left + 10, top, right - 4, bottom, font, color, DT_VCENTER | DT_SINGLELINE | DT_END_ELLIPSIS)
    return
  end if
  length = SendMessageW(hwnd, LB_GETTEXTLEN, index, 0)
  if length < 0 or length > 1024 then return end if
  buffer = bytes((length + 1) * 2, 0)
  SendMessageBufferW(hwnd, LB_GETTEXT, index, buffer)
  label = decode16Z(buffer)
  if typeof(label) == "string" then _drawText(hdc, label, left + 10, top, right - 4, bottom, font, color, DT_VCENTER | DT_SINGLELINE | DT_END_ELLIPSIS) end if
end function

function measureItem(pointer)
  item = bytes(32, 0)
  MoveNativeBytes(item, pointer, 32)
  rawbytes.writeU32LE(item, 16, 29)
  CopyNativeBytes(pointer, item, 32)
end function

function formatRichText(hwnd, background, foreground)
  if hwnd == 0 then return end if
  SendMessageW(hwnd, EM_SETBKGNDCOLOR, 0, background)
  format = bytes(92, 0)
  rawbytes.writeU32LE(format, 0, 92)
  rawbytes.writeU32LE(format, 4, 0x40000000)
  rawbytes.writeU32LE(format, 20, foreground)
  SendMessageBufferW(hwnd, EM_SETCHARFORMAT, 4, format)
end function

function textLength(hwnd)
  return GetWindowTextLengthW(hwnd)
end function

function selectEnd(hwnd)
  length = textLength(hwnd)
  SendMessageW(hwnd, EM_SETSEL, length, length)
end function

function textEnd(hwnd)
  options = bytes(8)
  rawbytes.writeU32LE(options, 0, GTL_NUMCHARS)
  rawbytes.writeU32LE(options, 4, 1200)
  return SendMessageW(hwnd, EM_GETTEXTLENGTHEX, nativeBytesPtr(options), 0)
end function

function _wideText(value)
  required = _wideSize(65001, 8, value, -1, 0, 0)
  if required <= 0 then return end if
  wide = bytes(required * 2, 0)
  if _wideBytes(65001, 8, value, -1, wide, required) <= 0 then return end if
  return wide
end function

function _replaceSelection(hwnd, value)
  // The compiler's wstr conversion buffer is too small for long chat messages.
  if len(value) < 4000 then SendMessageTextW(hwnd, EM_REPLACESEL, 0, value) return end if
  wide = _wideText(value)
  if wide is not void then SendMessageBufferW(hwnd, EM_REPLACESEL, 0, wide) end if
end function

function appendText(hwnd, value)
  view = captureRichTextView(hwnd)
  selectEnd(hwnd)
  _replaceSelection(hwnd, value)
  restoreRichTextView(hwnd, view)
end function

function replaceText(hwnd, start, value)
  view = captureRichTextView(hwnd)
  SendMessageW(hwnd, EM_SETSEL, start, textLength(hwnd))
  _replaceSelection(hwnd, value)
  restoreRichTextView(hwnd, view)
end function

// Refresh one placeholder without moving the reader's selection or viewport.
function replaceCharacter(hwnd, index, value)
  view = captureRichTextView(hwnd)
  SendMessageW(hwnd, EM_SETSEL, index, index + 1)
  SendMessageTextW(hwnd, EM_REPLACESEL, 0, value)
  restoreRichTextView(hwnd, view)
end function

function scrollToEnd(hwnd)
  if hwnd != 0 then SendMessageW(hwnd, WM_VSCROLL, SB_BOTTOM, 0) end if
end function

function insertRtf(hwnd, rtf, replaceFrom = -1)
  data = bytes(rtf)
  terminated = bytes(len(data) + 1, 0)
  CopyNativeBytes(nativeBytesPtr(terminated), data, len(data))
  options = bytes(8, 0)
  rawbytes.writeU32LE(options, 0, 2)
  rawbytes.writeU32LE(options, 4, 65001)
  if replaceFrom < 0 then selectEnd(hwnd)
  else SendMessageW(hwnd, EM_SETSEL, replaceFrom, textLength(hwnd)) end if
  before = textLength(hwnd)
  SendMessageW(hwnd, EM_SETREADONLY, 0, 0)
  inserted = SendMessageBufferW(hwnd, EM_SETTEXTEX, nativeBytesPtr(options), terminated)
  SendMessageW(hwnd, EM_SETREADONLY, 1, 0)
  return inserted > 0 and (replaceFrom >= 0 or textLength(hwnd) > before)
end function

function textPosition(hwnd, needle)
  query = bytes(32)
  rawbytes.writeU32LE(query, 4, 0xFFFFFFFF)
  wide = _wideText(needle)
  if wide is void then return end if
  _putPointer(query, 8, nativeBytesPtr(wide))
  index = SendMessageBufferW(hwnd, EM_FINDTEXTEXW, 1, query)
  if index == -1 then return end if
  point = bytes(8)
  SendMessageW(hwnd, EM_POSFROMCHAR, nativeBytesPtr(point), index)
  return [rawbytes.readU32LE(point, 0), rawbytes.readU32LE(point, 4)]
end function

function isBold(hwnd, start)
  SendMessageW(hwnd, EM_SETSEL, start, start + 1)
  format = bytes(92)
  rawbytes.writeU32LE(format, 0, 92)
  SendMessageBufferW(hwnd, EM_GETCHARFORMAT, 1, format)
  return (rawbytes.readU32LE(format, 8) & 1) != 0
end function

function setTextLimit(hwnd, limit)
  SendMessageW(hwnd, EM_EXLIMITTEXT, 0, limit)
end function

function setMargins(hwnd, left, right)
  SendMessageW(hwnd, EM_SETMARGINS, 3, left | (right << 16))
end function

function setPlaceholder(hwnd, text)
  SendMessageTextW(hwnd, 0x1501, 1, text)
end function

struct ImagePreview
  token
  counter

  static function create()
    input = bytes(24, 0)
    rawbytes.writeU32LE(input, 0, 1)
    token = bytes(8, 0)
    if GdiplusStartup(token, input, 0) != 0 then return ImagePreview(0, 0) end if
    return ImagePreview(_readPointer(token, 0), 0)
  end function

  function close()
    if this.token != 0 then
      GdiplusShutdown(this.token)
      this.token = 0
    end if
  end function

  function rtf(path, maxWidth, maxHeight)
    if this.token == 0 then return error(1785, "Bildvorschau nicht verfügbar") end if
    imageSlot = bytes(8, 0)
    if GdipLoadImageFromFile(path, imageSlot) != 0 then return error(1785, "Bild kann nicht dekodiert werden") end if
    image = _readPointer(imageSlot, 0)
    widthSlot = bytes(4, 0)
    heightSlot = bytes(4, 0)
    widthOk = GdipGetImageWidth(image, widthSlot)
    heightOk = GdipGetImageHeight(image, heightSlot)
    width = rawbytes.readU32LE(widthSlot, 0)
    height = rawbytes.readU32LE(heightSlot, 0)
    if widthOk != 0 or heightOk != 0 or width == 0 or height == 0 or width > 20000 or height > 20000 then GdipDisposeImage(image) return error(1785, "Ungültige Bildgröße") end if
    previewWidth = width
    previewHeight = height
    if width > maxWidth or height > maxHeight then
      if width * maxHeight > height * maxWidth then
        previewWidth = maxWidth
        previewHeight = math.floorInt(height * maxWidth * 1.0 / width)
      else
        previewHeight = maxHeight
        previewWidth = math.floorInt(width * maxHeight * 1.0 / height)
      end if
    end if
    if previewWidth < 1 then previewWidth = 1 end if
    if previewHeight < 1 then previewHeight = 1 end if
    thumbnailSlot = bytes(8, 0)
    created = GdipGetImageThumbnail(image, previewWidth, previewHeight, thumbnailSlot, 0, 0)
    GdipDisposeImage(image)
    if created != 0 then return error(1785, "Bildvorschau konnte nicht erzeugt werden") end if
    thumbnail = _readPointer(thumbnailSlot, 0)
    tempBuffer = bytes(520, 0)
    pathLength = GetTempPathW(260, tempBuffer)
    if pathLength == 0 or pathLength >= 260 then GdipDisposeImage(thumbnail) return error(1785, "Temporärer Ordner nicht verfügbar") end if
    tempRoot = decode16Z(tempBuffer)
    this.counter = this.counter + 1
    tempFile = tempRoot + "MiniLLM-preview-" + str(GetCurrentProcessId()) + "-" + str(this.counter) + ".png"
    encoder = bytes(16, 0)
    pngClsid = [6, 244, 124, 85, 4, 26, 211, 17, 154, 115, 0, 0, 248, 30, 243, 46]
    for i = 0 to 15
      encoder[i] = pngClsid[i]
    end for
    saved = GdipSaveImageToFile(thumbnail, tempFile, encoder, 0)
    GdipDisposeImage(thumbnail)
    if saved != 0 then DeleteFileW(tempFile) return error(1785, "Bildvorschau konnte nicht gespeichert werden") end if
    picture = try(files.readAllBytes(tempFile, 2000000))
    DeleteFileW(tempFile)
    if typeof(picture) == "error" then return picture end if
    return "{\\rtf1\\ansi{\\pict\\pngblip\\picw" + str(previewWidth) + "\\pich" + str(previewHeight) + "\\picwgoal" + str(previewWidth * 15) + "\\pichgoal" + str(previewHeight * 15) + " " + rawbytes.toHex(picture) + "}}"
  end function
end struct
