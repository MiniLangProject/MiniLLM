// SPDX-License-Identifier: Apache-2.0
// Native Windows chat UI. Inference and event handling stay in MiniLang.
import std.llm_chat as chat
import std.llm_settings as cfg
import std.llm_backend as backends
import std.concurrent.channel as channels
import std.string as strings
import std.bytes as rawbytes
import std.fs as fs
import std.llm_hub as hub
import std.io.file as files
import std.path as paths
import std.llm_projects as projects
import std.math as math
import std.llm_access as access
import std.llm_modules as modules
import std.llm_json as json

extern function GetModuleHandleW(name as ptr) from "kernel32.dll" returns ptr
extern function GetLastError() from "kernel32.dll" returns u32
extern function RegisterClassW(definition as bytes) from "user32.dll" returns u16
extern function CreateWindowExW(exStyle as u32, className as wstr, title as wstr, style as u32, x as i32, y as i32, width as i32, height as i32, parent as ptr, controlId as ptr, instance as ptr, parameter as ptr) from "user32.dll" returns ptr
extern function DefWindowProcW(hwnd as ptr, message as u32, wParam as ptr, lParam as ptr) from "user32.dll" returns ptr
extern function GetMessageW(message as bytes, hwnd as ptr, minMessage as u32, maxMessage as u32) from "user32.dll" returns i32
extern function TranslateMessage(message as bytes) from "user32.dll" returns bool
extern function DispatchMessageW(message as bytes) from "user32.dll" returns ptr
extern function ShowWindow(hwnd as ptr, command as i32) from "user32.dll" returns bool
extern function UpdateWindow(hwnd as ptr) from "user32.dll" returns bool
extern function DestroyWindow(hwnd as ptr) from "user32.dll" returns bool
extern function PostQuitMessage(code as i32) from "user32.dll" returns void
extern function GetClientRect(hwnd as ptr, rect as bytes) from "user32.dll" returns bool
extern function GetWindowRect(hwnd as ptr, rect as bytes) from "user32.dll" returns bool
extern function MoveWindow(hwnd as ptr, x as i32, y as i32, width as i32, height as i32, repaint as bool) from "user32.dll" returns bool
extern function SetWindowTextW(hwnd as ptr, text as wstr) from "user32.dll" returns bool
extern function GetWindowTextW(hwnd as ptr, text as bytes, capacity as i32) from "user32.dll" returns i32
extern function GetWindowTextLengthW(hwnd as ptr) from "user32.dll" returns i32
extern function EnableWindow(hwnd as ptr, enabled as bool) from "user32.dll" returns bool
extern function SetFocus(hwnd as ptr) from "user32.dll" returns ptr
extern function SendMessageW(hwnd as ptr, message as u32, wParam as ptr, lParam as ptr) from "user32.dll" returns ptr
extern function SendMessageTextW(hwnd as ptr, message as u32, wParam as ptr, lParam as wstr) from "user32.dll" symbol "SendMessageW" returns ptr
extern function SendMessageBufferW(hwnd as ptr, message as u32, wParam as ptr, lParam as bytes) from "user32.dll" symbol "SendMessageW" returns ptr
extern function SetTimer(hwnd as ptr, id as ptr, interval as u32, callback as ptr) from "user32.dll" returns ptr
extern function KillTimer(hwnd as ptr, id as ptr) from "user32.dll" returns bool
extern function MessageBoxW(hwnd as ptr, text as wstr, caption as wstr, style as u32) from "user32.dll" returns i32
extern function LoadCursorW(instance as ptr, name as ptr) from "user32.dll" returns ptr
extern function GetStockObject(index as i32) from "gdi32.dll" returns ptr
extern function GetOpenFileNameW(options as bytes) from "comdlg32.dll" returns bool
extern function GetSaveFileNameW(options as bytes) from "comdlg32.dll" returns bool
extern function BeginPaint(hwnd as ptr, paint as bytes) from "user32.dll" returns ptr
extern function EndPaint(hwnd as ptr, paint as bytes) from "user32.dll" returns bool
extern function FillRect(hdc as ptr, rect as bytes, brush as ptr) from "user32.dll" returns i32
extern function DrawTextW(hdc as ptr, value as wstr, count as i32, rect as bytes, format as u32) from "user32.dll" returns i32
extern function InvalidateRect(hwnd as ptr, rect as ptr, erase as bool) from "user32.dll" returns bool
extern function CreateSolidBrush(color as u32) from "gdi32.dll" returns ptr
extern function CreateFontW(height as i32, width as i32, escapement as i32, orientation as i32, weight as i32, italic as u32, underline as u32, strikeOut as u32, charSet as u32, outputPrecision as u32, clipPrecision as u32, quality as u32, pitchAndFamily as u32, face as wstr) from "gdi32.dll" returns ptr
extern function SelectObject(hdc as ptr, object as ptr) from "gdi32.dll" returns ptr
extern function DeleteObject(object as ptr) from "gdi32.dll" returns bool
extern function SetTextColor(hdc as ptr, color as u32) from "gdi32.dll" returns u32
extern function SetBkColor(hdc as ptr, color as u32) from "gdi32.dll" returns u32
extern function SetBkMode(hdc as ptr, mode as i32) from "gdi32.dll" returns i32
extern function RoundRect(hdc as ptr, left as i32, top as i32, right as i32, bottom as i32, width as i32, height as i32) from "gdi32.dll" returns bool
extern function CreateCompatibleDC(hdc as ptr) from "gdi32.dll" returns ptr
extern function CreateCompatibleBitmap(hdc as ptr, width as i32, height as i32) from "gdi32.dll" returns ptr
extern function BitBlt(destination as ptr, x as i32, y as i32, width as i32, height as i32, source as ptr, sourceX as i32, sourceY as i32, operation as u32) from "gdi32.dll" returns bool
extern function DeleteDC(hdc as ptr) from "gdi32.dll" returns bool
extern function RedrawWindow(hwnd as ptr, rect as ptr, region as ptr, flags as u32) from "user32.dll" returns bool
extern function MoveNativeBytes(destination as bytes, source as ptr, count as u64) from "kernel32.dll" symbol "RtlMoveMemory" returns ptr
extern function CopyNativeBytes(destination as ptr, source as bytes, count as u64) from "kernel32.dll" symbol "RtlMoveMemory" returns ptr
extern function DwmSetWindowAttribute(hwnd as ptr, attribute as u32, value as bytes, size as u32) from "dwmapi.dll" returns i32
extern function GetFocus() from "user32.dll" returns ptr
extern function GetKeyState(key as i32) from "user32.dll" returns i32
extern function IsWindowVisible(hwnd as ptr) from "user32.dll" returns bool
extern function SHBrowseForFolderW(info as bytes) from "shell32.dll" returns ptr
extern function SHGetPathFromIDListW(pidl as ptr, path as bytes) from "shell32.dll" returns bool
extern function CoTaskMemFree(pointer as ptr) from "ole32.dll" returns void
extern function LoadLibraryW(name as wstr) from "kernel32.dll" returns ptr
extern function GetTempPathW(capacity as u32, buffer as bytes) from "kernel32.dll" returns u32
extern function GetCurrentProcessId() from "kernel32.dll" returns u32
extern function DeleteFileW(path as wstr) from "kernel32.dll" returns bool
extern function GetScrollInfo(hwnd as ptr, bar as i32, info as bytes) from "user32.dll" returns bool
extern function GdiplusStartup(token as bytes, input as bytes, output as ptr) from "gdiplus.dll" returns i32
extern function GdiplusShutdown(token as ptr) from "gdiplus.dll" returns void
extern function GdipLoadImageFromFile(path as wstr, image as bytes) from "gdiplus.dll" returns i32
extern function GdipGetImageWidth(image as ptr, width as bytes) from "gdiplus.dll" returns i32
extern function GdipGetImageHeight(image as ptr, height as bytes) from "gdiplus.dll" returns i32
extern function GdipGetImageThumbnail(image as ptr, width as u32, height as u32, thumbnail as bytes, callback as ptr, data as ptr) from "gdiplus.dll" returns i32
extern function GdipSaveImageToFile(image as ptr, path as wstr, encoder as bytes, parameters as ptr) from "gdiplus.dll" returns i32
extern function GdipDisposeImage(image as ptr) from "gdiplus.dll" returns i32

const WS_CHILD = 0x40000000
const WS_VISIBLE = 0x10000000
const WS_BORDER = 0x00800000
const WS_TABSTOP = 0x00010000
const WS_VSCROLL = 0x00200000
const WS_CLIPCHILDREN = 0x02000000
const ES_MULTILINE = 0x0004
const ES_AUTOVSCROLL = 0x0040
const ES_READONLY = 0x0800
const ES_WANTRETURN = 0x1000
const WM_CREATE = 1
const WM_DESTROY = 2
const WM_SIZE = 5
const WM_CLOSE = 16
const WM_COMMAND = 0x111
const WM_TIMER = 0x113
const WM_SETFONT = 0x30
const WM_PAINT = 0x0F
const WM_ERASEBKGND = 0x14
const WM_DRAWITEM = 0x2B
const WM_MEASUREITEM = 0x2C
const WM_CTLCOLOREDIT = 0x133
const WM_CTLCOLORLISTBOX = 0x134
const WM_CTLCOLORBTN = 0x135
const WM_CTLCOLORSTATIC = 0x138
const WM_KEYDOWN = 0x100
const WM_VSCROLL = 0x115
const EM_SETSEL = 0xB1
const EM_GETFIRSTVISIBLELINE = 0xCE
const EM_REPLACESEL = 0xC2
const EM_SETREADONLY = 0xCF
const EM_SETMARGINS = 0xD3
const EM_SETTEXTEX = 0x461
const EM_EXLIMITTEXT = 0x435
const EM_SETBKGNDCOLOR = 0x443
const EM_SETCHARFORMAT = 0x444
const SB_BOTTOM = 7
const SB_VERT = 1
const BM_GETCHECK = 0xF0
const BM_SETCHECK = 0xF1
const ID_BROWSE_MODEL = 101
const ID_LOAD_MODEL = 102
const ID_BROWSE_PROJECTOR = 103
const ID_SETTINGS = 104
const ID_SAVE = 105
const ID_OPEN = 106
const ID_CLEAR = 107
const ID_IMAGE = 108
const ID_AUDIO = 109
const ID_SEND = 110
const ID_STOP = 111
const ID_DEMO = 112
const ID_CPU = 113
const ID_DRAWER = 114
const ID_DRAWER_CLOSE = 115
const ID_MODEL_TAB = 116
const ID_TUNING_TAB = 117
const ID_HUB_TAB = 118
const ID_HUB_INSTALLED = 119
const ID_HUB_SELECT = 120
const ID_HUB_CATALOG = 121
const ID_HUB_DOWNLOAD = 122
const ID_PROJECT_LIST = 123
const ID_CHAT_LIST = 124
const ID_NEW_PROJECT = 125
const ID_PROJECT_MEMORY = 126
const ID_SAVE_MEMORY = 127
const ID_THEME = 128
const ID_PROMPT_TAB = 129
const ID_APPLY_PROMPT = 130
const ID_FILE = 131
const ID_RIGHTS_TAB = 132
const ID_MODULES_TAB = 133
const ID_RIGHTS_SAVE = 134
const ID_ADD_READ_FOLDER = 135
const ID_ADD_WRITE_FOLDER = 136
const ID_REMOVE_FOLDER = 137
const ID_MODULE_INSTALL = 138
const ID_MODULE_TOGGLE = 139
const ID_HUB_REPO = 140
const ID_HUB_FILE = 141
const ID_HUB_PROJECTOR = 142
const EN_CHANGE = 0x300
const LBS_NOTIFY = 1
const LBS_OWNERDRAWFIXED = 0x10
const LBS_HASSTRINGS = 0x40
const LB_ADDSTRING = 0x180
const LB_RESETCONTENT = 0x184
const LB_SETCURSEL = 0x186
const LB_GETCURSEL = 0x188
const LB_GETTEXT = 0x189
const LB_GETTEXTLEN = 0x18A
const CBS_DROPDOWNLIST = 3
const CBS_OWNERDRAWFIXED = 0x10
const CBS_HASSTRINGS = 0x0200
const CB_ADDSTRING = 0x143
const CB_GETCURSEL = 0x147
const CB_RESETCONTENT = 0x14B
const CB_SETCURSEL = 0x14E
const CB_GETLBTEXT = 0x148
const CB_GETLBTEXTLEN = 0x149
const BS_OWNERDRAW = 0x000B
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

struct UiPalette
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

struct UiSkin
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
end struct

struct DrawerItem
  hwnd
  x
  y
  width
  height
  page
end struct

struct UiLayout
  drawerOpen
  buildingDrawer
  drawerX
  drawerItems
  drawerButton
  drawerPage
  buildingPage
  modelTab
  tuningTab
  hubTab
end struct

struct HubControls
  installedCombo
  selectButton
  catalogCombo
  repoEdit
  fileEdit
  projectorEdit
  downloadButton
  installedPaths
  events
  worker
  downloading
  modelTarget
  projectorTarget
  previewEdit
  operation
  pendingKey
  previewKey
  previewWarning
  modelStamp
  projectorStamp
end struct

struct NavControls
  projectList
  chatList
  newProjectButton
  memoryButton
  memoryEdit
  saveMemoryButton
  themeButton
  chatIds
end struct

struct PromptControls
  tab
  systemEdit
  reasoningCombo
  applyButton
end struct

struct AccessControls
  rightsTab
  modulesTab
  toggles
  folderList
  addRead
  addWrite
  removeFolder
  apply
  moduleList
  install
  toggleModule
  moduleEntries
end struct

struct HubDownloadRequest
  repo
  filename
  projector
  revision
  context
  modelStamp
  projectorStamp
  events
end struct

struct HubCheckEvent
  kind
  message
  warning
  modelStamp
  projectorStamp
end struct

struct TuningControls
  gpuLayers
  batch
  threads
  topK
  topP
  seed
  repeatPenalty
  timeout
  stopSequences
  contextOverflow
  maxToolCalls
  maxSummaryChars
end struct

struct GuiState
  hwnd
  instance
  modelEdit
  modelBrowse
  modelLoad
  cpuCheck
  contextEdit
  maxEdit
  tempEdit
  projectorEdit
  projectorBrowse
  settingsButton
  saveButton
  openButton
  clearButton
  imageButton
  audioButton
  fileButton
  demoCheck
  transcriptEdit
  inputEdit
  sendButton
  stopButton
  statusLabel
  tuning
  transcript
  settings
  conversation
  agent
  worker
  events
  busy
  closing
  mediaPath
  filePath
  smokeOutput
  smokeMode
  smokeChatPath
  responseStart
end struct

struct RunRequest
  agent
  text
  displayText
  mediaPath
  filePath
  events
end struct

function _putPointer(buffer, offset, value)
  rawbytes.writeU32LE(buffer, offset, value & 0xFFFFFFFF)
  rawbytes.writeU32LE(buffer, offset + 4, (value >> 32) & 0xFFFFFFFF)
end function

function _wideAscii(value)
  input = bytes(value)
  output = bytes((len(input) + 1) * 2, 0)
  if len(input) > 0 then
    for i = 0 to len(input) - 1
      output[i * 2] = input[i]
    end for
  end if
  return output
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

function _numericText(value)
  result = str(value)
  if strings.endsWith(result, ".") then result = result + "0" end if
  return result
end function

function _rect(left, top, right, bottom)
  value = bytes(16, 0)
  rawbytes.writeU32LE(value, 0, left)
  rawbytes.writeU32LE(value, 4, top)
  rawbytes.writeU32LE(value, 8, right)
  rawbytes.writeU32LE(value, 12, bottom)
  return value
end function

function _readPointer(value, offset)
  return rawbytes.readU32LE(value, offset) | (rawbytes.readU32LE(value, offset + 4) << 32)
end function

function _drawText(hdc, value, left, top, right, bottom, font, color, flags)
  SelectObject(hdc, font)
  SetTextColor(hdc, color)
  SetBkMode(hdc, 1)
  DrawTextW(hdc, value, -1, _rect(left, top, right, bottom), flags | DT_NOPREFIX)
end function

function _clientSize()
  global gApp
  rect = bytes(16, 0)
  GetClientRect(gApp.hwnd, rect)
  return [rawbytes.readU32LE(rect, 8), rawbytes.readU32LE(rect, 12)]
end function

function _palette(theme)
  if theme == "light" then return UiPalette(0x00FCFAF8, 0x00F9F5F1, 0x00FFFFFF, 0x00FAF7F5, 0x002D2117, 0x00796559, 0x00EB6325, 0x00EAE0D8, 0x00F5EEE9) end if
  return UiPalette(COLOR_CANVAS, COLOR_SIDEBAR, COLOR_PANEL, COLOR_INPUT, COLOR_TEXT, COLOR_MUTED, COLOR_ACCENT, COLOR_BORDER, 0x003A3531)
end function

function _replaceBrushes()
  global gSkin, gPalette
  if gSkin.canvasBrush != 0 then DeleteObject(gSkin.canvasBrush) end if
  if gSkin.sidebarBrush != 0 then DeleteObject(gSkin.sidebarBrush) end if
  if gSkin.panelBrush != 0 then DeleteObject(gSkin.panelBrush) end if
  if gSkin.inputBrush != 0 then DeleteObject(gSkin.inputBrush) end if
  if gSkin.accentBrush != 0 then DeleteObject(gSkin.accentBrush) end if
  if gSkin.buttonBrush != 0 then DeleteObject(gSkin.buttonBrush) end if
  if gSkin.borderBrush != 0 then DeleteObject(gSkin.borderBrush) end if
  gSkin.canvasBrush = CreateSolidBrush(gPalette.canvas)
  gSkin.sidebarBrush = CreateSolidBrush(gPalette.sidebar)
  gSkin.panelBrush = CreateSolidBrush(gPalette.panel)
  gSkin.inputBrush = CreateSolidBrush(gPalette.input)
  gSkin.accentBrush = CreateSolidBrush(gPalette.accent)
  gSkin.buttonBrush = CreateSolidBrush(gPalette.button)
  gSkin.borderBrush = CreateSolidBrush(gPalette.border)
end function

function _createSkin()
  global gSkin, gPalette
  gSkin = UiSkin(
    CreateFontW(-18, 0, 0, 0, 400, 0, 0, 0, 1, 0, 0, 5, 0, "Segoe UI"),
    CreateFontW(-14, 0, 0, 0, 400, 0, 0, 0, 1, 0, 0, 5, 0, "Segoe UI"),
    CreateFontW(-26, 0, 0, 0, 600, 0, 0, 0, 1, 0, 0, 5, 0, "Segoe UI"),
    CreateFontW(-16, 0, 0, 0, 600, 0, 0, 0, 1, 0, 0, 5, 0, "Segoe UI"),
    0, 0, 0, 0, 0, 0, 0
  )
  _replaceBrushes()
end function

function _setTheme(theme)
  global gApp, gPalette, gWorkspace, gLayout, gPendingPreview
  gPalette = _palette(theme)
  _replaceBrushes()
  dark = bytes(4, 0)
  if theme == "dark" then rawbytes.writeU32LE(dark, 0, 1) end if
  DwmSetWindowAttribute(gApp.hwnd, 20, dark, 4)
  _formatTranscript()
  _formatTranscript(gPendingPreview)
  _scrollTranscript()
  gWorkspace.theme = theme
  saved = try(gWorkspace.save())
  RedrawWindow(gApp.hwnd, 0, 0, 0x0085)
  for i = 0 to len(gLayout.drawerItems) - 1
    InvalidateRect(gLayout.drawerItems[i].hwnd, 0, true)
  end for
end function

function _freeSkin()
  global gSkin
  DeleteObject(gSkin.normalFont)
  DeleteObject(gSkin.smallFont)
  DeleteObject(gSkin.titleFont)
  DeleteObject(gSkin.strongFont)
  DeleteObject(gSkin.canvasBrush)
  DeleteObject(gSkin.sidebarBrush)
  DeleteObject(gSkin.panelBrush)
  DeleteObject(gSkin.inputBrush)
  DeleteObject(gSkin.accentBrush)
  DeleteObject(gSkin.buttonBrush)
  DeleteObject(gSkin.borderBrush)
end function

function _paint()
  global gApp, gSkin, gLayout, gPalette, gWorkspace
  paint = bytes(72, 0)
  target = BeginPaint(gApp.hwnd, paint)
  if target == 0 then return end if
  size = _clientSize()
  width = size[0]
  height = size[1]
  memoryDC = CreateCompatibleDC(target)
  bitmap = CreateCompatibleBitmap(target, width, height)
  oldBitmap = SelectObject(memoryDC, bitmap)
  hdc = memoryDC
  FillRect(hdc, _rect(0, 0, width, height), gSkin.canvasBrush)
  FillRect(hdc, _rect(0, 0, 246, height), gSkin.sidebarBrush)
  FillRect(hdc, _rect(246, 0, 247, height), gSkin.borderBrush)
  FillRect(hdc, _rect(247, 91, width, 92), gSkin.borderBrush)
  SelectObject(hdc, gSkin.accentBrush)
  SelectObject(hdc, GetStockObject(8))
  RoundRect(hdc, 20, 23, 58, 61, 14, 14)
  _drawText(hdc, "M", 20, 25, 58, 58, gSkin.strongFont, gPalette.sidebar, DT_CENTER | DT_VCENTER | DT_SINGLELINE)
  _drawText(hdc, "MiniLLM", 70, 23, 226, 49, gSkin.titleFont, gPalette.text, DT_SINGLELINE)
  _drawText(hdc, "LOCAL STUDIO", 72, 50, 225, 70, gSkin.smallFont, gPalette.muted, DT_SINGLELINE)
  _drawText(hdc, "PROJEKTE", 24, 88, 220, 107, gSkin.smallFont, gPalette.muted, DT_SINGLELINE)
  _drawText(hdc, "CHATS", 24, 289, 220, 310, gSkin.smallFont, gPalette.muted, DT_SINGLELINE)
  _drawText(hdc, "MODELL", 24, height - 157, 220, height - 137, gSkin.smallFont, gPalette.muted, DT_SINGLELINE)
  SelectObject(hdc, gSkin.panelBrush)
  RoundRect(hdc, 16, height - 132, 229, height - 28, 18, 18)
  modelName = gApp.settings.modelPath
  if modelName == "" then modelName = "Noch kein Modell" end if
  slash = strings.lastIndexOf(modelName, "\\")
  forward = strings.lastIndexOf(modelName, "/")
  if forward > slash then slash = forward end if
  if slash >= 0 then modelName = strings.substr(modelName, slash + 1, len(modelName) - slash - 1) end if
  _drawText(hdc, modelName, 29, height - 114, 215, height - 89, gSkin.strongFont, gPalette.text, DT_SINGLELINE | DT_END_ELLIPSIS)
  device = "GGUF lokal laden"
  if gApp.conversation is not void then device = gApp.conversation.model.device + " / " + gApp.conversation.profile end if
  _drawText(hdc, device, 29, height - 82, 215, height - 58, gSkin.smallFont, gPalette.muted, DT_SINGLELINE | DT_END_ELLIPSIS)
  mainRight = width
  if gLayout.drawerOpen then mainRight = width - 350 end if
  chatTitle = "Dein lokaler Chat"
  if gWorkspace.activeProjectId != "" then
    project = gWorkspace.findProject(gWorkspace.activeProjectId)
    if project is not void then chatTitle = project.name end if
  end if
  _drawText(hdc, chatTitle, 278, 22, mainRight - 262, 58, gSkin.titleFont, gPalette.text, DT_SINGLELINE | DT_END_ELLIPSIS)
  if gApp.transcript == "" then
    centerX = 247 + ((mainRight - 247) >> 1)
    centerY = 130 + ((height - 330) >> 1)
    _drawText(hdc, "Was möchtest du wissen?", 278, centerY - 45, mainRight - 24, centerY + 5, gSkin.titleFont, gPalette.text, DT_CENTER | DT_VCENTER | DT_SINGLELINE)
    hint = "Dein Modell läuft lokal auf deinem Rechner."
    if gApp.conversation is void then hint = "Öffne Einstellungen unten rechts und lade ein Modell." end if
    _drawText(hdc, hint, 278, centerY + 13, mainRight - 24, centerY + 43, gSkin.normalFont, gPalette.muted, DT_CENTER | DT_VCENTER | DT_SINGLELINE)
  end if
  chatWidth = mainRight - 247 - 56
  chatLeft = 247 + ((mainRight - 247 - chatWidth) >> 1)
  SelectObject(hdc, gSkin.inputBrush)
  RoundRect(hdc, chatLeft, height - COMPOSER_TOP_OFFSET, chatLeft + chatWidth, height - 55, 22, 22)
  if gLayout.drawerOpen then
    FillRect(hdc, _rect(width - 351, 0, width, height), gSkin.borderBrush)
    FillRect(hdc, _rect(width - 350, 0, width, height), gSkin.panelBrush)
    drawerTitle = "Einstellungen"
    if gLayout.drawerPage == 4 then drawerTitle = "Projektgedächtnis" end if
    _drawText(hdc, drawerTitle, width - 326, 26, width - 60, 62, gSkin.titleFont, gPalette.text, DT_SINGLELINE)
    drawerHint = "Änderungen gelten beim Laden des Modells."
    if gLayout.drawerPage == 4 then drawerHint = "Notizen für alle Chats dieses Projekts." end if
    if gLayout.drawerPage == 5 then drawerHint = "Prompt und Reasoning für neue Antworten." end if
    if gLayout.drawerPage == 6 then
      drawerHint = "Vorgaben für neue Chats einstellen."
      if gWorkspace.activeChatId != "" then drawerHint = "Werkzeuge für diesen Chat freigeben." end if
    end if
    if gLayout.drawerPage == 7 then drawerHint = "Erweiterungen aus MiniLang hinzufügen." end if
    _drawText(hdc, drawerHint, width - 326, 65, width - 25, 88, gSkin.smallFont, gPalette.muted, DT_SINGLELINE)
    detail = ""
    if gLayout.drawerPage == 6 then detail = "Ohne Chat gelten Rechte für neue Chats." end if
    if gLayout.drawerPage == 7 then detail = "Module haben deine Windows-Rechte." end if
    if detail != "" then _drawText(hdc, detail, width - 326, 544, width - 24, 568, gSkin.smallFont, gPalette.muted, DT_SINGLELINE | DT_END_ELLIPSIS) end if
  end if
  BitBlt(target, 0, 0, width, height, memoryDC, 0, 0, 0x00CC0020)
  SelectObject(memoryDC, oldBitmap)
  DeleteObject(bitmap)
  DeleteDC(memoryDC)
  EndPaint(gApp.hwnd, paint)
end function

function _drawButton(pointer)
  global gSkin, gLayout, gPalette
  item = bytes(64, 0)
  MoveNativeBytes(item, pointer, 64)
  id = rawbytes.readU32LE(item, 4)
  state = rawbytes.readU32LE(item, 16)
  hwnd = _readPointer(item, 24)
  hdc = _readPointer(item, 32)
  left = rawbytes.readU32LE(item, 40)
  top = rawbytes.readU32LE(item, 44)
  right = rawbytes.readU32LE(item, 48)
  bottom = rawbytes.readU32LE(item, 52)
  backgroundBrush = gSkin.sidebarBrush
  if id == ID_IMAGE or id == ID_AUDIO or id == ID_FILE or id == ID_SEND or id == ID_STOP then backgroundBrush = gSkin.inputBrush end if
  if id == ID_MODEL_TAB or id == ID_TUNING_TAB or id == ID_HUB_TAB or id == ID_PROMPT_TAB or id == ID_RIGHTS_TAB or id == ID_MODULES_TAB or id == ID_RIGHTS_SAVE or id == ID_ADD_READ_FOLDER or id == ID_ADD_WRITE_FOLDER or id == ID_REMOVE_FOLDER or id == ID_MODULE_INSTALL or id == ID_MODULE_TOGGLE or id == ID_SETTINGS or id == ID_LOAD_MODEL or id == ID_BROWSE_MODEL or id == ID_BROWSE_PROJECTOR or id == ID_HUB_SELECT or id == ID_HUB_DOWNLOAD or id == ID_SAVE_MEMORY or id == ID_APPLY_PROMPT or id == ID_THEME then backgroundBrush = gSkin.panelBrush end if
  if id == ID_DRAWER then backgroundBrush = gSkin.canvasBrush end if
  FillRect(hdc, _rect(left, top, right, bottom), backgroundBrush)
  brush = gSkin.buttonBrush
  textColor = gPalette.text
  if id == ID_CLEAR or id == ID_SEND or id == ID_LOAD_MODEL or id == ID_HUB_DOWNLOAD or id == ID_SAVE_MEMORY or id == ID_APPLY_PROMPT or id == ID_RIGHTS_SAVE or id == ID_MODULE_INSTALL then brush = gSkin.accentBrush textColor = gPalette.sidebar end if
  if id == ID_DRAWER and gLayout.drawerOpen then brush = gSkin.panelBrush end if
  if (id == ID_MODEL_TAB and gLayout.drawerPage == 1) or (id == ID_TUNING_TAB and gLayout.drawerPage == 2) or (id == ID_HUB_TAB and gLayout.drawerPage == 3) or (id == ID_PROMPT_TAB and gLayout.drawerPage == 5) or (id == ID_RIGHTS_TAB and gLayout.drawerPage == 6) or (id == ID_MODULES_TAB and gLayout.drawerPage == 7) then brush = gSkin.accentBrush textColor = gPalette.sidebar end if
  if (state & 1) != 0 then brush = gSkin.borderBrush end if
  if (state & 4) != 0 then textColor = gPalette.muted end if
  SelectObject(hdc, brush)
  SelectObject(hdc, GetStockObject(8))
  RoundRect(hdc, left, top, right, bottom, 16, 16)
  label = _readText(hwnd)
  if label == "" and id == ID_AUDIO then label = "+ Audio" end if
  font = gSkin.strongFont
  if id == ID_MODEL_TAB or id == ID_TUNING_TAB or id == ID_PROMPT_TAB or id == ID_RIGHTS_TAB or id == ID_MODULES_TAB or id == ID_HUB_TAB then font = gSkin.smallFont end if
  _drawText(hdc, label, left + 4, top, right - 4, bottom, font, textColor, DT_CENTER | DT_VCENTER | DT_SINGLELINE)
end function

function _drawCombo(pointer)
  global gSkin, gPalette
  item = bytes(64, 0)
  MoveNativeBytes(item, pointer, 64)
  index = rawbytes.readU32LE(item, 8)
  state = rawbytes.readU32LE(item, 16)
  hwnd = _readPointer(item, 24)
  hdc = _readPointer(item, 32)
  left = rawbytes.readU32LE(item, 40)
  top = rawbytes.readU32LE(item, 44)
  right = rawbytes.readU32LE(item, 48)
  bottom = rawbytes.readU32LE(item, 52)
  brush = gSkin.inputBrush
  color = gPalette.text
  if (state & 1) != 0 then brush = gSkin.accentBrush color = gPalette.sidebar end if
  FillRect(hdc, _rect(left, top, right, bottom), brush)
  if index == 0xFFFFFFFF then return end if
  length = SendMessageW(hwnd, CB_GETLBTEXTLEN, index, 0)
  if length < 0 or length > 1024 then return end if
  buffer = bytes((length + 1) * 2, 0)
  SendMessageBufferW(hwnd, CB_GETLBTEXT, index, buffer)
  label = decode16Z(buffer)
  if typeof(label) == "string" then _drawText(hdc, label, left + 6, top, right - 4, bottom, gSkin.normalFont, color, DT_VCENTER | DT_SINGLELINE | DT_END_ELLIPSIS) end if
end function

function _drawList(pointer)
  global gSkin, gPalette
  item = bytes(64, 0)
  MoveNativeBytes(item, pointer, 64)
  index = rawbytes.readU32LE(item, 8)
  state = rawbytes.readU32LE(item, 16)
  hwnd = _readPointer(item, 24)
  hdc = _readPointer(item, 32)
  left = rawbytes.readU32LE(item, 40)
  top = rawbytes.readU32LE(item, 44)
  right = rawbytes.readU32LE(item, 48)
  bottom = rawbytes.readU32LE(item, 52)
  brush = gSkin.sidebarBrush
  color = gPalette.text
  if (state & 1) != 0 then brush = gSkin.buttonBrush end if
  FillRect(hdc, _rect(left, top, right, bottom), brush)
  if index == 0xFFFFFFFF then return end if
  length = SendMessageW(hwnd, LB_GETTEXTLEN, index, 0)
  if length < 0 or length > 1024 then return end if
  buffer = bytes((length + 1) * 2, 0)
  SendMessageBufferW(hwnd, LB_GETTEXT, index, buffer)
  label = decode16Z(buffer)
  if typeof(label) == "string" then _drawText(hdc, label, left + 10, top, right - 4, bottom, gSkin.normalFont, color, DT_VCENTER | DT_SINGLELINE | DT_END_ELLIPSIS) end if
end function

function _measureCombo(pointer)
  item = bytes(32, 0)
  MoveNativeBytes(item, pointer, 32)
  rawbytes.writeU32LE(item, 16, 29)
  CopyNativeBytes(pointer, item, 32)
end function

function _controlColor(hdc, child, message)
  global gApp, gSkin, gLayout, gPalette, gNav, gSpeedLabel, gPendingLabel, gPendingPreview
  brush = gSkin.sidebarBrush
  background = gPalette.sidebar
  textColor = gPalette.muted
  if child == gApp.transcriptEdit then brush = gSkin.canvasBrush background = gPalette.canvas textColor = gPalette.text end if
  if child == gPendingPreview then brush = gSkin.canvasBrush background = gPalette.canvas textColor = gPalette.text end if
  if child == gApp.inputEdit then brush = gSkin.inputBrush background = gPalette.input textColor = gPalette.text end if
  if child == gApp.statusLabel or child == gSpeedLabel or child == gPendingLabel then brush = gSkin.canvasBrush background = gPalette.canvas end if
  if len(gLayout.drawerItems) > 0 then
    for i = 0 to len(gLayout.drawerItems) - 1
      if child == gLayout.drawerItems[i].hwnd then brush = gSkin.panelBrush background = gPalette.panel textColor = gPalette.text break end if
    end for
  end if
  if (message == WM_CTLCOLOREDIT or message == WM_CTLCOLORLISTBOX) and child != gApp.inputEdit and child != gApp.transcriptEdit and child != gPendingPreview and child != gNav.projectList and child != gNav.chatList then
    brush = gSkin.inputBrush
    background = gPalette.input
  end if
  SetTextColor(hdc, textColor)
  SetBkColor(hdc, background)
  return brush
end function

function _status(value)
  global gApp
  if gApp.statusLabel != 0 then SetWindowTextW(gApp.statusLabel, value) end if
end function

function _formatTranscript(target = void)
  global gApp, gPalette
  if target is void then target = gApp.transcriptEdit end if
  if target == 0 then return end if
  SendMessageW(target, EM_SETBKGNDCOLOR, 0, gPalette.canvas)
  format = bytes(92, 0)
  rawbytes.writeU32LE(format, 0, 92)
  rawbytes.writeU32LE(format, 4, 0x40000000)
  rawbytes.writeU32LE(format, 20, gPalette.text)
  SendMessageBufferW(target, EM_SETCHARFORMAT, 4, format)
end function

function _selectTextEnd(hwnd)
  length = GetWindowTextLengthW(hwnd)
  SendMessageW(hwnd, EM_SETSEL, length, length)
end function

function _scrollTranscript()
  global gApp
  if gApp.transcriptEdit == 0 then return end if
  SendMessageW(gApp.transcriptEdit, WM_VSCROLL, SB_BOTTOM, 0)
end function

function _error(value)
  global gApp
  _status(value)
  MessageBoxW(gApp.hwnd, value, "MiniLLMGui", 0x10)
end function

function _append(value)
  global gApp
  wasEmpty = gApp.transcript == ""
  gApp.transcript = gApp.transcript + value
  if len(gApp.transcript) > 60000 then gApp.transcript = strings.substr(gApp.transcript, len(gApp.transcript) - 50000, 50000) end if
  _selectTextEnd(gApp.transcriptEdit)
  SendMessageTextW(gApp.transcriptEdit, EM_REPLACESEL, 0, value)
  ShowWindow(gApp.transcriptEdit, 5)
  if wasEmpty then InvalidateRect(gApp.hwnd, 0, false) end if
  _scrollTranscript()
end function

function _insertRtf(rtf, target = void)
  global gApp
  if target is void then target = gApp.transcriptEdit end if
  data = bytes(rtf)
  terminated = bytes(len(data) + 1, 0)
  CopyNativeBytes(nativeBytesPtr(terminated), data, len(data))
  options = bytes(8, 0)
  rawbytes.writeU32LE(options, 0, 2)
  rawbytes.writeU32LE(options, 4, 65001)
  _selectTextEnd(target)
  before = GetWindowTextLengthW(target)
  SendMessageW(target, EM_SETREADONLY, 0, 0)
  inserted = SendMessageBufferW(target, EM_SETTEXTEX, nativeBytesPtr(options), terminated)
  SendMessageW(target, EM_SETREADONLY, 1, 0)
  after = GetWindowTextLengthW(target)
  _formatTranscript(target)
  if target == gApp.transcriptEdit then _scrollTranscript() end if
  return inserted > 0 and after > before
end function

function _imageRtf(path, maxWidth = 420, maxHeight = 260)
  global gGdiToken, gPreviewCounter
  if gGdiToken == 0 then return error(1785, "Bildvorschau nicht verfügbar") end if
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
  gPreviewCounter = gPreviewCounter + 1
  tempFile = tempRoot + "MiniLLM-preview-" + str(GetCurrentProcessId()) + "-" + str(gPreviewCounter) + ".png"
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

function _isImageFile(path)
  lower = strings.toLowerAscii(path)
  return strings.endsWith(lower, ".png") or strings.endsWith(lower, ".jpg") or strings.endsWith(lower, ".jpeg") or strings.endsWith(lower, ".gif") or strings.endsWith(lower, ".bmp") or strings.endsWith(lower, ".tif") or strings.endsWith(lower, ".tiff")
end function

function _appendAttachment(path, kind)
  if kind == "file" and _isImageFile(path) then kind = "image" end if
  name = paths.fileName(path)
  if name == "" then name = path end if
  if kind == "image" then
    _append("🖼  " + name + "\r\n")
    if fs.isFile(path) then
      rtf = try(_imageRtf(path))
      if typeof(rtf) == "string" and _insertRtf(rtf) then _append("\r\n") return true end if
    end if
    _append("[Bildvorschau nicht verfügbar]\r\n")
    return false
  end if
  if kind == "audio" then _append("♫  Audio: " + name + "\r\n") return true end if
  _append("▣  Datei: " + name + "\r\n")
  return true
end function

function _updatePendingLabel()
  global gApp, gPendingLabel, gPendingPreview
  if gPendingLabel == 0 then return end if
  label = ""
  if gApp.mediaPath != "" then label = "Angehängt: " + paths.fileName(gApp.mediaPath) end if
  if gApp.filePath != "" then label = "Datei: " + paths.fileName(gApp.filePath) end if
  SetWindowTextW(gPendingLabel, label)
  if gPendingPreview != 0 then
    path = gApp.mediaPath
    if gApp.filePath != "" then path = gApp.filePath end if
    SetWindowTextW(gPendingPreview, "")
    if path != "" then
      shown = false
      if _isImageFile(path) and fs.isFile(path) then
        preview = try(_imageRtf(path, 280, 62))
        if typeof(preview) == "string" then shown = _insertRtf(preview, gPendingPreview) end if
      end if
      if not shown then
        caption = "▣ Datei: " + paths.fileName(path)
        if gApp.mediaPath != "" then caption = "♫ Audio: " + paths.fileName(path) end if
        SetWindowTextW(gPendingPreview, caption)
      end if
    end if
    _layout()
  end if
end function

function _fileDialog(saveFile, title)
  global gApp
  selected = bytes(8192, 0)
  caption = _wideAscii(title)
  options = bytes(152, 0)
  rawbytes.writeU32LE(options, 0, 152)
  _putPointer(options, 8, gApp.hwnd)
  _putPointer(options, 48, nativeBytesPtr(selected))
  rawbytes.writeU32LE(options, 56, 4096)
  _putPointer(options, 88, nativeBytesPtr(caption))
  flags = 0x00080000 | 0x00000800
  if saveFile then flags = flags | 0x00000002 else flags = flags | 0x00001000 end if
  rawbytes.writeU32LE(options, 96, flags)
  chosen = false
  if saveFile then chosen = GetSaveFileNameW(options) else chosen = GetOpenFileNameW(options) end if
  if not chosen then return "" end if
  result = decode16Z(selected)
  if typeof(result) != "string" then return "" end if
  return result
end function

function _chooseFolder()
  global gApp
  display = bytes(520, 0)
  title = _wideAscii("Projektverzeichnis auswählen")
  info = bytes(64, 0)
  _putPointer(info, 0, gApp.hwnd)
  _putPointer(info, 16, nativeBytesPtr(display))
  _putPointer(info, 24, nativeBytesPtr(title))
  rawbytes.writeU32LE(info, 32, 0x51)
  pidl = SHBrowseForFolderW(info)
  if pidl == 0 then return "" end if
  selected = bytes(65536, 0)
  valid = SHGetPathFromIDListW(pidl, selected)
  CoTaskMemFree(pidl)
  if not valid then return "" end if
  folder = decode16Z(selected)
  if typeof(folder) != "string" then return "" end if
  return folder
end function

function _themeLabel()
  global gWorkspace
  if gWorkspace.theme == "dark" then return "Tagmodus einschalten" end if
  return "Nachtmodus einschalten"
end function

function _updateSpeedLabel()
  global gSpeedLabel, gWorkspace
  if gSpeedLabel == 0 then return end if
  label = "Letzte Antwort: – Tok/s"
  record = gWorkspace.findChat(gWorkspace.activeChatId)
  if record is not void and record.lastTokensPerSecond > 0 then label = "Letzte Antwort: " + chat.formatTokenRate(record.lastTokensPerSecond) + " Tok/s" end if
  SetWindowTextW(gSpeedLabel, label)
end function

function _refreshSidebar()
  global gWorkspace, gNav, gAccess
  if gNav.projectList == 0 then return end if
  SendMessageW(gNav.projectList, LB_RESETCONTENT, 0, 0)
  SendMessageTextW(gNav.projectList, LB_ADDSTRING, 0, "Alle Chats")
  projectSelected = 0
  if len(gWorkspace.projects) > 0 then
    for i = 0 to len(gWorkspace.projects) - 1
      project = gWorkspace.projects[i]
      SendMessageTextW(gNav.projectList, LB_ADDSTRING, 0, project.name)
      if project.id == gWorkspace.activeProjectId then projectSelected = i + 1 end if
    end for
  end if
  SendMessageW(gNav.projectList, LB_SETCURSEL, projectSelected, 0)
  EnableWindow(gNav.memoryButton, projectSelected != 0)
  SendMessageW(gNav.chatList, LB_RESETCONTENT, 0, 0)
  gNav.chatIds = []
  chatSelected = -1
  if len(gWorkspace.chats) > 0 then
    for i = 0 to len(gWorkspace.chats) - 1
      record = gWorkspace.chats[i]
      if gWorkspace.activeProjectId == "" or record.projectId == gWorkspace.activeProjectId then
        SendMessageTextW(gNav.chatList, LB_ADDSTRING, 0, record.title)
        if record.id == gWorkspace.activeChatId then chatSelected = len(gNav.chatIds) end if
        gNav.chatIds = gNav.chatIds + [record.id]
      end if
    end for
  end if
  SendMessageW(gNav.chatList, LB_SETCURSEL, chatSelected, 0)
  if gAccess.folderList != 0 then _syncRightsControls() end if
  if gAccess.moduleList != 0 then _refreshModuleList() end if
end function

function _autosaveChat()
  global gWorkspace, gApp
  if gWorkspace.activeChatId == "" or gApp.conversation is void then return true end if
  location = try(gWorkspace.chatPath(gWorkspace.activeChatId))
  if typeof(location) == "error" then return location end if
  return gApp.conversation.save(location)
end function

function _newChat()
  global gWorkspace, gApp
  saved = try(_autosaveChat())
  if typeof(saved) == "error" then return saved end if
  gWorkspace.activeChatId = ""
  persisted = try(gWorkspace.save())
  if typeof(persisted) == "error" then return persisted end if
  if gApp.conversation is not void then gApp.conversation.reset() end if
  updated = try(_rebuildTools())
  if typeof(updated) == "error" then return updated end if
  gApp.mediaPath = ""
  gApp.filePath = ""
  _updatePendingLabel()
  gApp.transcript = ""
  SetWindowTextW(gApp.transcriptEdit, "")
  ShowWindow(gApp.transcriptEdit, 0)
  _refreshSidebar()
  _updateSpeedLabel()
  InvalidateRect(gApp.hwnd, 0, false)
  return true
end function

function _selectProject()
  global gWorkspace, gNav
  index = SendMessageW(gNav.projectList, LB_GETCURSEL, 0, 0)
  if index < 0 then return true end if
  id = ""
  if index > 0 and index <= len(gWorkspace.projects) then id = gWorkspace.projects[index - 1].id end if
  if id == gWorkspace.activeProjectId then return true end if
  changed = try(_newChat())
  if typeof(changed) == "error" then return changed end if
  gWorkspace.activeProjectId = id
  saved = try(gWorkspace.save())
  if typeof(saved) == "error" then return saved end if
  updated = try(_rebuildTools())
  if typeof(updated) == "error" then return updated end if
  _refreshSidebar()
  return true
end function

function _selectChat()
  global gWorkspace, gNav, gApp
  index = SendMessageW(gNav.chatList, LB_GETCURSEL, 0, 0)
  if index < 0 or index >= len(gNav.chatIds) then return true end if
  id = gNav.chatIds[index]
  if id == gWorkspace.activeChatId then return true end if
  if gApp.conversation is void then return error(1785, "Zum Öffnen eines Chats zuerst das passende Modell laden.") end if
  saved = try(_autosaveChat())
  if typeof(saved) == "error" then return saved end if
  location = try(gWorkspace.chatPath(id))
  if typeof(location) == "error" then return location end if
  restored = try(gApp.conversation.restore(location))
  if typeof(restored) == "error" then _refreshSidebar() return restored end if
  gApp.mediaPath = ""
  gApp.filePath = ""
  _updatePendingLabel()
  gWorkspace.activeChatId = id
  persisted = try(gWorkspace.save())
  if typeof(persisted) == "error" then return persisted end if
  updated = try(_rebuildTools())
  if typeof(updated) == "error" then return updated end if
  _showHistory()
  _refreshSidebar()
  _updateSpeedLabel()
  return true
end function

function _control(className, title, style, x, y, width, height, id)
  global gApp, gSkin, gLayout
  actualX = x
  if gLayout.buildingDrawer then actualX = gLayout.drawerX + x end if
  hwnd = CreateWindowExW(0, className, title, WS_CHILD | WS_VISIBLE | style, actualX, y, width, height, gApp.hwnd, id, gApp.instance, 0)
  if hwnd != 0 then
    font = gSkin.normalFont
    if className == "STATIC" then font = gSkin.smallFont end if
    if className == "BUTTON" then font = gSkin.strongFont end if
    SendMessageW(hwnd, WM_SETFONT, font, 1)
    if gLayout.buildingDrawer then gLayout.drawerItems = gLayout.drawerItems + [DrawerItem(hwnd, x, y, width, height, gLayout.buildingPage)] end if
  end if
  return hwnd
end function

function _tuningField(label, value, x, y)
  _control("STATIC", label, 0, x, y, 142, 20, 0)
  return _control("EDIT", value, WS_TABSTOP | 0x80, x, y + 21, 142, 28, 0)
end function

function _showSettings()
  global gApp, gPrompt
  settings = gApp.settings
  SetWindowTextW(gApp.modelEdit, settings.modelPath)
  SetWindowTextW(gApp.projectorEdit, settings.projectorPath)
  SetWindowTextW(gApp.contextEdit, str(settings.contextTokens))
  SetWindowTextW(gApp.maxEdit, str(settings.maxTokens))
  SetWindowTextW(gApp.tempEdit, _numericText(settings.temperature))
  if settings.backend != "cpu" and (settings.requireGpu or settings.backend != "auto") and backends.availableGpu() != "" then SendMessageW(gApp.cpuCheck, BM_SETCHECK, 0, 0)
  else SendMessageW(gApp.cpuCheck, BM_SETCHECK, 1, 0) end if
  SetWindowTextW(gApp.tuning.gpuLayers, str(settings.gpuLayers))
  SetWindowTextW(gApp.tuning.batch, str(settings.batchTokens))
  SetWindowTextW(gApp.tuning.threads, str(settings.threads))
  SetWindowTextW(gApp.tuning.topK, str(settings.topK))
  SetWindowTextW(gApp.tuning.topP, _numericText(settings.topP))
  SetWindowTextW(gApp.tuning.seed, str(settings.seed))
  SetWindowTextW(gApp.tuning.repeatPenalty, _numericText(settings.repeatPenalty))
  SetWindowTextW(gApp.tuning.timeout, str(settings.timeoutMs))
  SetWindowTextW(gApp.tuning.stopSequences, strings.join(settings.stopSequences, "|"))
  SetWindowTextW(gApp.tuning.contextOverflow, settings.contextOverflow)
  SetWindowTextW(gApp.tuning.maxToolCalls, str(settings.maxToolCalls))
  SetWindowTextW(gApp.tuning.maxSummaryChars, str(settings.maxSummaryChars))
  SetWindowTextW(gPrompt.systemEdit, settings.systemPrompt)
  reasoningIndex = 0
  if settings.reasoningMode == "off" then reasoningIndex = 1 end if
  if settings.reasoningMode == "on" then reasoningIndex = 2 end if
  SendMessageW(gPrompt.reasoningCombo, CB_SETCURSEL, reasoningIndex, 0)
end function

function _buildControls(hwnd)
  global gApp, gLayout, gHub, gNav, gPrompt, gAccess, gSpeedLabel, gPendingLabel, gPendingPreview
  gApp.hwnd = hwnd
  gNav.newProjectButton = _control("BUTTON", "+ Projekt", WS_TABSTOP | BS_OWNERDRAW, 16, 112, 213, 36, ID_NEW_PROJECT)
  gNav.projectList = _control("LISTBOX", "", WS_TABSTOP | WS_VSCROLL | LBS_NOTIFY | LBS_OWNERDRAWFIXED | LBS_HASSTRINGS, 16, 157, 213, 86, ID_PROJECT_LIST)
  gNav.memoryButton = _control("BUTTON", "Projektgedächtnis", WS_TABSTOP | BS_OWNERDRAW, 16, 249, 213, 32, ID_PROJECT_MEMORY)
  gApp.clearButton = _control("BUTTON", "+ Neuer Chat", WS_TABSTOP | BS_OWNERDRAW, 16, 316, 213, 38, ID_CLEAR)
  gNav.chatList = _control("LISTBOX", "", WS_TABSTOP | WS_VSCROLL | LBS_NOTIFY | LBS_OWNERDRAWFIXED | LBS_HASSTRINGS, 16, 362, 213, 180, ID_CHAT_LIST)
  gApp.openButton = _control("BUTTON", "Chat laden", WS_TABSTOP | BS_OWNERDRAW, 16, 548, 103, 32, ID_OPEN)
  gApp.saveButton = _control("BUTTON", "Exportieren", WS_TABSTOP | BS_OWNERDRAW, 126, 548, 103, 32, ID_SAVE)
  gLayout.drawerButton = _control("BUTTON", "Einstellungen", WS_TABSTOP | BS_OWNERDRAW, 980, 710, 150, 36, ID_DRAWER)
  LoadLibraryW("Msftedit.dll")
  gApp.transcriptEdit = _control("RICHEDIT50W", "", WS_VSCROLL | ES_MULTILINE | ES_AUTOVSCROLL | ES_READONLY, 280, 112, 830, 420, 0)
  SendMessageW(gApp.transcriptEdit, EM_EXLIMITTEXT, 0, 10000000)
  _formatTranscript()
  gPendingPreview = _control("RICHEDIT50W", "", ES_MULTILINE | ES_READONLY, 300, 450, 830, 86, 0)
  _formatTranscript(gPendingPreview)
  ShowWindow(gPendingPreview, 0)
  gApp.inputEdit = _control("EDIT", "", WS_TABSTOP | ES_MULTILINE | ES_AUTOVSCROLL | ES_WANTRETURN, 300, 630, 640, 66, 0)
  gApp.imageButton = _control("BUTTON", "+ Bild", WS_TABSTOP | BS_OWNERDRAW, 300, 710, 84, 30, ID_IMAGE)
  gApp.audioButton = _control("BUTTON", "+ Audio", WS_TABSTOP | BS_OWNERDRAW, 390, 710, 84, 30, ID_AUDIO)
  gApp.fileButton = _control("BUTTON", "+ Datei", WS_TABSTOP | BS_OWNERDRAW, 480, 710, 84, 30, ID_FILE)
  gPendingLabel = _control("STATIC", "", 0, 300, 600, 650, 22, 0)
  gApp.sendButton = _control("BUTTON", "Senden  >", WS_TABSTOP | BS_OWNERDRAW, 980, 710, 110, 34, ID_SEND)
  gApp.stopButton = _control("BUTTON", "Stop", WS_TABSTOP | BS_OWNERDRAW, 980, 710, 110, 34, ID_STOP)
  gApp.statusLabel = _control("STATIC", "Kein Modell geladen", 0, 278, 64, 800, 22, 0)
  gSpeedLabel = _control("STATIC", "Letzte Antwort: – Tok/s", 0x2, 960, 29, 240, 24, 0)
  SendMessageW(gApp.transcriptEdit, EM_SETMARGINS, 3, 24 | (24 << 16))
  SendMessageW(gApp.inputEdit, EM_SETMARGINS, 3, 8 | (8 << 16))
  gLayout.buildingDrawer = true
  gLayout.buildingPage = 0
  gLayout.modelTab = _control("BUTTON", "Modell", WS_TABSTOP | BS_OWNERDRAW, 22, 96, 96, 34, ID_MODEL_TAB)
  gLayout.tuningTab = _control("BUTTON", "Tuning", WS_TABSTOP | BS_OWNERDRAW, 125, 96, 96, 34, ID_TUNING_TAB)
  gPrompt.tab = _control("BUTTON", "Prompt", WS_TABSTOP | BS_OWNERDRAW, 228, 96, 96, 34, ID_PROMPT_TAB)
  gAccess.rightsTab = _control("BUTTON", "Rechte", WS_TABSTOP | BS_OWNERDRAW, 22, 135, 96, 34, ID_RIGHTS_TAB)
  gAccess.modulesTab = _control("BUTTON", "Module", WS_TABSTOP | BS_OWNERDRAW, 125, 135, 96, 34, ID_MODULES_TAB)
  gLayout.hubTab = _control("BUTTON", "Downloads", WS_TABSTOP | BS_OWNERDRAW, 228, 135, 96, 34, ID_HUB_TAB)
  gApp.settingsButton = _control("BUTTON", "JSON / XML laden", WS_TABSTOP | BS_OWNERDRAW, 22, 583, 302, 34, ID_SETTINGS)
  gApp.modelLoad = _control("BUTTON", "Modell laden", WS_TABSTOP | BS_OWNERDRAW, 22, 628, 302, 40, ID_LOAD_MODEL)
  gNav.themeButton = _control("BUTTON", "Tagmodus", WS_TABSTOP | BS_OWNERDRAW, 22, 679, 302, 36, ID_THEME)
  gLayout.buildingPage = 1
  _control("STATIC", "GGUF-MODELL", 0, 22, 191, 300, 20, 0)
  gApp.modelEdit = _control("EDIT", "", WS_TABSTOP | 0x80, 22, 214, 302, 34, 0)
  gApp.modelBrowse = _control("BUTTON", "GGUF wählen", WS_TABSTOP | BS_OWNERDRAW, 194, 254, 130, 32, ID_BROWSE_MODEL)
  _control("STATIC", "PROJEKTOR FÜR BILD / AUDIO", 0, 22, 300, 300, 20, 0)
  gApp.projectorEdit = _control("EDIT", "", WS_TABSTOP | 0x80, 22, 323, 302, 34, 0)
  gApp.projectorBrowse = _control("BUTTON", "Datei wählen", WS_TABSTOP | BS_OWNERDRAW, 194, 362, 130, 32, ID_BROWSE_PROJECTOR)
  gpuBackend = backends.availableGpu()
  cpuLabel = "Nur CPU"
  if gpuBackend != "" then cpuLabel = "CPU statt " + backends.label(gpuBackend) end if
  gApp.cpuCheck = _control("BUTTON", cpuLabel, WS_TABSTOP | 0x3, 22, 407, 148, 27, ID_CPU)
  gApp.demoCheck = _control("BUTTON", "Demo-Tool", WS_TABSTOP | 0x3, 180, 407, 144, 27, ID_DEMO)
  gApp.contextEdit = _tuningField("Kontext", "4096", 22, 453)
  gApp.maxEdit = _tuningField("Max. Tokens", "256", 182, 453)
  gApp.tempEdit = _tuningField("Temperatur", "0.0", 22, 512)
  gLayout.buildingPage = 2
  gApp.tuning = TuningControls(
    _tuningField("GPU-Layer", "-1", 22, 191),
    _tuningField("Batch", "512", 182, 191),
    _tuningField("Threads", "0", 22, 251),
    _tuningField("Top-K", "40", 182, 251),
    _tuningField("Top-P", "0.95", 22, 311),
    _tuningField("Seed", "0", 182, 311),
    _tuningField("Repeat-Penalty", "1.0", 22, 371),
    _tuningField("Timeout (ms)", "0", 182, 371),
    _tuningField("Stop-Sequenzen (|)", "", 22, 431),
    _tuningField("Kontextüberlauf", "drop_oldest", 182, 431),
    _tuningField("Max. Tool Calls", "4", 22, 491),
    _tuningField("Zusammenfassung", "2000", 182, 491)
  )
  gLayout.buildingPage = 3
  _control("STATIC", "INSTALLIERTE GGUF-MODELLE", 0, 22, 191, 302, 20, 0)
  gHub.installedCombo = _control("COMBOBOX", "", WS_TABSTOP | WS_VSCROLL | CBS_DROPDOWNLIST | CBS_OWNERDRAWFIXED | CBS_HASSTRINGS, 22, 214, 302, 200, ID_HUB_INSTALLED)
  gHub.selectButton = _control("BUTTON", "Für Chat auswählen", WS_TABSTOP | BS_OWNERDRAW, 22, 251, 302, 34, ID_HUB_SELECT)
  _control("STATIC", "VON HUGGING FACE LADEN", 0, 22, 288, 302, 20, 0)
  gHub.catalogCombo = _control("COMBOBOX", "", WS_TABSTOP | WS_VSCROLL | CBS_DROPDOWNLIST | CBS_OWNERDRAWFIXED | CBS_HASSTRINGS, 22, 308, 302, 170, ID_HUB_CATALOG)
  _control("STATIC", "REPOSITORY (AUTOR/NAME)", 0, 22, 341, 302, 20, 0)
  gHub.repoEdit = _control("EDIT", "", WS_TABSTOP | 0x80, 22, 360, 302, 28, ID_HUB_REPO)
  _control("STATIC", "GGUF-DATEINAME", 0, 22, 393, 302, 20, 0)
  gHub.fileEdit = _control("EDIT", "", WS_TABSTOP | 0x80, 22, 412, 302, 28, ID_HUB_FILE)
  _control("STATIC", "PROJEKTOR (OPTIONAL)", 0, 22, 445, 302, 20, 0)
  gHub.projectorEdit = _control("EDIT", "", WS_TABSTOP | 0x80, 22, 464, 302, 28, ID_HUB_PROJECTOR)
  gHub.previewEdit = _control("EDIT", "", WS_TABSTOP | WS_VSCROLL | ES_MULTILINE | ES_AUTOVSCROLL | ES_READONLY, 22, 501, 302, 75, 0)
  gHub.downloadButton = _control("BUTTON", "Modell prüfen", WS_TABSTOP | BS_OWNERDRAW, 22, 583, 302, 40, ID_HUB_DOWNLOAD)
  gLayout.buildingPage = 4
  _control("STATIC", "PROJEKTNOTIZEN", 0, 22, 191, 302, 20, 0)
  gNav.memoryEdit = _control("EDIT", "", WS_TABSTOP | WS_VSCROLL | ES_MULTILINE | ES_AUTOVSCROLL | ES_WANTRETURN, 22, 217, 302, 330, 0)
  gNav.saveMemoryButton = _control("BUTTON", "Gedächtnis speichern", WS_TABSTOP | BS_OWNERDRAW, 22, 583, 302, 40, ID_SAVE_MEMORY)
  gLayout.buildingPage = 5
  _control("STATIC", "SYSTEM-PROMPT", 0, 22, 191, 302, 20, 0)
  gPrompt.systemEdit = _control("EDIT", "", WS_TABSTOP | WS_VSCROLL | ES_MULTILINE | ES_AUTOVSCROLL | ES_WANTRETURN, 22, 217, 302, 273, 0)
  _control("STATIC", "REASONING (MODELLABHÄNGIG)", 0, 22, 506, 302, 20, 0)
  gPrompt.reasoningCombo = _control("COMBOBOX", "", WS_TABSTOP | WS_VSCROLL | CBS_DROPDOWNLIST | CBS_OWNERDRAWFIXED | CBS_HASSTRINGS, 22, 529, 302, 128, 0)
  SendMessageTextW(gPrompt.reasoningCombo, CB_ADDSTRING, 0, "Auto (Modellvorgabe)")
  SendMessageTextW(gPrompt.reasoningCombo, CB_ADDSTRING, 0, "Aus (Qwen3.5)")
  SendMessageTextW(gPrompt.reasoningCombo, CB_ADDSTRING, 0, "An (Qwen3.5)")
  gPrompt.applyButton = _control("BUTTON", "Prompt anwenden", WS_TABSTOP | BS_OWNERDRAW, 22, 583, 302, 40, ID_APPLY_PROMPT)
  gLayout.buildingPage = 6
  _control("STATIC", "WERKZEUGRECHTE", 0, 22, 191, 302, 19, 0)
  rights = [
    ["list_project_files", "Projektdateien auflisten"],
    ["read_project_file", "Projektdateien lesen"],
    ["write_project_file", "Projektdateien schreiben"],
    ["search_project_chats", "Andere Projektchats durchsuchen"],
    ["read_project_memory", "Projektgedächtnis lesen"],
    ["write_project_memory", "Projektgedächtnis schreiben"],
    ["list_allowed_files", "Freigabeordner auflisten"],
    ["read_allowed_file", "Freigabeordner lesen"],
    ["write_allowed_file", "Freigabeordner schreiben"],
    ["add_numbers", "Demo: Zahlen addieren"]
  ]
  for i = 0 to len(rights) - 1
    entry = rights[i]
    control = _control("BUTTON", entry[1], WS_TABSTOP | 0x3, 22, 211 + i * 21, 302, 21, 140 + i)
    gAccess.toggles = gAccess.toggles + [[entry[0], control]]
  end for
  _control("STATIC", "WEITERE ORDNER (0–15)", 0, 22, 423, 302, 19, 0)
  gAccess.folderList = _control("LISTBOX", "", WS_TABSTOP | WS_VSCROLL | LBS_NOTIFY | LBS_OWNERDRAWFIXED | LBS_HASSTRINGS, 22, 445, 302, 55, 0)
  gAccess.addRead = _control("BUTTON", "+ Lesen", WS_TABSTOP | BS_OWNERDRAW, 22, 508, 96, 30, ID_ADD_READ_FOLDER)
  gAccess.addWrite = _control("BUTTON", "+ Schreiben", WS_TABSTOP | BS_OWNERDRAW, 123, 508, 113, 30, ID_ADD_WRITE_FOLDER)
  gAccess.removeFolder = _control("BUTTON", "Entfernen", WS_TABSTOP | BS_OWNERDRAW, 241, 508, 83, 30, ID_REMOVE_FOLDER)
  gAccess.apply = _control("BUTTON", "Rechte speichern", WS_TABSTOP | BS_OWNERDRAW, 22, 583, 302, 40, ID_RIGHTS_SAVE)
  gLayout.buildingPage = 7
  _control("STATIC", "INSTALLIERTE MODULWERKZEUGE", 0, 22, 191, 302, 20, 0)
  gAccess.moduleList = _control("LISTBOX", "", WS_TABSTOP | WS_VSCROLL | LBS_NOTIFY | LBS_OWNERDRAWFIXED | LBS_HASSTRINGS, 22, 217, 302, 240, 0)
  gAccess.toggleModule = _control("BUTTON", "Freigabe umschalten", WS_TABSTOP | BS_OWNERDRAW, 22, 468, 302, 34, ID_MODULE_TOGGLE)
  gAccess.install = _control("BUTTON", "MiniLang-Modul installieren", WS_TABSTOP | BS_OWNERDRAW, 22, 583, 302, 40, ID_MODULE_INSTALL)
  gLayout.buildingPage = 0
  gLayout.buildingDrawer = false
  for i = 0 to len(gLayout.drawerItems) - 1
    ShowWindow(gLayout.drawerItems[i].hwnd, 0)
  end for
  EnableWindow(gApp.stopButton, false)
  ShowWindow(gApp.stopButton, 0)
  ShowWindow(gApp.transcriptEdit, 0)
  _showSettings()
  _populateHubCatalog()
  _refreshInstalled()
  _refreshSidebar()
  _syncRightsControls()
  _refreshModuleList()
  _updateSpeedLabel()
  SetWindowTextW(gNav.themeButton, _themeLabel())
  SetTimer(hwnd, 1, 40, 0)
  _layout()
end function

function _layout()
  global gApp, gLayout, gNav, gSpeedLabel, gPendingLabel, gPendingPreview
  if gApp.hwnd == 0 or gApp.transcriptEdit == 0 then return end if
  size = _clientSize()
  width = size[0]
  height = size[1]
  if width < 960 then width = 960 end if
  if height < 620 then height = 620 end if
  drawerWidth = 0
  if gLayout.drawerOpen then drawerWidth = 350 end if
  gLayout.drawerX = width - 350
  mainRight = width - drawerWidth
  contentWidth = mainRight - 247 - 56
  contentLeft = 247 + ((mainRight - 247 - contentWidth) >> 1)
  composerTop = height - COMPOSER_TOP_OFFSET
  transcriptBottom = composerTop - 16
  attached = gApp.mediaPath != "" or gApp.filePath != ""
  if attached then
    labelTop = composerTop - 32
    previewTop = labelTop - 82
    transcriptBottom = previewTop - 12
    MoveWindow(gPendingPreview, contentLeft + 22, previewTop, contentWidth - 44, 80, true)
    MoveWindow(gPendingLabel, contentLeft + 22, labelTop, contentWidth - 44, 24, true)
  end if
  MoveWindow(gApp.transcriptEdit, contentLeft + 8, 108, contentWidth - 16, transcriptBottom - 108, true)
  if gPendingPreview != 0 then
    if attached then ShowWindow(gPendingPreview, 5) else ShowWindow(gPendingPreview, 0) end if
  end if
  if attached then ShowWindow(gPendingLabel, 5) else ShowWindow(gPendingLabel, 0) end if
  MoveWindow(gApp.inputEdit, contentLeft + 22, composerTop + 18, contentWidth - 44, 62, true)
  MoveWindow(gApp.imageButton, contentLeft + 16, height - 91, 84, 30, true)
  MoveWindow(gApp.audioButton, contentLeft + 108, height - 91, 84, 30, true)
  MoveWindow(gApp.fileButton, contentLeft + 200, height - 91, 84, 30, true)
  MoveWindow(gApp.sendButton, contentLeft + contentWidth - 124, height - 94, 110, 34, true)
  MoveWindow(gApp.stopButton, contentLeft + contentWidth - 124, height - 94, 110, 34, true)
  MoveWindow(gLayout.drawerButton, mainRight - 170, height - 47, 150, 36, true)
  projectHeight = 86
  chatHeight = height - 594
  if chatHeight < 90 then chatHeight = 90 end if
  MoveWindow(gNav.projectList, 16, 157, 213, projectHeight, true)
  MoveWindow(gNav.chatList, 16, 362, 213, chatHeight, true)
  MoveWindow(gApp.openButton, 16, height - 210, 103, 32, true)
  MoveWindow(gApp.saveButton, 126, height - 210, 103, 32, true)
  MoveWindow(gApp.statusLabel, 278, 64, mainRight - 308, 23, true)
  MoveWindow(gSpeedLabel, mainRight - 250, 28, 230, 25, true)
  for i = 0 to len(gLayout.drawerItems) - 1
    item = gLayout.drawerItems[i]
    MoveWindow(item.hwnd, gLayout.drawerX + item.x, item.y, item.width, item.height, true)
  end for
  _scrollTranscript()
  InvalidateRect(gApp.hwnd, 0, false)
end function

function _showDrawerItems()
  global gLayout, gApp, gNav
  for i = 0 to len(gLayout.drawerItems) - 1
    item = gLayout.drawerItems[i]
    footer = item.hwnd == gApp.settingsButton or item.hwnd == gApp.modelLoad
    showCommon = item.page == 0 and (gLayout.drawerPage != 3 or not footer) and (gLayout.drawerPage != 4 or (not footer and item.hwnd != gNav.themeButton)) and (gLayout.drawerPage != 5 or not footer) and (gLayout.drawerPage != 6 or not footer) and (gLayout.drawerPage != 7 or not footer)
    if gLayout.drawerOpen and (item.page == gLayout.drawerPage or showCommon) then ShowWindow(item.hwnd, 5)
    else ShowWindow(gLayout.drawerItems[i].hwnd, 0) end if
    if item.page == 0 then InvalidateRect(item.hwnd, 0, true) end if
  end for
end function

function _toggleDrawer()
  global gLayout, gApp, gHub, gNav, gPrompt, gAccess
  gLayout.drawerOpen = not gLayout.drawerOpen
  _showDrawerItems()
  _layout()
  if gLayout.drawerOpen then
    if gLayout.drawerPage == 1 then SetFocus(gApp.modelEdit)
    else if gLayout.drawerPage == 2 then SetFocus(gApp.tuning.gpuLayers)
    else if gLayout.drawerPage == 4 then SetFocus(gNav.memoryEdit)
    else if gLayout.drawerPage == 5 then SetFocus(gPrompt.systemEdit)
    else if gLayout.drawerPage == 6 then _syncRightsControls() SetFocus(gAccess.folderList)
    else if gLayout.drawerPage == 7 then _refreshModuleList() SetFocus(gAccess.moduleList)
    else SetFocus(gHub.installedCombo) end if
  else SetFocus(gApp.inputEdit) end if
end function

function _selectDrawerPage(page)
  global gLayout, gApp, gHub, gNav, gWorkspace, gPrompt, gAccess
  gLayout.drawerPage = page
  _showDrawerItems()
  InvalidateRect(gApp.hwnd, 0, false)
  if page == 1 then SetFocus(gApp.modelEdit)
  else if page == 2 then SetFocus(gApp.tuning.gpuLayers)
  else if page == 5 then SetFocus(gPrompt.systemEdit)
  else if page == 6 then _syncRightsControls() SetFocus(gAccess.folderList)
  else if page == 7 then _refreshModuleList() SetFocus(gAccess.moduleList)
  else if page == 4 then
    memory = try(gWorkspace.readMemory(gWorkspace.activeProjectId))
    if typeof(memory) == "error" then _error(memory.message) return end if
    SetWindowTextW(gNav.memoryEdit, memory)
    SetFocus(gNav.memoryEdit)
  else _refreshInstalled() SetFocus(gHub.installedCombo) end if
end function

function _syncRightsControls()
  global gAccess, gWorkspace, gApp
  if gAccess.folderList == 0 then return end if
  policy = gWorkspace.activePolicy()
  demoEnabled = 0
  if policy.allows("add_numbers") then demoEnabled = 1 end if
  SendMessageW(gApp.demoCheck, BM_SETCHECK, demoEnabled, 0)
  for i = 0 to len(gAccess.toggles) - 1
    entry = gAccess.toggles[i]
    checked = 0
    if policy.allows(entry[0]) then checked = 1 end if
    SendMessageW(entry[1], BM_SETCHECK, checked, 0)
  end for
  SendMessageW(gAccess.folderList, LB_RESETCONTENT, 0, 0)
  if len(policy.folders) > 0 then
    for i = 0 to len(policy.folders) - 1
      folder = policy.folders[i]
      label = str(i) + "  Lesen · " + folder.path
      if folder.canWrite then label = str(i) + "  Lesen + Schreiben · " + folder.path end if
      SendMessageTextW(gAccess.folderList, LB_ADDSTRING, 0, label)
    end for
  end if
end function

function _applyRightsControls()
  global gAccess, gWorkspace
  policy = gWorkspace.activePolicy()
  for i = 0 to len(gAccess.toggles) - 1
    entry = gAccess.toggles[i]
    enabled = SendMessageW(entry[1], BM_GETCHECK, 0, 0) == 1
    updated = try(policy.setTool(entry[0], enabled))
    if typeof(updated) == "error" then return updated end if
  end for
  saved = try(gWorkspace.save())
  if typeof(saved) == "error" then return saved end if
  rebuilt = try(_rebuildTools())
  if typeof(rebuilt) == "error" then return rebuilt end if
  return true
end function

function _changeFolderGrant(writing)
  global gWorkspace
  applied = try(_applyRightsControls())
  if typeof(applied) == "error" then return applied end if
  folder = _chooseFolder()
  if folder == "" then return true end if
  policy = gWorkspace.activePolicy()
  added = try(policy.addFolder(folder, true, writing))
  if typeof(added) == "error" then return added end if
  policy.setTool("list_allowed_files", true)
  policy.setTool("read_allowed_file", true)
  if writing then policy.setTool("write_allowed_file", true) end if
  saved = try(gWorkspace.save())
  if typeof(saved) == "error" then return saved end if
  rebuilt = try(_rebuildTools())
  if typeof(rebuilt) == "error" then return rebuilt end if
  _syncRightsControls()
  return true
end function

function _removeFolderGrant()
  global gWorkspace, gAccess
  index = SendMessageW(gAccess.folderList, LB_GETCURSEL, 0, 0)
  if index < 0 then return error(1788, "Bitte einen Freigabeordner auswählen.") end if
  policy = gWorkspace.activePolicy()
  removed = try(policy.removeFolder(index))
  if typeof(removed) == "error" then return removed end if
  saved = try(gWorkspace.save())
  if typeof(saved) == "error" then return saved end if
  rebuilt = try(_rebuildTools())
  if typeof(rebuilt) == "error" then return rebuilt end if
  _syncRightsControls()
  return true
end function

function _refreshModuleList()
  global gAccess, gInstalledModules, gWorkspace
  if gAccess.moduleList == 0 then return end if
  SendMessageW(gAccess.moduleList, LB_RESETCONTENT, 0, 0)
  gAccess.moduleEntries = []
  policy = gWorkspace.activePolicy()
  if len(gInstalledModules) > 0 then
    for i = 0 to len(gInstalledModules) - 1
      module = gInstalledModules[i]
      for j = 0 to len(module.tools) - 1
        tool = module.tools[j]
        state = "Aus"
        if policy.allowsModule(module.id) and policy.allows(tool.name) then state = "An" end if
        SendMessageTextW(gAccess.moduleList, LB_ADDSTRING, 0, state + " · " + module.name + " / " + tool.name)
        gAccess.moduleEntries = gAccess.moduleEntries + [[module.id, tool.name]]
      end for
    end for
  end if
  if len(gAccess.moduleEntries) == 0 then SendMessageTextW(gAccess.moduleList, LB_ADDSTRING, 0, "Noch keine Module installiert") end if
  SetWindowTextW(gAccess.toggleModule, "Freigabe umschalten")
  EnableWindow(gAccess.toggleModule, len(gAccess.moduleEntries) > 0)
end function

function _toggleModuleTool()
  global gAccess, gWorkspace
  index = SendMessageW(gAccess.moduleList, LB_GETCURSEL, 0, 0)
  if index < 0 or index >= len(gAccess.moduleEntries) then return error(1789, "Bitte ein Modulwerkzeug auswählen.") end if
  entry = gAccess.moduleEntries[index]
  policy = gWorkspace.activePolicy()
  enable = not (policy.allowsModule(entry[0]) and policy.allows(entry[1]))
  setModule = try(policy.setModule(entry[0], true))
  if typeof(setModule) == "error" then return setModule end if
  setTool = try(policy.setTool(entry[1], enable))
  if typeof(setTool) == "error" then return setTool end if
  saved = try(gWorkspace.save())
  if typeof(saved) == "error" then return saved end if
  rebuilt = try(_rebuildTools())
  if typeof(rebuilt) == "error" then return rebuilt end if
  _refreshModuleList()
  SendMessageW(gAccess.moduleList, LB_SETCURSEL, index, 0)
  return true
end function

function _populateHubCatalog()
  global gHub
  for each preset in hub.presets()
    SendMessageTextW(gHub.catalogCombo, CB_ADDSTRING, 0, preset.title)
  end for
  SendMessageW(gHub.catalogCombo, CB_SETCURSEL, 0, 0)
  _applyHubPreset(0)
end function

function _applyHubPreset(index)
  global gHub
  presets = hub.presets()
  if index < 0 or index >= len(presets) then return end if
  preset = presets[index]
  SetWindowTextW(gHub.repoEdit, preset.repo)
  SetWindowTextW(gHub.fileEdit, preset.filename)
  SetWindowTextW(gHub.projectorEdit, preset.projector)
  _invalidateHubPreview()
end function

function _invalidateHubPreview()
  global gHub
  if gHub.downloading or gHub.previewEdit == 0 then return end if
  gHub.previewKey = ""
  gHub.previewWarning = false
  gHub.modelStamp = void
  gHub.projectorStamp = void
  SetWindowTextW(gHub.previewEdit, "")
  SetWindowTextW(gHub.downloadButton, "Modell prüfen")
end function

function _refreshInstalled()
  global gHub
  pathsFound = hub.installed()
  if typeof(pathsFound) == "error" then _status(pathsFound.message) return end if
  gHub.installedPaths = pathsFound
  SendMessageW(gHub.installedCombo, CB_RESETCONTENT, 0, 0)
  if len(pathsFound) == 0 then SendMessageTextW(gHub.installedCombo, CB_ADDSTRING, 0, "Noch keine Modelle installiert")
  else
    for i = 0 to len(pathsFound) - 1
      folder = paths.fileName(paths.directoryName(pathsFound[i]))
      label = folder + " / " + paths.fileName(pathsFound[i])
      SendMessageTextW(gHub.installedCombo, CB_ADDSTRING, 0, label)
    end for
  end if
  SendMessageW(gHub.installedCombo, CB_SETCURSEL, 0, 0)
end function

function _selectInstalled()
  global gApp, gHub
  selected = SendMessageW(gHub.installedCombo, CB_GETCURSEL, 0, 0)
  if selected < 0 or selected >= len(gHub.installedPaths) then _error("Noch kein Modell installiert.") return end if
  model = gHub.installedPaths[selected]
  projector = ""
  folder = paths.directoryName(model)
  names = fs.listDir(folder)
  if typeof(names) == "array" and len(names) > 0 then
    for i = 0 to len(names) - 1
      lower = strings.toLowerAscii(names[i])
      if strings.startsWith(lower, "mmproj") and strings.endsWith(lower, ".gguf") then projector = paths.join(folder, names[i]) break end if
    end for
  end if
  SetWindowTextW(gApp.modelEdit, model)
  SetWindowTextW(gApp.projectorEdit, projector)
  saved = try(_saveAppSettings())
  if typeof(saved) == "error" then _status(saved.message) end if
  _selectDrawerPage(1)
  _status("Modell ausgewählt. Mit 'Modell laden' aktivieren.")
end function

function _downloadHubWorker(request)
  model = try(hub.download(request.repo, request.filename, request.revision, request.events, request.modelStamp))
  if typeof(model) == "error" then request.events.Send(hub.HubEvent("error", model.message, 0, 0, "")) return model end if
  projector = ""
  if request.projector != "" then
    projector = try(hub.download(request.repo, request.projector, request.revision, request.events, request.projectorStamp))
    if typeof(projector) == "error" then
      request.events.Send(hub.HubEvent("partial", projector.message, 0, 0, model))
      return true
    end if
  end if
  request.events.Send(hub.HubEvent("done", projector, 0, 0, model))
  return true
end function

function _hubSize(bytes)
  if bytes <= 0 then return "unbekannt" end if
  return str((bytes + 1048575) div 1048576) + " MiB"
end function

function _inspectHubWorker(request)
  peek = try(hub.inspect(request.repo, request.filename, request.revision, request.projector, request.context))
  if typeof(peek) == "error" then
    request.events.Send(hub.HubEvent("error", peek.message, 0, 0, ""))
    return peek
  end if
  report = peek.report
  verdict = "GGUF-Index geprüft"
  warning = len(report.problems) > 0
  if warning then verdict = "Kompatibilität eingeschränkt" end if
  architecture = report.architecture
  if architecture == "" then architecture = "unbekannt" end if
  if report.loader is not void then architecture = report.loader + " (" + architecture + ")" end if
  detail = verdict + "\r\n" + architecture + " · " + _hubSize(report.fileBytes)
  if peek.projectorBytes > 0 then detail = detail + " + Projektor " + _hubSize(peek.projectorBytes) end if
  if len(report.problems) > 0 then detail = detail + "\r\n" + strings.join(report.problems, "\r\n") end if
  if len(report.formats) > 0 then detail = detail + "\r\nTensoren: " + strings.join(report.formats, ", ") end if
  if report.vramBytes > 0 then
    detail = detail + "\r\nVRAM geschätzt: " + _hubSize(report.vramBytes) + " bei " + str(report.context) + " Tokens und Vollauslagerung."
  end if
  if len(peek.tested) > 0 then
    detail = detail + "\r\nReferenztests: " + strings.join(peek.tested, ", ")
  else
    detail = detail + "\r\nFür diese Datei sind keine Referenztests hinterlegt."
  end if
  request.events.Send(HubCheckEvent("checked", detail, warning, peek.modelStamp, peek.projectorStamp))
  return true
end function

function _startHubDownload()
  global gApp, gHub
  if gHub.downloading then
    gHub.worker.Stop()
    if gHub.operation == "inspect" then _status("Prüfung wird abgebrochen ...")
    else _status("Download wird abgebrochen ...") end if
    return
  end if
  if gApp.busy then _error("Bitte Chat-Antwort abwarten.") return end if
  repo = strings.trim(_readText(gHub.repoEdit))
  filename = strings.trim(_readText(gHub.fileEdit))
  projector = strings.trim(_readText(gHub.projectorEdit))
  if projector == filename then _error("Projektor und Modell brauchen unterschiedliche Dateien.") return end if
  modelTarget = try(hub.modelPath(repo, filename))
  if typeof(modelTarget) == "error" then _error(modelTarget.message) return end if
  projectorTarget = ""
  if projector != "" then
    projectorTarget = try(hub.modelPath(repo, projector))
    if typeof(projectorTarget) == "error" then _error(projectorTarget.message) return end if
  end if
  revision = "main"
  preset = hub.matchingPreset(repo, filename)
  if preset is not void then revision = preset.revision end if
  context = toNumber(strings.trim(_readText(gApp.contextEdit)))
  if typeof(context) != "int" or context < 64 or context > 131072 then _error("Bitte eine gültige Kontextgröße in den Modelleinstellungen wählen.") return end if
  key = repo + "|" + filename + "|" + projector + "|" + revision + "|" + str(context)
  inspect = key != gHub.previewKey
  events = try(channels.Channel.new(128))
  if typeof(events) == "error" then _error(events.message) return end if
  request = HubDownloadRequest(repo, filename, projector, revision, context, gHub.modelStamp, gHub.projectorStamp, events)
  operation = "download"
  worker = void
  if inspect then
    operation = "inspect"
    worker = Thread(_inspectHubWorker, "MiniLLMGui-huggingface-preview")
  else
    worker = Thread(_downloadHubWorker, "MiniLLMGui-huggingface")
  end if
  if not worker.Start(request) then events.Dispose() _error("Hugging-Face-Thread konnte nicht starten.") return end if
  gHub.events = events
  gHub.worker = worker
  gHub.downloading = true
  gHub.operation = operation
  gHub.pendingKey = key
  if inspect then
    gHub.previewKey = ""
    SetWindowTextW(gHub.previewEdit, "GGUF-Index wird gelesen ...")
    SetWindowTextW(gHub.downloadButton, "Prüfung abbrechen")
  else
    gHub.modelTarget = modelTarget
    gHub.projectorTarget = projectorTarget
    SetWindowTextW(gHub.downloadButton, "Download abbrechen")
  end if
  EnableWindow(gApp.modelLoad, false)
  EnableWindow(gHub.repoEdit, false)
  EnableWindow(gHub.fileEdit, false)
  EnableWindow(gHub.projectorEdit, false)
  EnableWindow(gHub.catalogCombo, false)
  EnableWindow(gHub.installedCombo, false)
  EnableWindow(gHub.selectButton, false)
  if inspect then _status("Modell wird geprüft ...") else _status("Hugging-Face-Download gestartet ...") end if
end function

function _handleHubEvent(event)
  global gApp, gHub
  if event.kind == "progress" then
    label = "Download: " + event.message + " – " + str(event.doneBytes >> 20) + " MiB"
    if event.totalBytes > 0 then label = label + " / " + str(event.totalBytes >> 20) + " MiB" end if
    _status(label)
    return
  end if
  if event.kind == "error" then
    if gHub.operation == "inspect" then
      SetWindowTextW(gHub.previewEdit, event.message)
      _status("Modellprüfung fehlgeschlagen.")
    else
      if event.message == hub.FILE_CHANGED then
        gHub.previewKey = ""
        SetWindowTextW(gHub.previewEdit, event.message)
      end if
      _status("Download fehlgeschlagen: " + event.message)
    end if
    return
  end if
  if event.kind == "checked" then
    gHub.previewKey = gHub.pendingKey
    gHub.previewWarning = event.warning
    gHub.modelStamp = event.modelStamp
    gHub.projectorStamp = event.projectorStamp
    SetWindowTextW(gHub.previewEdit, event.message)
    _status("GGUF-Prüfung abgeschlossen.")
    return
  end if
  if event.kind == "done" or event.kind == "partial" then
    if event.kind == "partial" and event.message == hub.FILE_CHANGED then gHub.previewKey = "" end if
    SetWindowTextW(gApp.modelEdit, event.path)
    projector = event.message
    if event.kind == "partial" then projector = "" end if
    SetWindowTextW(gApp.projectorEdit, projector)
    saved = try(_saveAppSettings())
    if typeof(saved) == "error" then _status(saved.message) end if
    _refreshInstalled()
    _selectDrawerPage(1)
    if event.kind == "partial" then _status("Modell geladen; Projektor fehlgeschlagen: " + event.message)
    else _status("Download fertig. Modell laden, um zu chatten.") end if
  end if
end function

function _pollHub()
  global gApp, gHub
  if not gHub.downloading then return end if
  for i = 0 to 99
    received = gHub.events.TryReceive()
    if not received.received then break end if
    _handleHubEvent(received.value)
  end for
  if gHub.worker.IsAlive() then return end if
  gHub.worker.Join()
  workerStatus = gHub.worker.Status()
  gHub.worker.Close()
  if gHub.modelTarget != "" and fs.exists(gHub.modelTarget + ".part") then fs.delete(gHub.modelTarget + ".part") end if
  if gHub.projectorTarget != "" and fs.exists(gHub.projectorTarget + ".part") then fs.delete(gHub.projectorTarget + ".part") end if
  while true
    received = gHub.events.TryReceive()
    if not received.received then break end if
    _handleHubEvent(received.value)
  end while
  gHub.events.Dispose()
  gHub.events = void
  gHub.worker = void
  gHub.downloading = false
  operation = gHub.operation
  gHub.operation = ""
  gHub.pendingKey = ""
  gHub.modelTarget = ""
  gHub.projectorTarget = ""
  EnableWindow(gApp.modelLoad, true)
  EnableWindow(gHub.repoEdit, true)
  EnableWindow(gHub.fileEdit, true)
  EnableWindow(gHub.projectorEdit, true)
  EnableWindow(gHub.catalogCombo, true)
  EnableWindow(gHub.installedCombo, true)
  EnableWindow(gHub.selectButton, true)
  if workerStatus == "Stopped" then
    if operation == "inspect" then _invalidateHubPreview() _status("Prüfung abgebrochen.")
    else _status("Download abgebrochen.") end if
  end if
  button = "Modell prüfen"
  if gHub.previewKey != "" then
    button = "GGUF herunterladen"
    if gHub.previewWarning then button = "Trotzdem herunterladen" end if
  end if
  SetWindowTextW(gHub.downloadButton, button)
  if gApp.closing then saved = try(_saveAppSettings()) DestroyWindow(gApp.hwnd) return end if
  if gApp.smokeMode == "--smoke-hub" or gApp.smokeMode == "--smoke-hub-preview" then
    if gApp.smokeMode == "--smoke-hub-preview" then
      fs.writeAllText(gApp.smokeOutput, _readText(gHub.previewEdit))
      DestroyWindow(gApp.hwnd)
      return
    end if
    if operation == "inspect" and gHub.previewKey != "" then
      _startHubDownload()
      if gHub.downloading then return end if
    end if
    result = _readText(gApp.modelEdit)
    if result == "" then result = "download failed: " + _readText(gApp.statusLabel) end if
    fs.writeAllText(gApp.smokeOutput, _readText(gHub.previewEdit) + "\n" + result)
    DestroyWindow(gApp.hwnd)
    return
  end if
end function

function _addNumbers(call)
  return str(call.getNumber("a") + call.getNumber("b"))
end function

function _installDemoTool(conversation)
  tool = try(chat.Tool.create("add_numbers", "Add two numbers exactly and return their sum.", [chat.TypedParameter("a", "First number", true, "number"), chat.TypedParameter("b", "Second number", true, "number")], _addNumbers))
  if typeof(tool) == "error" then return tool end if
  return try(conversation.addTool(tool))
end function

function _listProjectFiles(call)
  global gWorkspace
  if not gWorkspace.activePolicy().allows("list_project_files") then return error(1788, "Werkzeug im Chat gesperrt.") end if
  relative = call.get("directory")
  if relative is void then relative = "" end if
  return gWorkspace.listProjectFiles(_currentProjectId(), relative)
end function

function _readProjectFile(call)
  global gWorkspace
  if not gWorkspace.activePolicy().allows("read_project_file") then return error(1788, "Werkzeug im Chat gesperrt.") end if
  return gWorkspace.readProjectFile(_currentProjectId(), call.get("path"))
end function

function _writeProjectFile(call)
  global gWorkspace
  if not gWorkspace.activePolicy().allows("write_project_file") then return error(1788, "Werkzeug im Chat gesperrt.") end if
  return gWorkspace.writeProjectFile(_currentProjectId(), call.get("path"), call.get("content"))
end function

function _searchProjectChats(call)
  global gWorkspace
  if not gWorkspace.activePolicy().allows("search_project_chats") then return error(1788, "Werkzeug im Chat gesperrt.") end if
  return gWorkspace.searchChats(_currentProjectId(), call.get("query"), gWorkspace.activeChatId)
end function

function _readProjectMemory(call)
  global gWorkspace
  if not gWorkspace.activePolicy().allows("read_project_memory") then return error(1788, "Werkzeug im Chat gesperrt.") end if
  return gWorkspace.readMemory(_currentProjectId())
end function

function _writeProjectMemory(call)
  global gWorkspace
  if not gWorkspace.activePolicy().allows("write_project_memory") then return error(1788, "Werkzeug im Chat gesperrt.") end if
  content = call.get("content")
  saved = try(gWorkspace.writeMemory(_currentProjectId(), content))
  if typeof(saved) == "error" then return saved end if
  return "Projektgedächtnis gespeichert."
end function

function _currentProjectId()
  global gWorkspace
  record = gWorkspace.findChat(gWorkspace.activeChatId)
  if record is not void then return record.projectId end if
  return gWorkspace.activeProjectId
end function

function _listAllowedFiles(call)
  global gWorkspace
  policy = gWorkspace.activePolicy()
  if not policy.allows("list_allowed_files") then return error(1788, "Werkzeug im Chat gesperrt.") end if
  relative = call.get("directory")
  if relative is void then relative = "" end if
  return policy.listFolder(toNumber(call.get("folder")), relative)
end function

function _readAllowedFile(call)
  global gWorkspace
  policy = gWorkspace.activePolicy()
  if not policy.allows("read_allowed_file") then return error(1788, "Werkzeug im Chat gesperrt.") end if
  return policy.readFolderFile(toNumber(call.get("folder")), call.get("path"))
end function

function _writeAllowedFile(call)
  global gWorkspace
  policy = gWorkspace.activePolicy()
  if not policy.allows("write_allowed_file") then return error(1788, "Werkzeug im Chat gesperrt.") end if
  return policy.writeFolderFile(toNumber(call.get("folder")), call.get("path"), call.get("content"))
end function

function _runModuleTool(call)
  global gWorkspace, gInstalledModules
  policy = gWorkspace.activePolicy()
  if not policy.allows(call.name) then return error(1788, "Modulwerkzeug im Chat gesperrt.") end if
  if len(gInstalledModules) > 0 then
    for i = 0 to len(gInstalledModules) - 1
      module = gInstalledModules[i]
      definition = module.tool(call.name)
      if definition is not void then
        if not policy.allowsModule(module.id) then return error(1788, "Modul im Chat gesperrt.") end if
        keys = []
        values = []
        if len(call.arguments) > 0 then
          for j = 0 to len(call.arguments) - 1
            argument = call.arguments[j]
            value = json.string(argument.value)
            if len(definition.parameters) > 0 then
              for k = 0 to len(definition.parameters) - 1
                parameter = definition.parameters[k]
                if parameter.name == argument.name and parameter.type != "string" then
                  parsed = try(json.parse(argument.value))
                  if typeof(parsed) == "error" then return parsed end if
                  value = parsed
                end if
              end for
            end if
            keys = keys + [argument.name]
            values = values + [value]
          end for
        end if
        arguments = try(json.stringify(json.object(keys, values)))
        if typeof(arguments) == "error" then return arguments end if
        return modules.run(module, call.name, arguments)
      end if
    end for
  end if
  return error(1789, "Modulwerkzeug nicht installiert.")
end function

function _rebuildTools()
  global gApp, gWorkspace, gInstalledModules
  if gApp.conversation is void then return true end if
  conversation = gApp.conversation
  conversation.tools.clear()
  policy = gWorkspace.activePolicy()
  toolsToAdd = []
  if _currentProjectId() != "" then toolsToAdd = [
    ["list_project_files", "List files in the selected project folder. Use a relative directory path; empty lists the root.", [chat.TypedParameter("directory", "Relative directory, or empty for project root", false, "string")], _listProjectFiles],
    ["read_project_file", "Read a UTF-8 text file in the selected project folder, up to 64 KB. Only relative paths allowed.", [chat.TypedParameter("path", "Relative file path", true, "string")], _readProjectFile],
    ["write_project_file", "Create or replace a UTF-8 text file in the selected project folder, up to 64 KB.", [chat.TypedParameter("path", "Relative file path", true, "string"), chat.TypedParameter("content", "Complete UTF-8 file content", true, "string")], _writeProjectFile],
    ["search_project_chats", "Search messages in other saved chats of the selected project.", [chat.TypedParameter("query", "Search text; empty returns recent excerpts", true, "string")], _searchProjectChats],
    ["read_project_memory", "Read persistent notes shared across all chats in the selected project.", [], _readProjectMemory],
    ["write_project_memory", "Replace persistent project notes with the given content, maximum 16 KB.", [chat.TypedParameter("content", "Complete new project notes", true, "string")], _writeProjectMemory]
  ] end if
  if len(policy.folders) > 0 then
    folderDescriptions = "Allowed folder numbers: "
    for i = 0 to len(policy.folders) - 1
      folderDescriptions = folderDescriptions + str(i) + "=" + policy.folders[i].path + "; "
    end for
    toolsToAdd = toolsToAdd + [
      ["list_allowed_files", "List files in an allowed folder. " + folderDescriptions, [chat.TypedParameter("folder", "Allowed folder number", true, "integer"), chat.TypedParameter("directory", "Relative directory; empty lists the root", false, "string")], _listAllowedFiles],
      ["read_allowed_file", "Read up to 64 KB of UTF-8 text from an allowed folder. " + folderDescriptions, [chat.TypedParameter("folder", "Allowed folder number", true, "integer"), chat.TypedParameter("path", "Relative file path", true, "string")], _readAllowedFile],
      ["write_allowed_file", "Create or replace up to 64 KB of UTF-8 text in a writable allowed folder. " + folderDescriptions, [chat.TypedParameter("folder", "Allowed folder number", true, "integer"), chat.TypedParameter("path", "Relative file path", true, "string"), chat.TypedParameter("content", "Complete UTF-8 file content", true, "string")], _writeAllowedFile]
    ]
  end if
  if len(toolsToAdd) > 0 then
    for i = 0 to len(toolsToAdd) - 1
      spec = toolsToAdd[i]
      if policy.allows(spec[0]) then
        tool = try(chat.Tool.create(spec[0], spec[1], spec[2], spec[3]))
        if typeof(tool) == "error" then return tool end if
        added = try(conversation.addTool(tool))
        if typeof(added) == "error" then return added end if
      end if
    end for
  end if
  if len(gInstalledModules) > 0 then
    for i = 0 to len(gInstalledModules) - 1
      module = gInstalledModules[i]
      if policy.allowsModule(module.id) then
        for j = 0 to len(module.tools) - 1
          spec = module.tools[j]
          if policy.allows(spec.name) then
            parameters = []
            if len(spec.parameters) > 0 then
              for k = 0 to len(spec.parameters) - 1
                item = spec.parameters[k]
                parameters = parameters + [chat.TypedParameter(item.name, item.description, item.required, item.type)]
              end for
            end if
            tool = try(chat.Tool.create(spec.name, spec.description, parameters, _runModuleTool))
            if typeof(tool) == "error" then return tool end if
            added = try(conversation.addTool(tool))
            if typeof(added) == "error" then return added end if
          end if
        end for
      end if
    end for
  end if
  if policy.allows("add_numbers") then
    installed = try(_installDemoTool(conversation))
    if typeof(installed) == "error" then return installed end if
  end if
  return true
end function

function _settingsFromControls()
  global gApp, gPrompt
  settings = gApp.settings
  settings.modelPath = strings.trim(_readText(gApp.modelEdit))
  settings.projectorPath = strings.trim(_readText(gApp.projectorEdit))
  settings.contextTokens = toNumber(strings.trim(_readText(gApp.contextEdit)))
  settings.maxTokens = toNumber(strings.trim(_readText(gApp.maxEdit)))
  settings.temperature = toNumber(_numericText(strings.trim(_readText(gApp.tempEdit))))
  settings.gpuLayers = toNumber(strings.trim(_readText(gApp.tuning.gpuLayers)))
  settings.batchTokens = toNumber(strings.trim(_readText(gApp.tuning.batch)))
  settings.threads = toNumber(strings.trim(_readText(gApp.tuning.threads)))
  settings.topK = toNumber(strings.trim(_readText(gApp.tuning.topK)))
  settings.topP = toNumber(_numericText(strings.trim(_readText(gApp.tuning.topP))))
  settings.seed = toNumber(strings.trim(_readText(gApp.tuning.seed)))
  settings.repeatPenalty = toNumber(_numericText(strings.trim(_readText(gApp.tuning.repeatPenalty))))
  settings.timeoutMs = toNumber(strings.trim(_readText(gApp.tuning.timeout)))
  stopText = strings.trim(_readText(gApp.tuning.stopSequences))
  if stopText == "" then settings.stopSequences = [] else settings.stopSequences = strings.split(stopText, "|") end if
  settings.contextOverflow = strings.trim(_readText(gApp.tuning.contextOverflow))
  settings.maxToolCalls = toNumber(strings.trim(_readText(gApp.tuning.maxToolCalls)))
  settings.maxSummaryChars = toNumber(strings.trim(_readText(gApp.tuning.maxSummaryChars)))
  settings.systemPrompt = _readText(gPrompt.systemEdit)
  reasoningIndex = SendMessageW(gPrompt.reasoningCombo, CB_GETCURSEL, 0, 0)
  settings.reasoningMode = "auto"
  if reasoningIndex == 1 then settings.reasoningMode = "off" end if
  if reasoningIndex == 2 then settings.reasoningMode = "on" end if
  settings.requireGpu = backends.availableGpu() != "" and SendMessageW(gApp.cpuCheck, BM_GETCHECK, 0, 0) != 1
  if settings.requireGpu then
    settings.backend = "auto"
    if settings.gpuLayers == 0 then settings.gpuLayers = -1 end if
  else
    settings.backend = "cpu"
    settings.gpuLayers = 0
  end if
  return try(settings.validate())
end function

function _applyPromptControls()
  global gApp, gPrompt
  prompt = _readText(gPrompt.systemEdit)
  if len(prompt) > 16000 then return error(1784, "System-Prompt darf höchstens 16000 Zeichen enthalten.") end if
  selected = SendMessageW(gPrompt.reasoningCombo, CB_GETCURSEL, 0, 0)
  mode = "auto"
  if selected == 1 then mode = "off" end if
  if selected == 2 then mode = "on" end if
  if gApp.conversation is not void and gApp.conversation.profile != "qwen35" and mode != "auto" then return error(1785, "Dieses Modell unterstützt die Reasoning-Wahl nicht.") end if
  gApp.settings.systemPrompt = prompt
  gApp.settings.reasoningMode = mode
  if strings.trim(_readText(gApp.modelEdit)) != "" then
    saved = try(_persistAppSettings())
    if typeof(saved) == "error" then return saved end if
  end if
  if gApp.conversation is not void then
    gApp.conversation.settings.systemPrompt = prompt
    gApp.conversation.settings.reasoningMode = mode
  end if
  return true
end function

function _saveAppSettings()
  global gApp
  if gApp.smokeOutput != "" and gApp.smokeMode != "--smoke-appdata" then return true end if
  if strings.trim(_readText(gApp.modelEdit)) == "" then return true end if
  valid = try(_settingsFromControls())
  if typeof(valid) == "error" then return valid end if
  return _persistAppSettings()
end function

function _persistAppSettings()
  global gApp
  if gApp.smokeOutput != "" and gApp.smokeMode != "--smoke-appdata" then return true end if
  if gApp.settings.modelPath == "" then return true end if
  valid = try(gApp.settings.validate())
  if typeof(valid) == "error" then return valid end if
  directory = try(hub.ensureDirectories())
  if typeof(directory) == "error" then return directory end if
  destination = try(hub.settingsPath())
  if typeof(destination) == "error" then return destination end if
  content = try(gApp.settings.toJson())
  if typeof(content) == "error" then return content end if
  temporary = destination + ".tmp"
  written = try(fs.writeAllText(temporary, content))
  if typeof(written) == "error" then return written end if
  moved = try(files.atomicMove(temporary, destination, true))
  if typeof(moved) == "error" then return moved end if
  return true
end function

function _setBusy(busy)
  global gApp, gNav, gWorkspace, gPrompt, gAccess
  gApp.busy = busy
  EnableWindow(gApp.sendButton, not busy)
  EnableWindow(gApp.modelLoad, not busy)
  EnableWindow(gApp.saveButton, not busy)
  EnableWindow(gApp.openButton, not busy)
  EnableWindow(gApp.clearButton, not busy)
  EnableWindow(gApp.modelEdit, not busy)
  EnableWindow(gApp.modelBrowse, not busy)
  EnableWindow(gApp.cpuCheck, not busy and backends.availableGpu() != "")
  EnableWindow(gApp.contextEdit, not busy)
  EnableWindow(gApp.maxEdit, not busy)
  EnableWindow(gApp.tempEdit, not busy)
  EnableWindow(gApp.projectorEdit, not busy)
  EnableWindow(gApp.projectorBrowse, not busy)
  EnableWindow(gApp.settingsButton, not busy)
  EnableWindow(gApp.imageButton, not busy)
  EnableWindow(gApp.audioButton, not busy)
  EnableWindow(gApp.fileButton, not busy)
  EnableWindow(gApp.demoCheck, not busy)
  EnableWindow(gNav.projectList, not busy)
  EnableWindow(gNav.chatList, not busy)
  EnableWindow(gNav.newProjectButton, not busy)
  EnableWindow(gNav.memoryButton, not busy and gWorkspace.activeProjectId != "")
  EnableWindow(gNav.memoryEdit, not busy)
  EnableWindow(gNav.saveMemoryButton, not busy)
  EnableWindow(gPrompt.systemEdit, not busy)
  EnableWindow(gPrompt.applyButton, not busy)
  for i = 0 to len(gAccess.toggles) - 1
    EnableWindow(gAccess.toggles[i][1], not busy)
  end for
  EnableWindow(gAccess.apply, not busy)
  EnableWindow(gAccess.addRead, not busy)
  EnableWindow(gAccess.addWrite, not busy)
  EnableWindow(gAccess.removeFolder, not busy)
  EnableWindow(gAccess.install, not busy)
  EnableWindow(gAccess.toggleModule, not busy)
  if gApp.conversation is void then EnableWindow(gPrompt.reasoningCombo, not busy)
  else EnableWindow(gPrompt.reasoningCombo, not busy and gApp.conversation.profile == "qwen35") end if
  EnableWindow(gApp.tuning.gpuLayers, not busy)
  EnableWindow(gApp.tuning.batch, not busy)
  EnableWindow(gApp.tuning.threads, not busy)
  EnableWindow(gApp.tuning.topK, not busy)
  EnableWindow(gApp.tuning.topP, not busy)
  EnableWindow(gApp.tuning.seed, not busy)
  EnableWindow(gApp.tuning.repeatPenalty, not busy)
  EnableWindow(gApp.tuning.timeout, not busy)
  EnableWindow(gApp.tuning.stopSequences, not busy)
  EnableWindow(gApp.tuning.contextOverflow, not busy)
  EnableWindow(gApp.tuning.maxToolCalls, not busy)
  EnableWindow(gApp.tuning.maxSummaryChars, not busy)
  EnableWindow(gApp.stopButton, busy)
  if busy then ShowWindow(gApp.sendButton, 0) ShowWindow(gApp.stopButton, 5)
  else ShowWindow(gApp.stopButton, 0) ShowWindow(gApp.sendButton, 5) end if
end function

function _loadModel()
  global gApp, gLayout, gHub, gWorkspace, gPrompt
  if gApp.busy then return end if
  if gHub.downloading then _error("Bitte Download abwarten.") return end if
  savedPrevious = try(_autosaveChat())
  if typeof(savedPrevious) == "error" then _error(savedPrevious.message) return end if
  valid = try(_settingsFromControls())
  if typeof(valid) == "error" then _error(valid.message) return end if
  if not fs.exists(gApp.settings.modelPath) then _error("GGUF-Datei nicht gefunden.") return end if
  _status("Modell wird geladen ...")
  UpdateWindow(gApp.hwnd)
  if gApp.conversation is not void then gApp.conversation.close() end if
  gApp.conversation = void
  gApp.agent = void
  opened = try(chat.Chat.open(gApp.settings))
  if typeof(opened) == "error" then _error(opened.message) return end if
  gApp.conversation = opened
  installedProjects = try(_rebuildTools())
  if typeof(installedProjects) == "error" then opened.close() gApp.conversation = void _error(installedProjects.message) return end if
  gApp.agent = chat.Agent.create(opened)
  EnableWindow(gPrompt.reasoningCombo, opened.profile == "qwen35")
  gApp.mediaPath = ""
  gApp.filePath = ""
  _updatePendingLabel()
  gApp.transcript = ""
  SetWindowTextW(gApp.transcriptEdit, "")
  ShowWindow(gApp.transcriptEdit, 0)
  _updateSpeedLabel()
  if gWorkspace.activeChatId != "" then
    location = gWorkspace.chatPath(gWorkspace.activeChatId)
    if typeof(location) == "string" and fs.isFile(location) then
      restored = try(opened.restore(location))
      if typeof(restored) == "error" then
        gWorkspace.activeChatId = ""
        persisted = try(gWorkspace.save())
        _refreshSidebar()
        _updateSpeedLabel()
        _status("Chat konnte mit diesem Modell nicht geöffnet werden: " + restored.message)
      else _showHistory() end if
    end if
  end if
  _status("Geladen: " + opened.model.device + " / " + opened.profile)
  saved = try(_saveAppSettings())
  if typeof(saved) == "error" then _status("Modell geladen; Einstellungen konnten nicht gespeichert werden: " + saved.message) end if
  if gLayout.drawerOpen then _toggleDrawer() end if
  SetFocus(gApp.inputEdit)
end function

function _attachMedia(kind, path)
  global gApp
  if gApp.conversation is void then return error(1785, "Bitte zuerst ein Modell laden.") end if
  if gApp.settings.projectorPath == "" then return error(1785, "Fuer Bild und Audio zuerst einen passenden Projektor waehlen und das Modell neu laden.") end if
  if kind == "image" and not gApp.conversation.model.supportsVision() then return error(1785, "Dieses Modell unterstuetzt keine Bilder.") end if
  if kind == "audio" and not gApp.conversation.model.supportsAudio() then return error(1785, "Dieses Modell unterstuetzt kein Audio.") end if
  if path != "" then
    if not fs.exists(path) then return error(1785, "Anhang nicht gefunden: " + path) end if
    gApp.mediaPath = path
    gApp.filePath = ""
    _updatePendingLabel()
    _status("Anhang: " + path)
  end if
  return true
end function

function _attachFile(path)
  global gApp
  if gApp.conversation is void then return error(1785, "Bitte zuerst ein Modell laden.") end if
  if not fs.isFile(path) then return error(1785, "Datei nicht gefunden: " + path) end if
  if _isImageFile(path) and gApp.settings.projectorPath != "" and gApp.conversation.model.supportsVision() then return _attachMedia("image", path) end if
  gApp.filePath = path
  gApp.mediaPath = ""
  _updatePendingLabel()
  _status("Datei angehängt: " + path)
  return true
end function

function _fileExcerpt(path)
  file = try(files.openRead(path))
  if typeof(file) == "error" then return "" end if
  size = try(file.size())
  if typeof(size) == "error" then file.close() return "" end if
  count = size
  if count > 10000 then count = 10000 end if
  buffer = bytes(count, 0)
  if count > 0 then
    read = try(file.readExactAt(0, buffer, 0, count))
    if typeof(read) == "error" then file.close() return "" end if
  end if
  file.close()
  if count > 0 then
    for i = 0 to count - 1
      if buffer[i] == 0 then return "" end if
    end for
  end if
  content = decode(buffer)
  attempts = 0
  while typeof(content) != "string" and count > 0 and attempts < 4
    count = count - 1
    attempts = attempts + 1
    content = decode(slice(buffer, 0, count))
  end while
  if typeof(content) != "string" then return "" end if
  if size > count then content = content + "\n[Dateiauszug gekürzt]" end if
  return content
end function

function _worker(request)
  paths = []
  if request.mediaPath != "" then paths = [request.mediaPath] end if
  filePaths = []
  if request.filePath != "" then filePaths = [request.filePath] end if
  started = try(request.agent.beginMediaStreamWithAttachments(request.text, paths, request.displayText, filePaths))
  if typeof(started) == "error" then request.events.Send(chat.AgentEvent("error", started.message, void, void, void)) return started end if
  while true
    if threadStopRequested() then
      request.agent.cancelStream()
      request.events.Send(chat.AgentEvent("cancelled", "", void, void, void))
      return true
    end if
    event = try(request.agent.nextEvent())
    if threadStopRequested() then
      request.agent.cancelStream()
      request.events.Send(chat.AgentEvent("cancelled", "", void, void, void))
      return true
    end if
    if typeof(event) == "error" then request.events.Send(chat.AgentEvent("error", event.message, void, void, void)) return event end if
    request.events.Send(event)
    if event.kind == "done" then return true end if
  end while
end function

function _send()
  global gApp, gHub, gWorkspace
  if gApp.busy then return end if
  if gHub.downloading then _error("Bitte Download abwarten.") return end if
  if gApp.agent is void then _error("Bitte zuerst ein Modell laden.") return end if
  text = strings.trim(_readText(gApp.inputEdit))
  if text == "" and gApp.mediaPath == "" and gApp.filePath == "" then return end if
  if gApp.mediaPath != "" and not fs.exists(gApp.mediaPath) then _error("Anhang nicht gefunden: " + gApp.mediaPath) return end if
  if gApp.filePath != "" and not fs.isFile(gApp.filePath) then _error("Datei nicht gefunden: " + gApp.filePath) return end if
  if text == "" then
    if gApp.filePath != "" then text = "Fasse die angehängte Datei zusammen."
    else
      mediaName = strings.toLowerAscii(gApp.mediaPath)
      text = "Describe this image."
      if strings.endsWith(mediaName, ".mp3") or strings.endsWith(mediaName, ".wav") or strings.endsWith(mediaName, ".flac") or strings.endsWith(mediaName, ".ogg") then text = "Transcribe this audio." end if
    end if
  end if
  modelText = text
  if gApp.filePath != "" then
    fileName = paths.fileName(gApp.filePath)
    excerpt = _fileExcerpt(gApp.filePath)
    if excerpt == "" then modelText = text + "\n\nDatei: " + fileName + ". Der Inhalt ist kein lesbarer UTF-8-Text."
    else modelText = text + "\n\nDatei " + fileName + ":\n" + excerpt end if
  end if
  if not chat._safeContent(modelText) then _error("Die Nachricht oder Datei enthält reservierte Modell-Steuerzeichen.") return end if
  if gWorkspace.activeChatId == "" then
    title = strings.replaceAll(text, "\n", " ")
    if len(title) > 48 then title = strings.substr(title, 0, 48) + "…" end if
    created = try(gWorkspace.newChat(title))
    if typeof(created) == "error" then _error(created.message) return end if
    _refreshSidebar()
    installed = try(_rebuildTools())
    if typeof(installed) == "error" then _error(installed.message) return end if
  end if
  events = try(channels.Channel.new(256))
  if typeof(events) == "error" then _error(events.message) return end if
  request = RunRequest(gApp.agent, modelText, text, gApp.mediaPath, gApp.filePath, events)
  worker = Thread(_worker, "MiniLLMGui-inference")
  if not worker.Start(request) then events.Dispose() _error("Inferenz-Thread konnte nicht starten.") return end if
  gApp.events = events
  gApp.worker = worker
  _append("DU\r\n" + text + "\r\n")
  if gApp.mediaPath != "" then
    kind = "audio"
    if _isImageFile(gApp.mediaPath) then kind = "image" end if
    _appendAttachment(gApp.mediaPath, kind)
  end if
  if gApp.filePath != "" then _appendAttachment(gApp.filePath, "file") end if
  _append("\r\nMINILLM\r\n")
  gApp.responseStart = len(gApp.transcript)
  gApp.mediaPath = ""
  gApp.filePath = ""
  _updatePendingLabel()
  SetWindowTextW(gApp.inputEdit, "")
  _setBusy(true)
  _status("Generierung läuft ...")
end function

function _poll()
  global gApp
  if not gApp.busy then return end if
  cancelledSeen = false
  for i = 0 to 99
    received = gApp.events.TryReceive()
    if not received.received then break end if
    if received.value.kind == "cancelled" then cancelledSeen = true end if
    _handleEvent(received.value)
  end for
  if gApp.worker.IsAlive() then return end if
  gApp.worker.Join()
  workerStatus = gApp.worker.Status()
  gApp.worker.Close()
  while true
    received = gApp.events.TryReceive()
    if not received.received then break end if
    if received.value.kind == "cancelled" then cancelledSeen = true end if
    _handleEvent(received.value)
  end while
  if workerStatus == "Stopped" then
    gApp.agent.cancelStream()
    if not cancelledSeen then _handleEvent(chat.AgentEvent("cancelled", "", void, void, void)) end if
  end if
  gApp.events.Dispose()
  gApp.worker = void
  gApp.events = void
  _setBusy(false)
  persisted = try(_autosaveChat())
  if typeof(persisted) == "error" then _status("Chat konnte nicht gespeichert werden: " + persisted.message) end if
  if gApp.smokeOutput != "" then
    if gApp.smokeMode == "--smoke-cancel" then
      gApp.smokeMode = "--smoke"
      SetWindowTextW(gApp.inputEdit, "Say only the word sunrise.")
      _send()
      return
    end if
    if gApp.smokeMode == "--smoke-save-load" then
      saved = try(_saveChat(gApp.smokeChatPath))
      if typeof(saved) == "error" then gApp.transcript = gApp.transcript + "save failed: " + saved.message
      else
        loaded = try(_openChat(gApp.smokeChatPath))
        if typeof(loaded) == "error" then gApp.transcript = gApp.transcript + "load failed: " + loaded.message end if
      end if
    end if
    if gApp.smokeMode == "--smoke-file-chat" then
      saved = try(_saveChat(gApp.smokeChatPath))
      if typeof(saved) == "error" then gApp.transcript = gApp.transcript + "save failed: " + saved.message
      else
        loaded = try(_openChat(gApp.smokeChatPath))
        if typeof(loaded) == "error" then gApp.transcript = gApp.transcript + "load failed: " + loaded.message end if
      end if
    end if
    output = gApp.transcript
    if gApp.smokeMode == "--smoke" then output = _readText(gApp.transcriptEdit) end if
    fs.writeAllText(gApp.smokeOutput, output)
    DestroyWindow(gApp.hwnd)
    return
  end if
  if gApp.closing then saved = try(_saveAppSettings()) DestroyWindow(gApp.hwnd) end if
end function

function _handleEvent(event)
  global gApp, gWorkspace
  if event.kind == "text" then _append(event.text) return end if
  if event.kind == "tool_call" then _append("\r\n[Tool: " + event.call.name + "]\r\n") return end if
  if event.kind == "tool_result" then _append("[Ergebnis: " + event.result + "]\r\n") return end if
  if event.kind == "error" then _append("\r\nFehler: " + event.text + "\r\n") _status(event.text) return end if
  if event.kind == "cancelled" then _append("\r\n[Abgebrochen]\r\n") _status("Generierung abgebrochen") return end if
  if event.kind == "done" then
    if gApp.conversation.profile == "qwen3asr" and gApp.responseStart <= len(gApp.transcript) then
      _showHistory()
    end if
    _append("\r\n\r\n")
    stats = event.response.stats
    rate = chat.tokensPerSecond(stats)
    record = gWorkspace.findChat(gWorkspace.activeChatId)
    if record is not void then
      record.lastTokensPerSecond = rate
      saved = try(gWorkspace.save())
      if typeof(saved) == "error" then _status("Tokenrate konnte nicht gespeichert werden: " + saved.message) end if
    end if
    _updateSpeedLabel()
    _status("Fertig: " + str(stats.outputTokens) + " Tokens, " + chat.formatTokenRate(rate) + " Tok/s, " + str(stats.elapsedMs) + " ms, " + stats.finishReason)
  end if
end function

function _showHistory()
  global gApp
  gApp.transcript = ""
  SetWindowTextW(gApp.transcriptEdit, "")
  ShowWindow(gApp.transcriptEdit, 0)
  InvalidateRect(gApp.hwnd, 0, false)
  if gApp.conversation.messages.len() > 0 then
    for i = 0 to gApp.conversation.messages.len() - 1
      message = gApp.conversation.messages.get(i)
      content = message.displayContent
      if message.role == "assistant" then content = chat._visible(message.content, gApp.conversation.profile, gApp.conversation.settings.reasoningMode) end if
      if message.role == "user" then
        _append("DU\r\n" + content + "\r\n")
        if len(message.mediaPaths) > 0 then
          for j = 0 to len(message.mediaPaths) - 1
            kind = "audio"
            if _isImageFile(message.mediaPaths[j]) then kind = "image" end if
            _appendAttachment(message.mediaPaths[j], kind)
          end for
        end if
        if len(message.filePaths) > 0 then
          for j = 0 to len(message.filePaths) - 1
            _appendAttachment(message.filePaths[j], "file")
          end for
        end if
        _append("\r\n")
      end if
      if message.role == "assistant" and content != "" then _append("MINILLM\r\n" + content + "\r\n\r\n") end if
      if message.role == "tool" then _append("[Tool-Ergebnis: " + content + "]\r\n") end if
    end for
  end if
  _scrollTranscript()
end function

function _saveChat(path)
  global gApp
  if gApp.conversation is void then return error(1785, "Kein Chat geladen.") end if
  saved = try(gApp.conversation.save(path))
  if typeof(saved) == "error" then return saved end if
  _status("Chat gespeichert: " + path)
  return true
end function

function _openChat(path)
  global gApp, gWorkspace
  if gApp.conversation is void then return error(1785, "Kein Modell geladen.") end if
  if not fs.exists(path) then return error(1785, "Chat-Datei nicht gefunden.") end if
  saved = try(_autosaveChat())
  if typeof(saved) == "error" then return saved end if
  gApp.mediaPath = ""
  gApp.filePath = ""
  _updatePendingLabel()
  restored = try(gApp.conversation.restore(path))
  if typeof(restored) == "error" then return restored end if
  record = try(gWorkspace.newChat(paths.fileName(path)))
  if typeof(record) == "error" then return record end if
  copied = try(_autosaveChat())
  if typeof(copied) == "error" then return copied end if
  _showHistory()
  _refreshSidebar()
  _updateSpeedLabel()
  _status("Chat geladen: " + path)
  return true
end function

function _command(id)
  global gApp, gHub, gNav, gWorkspace, gLayout, gAccess, gInstalledModules
  if id == 0 then return end if
  if id == ID_STOP then
    if gApp.busy then gApp.worker.Stop() _status("Abbruch angefordert ...") end if
    return
  end if
  if gApp.busy then return end if
  if id == ID_PROJECT_LIST then
    selected = try(_selectProject())
    if typeof(selected) == "error" then _error(selected.message) _refreshSidebar() end if
    return
  end if
  if id == ID_CHAT_LIST then
    selected = try(_selectChat())
    if typeof(selected) == "error" then _error(selected.message) _refreshSidebar() end if
    return
  end if
  if id == ID_NEW_PROJECT then
    folder = _chooseFolder()
    if folder == "" then return end if
    cleared = try(_newChat())
    if typeof(cleared) == "error" then _error(cleared.message) return end if
    added = try(gWorkspace.addProject(folder))
    if typeof(added) == "error" then _error(added.message) return end if
    _refreshSidebar()
    _status("Projekt angelegt: " + added.name)
    InvalidateRect(gApp.hwnd, 0, false)
    return
  end if
  if id == ID_PROJECT_MEMORY then
    if gWorkspace.activeProjectId == "" then _error("Bitte ein Projekt auswählen.") return end if
    if not gLayout.drawerOpen then _toggleDrawer() end if
    _selectDrawerPage(4)
    return
  end if
  if id == ID_SAVE_MEMORY then
    written = try(gWorkspace.writeMemory(gWorkspace.activeProjectId, _readText(gNav.memoryEdit)))
    if typeof(written) == "error" then _error(written.message) else _status("Projektgedächtnis gespeichert.") end if
    return
  end if
  if id == ID_THEME then
    theme = "light"
    if gWorkspace.theme == "light" then theme = "dark" end if
    _setTheme(theme)
    SetWindowTextW(gNav.themeButton, _themeLabel())
    return
  end if
  if id == ID_DRAWER or id == ID_DRAWER_CLOSE then _toggleDrawer() return end if
  if id == ID_MODEL_TAB then _selectDrawerPage(1) return end if
  if id == ID_TUNING_TAB then _selectDrawerPage(2) return end if
  if id == ID_PROMPT_TAB then _selectDrawerPage(5) return end if
  if id == ID_RIGHTS_TAB then _selectDrawerPage(6) return end if
  if id == ID_MODULES_TAB then _selectDrawerPage(7) return end if
  if id == ID_HUB_TAB then _selectDrawerPage(3) return end if
  if id == ID_RIGHTS_SAVE then
    savedRights = try(_applyRightsControls())
    if typeof(savedRights) == "error" then _error(savedRights.message) else _status("Werkzeugrechte gespeichert.") end if
    return
  end if
  if id == ID_ADD_READ_FOLDER or id == ID_ADD_WRITE_FOLDER then
    addedFolder = try(_changeFolderGrant(id == ID_ADD_WRITE_FOLDER))
    if typeof(addedFolder) == "error" then _error(addedFolder.message) else _status("Ordnerfreigaben aktualisiert.") end if
    return
  end if
  if id == ID_REMOVE_FOLDER then
    removedFolder = try(_removeFolderGrant())
    if typeof(removedFolder) == "error" then _error(removedFolder.message) else _status("Ordnerfreigabe entfernt.") end if
    return
  end if
  if id == ID_MODULE_INSTALL then
    manifestPath = _fileDialog(false, "MiniLang-Modul: module.json wählen")
    if manifestPath == "" then return end if
    installed = try(modules.install(manifestPath))
    if typeof(installed) == "error" then _error(installed.message) return end if
    gInstalledModules = try(modules.loadInstalled())
    if typeof(gInstalledModules) == "error" then _error(gInstalledModules.message) return end if
    _refreshModuleList()
    _status("Modul installiert: " + installed.name + ". Werkzeug separat freigeben.")
    return
  end if
  if id == ID_MODULE_TOGGLE then
    changed = try(_toggleModuleTool())
    if typeof(changed) == "error" then _error(changed.message) else _status("Modulrecht aktualisiert.") end if
    return
  end if
  if id == ID_APPLY_PROMPT then
    applied = try(_applyPromptControls())
    if typeof(applied) == "error" then _error(applied.message)
    else _status("System-Prompt und Reasoning gelten ab der nächsten Antwort.") end if
    return
  end if
  if id == ID_HUB_INSTALLED then return end if
  if id == ID_HUB_CATALOG then _applyHubPreset(SendMessageW(gHub.catalogCombo, CB_GETCURSEL, 0, 0)) return end if
  if id == ID_HUB_SELECT then _selectInstalled() return end if
  if id == ID_HUB_DOWNLOAD then _startHubDownload() return end if
  if id == ID_BROWSE_MODEL then
    path = _fileDialog(false, "GGUF-Modell auswaehlen")
    if path != "" then SetWindowTextW(gApp.modelEdit, path) end if
    return
  end if
  if id == ID_BROWSE_PROJECTOR then
    path = _fileDialog(false, "Multimodalen Projektor auswaehlen")
    if path != "" then SetWindowTextW(gApp.projectorEdit, path) end if
    return
  end if
  if id == ID_LOAD_MODEL then _loadModel() return end if
  if id == ID_CPU then
    if SendMessageW(gApp.cpuCheck, BM_GETCHECK, 0, 0) == 1 then SetWindowTextW(gApp.tuning.gpuLayers, "0")
    else SetWindowTextW(gApp.tuning.gpuLayers, "-1") end if
    return
  end if
  if id == ID_DEMO then
    enabled = SendMessageW(gApp.demoCheck, BM_GETCHECK, 0, 0) == 1
    policy = gWorkspace.activePolicy()
    changed = try(policy.setTool("add_numbers", enabled))
    if typeof(changed) == "error" then _error(changed.message) return end if
    saved = try(gWorkspace.save())
    if typeof(saved) == "error" then _error(saved.message) return end if
    rebuilt = try(_rebuildTools())
    if typeof(rebuilt) == "error" then _error(rebuilt.message) return end if
    _syncRightsControls()
    label = "deaktiviert"
    if enabled then label = "aktiviert" end if
    _status("Demo-Tool " + label + ".")
    return
  end if
  if id == ID_SEND then _send() return end if
  if id == ID_SETTINGS then
    path = _fileDialog(false, "JSON- oder XML-Settings laden")
    if path == "" then return end if
    loaded = try(cfg.Settings.load(path))
    if typeof(loaded) == "error" then _error(loaded.message) return end if
    gApp.settings = loaded
    _showSettings()
    saved = try(_saveAppSettings())
    if typeof(saved) == "error" then _status("Settings geladen; AppData-Speicherung fehlgeschlagen: " + saved.message) return end if
    _status("Settings geladen. Mit 'Modell laden' anwenden.")
    return
  end if
  if id == ID_IMAGE or id == ID_AUDIO then
    kind = "image"
    if id == ID_AUDIO then kind = "audio" end if
    available = try(_attachMedia(kind, ""))
    if typeof(available) == "error" then _error(available.message) return end if
    title = "Bild auswaehlen"
    if id == ID_AUDIO then title = "Audio auswaehlen" end if
    path = _fileDialog(false, title)
    if path != "" then
      attached = try(_attachMedia(kind, path))
      if typeof(attached) == "error" then _error(attached.message) end if
    end if
    return
  end if
  if id == ID_FILE then
    path = _fileDialog(false, "Datei auswählen")
    if path != "" then
      attached = try(_attachFile(path))
      if typeof(attached) == "error" then _error(attached.message) end if
    end if
    return
  end if
  if gApp.conversation is void then _error("Bitte zuerst ein Modell laden.") return end if
  if id == ID_CLEAR then
    cleared = try(_newChat())
    if typeof(cleared) == "error" then _error(cleared.message) else _status("Neuer Chat") end if
    return
  end if
  if id == ID_SAVE then
    path = _fileDialog(true, "Chat als JSON speichern")
    if path == "" then return end if
    saved = try(_saveChat(path))
    if typeof(saved) == "error" then _error(saved.message) end if
    return
  end if
  if id == ID_OPEN then
    path = _fileDialog(false, "Chat-JSON laden")
    if path == "" then return end if
    loaded = try(_openChat(path))
    if typeof(loaded) == "error" then _error(loaded.message) end if
    return
  end if
end function

function _wndproc(hwnd, message, wParam, lParam)
  global gApp, gHub, gGdiToken
  if message == WM_CREATE then _buildControls(hwnd) return 0 end if
  if message == WM_SIZE then _layout() return 0 end if
  if message == WM_PAINT then _paint() return 0 end if
  if message == WM_ERASEBKGND then return 1 end if
  if message == WM_DRAWITEM then
    kind = bytes(4, 0)
    MoveNativeBytes(kind, lParam, 4)
    if rawbytes.readU32LE(kind, 0) == 3 then _drawCombo(lParam)
    else if rawbytes.readU32LE(kind, 0) == 2 then _drawList(lParam)
    else _drawButton(lParam) end if
    return 1
  end if
  if message == WM_MEASUREITEM then _measureCombo(lParam) return 1 end if
  if message == WM_CTLCOLOREDIT or message == WM_CTLCOLORLISTBOX or message == WM_CTLCOLORSTATIC or message == WM_CTLCOLORBTN then return _controlColor(wParam, lParam, message) end if
  if message == WM_COMMAND then
    id = wParam & 0xFFFF
    notification = (wParam >> 16) & 0xFFFF
    if id == ID_HUB_REPO or id == ID_HUB_FILE or id == ID_HUB_PROJECTOR then
      if notification == EN_CHANGE then _invalidateHubPreview() end if
    else if id == ID_PROJECT_LIST or id == ID_CHAT_LIST then
      if notification == 1 then _command(id) end if
    else _command(id) end if
    return 0
  end if
  if message == WM_TIMER then _pollHub() _poll() return 0 end if
  if message == WM_CLOSE then
    if gApp.busy then gApp.closing = true gApp.worker.Stop() _status("Beenden nach Abbruch ...")
    else if gHub.downloading then gApp.closing = true gHub.worker.Stop() _status("Download wird beendet ...")
    else
      archived = try(_autosaveChat())
      if typeof(archived) == "error" then _error(archived.message) return 0 end if
      saved = try(_saveAppSettings())
      if typeof(saved) == "error" then _status("Einstellungen konnten nicht gespeichert werden: " + saved.message) end if
      DestroyWindow(hwnd)
    end if
    return 0
  end if
  if message == WM_DESTROY then
    KillTimer(hwnd, 1)
    if gApp.conversation is not void then gApp.conversation.close() end if
    if gGdiToken != 0 then GdiplusShutdown(gGdiToken) end if
    _freeSkin()
    PostQuitMessage(0)
    return 0
  end if
  return DefWindowProcW(hwnd, message, wParam, lParam)
end function

function main(args)
  global gApp, gLayout, gHub, gNav, gWorkspace, gPalette, gPrompt, gAccess, gSpeedLabel, gPendingLabel, gPendingPreview, gGdiToken, gPreviewCounter, gInstalledModules
  settings = cfg.Settings.defaults()
  if len(args) == 0 or not strings.startsWith(args[0], "--smoke") then
    storedPath = hub.settingsPath()
    if typeof(storedPath) == "string" and fs.isFile(storedPath) then
      stored = try(cfg.Settings.load(storedPath))
      if typeof(stored) != "error" then settings = stored end if
    end if
  end if
  smokeOutput = ""
  smokeMode = ""
  smokeMediaPath = ""
  smokeChatPath = ""
  smokeRepo = ""
  smokeFilename = ""
  if len(args) > 0 then
    if args[0] == "--smoke-scroll" then
      if len(args) != 2 then return 2 end if
      smokeMode = args[0]
      smokeOutput = args[1]
    else if args[0] == "--smoke-preview" or args[0] == "--smoke-file" then
      if len(args) != 3 then return 2 end if
      smokeMode = args[0]
      smokeMediaPath = args[1]
      smokeOutput = args[2]
    else if args[0] == "--smoke-hub" or args[0] == "--smoke-hub-preview" then
      if len(args) != 4 and len(args) != 5 then return 2 end if
      smokeMode = args[0]
      smokeRepo = args[1]
      smokeFilename = args[2]
      smokeOutput = args[3]
      if len(args) == 5 then smokeMediaPath = args[4] end if
    else if args[0] == "--smoke-file-chat" then
      if len(args) != 5 then return 2 end if
      smokeMode = args[0]
      settings.modelPath = args[1]
      smokeMediaPath = args[2]
      smokeOutput = args[3]
      smokeChatPath = args[4]
    else if args[0] == "--smoke-appdata" then
      if len(args) != 3 then return 2 end if
      smokeMode = "--smoke-appdata"
      settings.modelPath = args[1]
      smokeOutput = args[2]
    else if args[0] == "--smoke-layout" then
      if len(args) != 2 and len(args) != 3 then return 2 end if
      smokeMode = "--smoke-layout"
      smokeOutput = args[1]
      if len(args) == 3 then smokeMediaPath = args[2] end if
    else if args[0] == "--smoke" or args[0] == "--smoke-tool" or args[0] == "--smoke-cancel" or args[0] == "--smoke-save-load" or args[0] == "--smoke-image" or args[0] == "--smoke-audio" or args[0] == "--smoke-settings" then
      smokeMode = args[0]
      if (smokeMode == "--smoke-image" or smokeMode == "--smoke-audio") and len(args) != 5 then return 2 end if
      if smokeMode == "--smoke-save-load" and len(args) != 4 then return 2 end if
      if smokeMode == "--smoke-settings" and len(args) != 3 then return 2 end if
      if (smokeMode == "--smoke" or smokeMode == "--smoke-tool" or smokeMode == "--smoke-cancel") and len(args) != 3 then return 2 end if
      settings.modelPath = args[1]
      smokeOutput = args[2]
      if smokeMode == "--smoke-save-load" then smokeChatPath = args[3] end if
      if smokeMode == "--smoke-image" or smokeMode == "--smoke-audio" then
        settings.projectorPath = args[2]
        smokeMediaPath = args[3]
        smokeOutput = args[4]
      end if
      if smokeMode == "--smoke-audio" then settings.systemPrompt = "" end if
      if smokeMode == "--smoke-settings" then
        loaded = try(cfg.Settings.load(args[1]))
        if typeof(loaded) == "error" then return 2 end if
        settings = loaded
      end if
    else settings.modelPath = args[0] end if
  end if
  if len(args) > 1 and smokeOutput == "" then
    loaded = try(cfg.Settings.load(args[1]))
    if typeof(loaded) == "error" then MessageBoxW(0, loaded.message, "MiniLLMGui", 0x10) return 2 end if
    settings = loaded
    if len(args) > 0 and args[0] != "" then settings.modelPath = args[0] end if
  end if
  instance = GetModuleHandleW(0)
  gWorkspace = try(projects.Workspace.load())
  if typeof(gWorkspace) == "error" then MessageBoxW(0, gWorkspace.message, "MiniLLMGui", 0x10) return 2 end if
  if smokeMode == "--smoke-layout" and smokeMediaPath != "" then
    installedExample = try(modules.install(smokeMediaPath))
    if typeof(installedExample) == "error" then return 2 end if
  end if
  gInstalledModules = try(modules.loadInstalled())
  if typeof(gInstalledModules) == "error" then MessageBoxW(0, gInstalledModules.message, "MiniLLMGui", 0x10) return 2 end if
  gPalette = _palette(gWorkspace.theme)
  _createSkin()
  gLayout = UiLayout(false, false, 930, [], 0, 1, 0, 0, 0, 0)
  gHub = HubControls(0, 0, 0, 0, 0, 0, 0, [], void, void, false, "", "", 0, "", "", "", false, void, void)
  gNav = NavControls(0, 0, 0, 0, 0, 0, 0, [])
  gPrompt = PromptControls(0, 0, 0, 0)
  gAccess = AccessControls(0, 0, [], 0, 0, 0, 0, 0, 0, 0, 0, [])
  gSpeedLabel = 0
  gPendingLabel = 0
  gPendingPreview = 0
  gPreviewCounter = 0
  gGdiToken = 0
  gdiInput = bytes(24, 0)
  rawbytes.writeU32LE(gdiInput, 0, 1)
  gdiSlot = bytes(8, 0)
  if GdiplusStartup(gdiSlot, gdiInput, 0) == 0 then gGdiToken = _readPointer(gdiSlot, 0) end if
  gApp = GuiState(0, instance, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, TuningControls(0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0), "", settings, void, void, void, void, false, false, "", "", smokeOutput, smokeMode, smokeChatPath, 0)
  name = _wideAscii("MiniLLMGuiWindow")
  definition = bytes(72, 0)
  rawbytes.writeU32LE(definition, 0, 0)
  _putPointer(definition, 8, nativeCallback(_wndproc, "wndproc"))
  _putPointer(definition, 24, instance)
  _putPointer(definition, 40, LoadCursorW(0, 32512))
  _putPointer(definition, 48, 16)
  _putPointer(definition, 64, nativeBytesPtr(name))
  registered = RegisterClassW(definition)
  hwnd = CreateWindowExW(0, "MiniLLMGuiWindow", "MiniLLM · Lokaler Chat", 0x00CF0000 | WS_VISIBLE | WS_CLIPCHILDREN, 100, 100, 1280, 760, 0, 0, instance, 0)
  if hwnd == 0 then MessageBoxW(0, "Fenster konnte nicht erstellt werden (class=" + str(registered) + ", win32=" + str(GetLastError()) + ").", "MiniLLMGui", 0x10) return 1 end if
  dark = bytes(4, 0)
  if gWorkspace.theme == "dark" then rawbytes.writeU32LE(dark, 0, 1) end if
  DwmSetWindowAttribute(hwnd, 20, dark, 4)
  ShowWindow(hwnd, 5)
  UpdateWindow(hwnd)
  _layout()
  if smokeOutput != "" then
    if smokeMode == "--smoke-scroll" then
      _append("DU\r\nHello from the user.\r\n\r\nMINILLM\r\n")
      _handleEvent(chat.AgentEvent("text", "Hello from MiniLLM.", void, void, void))
      _append("\r\n\r\n")
      UpdateWindow(gApp.transcriptEdit)
      content = _readText(gApp.transcriptEdit)
      firstVisible = SendMessageW(gApp.transcriptEdit, EM_GETFIRSTVISIBLELINE, 0, 0)
      shortVisible = IsWindowVisible(gApp.transcriptEdit) and firstVisible == 0 and strings.contains(content, "Hello from the user.") and strings.contains(content, "Hello from MiniLLM.")
      composerClear = not IsWindowVisible(gPendingLabel) and not IsWindowVisible(gPendingPreview)
      lines = ""
      for i = 0 to 199
        lines = lines + "Line " + str(i) + "\r\n"
      end for
      _append(lines)
      UpdateWindow(gApp.transcriptEdit)
      info = bytes(28, 0)
      rawbytes.writeU32LE(info, 0, 28)
      rawbytes.writeU32LE(info, 4, 0x17)
      got = GetScrollInfo(gApp.transcriptEdit, SB_VERT, info)
      maximum = rawbytes.readU32LE(info, 12)
      page = rawbytes.readU32LE(info, 16)
      position = rawbytes.readU32LE(info, 20)
      result = "scroll failed, short visible=" + str(shortVisible) + ", first line=" + str(firstVisible) + ", composer clear=" + str(composerClear) + ", position=" + str(position) + ", page=" + str(page) + ", maximum=" + str(maximum)
      if shortVisible and composerClear and got and maximum > page and position + page >= maximum then result = "scroll ok" end if
      fs.writeAllText(smokeOutput, result)
      DestroyWindow(hwnd)
      if result == "scroll ok" then return 0 else return 1 end if
    end if
    if smokeMode == "--smoke-preview" or smokeMode == "--smoke-file" then
      if smokeMode == "--smoke-preview" then gApp.mediaPath = smokeMediaPath else gApp.filePath = smokeMediaPath end if
      _updatePendingLabel()
      labelRect = bytes(16)
      inputRect = bytes(16)
      labelMeasured = GetWindowRect(gPendingLabel, labelRect)
      inputMeasured = GetWindowRect(gApp.inputEdit, inputRect)
      labelClear = IsWindowVisible(gPendingLabel) and labelMeasured and inputMeasured and rawbytes.readU32LE(labelRect, 12) < rawbytes.readU32LE(inputRect, 4) - 18
      pendingShown = labelClear and IsWindowVisible(gPendingPreview) and GetWindowTextLengthW(gPendingPreview) > 0
      if smokeMode == "--smoke-preview" then pendingShown = pendingShown and GetWindowTextLengthW(gPendingPreview) == 1 end if
      _append("DU\r\nTest\r\n")
      kind = "file"
      if smokeMode == "--smoke-preview" then kind = "image" end if
      inserted = _appendAttachment(smokeMediaPath, kind)
      result = "attachment failed"
      if inserted and pendingShown and strings.contains(gApp.transcript, paths.fileName(smokeMediaPath)) and GetWindowTextLengthW(gApp.transcriptEdit) > 10 then result = "attachment ok" end if
      if kind == "file" and not strings.contains(_fileExcerpt(smokeMediaPath), "Project file") then result = "attachment failed" end if
      fs.writeAllText(smokeOutput, result)
      DestroyWindow(hwnd)
      if result == "attachment ok" then return 0 else return 1 end if
    end if
    if smokeMode == "--smoke-appdata" then
      saved = try(_saveAppSettings())
      result = "appdata failed"
      if typeof(saved) != "error" then
        storedPath = hub.settingsPath()
        loaded = try(cfg.Settings.load(storedPath))
        if typeof(loaded) != "error" and loaded.modelPath == settings.modelPath then result = "appdata ok" end if
      end if
      fs.writeAllText(smokeOutput, result)
      DestroyWindow(hwnd)
      if result == "appdata ok" then return 0 else return 1 end if
    end if
    if smokeMode == "--smoke-hub" or smokeMode == "--smoke-hub-preview" then
      _command(ID_DRAWER)
      _command(ID_HUB_TAB)
      SetWindowTextW(gHub.repoEdit, smokeRepo)
      SetWindowTextW(gHub.fileEdit, smokeFilename)
      SetWindowTextW(gHub.projectorEdit, smokeMediaPath)
      _startHubDownload()
      if not gHub.downloading then fs.writeAllText(smokeOutput, "download failed") DestroyWindow(hwnd) return 1 end if
    end if
    if smokeMode == "--smoke-layout" then
      initialTheme = gWorkspace.theme
      _command(ID_THEME)
      themeChanged = gWorkspace.theme != initialTheme
      lightApplied = gWorkspace.theme == "light" and gPalette.canvas == 0x00FCFAF8
      if initialTheme == "light" then lightApplied = gWorkspace.theme == "dark" and gPalette.canvas == COLOR_CANVAS end if
      _command(ID_THEME)
      themeRestored = gWorkspace.theme == initialTheme
      _command(ID_DRAWER)
      firstPage = IsWindowVisible(gApp.modelEdit) and not IsWindowVisible(gApp.tuning.gpuLayers)
      _command(ID_TUNING_TAB)
      secondPage = not IsWindowVisible(gApp.modelEdit) and IsWindowVisible(gApp.tuning.gpuLayers)
      _command(ID_PROMPT_TAB)
      promptPage = IsWindowVisible(gPrompt.systemEdit) and IsWindowVisible(gPrompt.reasoningCombo) and not IsWindowVisible(gApp.modelEdit)
      SetWindowTextW(gPrompt.systemEdit, "Smoke system prompt")
      SendMessageW(gPrompt.reasoningCombo, CB_SETCURSEL, 2, 0)
      _command(ID_APPLY_PROMPT)
      promptApplied = gApp.settings.systemPrompt == "Smoke system prompt" and gApp.settings.reasoningMode == "on"
      _command(ID_HUB_TAB)
      thirdPage = IsWindowVisible(gHub.repoEdit) and not IsWindowVisible(gApp.tuning.gpuLayers)
      _command(ID_RIGHTS_TAB)
      rightsPage = IsWindowVisible(gAccess.folderList) and IsWindowVisible(gAccess.apply) and not IsWindowVisible(gHub.repoEdit)
      defaultSafe = gWorkspace.defaultPolicy.allows("read_project_file") and not gWorkspace.defaultPolicy.allows("write_project_file")
      SendMessageW(gAccess.toggles[2][1], BM_SETCHECK, 1, 0)
      _command(ID_RIGHTS_SAVE)
      rightsSaved = gWorkspace.defaultPolicy.allows("write_project_file")
      _command(ID_MODULES_TAB)
      modulesPage = IsWindowVisible(gAccess.moduleList) and IsWindowVisible(gAccess.install) and not IsWindowVisible(gAccess.folderList)
      moduleGranted = smokeMediaPath == ""
      if smokeMediaPath != "" and len(gAccess.moduleEntries) > 0 then
        SendMessageW(gAccess.moduleList, LB_SETCURSEL, 0, 0)
        _command(ID_MODULE_TOGGLE)
        moduleGranted = gWorkspace.activePolicy().allowsModule("text_stats") and gWorkspace.activePolicy().allows("module_text_stats_analyze")
      end if
      _command(ID_DRAWER)
      closed = not IsWindowVisible(gApp.modelEdit) and not IsWindowVisible(gApp.tuning.gpuLayers) and not IsWindowVisible(gHub.repoEdit) and not IsWindowVisible(gAccess.moduleList)
      result = "drawer failed"
      if firstPage and secondPage and promptPage and promptApplied and thirdPage and rightsPage and defaultSafe and rightsSaved and modulesPage and moduleGranted and closed and themeChanged and lightApplied and themeRestored and IsWindowVisible(gNav.projectList) and IsWindowVisible(gNav.chatList) and IsWindowVisible(gLayout.drawerButton) then result = "drawer ok" end if
      fs.writeAllText(smokeOutput, result)
      DestroyWindow(hwnd)
      if result == "drawer ok" then return 0 else return 1 end if
    end if
    if smokeMode != "--smoke-hub" and smokeMode != "--smoke-hub-preview" then
      if smokeMode == "--smoke-tool" then SendMessageW(gApp.demoCheck, BM_SETCHECK, 1, 0) _command(ID_DEMO) end if
      _loadModel()
      if gApp.conversation is void then fs.writeAllText(smokeOutput, "model load failed") DestroyWindow(hwnd) return 1 end if
      prompt = "Say only the word sunrise."
      if smokeMode == "--smoke-file-chat" then
        attached = try(_attachFile(smokeMediaPath))
        if typeof(attached) == "error" then fs.writeAllText(smokeOutput, attached.message) DestroyWindow(hwnd) return 1 end if
        prompt = "Which words are in the attached file? Answer briefly."
      end if
      if smokeMode == "--smoke-tool" then prompt = "Use the add_numbers tool to add 17.5 and 23.25. Then state only the result." end if
      if smokeMode == "--smoke-cancel" then prompt = "Write a long story about the history of the world in many chapters." end if
      if smokeMode == "--smoke-image" or smokeMode == "--smoke-audio" then
        kind = "image"
        prompt = "What color is the square? Answer with one word."
        if smokeMode == "--smoke-audio" then kind = "audio" prompt = "Transcribe this audio." end if
        attached = try(_attachMedia(kind, smokeMediaPath))
        if typeof(attached) == "error" then fs.writeAllText(smokeOutput, attached.message) DestroyWindow(hwnd) return 1 end if
      end if
      SetWindowTextW(gApp.inputEdit, prompt)
      _send()
      if smokeMode == "--smoke-cancel" and gApp.busy then gApp.worker.Stop() end if
    end if
  else
    if settings.modelPath != "" then _loadModel() end if
  end if
  message = bytes(48, 0)
  while GetMessageW(message, 0, 0, 0) > 0
    if rawbytes.readU32LE(message, 8) == WM_KEYDOWN and rawbytes.readU32LE(message, 16) == 13 and GetFocus() == gApp.inputEdit and (GetKeyState(16) & 0x8000) == 0 then
      _send()
      continue
    end if
    TranslateMessage(message)
    DispatchMessageW(message)
  end while
  return 0
end function
