// SPDX-License-Identifier: Apache-2.0
// Native Windows chat UI. Inference and event handling stay in MiniLang.
import std.llm_chat as chat
import std.llm_settings as cfg
import std.llm_model_profiles as profiles
import std.llm_remote as remote
import std.uuid as uuid
import std.llm_backend as backends
import std.llm_gguf as gguf
import std.llm_loaders as loaders
import std.concurrent.channel as channels
import std.threading as threads
import std.ds.list as list
import std.ds.hashmap as map
import std.string as strings
import std.string_builder as sb
import std.bytes as rawbytes
import std.fs as fs
import std.llm_hub as hub
import std.io.file as files
import std.path as paths
import std.llm_projects as projects
import std.math as math
import std.time as clock
import std.llm_access as access
import std.llm_tool_plugins as toolPlugins
import std.llm_web_research as webResearch
import std.llm_modules as modules
import std.llm_json as json
import std.llm_markdown_rtf as markdown
import std.llm_generation as generation
import std.llm_setup as setup
import std.llm_playback as playback
import std.llm_narration as narration
import std.llm_capture_windows as capture
import std.llm_transcription as transcription
import std.llm_model_plugins as modelPlugins
import std.llm_resources_windows as resources

extern function ShellExecuteW(hwnd as ptr, operation as wstr, file as wstr, parameters as ptr, directory as ptr, show as i32) from "shell32.dll" returns ptr
extern function GetModuleHandleW(name as ptr) from "kernel32.dll" returns ptr
extern function GetLastError() from "kernel32.dll" returns u32
extern function RegisterClassW(definition as bytes) from "user32.dll" returns u32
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
extern function GetWindow(hwnd as ptr, direction as u32) from "user32.dll" returns ptr
extern function ScreenToClient(hwnd as ptr, point as bytes) from "user32.dll" returns bool
extern function ClientToScreen(hwnd as ptr, point as bytes) from "user32.dll" returns bool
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
extern function CreatePopupMenu() from "user32.dll" returns ptr
extern function AppendMenuW(menu as ptr, flags as u32, item as ptr, text as wstr) from "user32.dll" returns bool
extern function DestroyMenu(menu as ptr) from "user32.dll" returns bool
extern function GetSubMenu(menu as ptr, index as i32) from "user32.dll" returns ptr
extern function GetMenuItemID(menu as ptr, index as i32) from "user32.dll" returns u32
extern function TrackPopupMenuEx(menu as ptr, flags as u32, x as i32, y as i32, owner as ptr, options as ptr) from "user32.dll" returns i32
extern function DialogBoxIndirectParamW(instance as ptr, template as bytes, parent as ptr, procedure as ptr, parameter as ptr) from "user32.dll" returns i64
extern function GetDlgItem(dialog as ptr, id as i32) from "user32.dll" returns ptr
extern function EndDialog(dialog as ptr, result as ptr) from "user32.dll" returns bool
extern function LoadCursorW(instance as ptr, name as ptr) from "user32.dll" returns ptr
extern function GetStockObject(index as i32) from "gdi32.dll" returns ptr
extern function GetOpenFileNameW(options as bytes) from "comdlg32.dll" returns bool
extern function GetSaveFileNameW(options as bytes) from "comdlg32.dll" returns bool
extern function BeginPaint(hwnd as ptr, paint as bytes) from "user32.dll" returns ptr
extern function EndPaint(hwnd as ptr, paint as bytes) from "user32.dll" returns bool
extern function FillRect(hdc as ptr, rect as bytes, brush as ptr) from "user32.dll" returns i32
extern function DrawTextW(hdc as ptr, value as wstr, count as i32, rect as bytes, format as u32) from "user32.dll" returns i32
extern function DrawFocusRect(hdc as ptr, rect as bytes) from "user32.dll" returns bool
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
extern function SaveDC(hdc as ptr) from "gdi32.dll" returns i32
extern function RestoreDC(hdc as ptr, state as i32) from "gdi32.dll" returns bool
extern function SetViewportOrgEx(hdc as ptr, x as i32, y as i32, previous as ptr) from "gdi32.dll" returns bool
extern function IntersectClipRect(hdc as ptr, left as i32, top as i32, right as i32, bottom as i32) from "gdi32.dll" returns i32
extern function CreateDIBSection(hdc as ptr, info as bytes, usage as u32, bits as bytes, section as ptr, offset as u32) from "gdi32.dll" returns ptr
extern function BitBlt(destination as ptr, x as i32, y as i32, width as i32, height as i32, source as ptr, sourceX as i32, sourceY as i32, operation as u32) from "gdi32.dll" returns bool
extern function DeleteDC(hdc as ptr) from "gdi32.dll" returns bool
extern function RedrawWindow(hwnd as ptr, rect as ptr, region as ptr, flags as u32) from "user32.dll" returns bool
extern function MoveNativeBytes(destination as ptr, source as ptr, count as u64) from "kernel32.dll" symbol "RtlMoveMemory" returns void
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
extern function SetScrollInfo(hwnd as ptr, bar as i32, info as bytes, redraw as bool) from "user32.dll" returns i32
extern function GetNextDlgTabItem(dialog as ptr, child as ptr, previous as bool) from "user32.dll" returns ptr
extern function _wideSize(codepage as u32, flags as u32, text as cstr, length as i32, output as ptr, capacity as i32) from "kernel32.dll" symbol "MultiByteToWideChar" returns i32
extern function _wideBytes(codepage as u32, flags as u32, text as cstr, length as i32, output as bytes, capacity as i32) from "kernel32.dll" symbol "MultiByteToWideChar" returns i32
extern function GdiplusStartup(token as bytes, input as bytes, output as ptr) from "gdiplus.dll" returns i32
extern function GdiplusShutdown(token as ptr) from "gdiplus.dll" returns void
extern function GdipLoadImageFromFile(path as wstr, image as bytes) from "gdiplus.dll" returns i32
extern function GdipGetImageWidth(image as ptr, width as bytes) from "gdiplus.dll" returns i32
extern function GdipGetImageHeight(image as ptr, height as bytes) from "gdiplus.dll" returns i32
extern function GdipGetImageThumbnail(image as ptr, width as u32, height as u32, thumbnail as bytes, callback as ptr, data as ptr) from "gdiplus.dll" returns i32
extern function GdipSaveImageToFile(image as ptr, path as wstr, encoder as bytes, parameters as ptr) from "gdiplus.dll" returns i32
extern function GdipDisposeImage(image as ptr) from "gdiplus.dll" returns i32
extern function GdipCreateBitmapFromScan0(width as i32, height as i32, stride as i32, format as i32, pixels as ptr, bitmap as bytes) from "gdiplus.dll" returns i32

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
const WM_GETMINMAXINFO = 0x24
const WM_CLOSE = 16
const WM_COMMAND = 0x111
const WM_TIMER = 0x113
const WM_SETFONT = 0x30
const WM_PAINT = 0x0F
const WM_PRINT = 0x317
const WM_PRINTCLIENT = 0x318
const PRF_NONCLIENT = 2
const PRF_CLIENT = 4
const PRF_CHILDREN = 16
const GW_HWNDLAST = 1
const GW_HWNDPREV = 3
const GW_CHILD = 5
const WM_ERASEBKGND = 0x14
const WM_DRAWITEM = 0x2B
const WM_MEASUREITEM = 0x2C
const WM_CONTEXTMENU = 0x7B
const WM_INITDIALOG = 0x110
const WM_CTLCOLOREDIT = 0x133
const WM_CTLCOLORLISTBOX = 0x134
const WM_CTLCOLORBTN = 0x135
const WM_CTLCOLORSTATIC = 0x138
const WM_KEYDOWN = 0x100
const WM_VSCROLL = 0x115
const WM_MOUSEWHEEL = 0x20A
const EM_SETSEL = 0xB1
const EM_LINESCROLL = 0xB6
const EM_LINEINDEX = 0xBB
const EM_POSFROMCHAR = 0xD6
const EM_GETFIRSTVISIBLELINE = 0xCE
const EM_LIMITTEXT = 0xC5
const EM_REPLACESEL = 0xC2
const EM_SETREADONLY = 0xCF
const EM_SETMARGINS = 0xD3
const EM_EXGETSEL = 0x434
const EM_EXLINEFROMCHAR = 0x436
const EM_EXSETSEL = 0x437
const EM_SETTEXTEX = 0x461
const EM_EXLIMITTEXT = 0x435
const EM_SETBKGNDCOLOR = 0x443
const EM_SETCHARFORMAT = 0x444
const EM_GETCHARFORMAT = 0x43A
const EM_FINDTEXTEXW = 0x47C
const EM_GETTEXTLENGTHEX = 0x45F
const GTL_NUMCHARS = 0x8
const SB_PAGEUP = 2
const SB_BOTTOM = 7
const SB_VERT = 1
const SB_CTL = 2
const DRAWER_PROFILE_COMMON = 11
const DRAWER_SETUP = 10
const DRAWER_TOOLS_COMMON = 13
const DRAWER_PROFILE_FOOTER = 12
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
const ID_GENERAL_TAB = 129
const ID_FILE = 131
const ID_OPEN_RESULT = 270
const ID_OUTPUT_FOLDER = 271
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
const ID_CHAT_NAME = 201
const ID_PROFILE_PICK = 250
const ID_PROFILE_NEW = 251
const ID_PROFILE_DEFAULT = 252
const ID_PROFILE_KIND = 253
const ID_CHAT_MODEL = 254
const ID_CHAT_FILTER = 255
const ID_PROFILE_DELETE = 256
const ID_RESPONSE_DISPLAY = 257
const ID_CATALOG_TAB = 258
const ID_LOCAL_MODELS_TAB = 259
const ID_SETUP_TAB = 360
const ID_SETUP_MODEL = 361
const ID_SETUP_INSTALL = 362
const ID_CATALOG_SEARCH = 260
const ID_CATALOG_RESULTS = 261
const ID_CATALOG_VARIANT = 262
const ID_CATALOG_PROJECTOR = 263
const ID_MODELSCOPE_TAB = 264
const ID_PROFILE_BASIC = 265
const ID_PROFILE_PATHS = 266
const ID_TOOL_RULES_TAB = 267
const ID_VOICE = 273
const ID_READ_REPLIES = 274
const ID_READ_LAST = 275
const ID_READ_DURING = 276
const ID_DICTATE = 277
const ID_VOICE_CHAT = 278
const ID_ASR_MODEL = 279
const ID_ASR_PROJECTOR = 280
const ID_ASR_ENGINE = 281
const ID_RESOURCES_TAB = 282
const ID_IMAGE_WIDTH = 283
const ID_IMAGE_HEIGHT = 284
const ID_MOSAIC = 285
const ID_MOSAIC_COLUMNS = 286
const ID_MOSAIC_ROWS = 287
const MENU_CHAT_OPEN = 301
const MENU_CHAT_RENAME = 302
const MENU_CHAT_EXPORT = 303
const MENU_CHAT_DELETE = 304
const MENU_CHAT_PROJECT = 1000
const MF_GRAYED = 1
const MF_CHECKED = 8
const MF_POPUP = 0x10
const MF_SEPARATOR = 0x800
const TPM_CHAT_MENU = 0x182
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
const LB_GETITEMRECT = 0x198
const LB_ITEMFROMPOINT = 0x1A9
const CBS_DROPDOWNLIST = 3
const CBS_OWNERDRAWFIXED = 0x10
const CBS_HASSTRINGS = 0x0200
const CB_ADDSTRING = 0x143
const CB_GETCURSEL = 0x147
const CB_RESETCONTENT = 0x14B
const CB_DELETESTRING = 0x144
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
const CHAT_METRICS_WIDTH = 350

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
  combo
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
  responseDisplay
  generalTab
  viewport
  scrollbar
  scroll
  scrollMax
  viewportHeight
  viewportWidth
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
  setupTab = 0
  setupModel = 0
  setupDetails = 0
  setupButton = 0
  setupModels = []
  setupStop = void
end struct

struct CatalogControls
  catalogTab
  modelScopeTab
  localTab
  query
  search
  sort
  results
  status
  details
  variant
  projector
  models
  variants
  projectors
  selected
  searched
  source
end struct

struct CatalogRequest
  operation
  query
  sort
  model
  events
  source
end struct

struct CatalogEvent
  kind
  entries
end struct

gCatalog = void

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
  systemEdit
  reasoningCombo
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
  scopeLabel
  pluginToggles = []
  remoteTools = 0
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
  source
  projectorRevision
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
  stopOnRepetition
end struct

struct GuiState
  hwnd
  instance
  modelEdit
  modelBrowse
  modelLoad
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
  markdownStart
  markdownText
  spinnerOffset
  spinnerFrame
  drawerTranscriptView
end struct

struct QueuedTurn
  chatId
  settings
  text
  displayText
  mediaPath
  filePath
  projectId
  policy
  journal
  modules
  streamResponses
  generator
  playSpeech
  audioStatus
  stopSignal
  readVoice
  readParts
  readDuring
  startedAt
  generationMs
  questionEndedAt
  researchUrls = []
end struct

struct InferenceQueue
  pending
  running
  boundChatId
  modelKey
  drafts
  outcomes
  images
end struct

struct SpeechInput
  dictate
  voiceChat
  engine
  model
  projector
  nemotronStatus
  recorder
  worker
  stopSignal
  voiceTurn
  draft
  live
  recognizer
  nemotronModel
  lastQwenUse
  questionEndedAt
  nemotronGpuBytes
end struct

struct LoadEvent
  kind
  percent
  label
  conversation
end struct

struct LoadState
  worker
  events
  active
  percent
  label
  name
  started
  lastPaint
  result
end struct

struct LoadProgress
  events
  lastPercent
  lastSent
  kind

  function _send(percent, label)
    now = clock.ticks()
    if percent < this.lastPercent then percent = this.lastPercent end if
    if percent == this.lastPercent and now - this.lastSent < 150 then return end if
    this.lastPercent = percent
    this.lastSent = now
    if this.kind == "turn" then this.events.Send(chat.AgentEvent("model-load", label, void, void, percent))
    else this.events.Send(LoadEvent("progress", percent, label, void)) end if
  end function

  function read(done, total)
    percent = 0
    if total > 0 then percent = math.min(50, done * 50 div total) end if
    this._send(percent, "GGUF lesen")
  end function

  function upload(done, total)
    percent = 50
    if total > 0 then percent = 50 + math.min(40, done * 40 div total) end if
    this._send(percent, "Gewichte auf GPU übertragen")
  end function

  function cpuReady()
    this._send(90, "CPU-Modell bereit")
  end function

  function projector(done, total)
    this._send(90 + done * 6 div total, "Projektor laden")
  end function

  function session(done, total)
    this._send(96 + done * 4 div total, "Kontext vorbereiten")
  end function
end struct

struct GeneratorProgress
  events
  passes
  index
  lastPercent
  lastSent
  kind

  function _send(percent, label)
    now = clock.ticks()
    if percent < this.lastPercent then percent = this.lastPercent end if
    if percent == this.lastPercent and now - this.lastSent < 150 then return end if
    this.lastPercent = percent
    this.lastSent = now
    this.events.Send(chat.AgentEvent("generator-progress", label, void, void, percent))
  end function

  function update(percent, label)
    overall = 1 + (this.index * 97 + percent * 97 div 100) div this.passes
    this._send(math.min(98, overall), label)
  end function

  function tile(done, total)
    label = "Mosaik · Kachel " + str(done + 1) + "/" + str(total) + " wird erzeugt"
    if done < 0 then label = "Mosaik · Basisbild wird erzeugt" end if
    if done == total then label = "Mosaik · alle Kacheln fertig" end if
    this.index = math.min(this.passes - 1, done + 1)
    if done == total then this._send(98, label)
    else this.update(0, label) end if
  end function

  function finish()
    label = "Bild gespeichert"
    if this.kind == "drama3" then label = "Audio gespeichert" end if
    if this.passes > 1 then label = "Mosaik · alle Kacheln fertig" end if
    this._send(100, label)
  end function
end struct

struct ResourceControls
  navButton
  summary
  details
  lastRefresh
end struct

gLoad = void
gResources = void

struct LiveSpeech
  input
  partials
  failure
end struct

struct ProfileControls
  listBox
  chatCombo
  nameEdit
  kindCombo
  endpoint
  remoteModel
  keyEnvironment
  apiKey
  clearKey
  remoteSampling
  remoteUsage
  backend
  localFields
  remoteFields
  editingId
  chosenId
  filterEdit
  pageStatus
  defaultCheck
  modelName
  projectorName
  showPathsButton
  showPaths
  draftKind
end struct

gProfiles = void
gProfileUi = void
gInference = void
gOpenResult = 0
gOutputFolder = 0
gLiveSpeech = 0
gImageWidthLabel = 0
gImageHeightLabel = 0
gImageWidthEdit = 0
gImageHeightEdit = 0
gMosaicCheck = 0
gMosaicColumnsLabel = 0
gMosaicRowsLabel = 0
gMosaicColumnsEdit = 0
gMosaicRowsEdit = 0
gMosaicSummary = 0
gImageKey = ""
gImageSizes = void
gChatModelIds = []
gGeneratorChecked = false
gGeneratorReady = false
gGeneratorInt8 = false
gReadLast = 0
gVoice = 0
gReadReplies = 0
gReadDuring = 0
gSpeechInput = void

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

function _setTheme(theme, persist = true)
  global gApp, gPalette, gWorkspace, gLayout, gPendingPreview
  gPalette = _palette(theme)
  _replaceBrushes()
  dark = bytes(4, 0)
  if theme == "dark" then rawbytes.writeU32LE(dark, 0, 1) end if
  DwmSetWindowAttribute(gApp.hwnd, 20, dark, 4)
  _formatTranscript()
  _formatTranscript(gPendingPreview)
  gWorkspace.theme = theme
  if persist then
    saved = try(gWorkspace.save())
  end if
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

function _paintClient(hdc, width, height)
  global gApp, gSkin, gLayout, gPalette, gWorkspace, gLoad
  sidebar = _sidebarWidth(width)
  FillRect(hdc, _rect(0, 0, width, height), gSkin.canvasBrush)
  if gLayout.drawerOpen then
    _paintSettings(hdc, width, height)
  else
    FillRect(hdc, _rect(0, 0, sidebar, height), gSkin.sidebarBrush)
    FillRect(hdc, _rect(sidebar, 0, sidebar + 1, height), gSkin.borderBrush)
    headerBottom = 91
    if gLoad is not void and gLoad.active then headerBottom = 130 end if
    FillRect(hdc, _rect(sidebar, headerBottom, width, headerBottom + 1), gSkin.borderBrush)
    SelectObject(hdc, gSkin.accentBrush)
    SelectObject(hdc, GetStockObject(8))
    brandTop = 23
    brandBottom = 61
    RoundRect(hdc, 20, brandTop, 58, brandBottom, 14, 14)
    _drawText(hdc, "M", 20, brandTop, 58, brandBottom, gSkin.strongFont, gPalette.sidebar, DT_CENTER | DT_VCENTER | DT_SINGLELINE)
    _drawText(hdc, "MiniLLM", 70, brandTop, 226, brandBottom, gSkin.titleFont, gPalette.text, DT_VCENTER | DT_SINGLELINE)
    _drawText(hdc, "PROJEKTE", 24, 79, 220, 99, gSkin.smallFont, gPalette.muted, DT_SINGLELINE)
    _drawText(hdc, "CHATS", 24, 240, 220, 263, gSkin.smallFont, gPalette.muted, DT_SINGLELINE)
    _drawText(hdc, "MODELL", 24, height - 121, 220, height - 101, gSkin.smallFont, gPalette.muted, DT_SINGLELINE)
    SelectObject(hdc, gSkin.panelBrush)
    RoundRect(hdc, 16, height - 98, sidebar - 16, height - 28, 18, 18)
    profile = _chatModel(gWorkspace.activeChatId)
    generator = _selectedGenerator()
    device = "Profil hinzufügen"
    if generator is not void then
      device = "Bild erzeugen · PNG"
      if generator.extension == ".wav" then device = "Text vorlesen · WAV" end if
    else if profile is not void then
      device = "Lokal · " + profile.settings.backend
      if profile.settings.remoteEndpoint != "" then device = profile.settings.remoteModel + " · Remote" end if
    end if
    _drawText(hdc, device, 29, height - 59, sidebar - 26, height - 35, gSkin.smallFont, gPalette.muted, DT_SINGLELINE | DT_END_ELLIPSIS)
    mainRight = width
    chatTitle = "Neuer Chat"
    selected = gWorkspace.findChat(gWorkspace.activeChatId)
    if selected is not void then chatTitle = selected.title
    else if gWorkspace.activeProjectId != "" then
      project = gWorkspace.findProject(gWorkspace.activeProjectId)
      if project is not void then chatTitle = project.name end if
    end if
    _drawText(hdc, chatTitle, sidebar + 24, 22, mainRight - CHAT_METRICS_WIDTH - 32, 58, gSkin.titleFont, gPalette.text, DT_SINGLELINE | DT_END_ELLIPSIS)
    if gApp.transcript == "" then
      centerY = 130 + ((height - 330) >> 1)
      heading = "Was möchtest du wissen?"
      hint = "Wähle links ein Modell und sende eine Nachricht."
      if profile is void then hint = "Wähle ein Modell oder einen Generator in der Seitenleiste." end if
      if generator is not void then
        heading = generator.name
        hint = "Beschreibe dein Bild. Jede Nachricht erzeugt ein neues PNG."
        if generator.extension == ".wav" then hint = "Gib den Sprechtext ein. Mit [laughs] oder [whispers] steuerst du den Vortrag." end if
      end if
      _drawText(hdc, heading, sidebar + 24, centerY - 45, mainRight - 24, centerY + 5, gSkin.titleFont, gPalette.text, DT_CENTER | DT_VCENTER | DT_SINGLELINE | DT_END_ELLIPSIS)
      _drawText(hdc, hint, sidebar + 24, centerY + 13, mainRight - 24, centerY + 43, gSkin.normalFont, gPalette.muted, DT_CENTER | DT_VCENTER | DT_SINGLELINE | DT_END_ELLIPSIS)
    end if
    chat = _chatGeometry(width, height, generator is not void and generator.extension == ".png")
    SelectObject(hdc, gSkin.inputBrush)
    RoundRect(hdc, chat.left, chat.top, chat.left + chat.width, height - 55, 22, 22)
  end if
  if not gLayout.drawerOpen and gLoad is not void and gLoad.active then
    text = gLoad.name + " · " + gLoad.label + " · " + str(gLoad.percent) + " %"
    elapsed = clock.ticks() - gLoad.started
    if gLoad.percent >= 5 and gLoad.percent < 100 and elapsed >= 1000 then
      remaining = elapsed * (100 - gLoad.percent) div gLoad.percent
      text = text + " · ca. " + _remainingLabel(remaining)
    end if
    left = sidebar + 24
    _drawText(hdc, text, left, 89, width - 25, 110, gSkin.smallFont, gPalette.text, DT_SINGLELINE | DT_END_ELLIPSIS)
    FillRect(hdc, _rect(left, 115, width - 25, 123), gSkin.borderBrush)
    length = (width - left - 25) * gLoad.percent div 100
    if length > 0 then FillRect(hdc, _rect(left, 115, left + length, 123), gSkin.accentBrush) end if
  end if
end function

function _paint()
  global gApp
  paint = bytes(72, 0)
  target = BeginPaint(gApp.hwnd, paint)
  if target == 0 then return end if
  defer EndPaint(gApp.hwnd, paint)
  size = _clientSize()
  if size[0] <= 0 or size[1] <= 0 then return end if
  memoryDC = CreateCompatibleDC(target)
  bitmap = CreateCompatibleBitmap(target, size[0], size[1])
  if memoryDC == 0 or bitmap == 0 then
    if bitmap != 0 then DeleteObject(bitmap) end if
    if memoryDC != 0 then DeleteDC(memoryDC) end if
    _paintClient(target, size[0], size[1])
    return
  end if
  oldBitmap = SelectObject(memoryDC, bitmap)
  _paintClient(memoryDC, size[0], size[1])
  BitBlt(target, 0, 0, size[0], size[1], memoryDC, 0, 0, 0x00CC0020)
  SelectObject(memoryDC, oldBitmap)
  DeleteObject(bitmap)
  DeleteDC(memoryDC)
end function

function _saveView(path)
  global gApp
  size = _clientSize()
  info = bytes(40, 0)
  rawbytes.writeU32LE(info, 0, 40)
  rawbytes.writeU32LE(info, 4, size[0])
  rawbytes.writeU32LE(info, 8, 0x100000000 - size[1])
  rawbytes.writeU16LE(info, 12, 1)
  rawbytes.writeU16LE(info, 14, 32)
  target = CreateCompatibleDC(0)
  if target == 0 then return error(1785, "PNG render device unavailable") end if
  defer DeleteDC(target)
  pixels = bytes(8, 0)
  dib = CreateDIBSection(target, info, 0, pixels, 0, 0)
  if dib == 0 then return error(1785, "PNG render bitmap unavailable") end if
  defer DeleteObject(dib)
  oldBitmap = SelectObject(target, dib)
  _paintClient(target, size[0], size[1])
  // Compose in client coordinates so the window frame cannot offset the controls.
  child = GetWindow(gApp.hwnd, GW_CHILD)
  if child != 0 then child = GetWindow(child, GW_HWNDLAST) end if
  bounds = bytes(16, 0)
  while child != 0
    if IsWindowVisible(child) and GetWindowRect(child, bounds) then
      left = _signedCoordinate(rawbytes.readU32LE(bounds, 0), 0x80000000)
      top = _signedCoordinate(rawbytes.readU32LE(bounds, 4), 0x80000000)
      width = _signedCoordinate(rawbytes.readU32LE(bounds, 8), 0x80000000) - left
      height = _signedCoordinate(rawbytes.readU32LE(bounds, 12), 0x80000000) - top
      if ScreenToClient(gApp.hwnd, bounds) then
        x = _signedCoordinate(rawbytes.readU32LE(bounds, 0), 0x80000000)
        y = _signedCoordinate(rawbytes.readU32LE(bounds, 4), 0x80000000)
        state = SaveDC(target)
        if state != 0 then
          SetViewportOrgEx(target, x, y, 0)
          IntersectClipRect(target, 0, 0, width, height)
          SendMessageW(child, WM_PRINT, target, PRF_NONCLIENT | PRF_CLIENT | PRF_CHILDREN)
          RestoreDC(target, state)
        end if
      end if
    end if
    child = GetWindow(child, GW_HWNDPREV)
  end while
  SelectObject(target, oldBitmap)
  imageSlot = bytes(8, 0)
  result = GdipCreateBitmapFromScan0(size[0], size[1], size[0] * 4, 0x22009, _readPointer(pixels, 0), imageSlot)
  if result != 0 then return error(1785, "PNG bitmap conversion failed: " + str(result)) end if
  image = _readPointer(imageSlot, 0)
  defer GdipDisposeImage(image)
  result = GdipSaveImageToFile(image, path, fromHex("06f47c55041ad3119a730000f81ef32e"), 0)
  if result != 0 then return error(1785, "PNG save failed: " + path) end if
  return true
end function

function _renderViews(directory)
  global gApp, gLayout, gCatalog, gProfileUi, gWorkspace, gNav
  project = projects.Project(uuid.v4(), "Beispielprojekt", directory)
  gWorkspace.projects = [project]
  gWorkspace.chats = []
  gWorkspace.activeProjectId = project.id
  gWorkspace.activeChatId = ""
  _refreshSidebar()
  for each mode in [["standard", 1280, 780, "dark"], ["kompakt", 920, 640, "light"]]
    MoveWindow(gApp.hwnd, 80, 80, mode[1], mode[2], false)
    _setTheme(mode[3], false)
    SetWindowTextW(gNav.themeButton, _themeLabel())
    prefix = paths.join(directory, mode[0] + "-")
    if gLayout.drawerOpen then _toggleDrawer() end if
    _appendMarkdown("Du\r\nKannst du die nächsten Schritte für den Modelltest zusammenfassen?\r\n\r\nMiniLLM\r\n1. Ein Modellprofil auswählen und den verfügbaren Speicher prüfen.\r\n2. Einen kurzen Chat starten und die Antwortzeit erfassen.\r\n3. Das Ergebnis in den Projektnotizen festhalten.\r\n")
    ShowWindow(gApp.transcriptEdit, 5)
    _saveView(prefix + "01-chat.png")
    originalModel = gProfileUi.chosenId
    for each example in [["sd35", "Stable Diffusion 3.5", "11-bildgenerator", "Ein Bergsee im Abendlicht, Aquarell."],
        ["drama3", "Fish Audio Drama 3", "12-sprachgenerator", "Willkommen zu unserem MiniLLM-Projekt."]]
      if generation.find(example[0]) is void then continue end if
      gApp.transcript = ""
      SetWindowTextW(gApp.transcriptEdit, "")
      ShowWindow(gApp.transcriptEdit, 0)
      SetWindowTextW(gApp.inputEdit, example[3])
      gProfileUi.chosenId = "generator:" + example[0]
      index = SendMessageTextW(gProfileUi.chatCombo, CB_ADDSTRING, 0, example[1])
      SendMessageW(gProfileUi.chatCombo, CB_SETCURSEL, index, 0)
      _syncComposer()
      _saveView(prefix + example[2] + ".png")
      SendMessageW(gProfileUi.chatCombo, CB_DELETESTRING, index, 0)
    end for
    gProfileUi.chosenId = originalModel
    SetWindowTextW(gApp.inputEdit, "")
    _syncChatModel()
    _toggleDrawer()
    for each page in [[5, "02-allgemein"], [1, "03-profil"], [2, "04-erweitert"], [3, "05-katalog"],
        [8, "06-lokale-modelle"], [6, "07-berechtigungen"], [7, "08-module"], [4, "09-projektnotizen"], [9, "10-ressourcen"], [DRAWER_SETUP, "13-modelleinrichtung"]]
      _selectDrawerPage(page[0])
      if page[0] == 4 then SetWindowTextW(gNav.memoryEdit, "Projektziel\r\nDie Notizen fassen Entscheidungen für spätere Chats zusammen.\r\n\r\nOffen\r\n- Modellprofil für den nächsten Test auswählen.") end if
      if page[0] == 9 and (IsWindowVisible(gProfileUi.listBox) or IsWindowVisible(gApp.modelLoad)) then return error(1785, "Profile controls visible in Resources") end if
      if page[0] == 3 then
        SendMessageW(gCatalog.results, 0x0184, 0, 0)
        _showCatalogResults([
          hub.CatalogModel("Qwen/Qwen3-14B-GGUF", "main", "text-generation", 12650, "apache-2.0", hub.HUGGING_FACE),
          hub.CatalogModel("LiquidAI/LFM2-350M-GGUF", "main", "text-generation", 3104, "lfm1.0", hub.HUGGING_FACE),
          hub.CatalogModel("ggml-org/gpt-oss-20b-GGUF", "main", "text-generation", 8050, "apache-2.0", hub.HUGGING_FACE)])
        SendMessageW(gCatalog.results, LB_SETCURSEL, 0, 0)
        gCatalog.selected = gCatalog.models[0]
        SetWindowTextW(gCatalog.details, "Qwen/Qwen3-14B-GGUF\r\nText · Apache 2.0")
        _showCatalogFiles([hub.CatalogFile("Qwen3-14B-Q6_K.gguf", 12198932480, false, "main")])
      end if
      _saveView(prefix + page[1] + ".png")
      if page[0] == 3 then
        _selectCatalogSource(hub.MODEL_SCOPE)
        _showCatalogResults([hub.CatalogModel("Qwen/Qwen3-14B-GGUF", "master", "text-generation", 0, "apache-2.0", hub.MODEL_SCOPE)])
        _saveView(prefix + page[1] + "-modelscope.png")
        _selectCatalogSource(hub.HUGGING_FACE)
      end if
      if page[0] == 1 or page[0] == 2 then
        if page[0] == 2 and mode[0] == "kompakt" then
          MoveWindow(gApp.hwnd, 80, 80, 880, 590, false)
          if gLayout.scrollMax <= 0 then return error(1785, "Compact profile has no scroll range") end if
          _scrollDrawer(gLayout.scrollMax)
          _saveView(prefix + page[1] + "-unten.png")
          MoveWindow(gApp.hwnd, 80, 80, mode[1], mode[2], false)
        end if
        SendMessageW(gProfileUi.kindCombo, CB_SETCURSEL, 1, 0)
        _showDrawerItems()
        _saveView(prefix + page[1] + "-remote.png")
        SendMessageW(gProfileUi.kindCombo, CB_SETCURSEL, 0, 0)
        _showDrawerItems()
      end if
    end for
  end for
  return true
end function

function _paintSettings(hdc, width, height)
  global gSkin, gPalette, gLayout
  sidebar = _sidebarWidth(width)
  FillRect(hdc, _rect(0, 0, sidebar, height), gSkin.sidebarBrush)
  FillRect(hdc, _rect(sidebar, 0, sidebar + 1, height), gSkin.borderBrush)
  FillRect(hdc, _rect(sidebar, 79, width, 80), gSkin.borderBrush)
  FillRect(hdc, _rect(sidebar, height - 51, width, height - 50), gSkin.borderBrush)
  _drawText(hdc, "Einstellungen", 22, 24, 229, 59, gSkin.titleFont, gPalette.text, DT_SINGLELINE)
  titles = ["Modellprofile", "Modellprofile", "Modellkatalog", "Projektgedächtnis", "Allgemein", "Werkzeuge und Rechte", "Werkzeuge und Rechte", "Lokale Modelle und Direktdownload", "Ressourcen", "Bild- und Sprachmodelle"]
  hints = ["Quelle, Antwortlänge und System-Prompt pro Profil festlegen.", "Ausführung, Kontext und Sampling für das ausgewählte Profil.", "GGUF-Modelle finden, prüfen und herunterladen.", "Gemeinsame Notizen für alle Chats des Projekts.", "Design und Antwortanzeige für die Chat-Anwendung.", "Zugriff auf Dateien und Gesprächskontext festlegen.", "Installierte Module verwalten und ihre Werkzeuge freigeben.", "Installierte Modelle nutzen oder Hugging-Face-Dateien direkt auswählen.", "Geladene Modelle und freier CPU- und GPU-Speicher.", "Fehlende Dateien prüfen, herunterladen und für Chats freischalten."]
  index = gLayout.drawerPage - 1
  _drawText(hdc, titles[index], gLayout.drawerX, 18, width - 24, 54, gSkin.titleFont, gPalette.text, DT_SINGLELINE | DT_END_ELLIPSIS)
  _drawText(hdc, hints[index], gLayout.drawerX, 55, width - 24, 78, gSkin.smallFont, gPalette.muted, DT_SINGLELINE | DT_END_ELLIPSIS)
end function

function _drawButton(pointer)
  global gSkin, gLayout, gPalette, gCatalog
  item = bytes(64, 0)
  MoveNativeBytes(nativeBytesPtr(item), pointer, 64)
  id = rawbytes.readU32LE(item, 4)
  state = rawbytes.readU32LE(item, 16)
  hwnd = _readPointer(item, 24)
  hdc = _readPointer(item, 32)
  left = rawbytes.readU32LE(item, 40)
  top = rawbytes.readU32LE(item, 44)
  right = rawbytes.readU32LE(item, 48)
  bottom = rawbytes.readU32LE(item, 52)
  primaryNav = id == ID_GENERAL_TAB or id == ID_MODEL_TAB or id == ID_HUB_TAB or id == ID_RIGHTS_TAB or id == ID_RESOURCES_TAB
  backgroundBrush = gSkin.canvasBrush
  if primaryNav or id == ID_NEW_PROJECT or id == ID_PROJECT_MEMORY or id == ID_CLEAR or id == ID_OPEN or id == ID_SAVE then backgroundBrush = gSkin.sidebarBrush end if
  if id == ID_IMAGE or id == ID_AUDIO or id == ID_FILE or id == ID_SEND or id == ID_STOP or id == ID_READ_LAST or id == ID_DICTATE or id == ID_VOICE_CHAT or id == ID_OPEN_RESULT or id == ID_OUTPUT_FOLDER then backgroundBrush = gSkin.inputBrush end if
  FillRect(hdc, _rect(left, top, right, bottom), backgroundBrush)
  brush = gSkin.buttonBrush
  textColor = gPalette.text
  if id == ID_CLEAR or id == ID_SEND or id == ID_LOAD_MODEL or id == ID_HUB_DOWNLOAD or id == ID_SAVE_MEMORY or id == ID_RIGHTS_SAVE or id == ID_MODULE_INSTALL then brush = gSkin.accentBrush textColor = gPalette.sidebar end if
  if id == ID_IMAGE or id == ID_AUDIO or id == ID_FILE then brush = gSkin.inputBrush textColor = gPalette.muted end if
  page = gLayout.drawerPage
  selected = (id == ID_GENERAL_TAB and page == 5) or (id == ID_MODEL_TAB and (page == 1 or page == 2)) or (id == ID_HUB_TAB and (page == 3 or page == 8 or page == DRAWER_SETUP)) or (id == ID_RIGHTS_TAB and (page == 6 or page == 7)) or (id == ID_RESOURCES_TAB and page == 9)
  selected = selected or (id == ID_PROFILE_BASIC and page == 1) or (id == ID_TUNING_TAB and page == 2) or (id == ID_TOOL_RULES_TAB and page == 6) or (id == ID_MODULES_TAB and page == 7)
  selected = selected or (id == ID_CATALOG_TAB and page == 3 and gCatalog.source == hub.HUGGING_FACE) or (id == ID_MODELSCOPE_TAB and page == 3 and gCatalog.source == hub.MODEL_SCOPE) or (id == ID_LOCAL_MODELS_TAB and page == 8)
  selected = selected or (id == ID_SETUP_TAB and page == DRAWER_SETUP)
  if selected then brush = gSkin.accentBrush textColor = gPalette.sidebar end if
  if (state & 4) != 0 then brush = gSkin.panelBrush textColor = gPalette.muted end if
  if (state & 1) != 0 then brush = gSkin.borderBrush textColor = gPalette.text end if
  SelectObject(hdc, brush)
  SelectObject(hdc, GetStockObject(8))
  RoundRect(hdc, left, top, right, bottom, 16, 16)
  label = _readText(hwnd)
  if label == "" and id == ID_AUDIO then label = "+ Audio" end if
  font = gSkin.strongFont
  if primaryNav then
    _drawText(hdc, label, left + 12, top, right - 6, bottom, font, textColor, DT_VCENTER | DT_SINGLELINE | DT_END_ELLIPSIS)
  else
    if id == ID_OPEN or id == ID_SAVE or id == ID_ADD_WRITE_FOLDER then font = gSkin.smallFont end if
    _drawText(hdc, label, left + 4, top, right - 4, bottom, font, textColor, DT_CENTER | DT_VCENTER | DT_SINGLELINE | DT_END_ELLIPSIS)
  end if
  if (state & 16) != 0 and (state & 512) == 0 then DrawFocusRect(hdc, _rect(left + 4, top + 4, right - 4, bottom - 4)) end if
end function

function _drawCombo(pointer)
  global gSkin, gPalette
  item = bytes(64, 0)
  MoveNativeBytes(nativeBytesPtr(item), pointer, 64)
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
  if typeof(label) == "string" then
    font = gSkin.normalFont
    if right - left < 160 then font = gSkin.smallFont end if
    _drawText(hdc, label, left + 6, top, right - 4, bottom, font, color, DT_VCENTER | DT_SINGLELINE | DT_END_ELLIPSIS)
  end if
end function

function _drawList(pointer)
  global gSkin, gPalette, gNav, gCatalog
  item = bytes(64, 0)
  MoveNativeBytes(nativeBytesPtr(item), pointer, 64)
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
  heading = hwnd == gNav.chatList and index < len(gNav.chatIds) and gNav.chatIds[index] == ""
  font = gSkin.normalFont
  if heading then
    color = gPalette.muted
    font = gSkin.smallFont
  else if (state & 1) != 0 then brush = gSkin.buttonBrush end if
  FillRect(hdc, _rect(left, top, right, bottom), brush)
  if index == 0xFFFFFFFF then return end if
  if hwnd == gCatalog.results and index < len(gCatalog.models) then
    model = gCatalog.models[index]
    slash = strings.indexOf(model.repo, "/", 0)
    title = strings.substr(model.repo, slash + 1, len(model.repo) - slash - 1)
    subtitle = strings.substr(model.repo, 0, slash) + "  ·  " + _catalogTask(model.task) + "  ·  " + str(model.downloads) + " Downloads"
    _drawText(hdc, title, left + 10, top + 3, right - 6, top + 24, gSkin.strongFont, color, DT_VCENTER | DT_SINGLELINE | DT_END_ELLIPSIS)
    _drawText(hdc, subtitle, left + 10, top + 25, right - 6, bottom - 3, gSkin.smallFont, gPalette.muted, DT_VCENTER | DT_SINGLELINE | DT_END_ELLIPSIS)
    return
  end if
  length = SendMessageW(hwnd, LB_GETTEXTLEN, index, 0)
  if length < 0 or length > 1024 then return end if
  buffer = bytes((length + 1) * 2, 0)
  SendMessageBufferW(hwnd, LB_GETTEXT, index, buffer)
  label = decode16Z(buffer)
  if typeof(label) == "string" then _drawText(hdc, label, left + 10, top, right - 4, bottom, font, color, DT_VCENTER | DT_SINGLELINE | DT_END_ELLIPSIS) end if
end function

function _measureCombo(pointer)
  item = bytes(32, 0)
  MoveNativeBytes(nativeBytesPtr(item), pointer, 32)
  rawbytes.writeU32LE(item, 16, 29)
  MoveNativeBytes(pointer, nativeBytesPtr(item), 32)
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
      if child == gLayout.drawerItems[i].hwnd then
        brush = gSkin.canvasBrush
        background = gPalette.canvas
        textColor = gPalette.text
        break
      end if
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

function _settingsStatus(value)
  global gProfileUi
  if gProfileUi.pageStatus != 0 then SetWindowTextW(gProfileUi.pageStatus, value) end if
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

function _transcriptEnd(hwnd)
  options = bytes(8)
  rawbytes.writeU32LE(options, 0, GTL_NUMCHARS)
  rawbytes.writeU32LE(options, 4, 1200)
  return SendMessageW(hwnd, EM_GETTEXTLENGTHEX, nativeBytesPtr(options), 0)
end function

function _firstVisibleLine(hwnd)
  return SendMessageW(hwnd, EM_GETFIRSTVISIBLELINE, 0, 0)
end function

function _scrollAtBottom(hwnd)
  info = bytes(28, 0)
  rawbytes.writeU32LE(info, 0, 28)
  rawbytes.writeU32LE(info, 4, 0x07)
  if not GetScrollInfo(hwnd, SB_VERT, info) then return true end if
  maximum = rawbytes.readU32LE(info, 12)
  page = rawbytes.readU32LE(info, 16)
  position = rawbytes.readU32LE(info, 20)
  return position + page >= maximum
end function

// Keep the first visible character as the anchor when word wrapping changes.
function _scrollAnchor(hwnd)
  if _scrollAtBottom(hwnd) then return -1 end if
  return SendMessageW(hwnd, EM_LINEINDEX, _firstVisibleLine(hwnd), 0)
end function

function _restoreScroll(hwnd, anchor)
  if anchor < 0 then SendMessageW(hwnd, WM_VSCROLL, SB_BOTTOM, 0) return end if
  line = SendMessageW(hwnd, EM_EXLINEFROMCHAR, 0, anchor)
  offset = line - _firstVisibleLine(hwnd)
  if offset != 0 then SendMessageW(hwnd, EM_LINESCROLL, 0, offset) end if
end function

struct TranscriptView
  anchor
  selection
end struct

function _captureTranscriptView(hwnd)
  selection = bytes(8)
  SendMessageBufferW(hwnd, EM_EXGETSEL, 0, selection)
  return TranscriptView(_scrollAnchor(hwnd), selection)
end function

function _restoreTranscriptView(hwnd, view)
  SendMessageBufferW(hwnd, EM_EXSETSEL, 0, view.selection)
  _restoreScroll(hwnd, view.anchor)
end function

function _transcriptView()
  global gApp
  if IsWindowVisible(gApp.transcriptEdit) then return _captureTranscriptView(gApp.transcriptEdit) end if
end function

function _wideText(value)
  required = _wideSize(65001, 8, value, -1, 0, 0)
  if required <= 0 then return end if
  wide = bytes(required * 2, 0)
  if _wideBytes(65001, 8, value, -1, wide, required) <= 0 then return end if
  return wide
end function

function _replaceTranscriptSelection(hwnd, value)
  // The compiler's wstr conversion buffer is too small for long chat messages.
  if len(value) < 4000 then SendMessageTextW(hwnd, EM_REPLACESEL, 0, value) return end if
  wide = _wideText(value)
  if wide is not void then SendMessageBufferW(hwnd, EM_REPLACESEL, 0, wide) end if
end function

function _appendTranscriptText(hwnd, value)
  view = _captureTranscriptView(hwnd)
  _selectTextEnd(hwnd)
  _replaceTranscriptSelection(hwnd, value)
  _restoreTranscriptView(hwnd, view)
end function

function _replaceTranscriptText(hwnd, start, value)
  view = _captureTranscriptView(hwnd)
  SendMessageW(hwnd, EM_SETSEL, start, GetWindowTextLengthW(hwnd))
  _replaceTranscriptSelection(hwnd, value)
  _restoreTranscriptView(hwnd, view)
end function

function _replaceTranscriptCharacter(hwnd, index, value)
  view = _captureTranscriptView(hwnd)
  SendMessageW(hwnd, EM_SETSEL, index, index + 1)
  SendMessageTextW(hwnd, EM_REPLACESEL, 0, value)
  _restoreTranscriptView(hwnd, view)
end function

function _scrollTranscript()
  global gApp
  if gApp.transcriptEdit == 0 then return end if
  SendMessageW(gApp.transcriptEdit, WM_VSCROLL, SB_BOTTOM, 0)
end function

function _error(value)
  global gApp, gLayout
  if gLayout.drawerOpen then _settingsStatus(value) else _status(value) end if
  MessageBoxW(gApp.hwnd, value, "MiniLLMGui", 0x10)
end function

function _append(value)
  global gApp
  wasEmpty = gApp.transcript == ""
  gApp.transcript = gApp.transcript + value
  if len(gApp.transcript) > 60000 then gApp.transcript = strings.substr(gApp.transcript, len(gApp.transcript) - 50000, 50000) end if
  if wasEmpty then ShowWindow(gApp.transcriptEdit, 5) end if
  _appendTranscriptText(gApp.transcriptEdit, value)
  if wasEmpty then InvalidateRect(gApp.hwnd, 0, false) end if
end function

function _insertRtf(rtf, target = void, replaceFrom = -1)
  global gApp
  if target is void then target = gApp.transcriptEdit end if
  view = void
  if target == gApp.transcriptEdit then view = _transcriptView() end if
  data = bytes(rtf)
  terminated = bytes(len(data) + 1, 0)
  MoveNativeBytes(nativeBytesPtr(terminated), nativeBytesPtr(data), len(data))
  options = bytes(8, 0)
  rawbytes.writeU32LE(options, 0, 2)
  rawbytes.writeU32LE(options, 4, 65001)
  if replaceFrom < 0 then _selectTextEnd(target)
  else SendMessageW(target, EM_SETSEL, replaceFrom, GetWindowTextLengthW(target)) end if
  before = GetWindowTextLengthW(target)
  SendMessageW(target, EM_SETREADONLY, 0, 0)
  inserted = SendMessageBufferW(target, EM_SETTEXTEX, nativeBytesPtr(options), terminated)
  SendMessageW(target, EM_SETREADONLY, 1, 0)
  after = GetWindowTextLengthW(target)
  _formatTranscript(target)
  if view is not void then _restoreTranscriptView(target, view) end if
  return inserted > 0 and (replaceFrom >= 0 or after > before)
end function

function _appendMarkdown(value)
  global gApp
  if gApp.markdownStart < 0 then
    gApp.markdownStart = _transcriptEnd(gApp.transcriptEdit)
  end if
  gApp.markdownText = gApp.markdownText + value
  _append(value)
end function

function _finishMarkdown()
  global gApp
  if gApp.markdownStart < 0 then return end if
  start = gApp.markdownStart
  text = gApp.markdownText
  gApp.markdownStart = -1
  gApp.markdownText = ""
  rect = bytes(16)
  GetClientRect(gApp.transcriptEdit, rect)
  width = math.max(120, rawbytes.readU32LE(rect, 8) - 48)
  formatted = markdown.render(text, width * 15)
  if formatted is void then return end if
  if not _insertRtf(formatted, gApp.transcriptEdit, start) then
    _replaceTranscriptText(gApp.transcriptEdit, start, text)
  end if
end function

function _chatTextPosition(needle)
  global gApp
  query = bytes(32)
  rawbytes.writeU32LE(query, 4, 0xFFFFFFFF)
  wide = _wideText(needle)
  if wide is void then return end if
  _putPointer(query, 8, nativeBytesPtr(wide))
  index = SendMessageBufferW(gApp.transcriptEdit, EM_FINDTEXTEXW, 1, query)
  if index == -1 then return end if
  point = bytes(8)
  SendMessageW(gApp.transcriptEdit, EM_POSFROMCHAR, nativeBytesPtr(point), index)
  return [rawbytes.readU32LE(point, 0), rawbytes.readU32LE(point, 4)]
end function

function _smokeMarkdown()
  global gApp
  _append("DU\r\nÜbersicht bitte.\r\n\r\nMINILLM\r\n")
  _handleEvent(chat.AgentEvent("text", "**Übersicht** 🌍\n\n| Planet | Typ | Beschreibung |\n| --- | :---: | --- |\n", void, void, void))
  start = gApp.markdownStart
  _handleEvent(chat.AgentEvent("text", "| **Merkur** | Gestein | Heiß und kalt |\n| Venus | Gestein | a\\|b |\n\n", void, void, void))
  _handleEvent(chat.AgentEvent("text", "### Beispiel\n```text\n{\\rtf1}\n```\n- Grüße", void, void, void))
  _finishMarkdown()
  _append("\r\n\r\nDU\r\nNächste Nachricht.")
  UpdateWindow(gApp.transcriptEdit)
  content = _readText(gApp.transcriptEdit)
  first = _chatTextPosition("Planet")
  second = _chatTextPosition("Typ")
  SendMessageW(gApp.transcriptEdit, EM_SETSEL, start, start + 1)
  format = bytes(92)
  rawbytes.writeU32LE(format, 0, 92)
  SendMessageBufferW(gApp.transcriptEdit, EM_GETCHARFORMAT, 1, format)
  bold = (rawbytes.readU32LE(format, 8) & 1) != 0
  table = first is not void and second is not void and first[1] == second[1] and second[0] > first[0]
  clean = not strings.contains(content, "**") and not strings.contains(content, ":---:") and strings.contains(content, "Übersicht 🌍") and strings.contains(content, "Heiß und kalt") and strings.contains(content, "{\\rtf1}") and strings.contains(content, "a|b") and strings.contains(content, "Nächste Nachricht.")
  if bold and table and clean then return "markdown ok" end if
  return "markdown failed, bold=" + str(bold) + ", table=" + str(table) + "\n" + content
end function

function _smokeScroll()
  global gApp, gPendingLabel, gPendingPreview
  hwnd = gApp.transcriptEdit
  _append("DU\r\nHello from the user.\r\n\r\nMINILLM\r\n")
  _handleEvent(chat.AgentEvent("text", "Hello from MiniLLM.", void, void, void))
  _finishMarkdown()
  _append("\r\n\r\n")
  content = _readText(hwnd)
  if not IsWindowVisible(hwnd) or _firstVisibleLine(hwnd) != 0 or not strings.contains(content, "Hello from the user.") or not strings.contains(content, "Hello from MiniLLM.") then return "short chat is not visible" end if
  if IsWindowVisible(gPendingLabel) or IsWindowVisible(gPendingPreview) then return "empty attachment preview is visible" end if

  lines = sb.StringBuilder.withCapacity(30000)
  for i = 1 to 3000
    lines.appendString("Line " + str(i) + "\r\n")
  end for
  wasAtBottom = _scrollAtBottom(hwnd)
  _append(lines.toString())
  firstLine = _firstVisibleLine(hwnd)
  atBottom = _scrollAtBottom(hwnd)
  if not atBottom or firstLine < 2800 then
    return "long chat did not scroll to the last reply · before append " + str(wasAtBottom) + " · at bottom " + str(atBottom) + " · first line " + str(firstLine) + " · length " + str(_transcriptEnd(hwnd))
  end if

  SendMessageW(hwnd, EM_SETSEL, 0, 2)
  SendMessageW(hwnd, WM_VSCROLL, SB_BOTTOM, 0)
  SendMessageW(hwnd, WM_VSCROLL, SB_PAGEUP, 0)
  before = _captureTranscriptView(hwnd)
  if before.anchor < 0 or _firstVisibleLine(hwnd) < 2800 then return "could not scroll up from the newest reply" end if
  _handleEvent(chat.AgentEvent("text", "**First streamed piece.**\r\n", void, void, void))
  _handleEvent(chat.AgentEvent("text", "Second streamed piece.\r\n", void, void, void))
  if _scrollAnchor(hwnd) != before.anchor then return "streaming moved the reading position" end if
  _finishMarkdown()
  _replaceTranscriptCharacter(hwnd, _transcriptEnd(hwnd) - 2, "!")
  gApp.filePath = "scroll-test.txt"
  _updatePendingLabel()
  gApp.filePath = ""
  _updatePendingLabel()
  after = _captureTranscriptView(hwnd)
  if after.anchor != before.anchor then return "formatting or layout moved the reading position" end if
  if rawbytes.readU32LE(after.selection, 0) != rawbytes.readU32LE(before.selection, 0) or rawbytes.readU32LE(after.selection, 4) != rawbytes.readU32LE(before.selection, 4) then return "generation cleared the user's selection" end if

  SendMessageW(hwnd, WM_VSCROLL, SB_BOTTOM, 0)
  _handleEvent(chat.AgentEvent("text", lines.toString(), void, void, void))
  if not _scrollAtBottom(hwnd) or _firstVisibleLine(hwnd) < 5800 then return "scrolling to the end did not resume following" end if
  return "scroll ok"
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

function _durationLabel(milliseconds)
  if milliseconds < 0 then return "– s" end if
  if milliseconds < 1000 then return str(milliseconds) + " ms" end if
  tenths = (milliseconds + 50) div 100
  return str(tenths div 10) + "," + str(tenths % 10) + " s"
end function

function _remainingLabel(milliseconds)
  seconds = math.max(1, (milliseconds + 999) div 1000)
  hours = seconds div 3600
  minutes = (seconds % 3600) div 60
  seconds = seconds % 60
  label = ""
  if hours > 0 then label = str(hours) + " h" end if
  if minutes > 0 then
    if label != "" then label = label + " " end if
    label = label + str(minutes) + " min"
  end if
  if seconds > 0 or label == "" then
    if label != "" then label = label + " " end if
    label = label + str(seconds) + " sek"
  end if
  return label
end function

function _memoryLabel(value)
  if value <= 0 then return "0 MiB" end if
  unit = 1048576
  suffix = " MiB"
  if value >= 1073741824 then unit = 1073741824 suffix = " GiB" end if
  tenths = (value * 10 + unit div 2) div unit
  return str(tenths div 10) + "," + str(tenths % 10) + suffix
end function

function _resourceModel(name, model, projectorPath)
  handle = model.handle
  gpu = math.max(0, handle.gpuBytes - handle.projectorGpuBytes)
  result = name + "\r\n  GPU: " + _memoryLabel(gpu) + " · CPU: ca. " + _memoryLabel(handle.cpuBytes) + "\r\n"
  if projectorPath != "" and handle.projectorGpuBytes > 0 then
    result = result + "  Projektor " + paths.fileName(projectorPath) + "\r\n    GPU: " + _memoryLabel(handle.projectorGpuBytes) + " · CPU: ca. " + _memoryLabel(handle.projectorCpuBytes) + "\r\n"
  end if
  return result + "\r\n"
end function

function _refreshResources()
  global gResources, gLayout, gApp, gSpeechInput, gInference, gWorkspace, gLoad
  if gResources is void or gResources.summary == 0 or not gLayout.drawerOpen or gLayout.drawerPage != 9 then return end if
  snapshot = try(resources.snapshot())
  if typeof(snapshot) == "error" then SetWindowTextW(gResources.summary, snapshot.message) return end if
  summary = "CPU-RAM: " + _memoryLabel(snapshot.freeRam) + " frei / " + _memoryLabel(snapshot.totalRam) + " gesamt\r\n"
  summary = summary + "MiniLLM-Prozess: " + _memoryLabel(snapshot.processRam) + " RAM belegt\r\n"
  if snapshot.totalGpu > 0 then summary = summary + "GPU-VRAM (NVIDIA): " + _memoryLabel(snapshot.freeGpu) + " frei / " + _memoryLabel(snapshot.totalGpu) + " gesamt"
  else summary = summary + "GPU-VRAM: Treiberwert nicht verfügbar" end if
  SetWindowTextW(gResources.summary, summary)
  detail = "AKTUELL GELADENE MODELLE\r\n\r\n"
  found = false
  if gLoad.active then
    detail = detail + gLoad.name + " · wird geladen (" + str(gLoad.percent) + " %)\r\n\r\n"
    found = true
  end if
  if gApp.conversation is not void and not (gLoad.active and gLoad.worker is void) and gApp.conversation.profile != "remote" then
    detail = detail + _resourceModel(paths.fileName(gApp.conversation.settings.modelPath), gApp.conversation.model, gApp.conversation.settings.projectorPath)
    found = true
  end if
  if gSpeechInput.recognizer is not void then
    recognizer = gSpeechInput.recognizer
    detail = detail + _resourceModel(paths.fileName(recognizer.modelPath), recognizer.model, recognizer.projectorPath)
    found = true
  end if
  if gSpeechInput.nemotronModel is not void then
    path = paths.join(_nemotronDirectory(), "encoder.int8.onnx")
    size = try(fs.fileSize(path))
    detail = detail + "Nemotron · OpenCL\r\n"
    if gSpeechInput.nemotronGpuBytes > 0 then detail = detail + "  GPU-Puffer: " + _memoryLabel(gSpeechInput.nemotronGpuBytes) + "\r\n" end if
    if typeof(size) == "int" then detail = detail + "  Encoder-Datei: " + _memoryLabel(size) + "\r\n" end if
    detail = detail + "\r\n"
    found = true
  end if
  if gInference.running is not void and gInference.running.generator is not void then
    detail = detail + gInference.running.generator.model.name + " · Generierung läuft\r\n"
    detail = detail + "  GPU-/CPU-Aufteilung während der Arbeit nicht separat messbar\r\n\r\n"
    found = true
  end if
  if gInference.running is void and gInference.images.graph is not void then
    detail = detail + gInference.images.key + " · im GPU-Zwischenspeicher\r\n"
    detail = detail + "  GPU-/CPU-Aufteilung nicht separat messbar\r\n\r\n"
    found = true
  end if
  if not found then detail = detail + "Kein lokales Modell geladen.\r\n\r\n" end if
  detail = detail + "Modellanteile sind Schätzungen aus geladenen Tensoren und GPU-Puffern. Der freie Speicher oben stammt vom Systemtreiber und berücksichtigt auch andere Programme."
  SetWindowTextW(gResources.details, detail)
  gResources.lastRefresh = clock.ticks()
end function

function _updateSpeedLabel(now = -1)
  global gSpeedLabel, gWorkspace, gInference
  if gSpeedLabel == 0 then return end if
  rate = 0.0
  elapsed = -1
  record = gWorkspace.findChat(gWorkspace.activeChatId)
  if record is not void then
    rate = record.lastTokensPerSecond
    elapsed = record.lastGenerationMs
  end if
  turn = gInference.running
  if turn is not void and turn.chatId == gWorkspace.activeChatId and turn.readParts is void then
    if turn.generationMs < 0 then
      if now < 0 then now = clock.ticks() end if
      rate = 0.0
      elapsed = now - turn.startedAt
    else if turn.generator is not void then
      rate = 0.0
      elapsed = turn.generationMs
    end if
  end if
  label = chat.formatTokenRate(rate) + " Tok/s · " + _durationLabel(elapsed)
  if record is not void and record.lastVoiceReplyMs >= 0 then
    label = label + " · Bis Sprachausgabe " + _durationLabel(record.lastVoiceReplyMs)
  end if
  if _readText(gSpeedLabel) != label then SetWindowTextW(gSpeedLabel, label) end if
end function

function _updateGenerationUi(now)
  global gApp, gLayout, gWorkspace, gInference
  if gLayout.drawerOpen then return end if
  _updateSpeedLabel(now)
  if gApp.spinnerOffset < 0 then return end if
  turn = gInference.running
  frame = -1
  if turn is not void and turn.chatId == gWorkspace.activeChatId and turn.readParts is void and turn.generationMs < 0 then frame = (now div 110) % 4 end if
  if frame == gApp.spinnerFrame then return end if
  glyph = " "
  if frame >= 0 then
    frames = ["◐", "◓", "◑", "◒"]
    glyph = frames[frame]
  end if
  _replaceTranscriptCharacter(gApp.transcriptEdit, gApp.spinnerOffset, glyph)
  gApp.spinnerFrame = frame
end function

function _refreshSidebar()
  global gWorkspace, gNav, gAccess, gInference, gProfileUi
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
  query = strings.toLowerAscii(strings.trim(_readText(gProfileUi.filterEdit)))
  groups = [[gWorkspace.activeProjectId, ""]]
  if gWorkspace.activeProjectId == "" then
    groups = []
    for each project in gWorkspace.projects
      groups = groups + [[project.id, project.name]]
    end for
    groups = groups + [["", "Ohne Projekt"]]
  end if
  for each group in groups
    showedGroup = false
    for each record in gWorkspace.chats
      if record.projectId != group[0] then continue end if
      if query != "" and not strings.contains(strings.toLowerAscii(record.title), query) then continue end if
      if not showedGroup and group[1] != "" then
        gNav.chatIds = gNav.chatIds + [""]
        SendMessageTextW(gNav.chatList, LB_ADDSTRING, 0, group[1])
        showedGroup = true
      end if
      label = "   " + record.title
      if gInference.running is not void and gInference.running.chatId == record.id then label = "●  " + record.title
      else if _chatTurn(record.id) is not void then label = "◷  " + record.title end if
      if record.id == gWorkspace.activeChatId then chatSelected = len(gNav.chatIds) end if
      gNav.chatIds = gNav.chatIds + [record.id]
      SendMessageTextW(gNav.chatList, LB_ADDSTRING, 0, label)
    end for
  end for
  SendMessageW(gNav.chatList, LB_SETCURSEL, chatSelected, 0)
  _syncChatModel()
  if gAccess.folderList != 0 then _syncRightsControls() end if
  if gAccess.moduleList != 0 then _refreshModuleList() end if
end function

function _autosaveChat()
  global gWorkspace, gApp, gInference
  if gWorkspace.activeChatId == "" or gApp.conversation is void or gApp.worker is not void or gInference.boundChatId != gWorkspace.activeChatId then return true end if
  location = try(gWorkspace.chatPath(gWorkspace.activeChatId))
  if typeof(location) == "error" then return location end if
  return gApp.conversation.save(location)
end function

function _chatTurn(id)
  global gInference
  if id == "" or gInference is void then return end if
  if gInference.running is not void and gInference.running.chatId == id then return gInference.running end if
  for each turn in gInference.pending.toArray()
    if turn.chatId == id then return turn end if
  end for
end function

function _draftKey()
  global gWorkspace
  if gWorkspace.activeChatId != "" then return gWorkspace.activeChatId end if
  return "draft:" + gWorkspace.activeProjectId
end function

function _rememberDraft()
  global gApp, gInference
  key = _draftKey()
  value = _readText(gApp.inputEdit)
  if value == "" and gApp.mediaPath == "" and gApp.filePath == "" then gInference.drafts.remove(key)
  else gInference.drafts.set(key, [value, gApp.mediaPath, gApp.filePath]) end if
end function

function _restoreDraft()
  global gApp, gInference
  draft = gInference.drafts.get(_draftKey())
  if draft is void then draft = ["", "", ""] end if
  SetWindowTextW(gApp.inputEdit, draft[0])
  gApp.mediaPath = draft[1]
  gApp.filePath = draft[2]
  _updatePendingLabel()
end function

function _newChat()
  global gWorkspace
  saved = try(_autosaveChat())
  if typeof(saved) == "error" then return saved end if
  _rememberDraft()
  previous = gWorkspace.activeChatId
  gWorkspace.activeChatId = ""
  persisted = try(gWorkspace.save())
  if typeof(persisted) == "error" then gWorkspace.activeChatId = previous return persisted end if
  _refreshProfiles()
  return _clearChatView()
end function

function _clearChatView()
  global gApp
  _closeNemotronModel()
  _restoreDraft()
  gApp.markdownStart = -1
  gApp.markdownText = ""
  gApp.spinnerOffset = -1
  gApp.spinnerFrame = -1
  gApp.drawerTranscriptView = void
  gApp.transcript = ""
  SetWindowTextW(gApp.transcriptEdit, "")
  ShowWindow(gApp.transcriptEdit, 0)
  _refreshSidebar()
  _updateSpeedLabel()
  _setBusy(false)
  _status("Neuer Chat")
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
  _restoreDraft()
  _refreshSidebar()
  return true
end function

function _selectChat()
  global gNav
  index = SendMessageW(gNav.chatList, LB_GETCURSEL, 0, 0)
  if index < 0 or index >= len(gNav.chatIds) then return true end if
  if gNav.chatIds[index] == "" then _refreshSidebar() return true end if
  return _selectChatById(gNav.chatIds[index])
end function

function _selectChatById(id)
  global gWorkspace
  if id == gWorkspace.activeChatId then return true end if
  if gWorkspace.findChat(id) is void then return error(1785, "Chat nicht gefunden.") end if
  _rememberDraft()
  former = gWorkspace.activeChatId
  gWorkspace.activeChatId = id
  persisted = try(gWorkspace.save())
  if typeof(persisted) == "error" then gWorkspace.activeChatId = former return persisted end if
  _closeNemotronModel()
  _restoreDraft()
  _showHistory()
  _setBusy(_chatTurn(id) is not void)
  _showTurnStatus(id)
  _refreshSidebar()
  _updateSpeedLabel()
  return true
end function

gChatTitle = ""

function _chatNameDialog(hwnd, message, wParam, lParam)
  global gApp, gSkin, gChatTitle
  if message == WM_INITDIALOG then
    bounds = bytes(16)
    GetClientRect(hwnd, bounds)
    width = rawbytes.readU32LE(bounds, 8)
    bottom = rawbytes.readU32LE(bounds, 12)
    field = CreateWindowExW(0, "EDIT", gChatTitle, WS_CHILD | WS_VISIBLE | WS_BORDER | WS_TABSTOP | 0x80, 16, 16, width - 32, 30, hwnd, ID_CHAT_NAME, gApp.instance, 0)
    save = CreateWindowExW(0, "BUTTON", "Speichern", WS_CHILD | WS_VISIBLE | WS_TABSTOP | 1, width - 205, bottom - 46, 90, 30, hwnd, 1, gApp.instance, 0)
    cancel = CreateWindowExW(0, "BUTTON", "Abbrechen", WS_CHILD | WS_VISIBLE | WS_TABSTOP, width - 106, bottom - 46, 90, 30, hwnd, 2, gApp.instance, 0)
    for each child in [field, save, cancel]
      SendMessageW(child, WM_SETFONT, gSkin.normalFont, 1)
    end for
    SendMessageW(field, EM_LIMITTEXT, 120, 0)
    SetFocus(field)
    SendMessageW(field, EM_SETSEL, 0, -1)
    return 0
  end if
  if message == WM_COMMAND then
    id = wParam & 0xFFFF
    if id == 1 then
      title = strings.trim(_readText(GetDlgItem(hwnd, ID_CHAT_NAME)))
      if title == "" then
        MessageBoxW(hwnd, "Bitte gib einen Chatnamen ein.", "Chat umbenennen", 0x30)
      else
        gChatTitle = title
        EndDialog(hwnd, 1)
      end if
      return 1
    end if
    if id == 2 then EndDialog(hwnd, 0) return 1 end if
  end if
  return 0
end function

function _askChatName(current)
  global gApp, gChatTitle
  caption = _wideAscii("Chat umbenennen")
  template = bytes(22 + len(caption))
  // Standard DLGTEMPLATE with controls created by the dialog procedure.
  rawbytes.writeU32LE(template, 0, 0x80C80880)
  rawbytes.writeU16LE(template, 14, 228)
  rawbytes.writeU16LE(template, 16, 74)
  copyBytes(template, 22, caption, 0, len(caption))
  gChatTitle = current
  result = DialogBoxIndirectParamW(gApp.instance, template, gApp.hwnd, nativeCallback(_chatNameDialog, "wndproc"), 0)
  title = gChatTitle
  gChatTitle = ""
  if result == -1 then return error(1785, "Dialog zum Umbenennen konnte nicht geöffnet werden.") end if
  if result == 1 then return title end if
end function

function _moveSidebarChat(id, projectId)
  global gApp, gWorkspace, gLayout
  moved = gWorkspace.moveChat(id, projectId)
  _refreshSidebar()
  InvalidateRect(gApp.hwnd, 0, false)
  if id == gWorkspace.activeChatId then
    if gLayout.drawerOpen and gLayout.drawerPage == 4 then
      if gWorkspace.activeProjectId == "" then _selectDrawerPage(1)
      else _selectDrawerPage(4) end if
    end if
  end if
  _status("Chat verschoben.")
  return moved
end function

function _deleteSidebarChat(id)
  global gWorkspace
  active = gWorkspace.activeChatId == id
  deleted = try(gWorkspace.deleteChat(id))
  cleared = true
  if active and gWorkspace.activeChatId == "" then cleared = try(_clearChatView())
  else _refreshSidebar() end if
  if typeof(deleted) == "error" then return deleted end if
  if typeof(cleared) == "error" then return cleared end if
  _status("Chat gelöscht.")
  return true
end function

function _exportSidebarChat(id, destination)
  global gApp, gWorkspace
  source = gWorkspace.chatPath(id)
  if not fs.isFile(source) then return error(1785, "Dieser Chat enthält noch keinen gespeicherten Verlauf.") end if
  if strings.toLowerAscii(source) != strings.toLowerAscii(destination) then copied = fs.copyFile(source, destination, true) end if
  _status("Chat gespeichert: " + destination)
  return true
end function

function _runChatMenu(id, action)
  global gApp, gWorkspace
  if action == 0 then return end if
  record = gWorkspace.findChat(id)
  if record is void then return end if
  if action == MENU_CHAT_OPEN then return _selectChatById(id) end if
  if action == MENU_CHAT_RENAME then
    title = _askChatName(record.title)
    if title is void then return end if
    saved = gWorkspace.renameChat(id, title)
    _refreshSidebar()
    _status("Chat umbenannt.")
    return saved
  end if
  if _chatTurn(id) is not void then return error(1785, "Bitte diesen Chat zuerst beenden oder abbrechen.") end if
  if action == MENU_CHAT_EXPORT then
    destination = _fileDialog(true, "Chat als JSON exportieren")
    if destination == "" then return end if
    return _exportSidebarChat(id, destination)
  end if
  if action == MENU_CHAT_DELETE then
    confirmed = MessageBoxW(gApp.hwnd, "„" + record.title + "“ endgültig aus dem Chatverlauf löschen?", "Chat löschen", 0x134)
    if confirmed == 6 then return _deleteSidebarChat(id) end if
    return
  end if
  index = action - MENU_CHAT_PROJECT
  if index == 0 then return _moveSidebarChat(id, "") end if
  if index > 0 and index <= len(gWorkspace.projects) then return _moveSidebarChat(id, gWorkspace.projects[index - 1].id) end if
end function

function _signedCoordinate(value, sign)
  if value >= sign then return value - sign * 2 end if
  return value
end function

function _chatContextTarget(position)
  global gNav
  list = gNav.chatList
  bounds = bytes(16)
  point = bytes(8)
  keyboard = (position & 0xFFFFFFFF) == 0xFFFFFFFF
  index = -1
  x = 0
  y = 0
  if keyboard then index = SendMessageW(list, LB_GETCURSEL, 0, 0)
  else
    x = _signedCoordinate(position & 65535, 32768)
    y = _signedCoordinate((position >> 16) & 65535, 32768)
    rawbytes.writeU32LE(point, 0, x & 0xFFFFFFFF)
    rawbytes.writeU32LE(point, 4, y & 0xFFFFFFFF)
    if not ScreenToClient(list, point) then return end if
    px = rawbytes.readU32LE(point, 0)
    py = rawbytes.readU32LE(point, 4)
    if px > 32767 or py > 32767 then return end if
    hit = SendMessageW(list, LB_ITEMFROMPOINT, 0, px | (py << 16))
    if (hit >> 16) != 0 then return end if
    index = hit & 65535
  end if
  if index < 0 or index >= len(gNav.chatIds) then return end if
  if gNav.chatIds[index] == "" then return end if
  if SendMessageBufferW(list, LB_GETITEMRECT, index, bounds) == -1 then return end if
  if keyboard then
    rawbytes.writeU32LE(point, 0, rawbytes.readU32LE(bounds, 0) + 10)
    rawbytes.writeU32LE(point, 4, rawbytes.readU32LE(bounds, 12))
    if not ClientToScreen(list, point) then return end if
    x = _signedCoordinate(rawbytes.readU32LE(point, 0), 0x80000000)
    y = _signedCoordinate(rawbytes.readU32LE(point, 4), 0x80000000)
  else
    px = rawbytes.readU32LE(point, 0)
    py = rawbytes.readU32LE(point, 4)
    top = _signedCoordinate(rawbytes.readU32LE(bounds, 4), 0x80000000)
    bottom = _signedCoordinate(rawbytes.readU32LE(bounds, 12), 0x80000000)
    if px >= rawbytes.readU32LE(bounds, 8) or py < top or py >= bottom then return end if
  end if
  return [gNav.chatIds[index], x, y]
end function

function _chatPopupMenu(record)
  global gApp, gWorkspace
  menu = CreatePopupMenu()
  if menu == 0 then return 0 end if
  destinations = CreatePopupMenu()
  if destinations == 0 then DestroyMenu(menu) return 0 end if
  withoutProject = 0
  if record.projectId == "" then withoutProject = MF_CHECKED | MF_GRAYED end if
  AppendMenuW(destinations, withoutProject, MENU_CHAT_PROJECT, "&Ohne Projekt")
  if len(gWorkspace.projects) > 0 then
    for i = 0 to len(gWorkspace.projects) - 1
      project = gWorkspace.projects[i]
      flags = 0
      if project.id == record.projectId then flags = MF_CHECKED | MF_GRAYED end if
      AppendMenuW(destinations, flags, MENU_CHAT_PROJECT + i + 1, "&" + strings.replaceAll(project.name, "&", "&&"))
    end for
  end if
  openFlags = 0
  if record.id == gWorkspace.activeChatId then openFlags = MF_GRAYED end if
  AppendMenuW(menu, openFlags, MENU_CHAT_OPEN, "&Öffnen")
  AppendMenuW(menu, 0, MENU_CHAT_RENAME, "&Umbenennen…")
  moveFlags = MF_POPUP
  locked = 0
  if _chatTurn(record.id) is not void then locked = MF_GRAYED end if
  if len(gWorkspace.projects) == 0 or locked != 0 then moveFlags = moveFlags | MF_GRAYED end if
  if not AppendMenuW(menu, moveFlags, destinations, "&Verschieben nach") then DestroyMenu(destinations) end if
  AppendMenuW(menu, locked, MENU_CHAT_EXPORT, "&Exportieren…")
  AppendMenuW(menu, MF_SEPARATOR, 0, "")
  AppendMenuW(menu, locked, MENU_CHAT_DELETE, "&Löschen…")
  return menu
end function

function _showChatContextMenu(position)
  global gApp, gWorkspace
  target = _chatContextTarget(position)
  if target is void then return end if
  record = gWorkspace.findChat(target[0])
  if record is void then return end if
  menu = _chatPopupMenu(record)
  if menu == 0 then return end if
  action = TrackPopupMenuEx(menu, TPM_CHAT_MENU, target[1], target[2], gApp.hwnd, 0)
  DestroyMenu(menu)
  return _runChatMenu(record.id, action)
end function

function _smokeChatMenu(folder)
  global gWorkspace, gNav
  unassigned = gWorkspace.newChat("Chat ohne Projekt", "")
  menu = _chatPopupMenu(unassigned)
  if menu == 0 then return "empty projects menu failed" end if
  targets = GetSubMenu(menu, 2)
  removeAssignment = GetMenuItemID(targets, 0)
  DestroyMenu(menu)
  if removeAssignment != MENU_CHAT_PROJECT then return "empty projects submenu failed" end if
  deleted = gWorkspace.deleteChat(unassigned.id)
  firstProject = gWorkspace.addProject(folder)
  destination = paths.join(folder, "Zielprojekt")
  created = files.createDirectory(destination)
  secondProject = gWorkspace.addProject(destination)
  gWorkspace.activeProjectId = firstProject.id
  active = gWorkspace.newChat("Aktiver Chat", "")
  other = gWorkspace.newChat("Anderer Chat", "")
  gWorkspace.activeChatId = active.id
  source = gWorkspace.chatPath(other.id)
  payload = "{\"version\":1,\"messages\":[]}"
  written = fs.writeAllText(source, payload)
  _refreshSidebar()
  keyboard = _chatContextTarget(-1)
  if keyboard is void or keyboard[0] != active.id then return "keyboard target failed" end if
  bounds = bytes(16)
  SendMessageBufferW(gNav.chatList, LB_GETITEMRECT, 1, bounds)
  point = bytes(8)
  rawbytes.writeU32LE(point, 0, 10)
  rawbytes.writeU32LE(point, 4, rawbytes.readU32LE(bounds, 4) + 2)
  if not ClientToScreen(gNav.chatList, point) then return "chat row missing" end if
  position = (rawbytes.readU32LE(point, 0) & 65535) | ((rawbytes.readU32LE(point, 4) & 65535) << 16)
  clicked = _chatContextTarget(position)
  if clicked is void or clicked[0] != other.id then return "mouse target failed" end if
  menu = _chatPopupMenu(other)
  targets = GetSubMenu(menu, 2)
  action = GetMenuItemID(targets, 2)
  removeAssignment = GetMenuItemID(targets, 0)
  DestroyMenu(menu)
  if action != MENU_CHAT_PROJECT + 2 or removeAssignment != MENU_CHAT_PROJECT then return "project submenu failed" end if
  moved = _runChatMenu(clicked[0], action)
  if other.projectId != secondProject.id or gWorkspace.activeChatId != active.id or fs.readAllText(source) != payload then return "move changed history or selection" end if
  exported = paths.join(gWorkspace.root, "exported.json")
  exportedChat = _exportSidebarChat(other.id, exported)
  if fs.readAllText(exported) != payload then return "export changed history" end if
  moved = _runChatMenu(active.id, removeAssignment)
  if active.projectId != "" or gWorkspace.activeProjectId != "" then return "unassign failed" end if
  deleted = _deleteSidebarChat(other.id)
  if fs.exists(source) or gWorkspace.findChat(other.id) is not void or gWorkspace.activeChatId != active.id then return "delete changed another chat" end if
  return "chat menu ok"
end function

function _control(className, title, style, x, y, width, height, id)
  global gApp, gSkin, gLayout
  parent = gApp.hwnd
  if gLayout.buildingDrawer and gLayout.buildingPage != 0 and gLayout.buildingPage != DRAWER_PROFILE_FOOTER then parent = gLayout.viewport end if
  hwnd = CreateWindowExW(0, className, title, WS_CHILD | WS_VISIBLE | style, x, y, width, height, parent, id, gApp.instance, 0)
  if hwnd != 0 then
    font = gSkin.normalFont
    if className == "STATIC" then font = gSkin.smallFont end if
    if className == "BUTTON" and (style & 0xF) != 3 then font = gSkin.strongFont end if
    if className == "BUTTON" and (style & 0xF) == 3 then font = gSkin.smallFont end if
    SendMessageW(hwnd, WM_SETFONT, font, 1)
    if gLayout.buildingDrawer then gLayout.drawerItems = gLayout.drawerItems + [DrawerItem(hwnd, x, y, width, height, gLayout.buildingPage, className == "COMBOBOX")] end if
  end if
  return hwnd
end function

function _drawerProc(hwnd, message, wParam, lParam)
  global gApp, gSkin
  if message == WM_ERASEBKGND or message == WM_PRINTCLIENT then
    rect = bytes(16, 0)
    GetClientRect(hwnd, rect)
    FillRect(wParam, rect, gSkin.canvasBrush)
    return 1
  end if
  if message == WM_COMMAND or message == WM_DRAWITEM or message == WM_MEASUREITEM or message == WM_MOUSEWHEEL or
      message == WM_CTLCOLORSTATIC or message == WM_CTLCOLOREDIT or message == WM_CTLCOLORLISTBOX or message == WM_CTLCOLORBTN then
    return SendMessageW(gApp.hwnd, message, wParam, lParam)
  end if
  return DefWindowProcW(hwnd, message, wParam, lParam)
end function

function _createDrawerViewport()
  global gApp, gLayout
  name = _wideAscii("MiniLLMSettingsViewport")
  definition = bytes(72, 0)
  _putPointer(definition, 8, nativeCallback(_drawerProc, "wndproc"))
  _putPointer(definition, 24, gApp.instance)
  _putPointer(definition, 40, LoadCursorW(0, 32512))
  _putPointer(definition, 64, nativeBytesPtr(name))
  RegisterClassW(definition)
  gLayout.viewport = CreateWindowExW(0x00010000, "MiniLLMSettingsViewport", "", WS_CHILD | WS_CLIPCHILDREN,
    0, 0, 1, 1, gApp.hwnd, 0, gApp.instance, 0)
  gLayout.scrollbar = CreateWindowExW(0, "SCROLLBAR", "", WS_CHILD | 1,
    0, 0, 1, 1, gApp.hwnd, 0, gApp.instance, 0)
end function

function _tuningField(label, value, x, y)
  _control("STATIC", label, 0, x, y, 142, 20, 0)
  return _control("EDIT", value, WS_TABSTOP | 0x80, x, y + 21, 142, 28, 0)
end function

function _syncProfilePaths()
  global gApp, gProfileUi
  model = _readText(gApp.modelEdit)
  projector = _readText(gApp.projectorEdit)
  modelName = "Keine Datei gewählt"
  projectorName = "Kein Projektor"
  if model != "" then modelName = paths.fileName(model) end if
  if projector != "" then projectorName = paths.fileName(projector) end if
  SetWindowTextW(gProfileUi.modelName, modelName)
  SetWindowTextW(gProfileUi.projectorName, projectorName)
end function

function _showSettings()
  global gApp, gPrompt, gProfileUi, gProfiles
  settings = gApp.settings
  kind = 0
  if settings.remoteEndpoint != "" then kind = 1 end if
  gProfileUi.draftKind = kind
  SendMessageW(gProfileUi.kindCombo, CB_SETCURSEL, kind, 0)
  first = len(gProfiles.entries) == 0
  currentDefault = gProfileUi.editingId != "" and gProfileUi.editingId == gProfiles.defaultId
  check = 0
  if first or currentDefault then check = 1 end if
  SendMessageW(gProfileUi.defaultCheck, BM_SETCHECK, check, 0)
  EnableWindow(gProfileUi.defaultCheck, not first and not currentDefault)
  SetWindowTextW(gProfileUi.endpoint, gApp.settings.remoteEndpoint)
  SetWindowTextW(gProfileUi.remoteModel, gApp.settings.remoteModel)
  SetWindowTextW(gProfileUi.keyEnvironment, gApp.settings.keyEnvironment)
  SetWindowTextW(gProfileUi.apiKey, "")
  cue = "Optional bei lokalen Servern"
  if gApp.settings.protectedApiKey != "" then cue = "Schlüssel gespeichert"
  end if
  SendMessageTextW(gProfileUi.apiKey, 0x1501, 1, cue)
  SendMessageW(gProfileUi.clearKey, BM_SETCHECK, 0, 0)
  sampling = 0
  usage = 0
  if settings.remoteSampling then sampling = 1 end if
  if settings.remoteUsage then usage = 1 end if
  SendMessageW(gProfileUi.remoteSampling, BM_SETCHECK, sampling, 0)
  SendMessageW(gProfileUi.remoteUsage, BM_SETCHECK, usage, 0)
  backendIndex = 0
  gpu = backends.availableGpu()
  if settings.backend == "cpu" or (settings.backend == "auto" and not settings.requireGpu and settings.gpuLayers <= 0) then backendIndex = 1
  else if gpu != "" and settings.backend == gpu then backendIndex = 2
  else if settings.backend != "auto" then backendIndex = -1 end if
  SendMessageW(gProfileUi.backend, CB_SETCURSEL, backendIndex, 0)
  localPath = settings.modelPath
  if kind == 1 then localPath = "" end if
  SetWindowTextW(gApp.modelEdit, localPath)
  SetWindowTextW(gApp.projectorEdit, settings.projectorPath)
  SetWindowTextW(gApp.contextEdit, str(settings.contextTokens))
  maxText = ""
  if settings.maxTokens > 0 then maxText = str(settings.maxTokens) end if
  SetWindowTextW(gApp.maxEdit, maxText)
  SetWindowTextW(gApp.tempEdit, _numericText(settings.temperature))
  _syncProfilePaths()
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
  repeatState = 0
  if settings.stopOnRepetition then repeatState = 1 end if
  SendMessageW(gApp.tuning.stopOnRepetition, BM_SETCHECK, repeatState, 0)
  SetWindowTextW(gPrompt.systemEdit, settings.systemPrompt)
  reasoningIndex = 0
  if settings.reasoningMode == "off" then reasoningIndex = 1 end if
  if settings.reasoningMode == "on" then reasoningIndex = 2 end if
  if settings.reasoningMode == "low" then reasoningIndex = 3 end if
  if settings.reasoningMode == "medium" then reasoningIndex = 4 end if
  if settings.reasoningMode == "high" then reasoningIndex = 5 end if
  SendMessageW(gPrompt.reasoningCombo, CB_SETCURSEL, reasoningIndex, 0)
end function

function _buildControls(hwnd)
  global gVoice, gReadReplies, gReadDuring, gSpeechInput
  global gOpenResult, gOutputFolder, gLiveSpeech, gReadLast, gImageWidthLabel, gImageHeightLabel, gImageWidthEdit, gImageHeightEdit
  global gMosaicCheck, gMosaicColumnsLabel, gMosaicRowsLabel, gMosaicColumnsEdit, gMosaicRowsEdit, gMosaicSummary
  global gApp, gLayout, gHub, gCatalog, gNav, gPrompt, gAccess, gResources, gSpeedLabel, gPendingLabel, gPendingPreview, gProfileUi, gWorkspace
  gApp.hwnd = hwnd
  gNav.newProjectButton = _control("BUTTON", "+ Projekt", WS_TABSTOP | BS_OWNERDRAW, 16, 112, 213, 36, ID_NEW_PROJECT)
  gNav.projectList = _control("LISTBOX", "", WS_TABSTOP | WS_VSCROLL | LBS_NOTIFY | LBS_OWNERDRAWFIXED | LBS_HASSTRINGS, 16, 157, 213, 86, ID_PROJECT_LIST)
  gNav.memoryButton = _control("BUTTON", "Projektgedächtnis", WS_TABSTOP | BS_OWNERDRAW, 16, 249, 213, 32, ID_PROJECT_MEMORY)
  gApp.clearButton = _control("BUTTON", "+ Neuer Chat", WS_TABSTOP | BS_OWNERDRAW, 16, 316, 213, 38, ID_CLEAR)
  gNav.chatList = _control("LISTBOX", "", WS_TABSTOP | WS_VSCROLL | LBS_NOTIFY | LBS_OWNERDRAWFIXED | LBS_HASSTRINGS, 16, 362, 213, 180, ID_CHAT_LIST)
  gProfileUi.filterEdit = _control("EDIT", "", WS_TABSTOP | 0x80, 16, 362, 213, 30, ID_CHAT_FILTER)
  SendMessageTextW(gProfileUi.filterEdit, 0x1501, 1, "Chats suchen")
  gProfileUi.chatCombo = _control("COMBOBOX", "", WS_TABSTOP | WS_VSCROLL | CBS_DROPDOWNLIST | CBS_OWNERDRAWFIXED | CBS_HASSTRINGS, 26, 550, 192, 175, ID_CHAT_MODEL)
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
  gOpenResult = _control("BUTTON", "Letzte Datei öffnen", WS_TABSTOP | BS_OWNERDRAW, 300, 710, 162, 30, ID_OPEN_RESULT)
  gOutputFolder = _control("BUTTON", "Ordner", WS_TABSTOP | BS_OWNERDRAW, 470, 710, 96, 30, ID_OUTPUT_FOLDER)
  gLiveSpeech = _control("BUTTON", "Live vorlesen", WS_TABSTOP | 0x3, 578, 710, 156, 30, 0)
  SendMessageW(gLiveSpeech, BM_SETCHECK, 1, 0)
  ShowWindow(gLiveSpeech, 0)
  gImageWidthLabel = _control("STATIC", "Breite", 0, 578, 717, 45, 20, 0)
  gImageWidthEdit = _control("EDIT", "", WS_TABSTOP | WS_BORDER | 0x2000, 624, 710, 60, 30, ID_IMAGE_WIDTH)
  gImageHeightLabel = _control("STATIC", "Höhe", 0, 691, 717, 42, 20, 0)
  gImageHeightEdit = _control("EDIT", "", WS_TABSTOP | WS_BORDER | 0x2000, 736, 710, 60, 30, ID_IMAGE_HEIGHT)
  for each control in [gImageWidthLabel, gImageHeightLabel, gImageWidthEdit, gImageHeightEdit]
    ShowWindow(control, 0)
  end for
  gMosaicCheck = _control("BUTTON", "Mosaik", WS_TABSTOP | 0x3, 300, 674, 98, 28, ID_MOSAIC)
  gMosaicColumnsLabel = _control("STATIC", "Spalten", 0, 406, 680, 54, 20, 0)
  gMosaicColumnsEdit = _control("EDIT", "2", WS_TABSTOP | WS_BORDER | 0x2000, 462, 674, 46, 28, ID_MOSAIC_COLUMNS)
  gMosaicRowsLabel = _control("STATIC", "Zeilen", 0, 520, 680, 50, 20, 0)
  gMosaicRowsEdit = _control("EDIT", "2", WS_TABSTOP | WS_BORDER | 0x2000, 572, 674, 46, 28, ID_MOSAIC_ROWS)
  gMosaicSummary = _control("STATIC", "", 0, 636, 680, 220, 20, 0)
  for each control in [gMosaicCheck, gMosaicColumnsLabel, gMosaicRowsLabel, gMosaicColumnsEdit, gMosaicRowsEdit, gMosaicSummary]
    ShowWindow(control, 0)
  end for
  gReadLast = _control("BUTTON", "Vorlesen", WS_TABSTOP | BS_OWNERDRAW, 578, 710, 106, 30, ID_READ_LAST)
  gSpeechInput.dictate = _control("BUTTON", "Diktieren", WS_TABSTOP | BS_OWNERDRAW, 617, 710, 85, 30, ID_DICTATE)
  gSpeechInput.voiceChat = _control("BUTTON", "Sprachchat", WS_TABSTOP | BS_OWNERDRAW, 710, 710, 96, 30, ID_VOICE_CHAT)
  gPendingLabel = _control("STATIC", "", 0, 300, 600, 650, 22, 0)
  gApp.sendButton = _control("BUTTON", "Senden  >", WS_TABSTOP | BS_OWNERDRAW, 980, 710, 110, 34, ID_SEND)
  gApp.stopButton = _control("BUTTON", "Stop", WS_TABSTOP | BS_OWNERDRAW, 980, 710, 110, 34, ID_STOP)
  gApp.statusLabel = _control("STATIC", "Kein Modell geladen", 0, 278, 64, 800, 22, 0)
  gSpeedLabel = _control("STATIC", "– Tok/s · – s", 0x2, 960, 29, 240, 24, 0)
  SendMessageW(gApp.transcriptEdit, EM_SETMARGINS, 3, 24 | (24 << 16))
  SendMessageW(gApp.inputEdit, EM_SETMARGINS, 3, 8 | (8 << 16))
  _createDrawerViewport()
  gLayout.buildingDrawer = true
  gLayout.buildingPage = 0
  gLayout.generalTab = _control("BUTTON", "Allgemein", WS_TABSTOP | BS_OWNERDRAW, 20, 96, 210, 40, ID_GENERAL_TAB)
  gLayout.modelTab = _control("BUTTON", "Modellprofile", WS_TABSTOP | BS_OWNERDRAW, 20, 142, 210, 40, ID_MODEL_TAB)
  gLayout.hubTab = _control("BUTTON", "Modellkatalog", WS_TABSTOP | BS_OWNERDRAW, 20, 188, 210, 40, ID_HUB_TAB)
  gAccess.rightsTab = _control("BUTTON", "Werkzeuge & Rechte", WS_TABSTOP | BS_OWNERDRAW, 20, 234, 210, 40, ID_RIGHTS_TAB)
  gResources.navButton = _control("BUTTON", "Ressourcen", WS_TABSTOP | BS_OWNERDRAW, 20, 280, 210, 40, ID_RESOURCES_TAB)
  gProfileUi.pageStatus = _control("STATIC", "", 0, 0, 0, 480, 40, 0)
  gLayout.buildingPage = 9
  gResources.summary = _control("STATIC", "", 0, 22, 185, 650, 105, 0)
  gResources.details = _control("EDIT", "", WS_VSCROLL | ES_MULTILINE | ES_AUTOVSCROLL | ES_READONLY, 22, 305, 650, 390, 0)
  gLayout.buildingPage = 5
  _control("STATIC", "Darstellung", 0, 22, 193, 340, 23, 0)
  gNav.themeButton = _control("BUTTON", "Tagmodus", WS_TABSTOP | BS_OWNERDRAW, 22, 221, 280, 36, ID_THEME)
  _control("STATIC", "Antwortanzeige", 0, 22, 286, 340, 23, 0)
  gLayout.responseDisplay = _control("COMBOBOX", "", WS_TABSTOP | CBS_DROPDOWNLIST | CBS_OWNERDRAWFIXED | CBS_HASSTRINGS, 22, 314, 280, 110, ID_RESPONSE_DISPLAY)
  SendMessageTextW(gLayout.responseDisplay, CB_ADDSTRING, 0, "Live anzeigen")
  SendMessageTextW(gLayout.responseDisplay, CB_ADDSTRING, 0, "Nach Abschluss")
  displayIndex = 0
  if not gWorkspace.streamResponses then displayIndex = 1 end if
  SendMessageW(gLayout.responseDisplay, CB_SETCURSEL, displayIndex, 0)

  _control("STATIC", "Sprachausgabe · Fish Audio Drama 3", 0, 360, 193, 320, 23, 0)
  gVoice = _control("COMBOBOX", "", WS_TABSTOP | CBS_DROPDOWNLIST | CBS_OWNERDRAWFIXED | CBS_HASSTRINGS, 360, 221, 294, 180, ID_VOICE)
  for each label in ["Stimme 1 · Klar", "Stimme 2 · Tief", "Stimme 3 · Ruhig", "Zufällige Stimme"]
    SendMessageTextW(gVoice, CB_ADDSTRING, 0, label)
  end for
  gReadReplies = _control("BUTTON", "Antworten automatisch vorlesen", WS_TABSTOP | 0x3, 360, 266, 306, 30, ID_READ_REPLIES)
  gReadDuring = _control("BUTTON", "Schon ab dem ersten Satz", WS_TABSTOP | 0x3, 378, 297, 288, 30, ID_READ_DURING)
  _control("STATIC", "Die Stimme gilt für Chats und Sprachdateien.", 0, 360, 334, 306, 42, 0)
  _syncSpeechSettings()
  _control("STATIC", "Spracheingabe", 0, 360, 380, 294, 23, 0)
  gSpeechInput.engine = _control("COMBOBOX", "", WS_TABSTOP | CBS_DROPDOWNLIST | CBS_OWNERDRAWFIXED | CBS_HASSTRINGS, 360, 410, 294, 125, ID_ASR_ENGINE)
  for each label in ["Qwen3-ASR · Nach Aufnahme", "Nemotron 3.5 · Live"]
    SendMessageTextW(gSpeechInput.engine, CB_ADDSTRING, 0, label)
  end for
  gSpeechInput.model = _control("BUTTON", "", WS_TABSTOP | BS_OWNERDRAW, 360, 454, 294, 32, ID_ASR_MODEL)
  gSpeechInput.projector = _control("BUTTON", "", WS_TABSTOP | BS_OWNERDRAW, 360, 494, 294, 32, ID_ASR_PROJECTOR)
  gSpeechInput.nemotronStatus = _control("STATIC", "", 0, 360, 458, 294, 57, 0)
  _syncSpeechInputSettings()

  gLayout.buildingPage = DRAWER_PROFILE_COMMON
  _control("STATIC", "Gespeicherte Profile", 0, 22, 174, 210, 20, 0)
  gProfileUi.listBox = _control("LISTBOX", "", WS_TABSTOP | WS_VSCROLL | LBS_NOTIFY | LBS_OWNERDRAWFIXED | LBS_HASSTRINGS, 22, 200, 210, 225, ID_PROFILE_PICK)
  _control("BUTTON", "+ Neues Profil", WS_TABSTOP | BS_OWNERDRAW, 22, 437, 210, 34, ID_PROFILE_NEW)
  gApp.settingsButton = _control("BUTTON", "JSON/XML importieren", WS_TABSTOP | BS_OWNERDRAW, 22, 479, 210, 34, ID_SETTINGS)
  _control("BUTTON", "Profil löschen", WS_TABSTOP | BS_OWNERDRAW, 22, 521, 210, 34, ID_PROFILE_DELETE)
  _control("BUTTON", "Grundlagen", WS_TABSTOP | BS_OWNERDRAW, 260, 174, 128, 34, ID_PROFILE_BASIC)
  gLayout.tuningTab = _control("BUTTON", "Erweitert", WS_TABSTOP | BS_OWNERDRAW, 400, 174, 128, 34, ID_TUNING_TAB)
  gProfileUi.defaultCheck = _control("BUTTON", "Als Standard für neue Chats", WS_TABSTOP | 0x3, 260, 577, 282, 27, ID_PROFILE_DEFAULT)
  gLayout.buildingPage = DRAWER_PROFILE_FOOTER
  gApp.modelLoad = _control("BUTTON", "Profil speichern", WS_TABSTOP | BS_OWNERDRAW, 260, 612, 220, 38, ID_LOAD_MODEL)

  gLayout.buildingPage = 1
  _control("STATIC", "Profilname", 0, 260, 224, 192, 20, 0)
  gProfileUi.nameEdit = _control("EDIT", "", WS_TABSTOP | 0x80, 260, 247, 192, 30, 0)
  _control("STATIC", "Modellquelle", 0, 470, 224, 200, 20, 0)
  gProfileUi.kindCombo = _control("COMBOBOX", "", WS_TABSTOP | CBS_DROPDOWNLIST | CBS_OWNERDRAWFIXED | CBS_HASSTRINGS, 470, 247, 200, 146, ID_PROFILE_KIND)
  SendMessageTextW(gProfileUi.kindCombo, CB_ADDSTRING, 0, "Lokale Datei")
  SendMessageTextW(gProfileUi.kindCombo, CB_ADDSTRING, 0, "Remote-Adresse")
  SendMessageTextW(gProfileUi.kindCombo, CB_ADDSTRING, 0, "Aus dem Katalog")
  localLabel = _control("STATIC", "GGUF-Datei", 0, 260, 288, 400, 20, 0)
  gApp.modelEdit = _control("EDIT", "", WS_TABSTOP | 0x80, 260, 309, 282, 30, 0)
  gProfileUi.modelName = _control("EDIT", "", 0x80 | ES_READONLY, 260, 309, 282, 30, 0)
  gApp.modelBrowse = _control("BUTTON", "Auswählen", WS_TABSTOP | BS_OWNERDRAW, 552, 309, 108, 30, ID_BROWSE_MODEL)
  projectorLabel = _control("STATIC", "Projektor für Bild und Audio", 0, 260, 347, 400, 20, 0)
  gApp.projectorEdit = _control("EDIT", "", WS_TABSTOP | 0x80, 260, 368, 282, 30, 0)
  gProfileUi.projectorName = _control("EDIT", "", 0x80 | ES_READONLY, 260, 368, 282, 30, 0)
  gApp.projectorBrowse = _control("BUTTON", "Auswählen", WS_TABSTOP | BS_OWNERDRAW, 552, 368, 108, 30, ID_BROWSE_PROJECTOR)
  gProfileUi.showPathsButton = _control("BUTTON", "Pfade anzeigen", WS_TABSTOP | BS_OWNERDRAW, 260, 421, 192, 32, ID_PROFILE_PATHS)
  gProfileUi.localFields = [localLabel, gApp.modelEdit, gProfileUi.modelName, gApp.modelBrowse, projectorLabel, gApp.projectorEdit, gProfileUi.projectorName, gApp.projectorBrowse, gProfileUi.showPathsButton]
  endpointLabel = _control("STATIC", "OpenAI-kompatible API-Adresse", 0, 260, 288, 400, 20, 0)
  gProfileUi.endpoint = _control("EDIT", "", WS_TABSTOP | 0x80, 260, 309, 400, 30, 0)
  SendMessageTextW(gProfileUi.endpoint, 0x1501, 1, "https://api.openai.com/v1")
  remoteModelLabel = _control("STATIC", "Modell-ID beim Anbieter", 0, 260, 347, 192, 20, 0)
  gProfileUi.remoteModel = _control("EDIT", "", WS_TABSTOP | 0x80, 260, 368, 192, 30, 0)
  keyLabel = _control("STATIC", "API-Schlüssel", 0, 470, 347, 200, 20, 0)
  gProfileUi.apiKey = _control("EDIT", "", WS_TABSTOP | 0x80 | 0x20, 470, 368, 200, 30, 0)
  gProfileUi.remoteFields = [endpointLabel, gProfileUi.endpoint, remoteModelLabel, gProfileUi.remoteModel, keyLabel, gProfileUi.apiKey]
  _control("STATIC", "Ausgabelimit (optional)", 0, 470, 407, 200, 20, 0)
  gApp.maxEdit = _control("EDIT", "", WS_TABSTOP | 0x80, 470, 429, 200, 28, 0)
  SendMessageTextW(gApp.maxEdit, 0x1501, 1, "Kein festes Limit")
  _control("STATIC", "System-Prompt", 0, 260, 462, 400, 20, 0)
  gPrompt.systemEdit = _control("EDIT", "", WS_TABSTOP | WS_VSCROLL | ES_MULTILINE | ES_AUTOVSCROLL | ES_WANTRETURN, 260, 485, 400, 76, 0)

  gLayout.buildingPage = 2
  backendLabel = _control("STATIC", "Ausführung", 0, 260, 224, 280, 20, 0)
  gProfileUi.backend = _control("COMBOBOX", "", WS_TABSTOP | CBS_DROPDOWNLIST | CBS_OWNERDRAWFIXED | CBS_HASSTRINGS, 260, 247, 280, 146, 0)
  SendMessageTextW(gProfileUi.backend, CB_ADDSTRING, 0, "Automatisch")
  SendMessageTextW(gProfileUi.backend, CB_ADDSTRING, 0, "CPU")
  if backends.availableGpu() != "" then SendMessageTextW(gProfileUi.backend, CB_ADDSTRING, 0, backends.label(backends.availableGpu())) end if
  gApp.tempEdit = _tuningField("Temperatur", "0.0", 260, 288)
  gApp.tuning = TuningControls(
    _tuningField("GPU-Layer", "-1", 260, 459),
    _tuningField("Batch", "512", 404, 459),
    _tuningField("Threads", "0", 548, 459),
    _tuningField("Top-K", "40", 404, 288),
    _tuningField("Top-P", "0.95", 548, 288),
    _tuningField("Seed", "0", 260, 345),
    _tuningField("Repeat-Penalty", "1.0", 404, 345),
    _tuningField("Timeout (ms)", "0", 548, 345),
    _tuningField("Stop-Sequenzen (|)", "", 260, 402),
    _tuningField("Kontextüberlauf", "drop_oldest", 404, 516),
    _tuningField("Max. Tool-Aufrufe", "4", 404, 402),
    _tuningField("Zusammenfassung", "2000", 548, 516),
    _control("BUTTON", "Schleifenstopp", WS_TABSTOP | 0x3, 548, 247, 142, 29, 0)
  )
  contextLabel = _control("STATIC", "Kontext-Tokens", 0, 260, 516, 142, 20, 0)
  gApp.contextEdit = _control("EDIT", "4096", WS_TABSTOP | 0x80, 260, 537, 142, 28, 0)
  reasoningLabel = _control("STATIC", "Reasoning", 0, 548, 402, 142, 20, 0)
  gPrompt.reasoningCombo = _control("COMBOBOX", "", WS_TABSTOP | WS_VSCROLL | CBS_DROPDOWNLIST | CBS_OWNERDRAWFIXED | CBS_HASSTRINGS, 548, 423, 142, 128, 0)
  SendMessageTextW(gPrompt.reasoningCombo, CB_ADDSTRING, 0, "Automatisch")
  SendMessageTextW(gPrompt.reasoningCombo, CB_ADDSTRING, 0, "Aus (Qwen)")
  SendMessageTextW(gPrompt.reasoningCombo, CB_ADDSTRING, 0, "An (Qwen)")
  SendMessageTextW(gPrompt.reasoningCombo, CB_ADDSTRING, 0, "Niedrig (gpt-oss)")
  SendMessageTextW(gPrompt.reasoningCombo, CB_ADDSTRING, 0, "Mittel (gpt-oss)")
  SendMessageTextW(gPrompt.reasoningCombo, CB_ADDSTRING, 0, "Hoch (gpt-oss)")
  for each item in gLayout.drawerItems
    if item.page == 2 and (item.y >= 459 or (item.x == 404 and item.y == 402) or item.hwnd == backendLabel or item.hwnd == gProfileUi.backend or item.hwnd == reasoningLabel or item.hwnd == gPrompt.reasoningCombo or item.hwnd == gApp.tuning.maxToolCalls or item.hwnd == gApp.tuning.stopOnRepetition) then
      gProfileUi.localFields = gProfileUi.localFields + [item.hwnd]
    end if
  end for
  envLabel = _control("STATIC", "Umgebungsvariable für den API-Schlüssel", 0, 260, 459, 400, 20, 0)
  gProfileUi.keyEnvironment = _control("EDIT", "", WS_TABSTOP | 0x80, 260, 480, 276, 28, 0)
  SendMessageTextW(gProfileUi.keyEnvironment, 0x1501, 1, "OPENAI_API_KEY")
  gProfileUi.clearKey = _control("BUTTON", "API-Key löschen", WS_TABSTOP | 0x3, 548, 478, 142, 30, 0)
  gProfileUi.remoteSampling = _control("BUTTON", "Sampling senden", WS_TABSTOP | 0x3, 260, 522, 170, 27, 0)
  gProfileUi.remoteUsage = _control("BUTTON", "Tokenstatistik", WS_TABSTOP | 0x3, 442, 522, 164, 27, 0)
  gProfileUi.remoteFields = gProfileUi.remoteFields + [envLabel, gProfileUi.keyEnvironment, gProfileUi.clearKey, gProfileUi.remoteSampling, gProfileUi.remoteUsage]
  gLayout.buildingPage = 3
  gCatalog.catalogTab = _control("BUTTON", "Hugging Face", WS_TABSTOP | BS_OWNERDRAW, 22, 174, 148, 34, ID_CATALOG_TAB)
  gCatalog.modelScopeTab = _control("BUTTON", "ModelScope", WS_TABSTOP | BS_OWNERDRAW, 180, 174, 138, 34, ID_MODELSCOPE_TAB)
  gCatalog.localTab = _control("BUTTON", "Lokale Modelle", WS_TABSTOP | BS_OWNERDRAW, 328, 174, 160, 34, ID_LOCAL_MODELS_TAB)
  gHub.setupTab = _control("BUTTON", "Einrichtung", WS_TABSTOP | BS_OWNERDRAW, 496, 174, 130, 34, ID_SETUP_TAB)
  gCatalog.query = _control("EDIT", "", WS_TABSTOP | 0x80, 22, 224, 242, 32, 0)
  SendMessageTextW(gCatalog.query, 0x1501, 1, "Modellname oder Autor/Name")
  gCatalog.search = _control("BUTTON", "Suchen", WS_TABSTOP | BS_OWNERDRAW, 265, 224, 102, 32, ID_CATALOG_SEARCH)
  gCatalog.sort = _control("COMBOBOX", "", WS_TABSTOP | CBS_DROPDOWNLIST | CBS_OWNERDRAWFIXED | CBS_HASSTRINGS, 22, 264, 214, 110, 0)
  SendMessageTextW(gCatalog.sort, CB_ADDSTRING, 0, "Nach Downloads")
  SendMessageTextW(gCatalog.sort, CB_ADDSTRING, 0, "Zuletzt aktualisiert")
  SendMessageW(gCatalog.sort, CB_SETCURSEL, 0, 0)
  gCatalog.results = _control("LISTBOX", "", WS_TABSTOP | WS_VSCROLL | LBS_NOTIFY | LBS_OWNERDRAWFIXED | LBS_HASSTRINGS, 22, 305, 321, 240, ID_CATALOG_RESULTS)
  SendMessageW(gCatalog.results, 0x01A0, 0, 47)
  gCatalog.status = _control("STATIC", "", 0, 22, 552, 321, 23, 0)
  gCatalog.details = _control("STATIC", "Wähle ein Modell aus der Trefferliste.", 0, 350, 224, 302, 58, 0)
  _control("STATIC", "GGUF-Variante", 0, 350, 290, 302, 20, 0)
  gCatalog.variant = _control("COMBOBOX", "", WS_TABSTOP | WS_VSCROLL | CBS_DROPDOWNLIST | CBS_OWNERDRAWFIXED | CBS_HASSTRINGS, 350, 313, 302, 280, ID_CATALOG_VARIANT)
  _control("STATIC", "Projektor für Bild und Audio (optional)", 0, 350, 355, 302, 20, 0)
  gCatalog.projector = _control("COMBOBOX", "", WS_TABSTOP | WS_VSCROLL | CBS_DROPDOWNLIST | CBS_OWNERDRAWFIXED | CBS_HASSTRINGS, 350, 378, 302, 240, ID_CATALOG_PROJECTOR)
  gLayout.buildingPage = 8
  _control("STATIC", "INSTALLIERTE GGUF-MODELLE", 0, 22, 220, 302, 20, 0)
  gHub.installedCombo = _control("COMBOBOX", "", WS_TABSTOP | WS_VSCROLL | CBS_DROPDOWNLIST | CBS_OWNERDRAWFIXED | CBS_HASSTRINGS, 22, 242, 334, 200, ID_HUB_INSTALLED)
  gHub.selectButton = _control("BUTTON", "Profil anlegen", WS_TABSTOP | BS_OWNERDRAW, 368, 242, 168, 32, ID_HUB_SELECT)
  _control("STATIC", "EMPFOHLENE MODELLE", 0, 22, 283, 302, 20, 0)
  gHub.catalogCombo = _control("COMBOBOX", "", WS_TABSTOP | WS_VSCROLL | CBS_DROPDOWNLIST | CBS_OWNERDRAWFIXED | CBS_HASSTRINGS, 22, 305, 514, 170, ID_HUB_CATALOG)
  _control("STATIC", "REPOSITORY (AUTOR/NAME)", 0, 22, 341, 302, 20, 0)
  gHub.repoEdit = _control("EDIT", "", WS_TABSTOP | 0x80, 22, 360, 302, 28, ID_HUB_REPO)
  _control("STATIC", "GGUF-DATEINAME", 0, 22, 393, 302, 20, 0)
  gHub.fileEdit = _control("EDIT", "", WS_TABSTOP | 0x80, 22, 412, 302, 28, ID_HUB_FILE)
  _control("STATIC", "PROJEKTOR (OPTIONAL)", 0, 22, 445, 302, 20, 0)
  gHub.projectorEdit = _control("EDIT", "", WS_TABSTOP | 0x80, 22, 464, 302, 28, ID_HUB_PROJECTOR)
  gHub.previewEdit = _control("EDIT", "", WS_TABSTOP | WS_VSCROLL | ES_MULTILINE | ES_AUTOVSCROLL | ES_READONLY, 22, 501, 302, 75, 0)
  gHub.downloadButton = _control("BUTTON", "Modell prüfen", WS_TABSTOP | BS_OWNERDRAW, 22, 583, 302, 40, ID_HUB_DOWNLOAD)
  gLayout.buildingPage = DRAWER_SETUP
  _control("STATIC", "Modell auswählen", 0, 22, 224, 302, 20, 0)
  gHub.setupModel = _control("COMBOBOX", "", WS_TABSTOP | CBS_DROPDOWNLIST | CBS_OWNERDRAWFIXED | CBS_HASSTRINGS, 22, 248, 520, 200, ID_SETUP_MODEL)
  gHub.setupDetails = _control("EDIT", "", WS_TABSTOP | WS_VSCROLL | ES_MULTILINE | ES_AUTOVSCROLL | ES_READONLY, 22, 295, 520, 200, 0)
  gHub.setupButton = _control("BUTTON", "Dateien herunterladen", WS_TABSTOP | BS_OWNERDRAW, 22, 509, 280, 40, ID_SETUP_INSTALL)
  gHub.setupModels = generation.catalog()
  for each model in gHub.setupModels
    SendMessageTextW(gHub.setupModel, CB_ADDSTRING, 0, model.name)
  end for
  SendMessageW(gHub.setupModel, CB_SETCURSEL, 0, 0)
  gLayout.buildingPage = 4
  _control("STATIC", "PROJEKTNOTIZEN", 0, 22, 191, 302, 20, 0)
  gNav.memoryEdit = _control("EDIT", "", WS_TABSTOP | WS_VSCROLL | ES_MULTILINE | ES_AUTOVSCROLL | ES_WANTRETURN, 22, 217, 302, 330, 0)
  gNav.saveMemoryButton = _control("BUTTON", "Gedächtnis speichern", WS_TABSTOP | BS_OWNERDRAW, 22, 583, 302, 40, ID_SAVE_MEMORY)
  gLayout.buildingPage = DRAWER_TOOLS_COMMON
  _control("BUTTON", "Berechtigungen", WS_TABSTOP | BS_OWNERDRAW, 22, 174, 156, 34, ID_TOOL_RULES_TAB)
  gAccess.modulesTab = _control("BUTTON", "Module", WS_TABSTOP | BS_OWNERDRAW, 190, 174, 126, 34, ID_MODULES_TAB)
  gAccess.scopeLabel = _control("STATIC", "", 0, 22, 218, 302, 26, 0)
  gLayout.buildingPage = 6
  _control("STATIC", "Werkzeug-Plugins", 0, 22, 252, 302, 19, 0)
  pluginY = 274
  for each plugin in toolPlugins.builtins()
    control = _control("BUTTON", plugin[1], WS_TABSTOP | 0x3, 22, pluginY, 302, 21, 0)
    gAccess.pluginToggles = gAccess.pluginToggles + [[plugin[0], control]]
    pluginY += 21
  end for
  _control("STATIC", "Dateien und Chat-Kontext", 0, 22, 348, 302, 19, 0)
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
    control = _control("BUTTON", entry[1], WS_TABSTOP | 0x3, 22, 370 + i * 21, 302, 21, 140 + i)
    gAccess.toggles = gAccess.toggles + [[entry[0], control]]
    if entry[0] == "add_numbers" then gApp.demoCheck = control end if
  end for
  _control("STATIC", "Freigabeordner (0–15)", 0, 350, 252, 302, 19, 0)
  gAccess.folderList = _control("LISTBOX", "", WS_TABSTOP | WS_VSCROLL | LBS_NOTIFY | LBS_OWNERDRAWFIXED | LBS_HASSTRINGS, 350, 276, 302, 150, 0)
  gAccess.addRead = _control("BUTTON", "+ Lesen", WS_TABSTOP | BS_OWNERDRAW, 350, 436, 82, 30, ID_ADD_READ_FOLDER)
  gAccess.addWrite = _control("BUTTON", "+ Schreiben", WS_TABSTOP | BS_OWNERDRAW, 440, 436, 107, 30, ID_ADD_WRITE_FOLDER)
  gAccess.removeFolder = _control("BUTTON", "Entfernen", WS_TABSTOP | BS_OWNERDRAW, 555, 436, 93, 30, ID_REMOVE_FOLDER)
  _control("STATIC", "Externe Modelle", 0, 350, 492, 302, 20, 0)
  gAccess.remoteTools = _control("BUTTON", "Werkzeugdaten an Anbieter senden", WS_TABSTOP | 0x3, 350, 514, 302, 23, 0)
  _control("STATIC", "Webrecherche benötigt TAVILY_API_KEY.", 0, 350, 551, 302, 25, 0)
  gAccess.apply = _control("BUTTON", "Rechte speichern", WS_TABSTOP | BS_OWNERDRAW, 350, 584, 220, 34, ID_RIGHTS_SAVE)
  gLayout.buildingPage = 7
  _control("STATIC", "Installierte Modulwerkzeuge", 0, 22, 252, 302, 20, 0)
  gAccess.moduleList = _control("LISTBOX", "", WS_TABSTOP | WS_VSCROLL | LBS_NOTIFY | LBS_OWNERDRAWFIXED | LBS_HASSTRINGS, 22, 276, 302, 184, 0)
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
  _refreshProfiles()
  _populateHubCatalog()
  _refreshInstalled()
  _syncHubControls()
  _refreshSidebar()
  _syncRightsControls()
  _refreshModuleList()
  _updateSpeedLabel()
  SetWindowTextW(gNav.themeButton, _themeLabel())
  SetTimer(hwnd, 1, 40, 0)
  _layout()
end function

function _sidebarWidth(width)
  return math.min(246, math.max(216, width div 5))
end function

function _drawerPlacement(item, width, height)
  global gLayout, gApp, gHub, gCatalog, gProfileUi, gResources, gNav, gAccess
  child = item.hwnd
  x = item.x - 22
  y = item.y - 174
  w = item.width
  h = item.height
  half = (width - 18) div 2
  if item.page == 5 then
    // Appearance and audio are two independent sets of preferences.
    if item.x >= 360 then x = half + 18 + item.x - 360 end if
    w = math.min(w, half)
    if item.x > 360 then w = math.min(w, half - (item.x - 360)) end if
  else if item.page == 1 or item.page == 2 or item.page == DRAWER_PROFILE_COMMON then
    rail = math.min(210, math.max(154, width div 3))
    detailX = rail + 20
    detail = width - detailX
    column = (detail - 16) div 3
    halfDetail = (detail - 12) div 2
    if item.page == DRAWER_PROFILE_COMMON then
      if item.x == 22 then
        x = 0
        w = rail
      else
        x = detailX
        w = math.min(item.width, detail)
        if item.x == 400 then x = detailX + 136 end if
      end if
    else if item.page == 1 then
      x = detailX
      w = detail
      if item.x == 470 then
        x = detailX + halfDetail + 12
        w = detail - halfDetail - 12
      else if item.y == 224 or item.y == 247 or ((item.y == 347 or item.y == 368) and item.width == 192) then
        w = halfDetail
      end if
      if child == gApp.modelEdit or child == gProfileUi.modelName or child == gApp.projectorEdit or child == gProfileUi.projectorName then
        w = detail - 116
      else if child == gApp.modelBrowse or child == gApp.projectorBrowse then
        x = detailX + detail - 108
        w = 108
      else if child == gProfileUi.showPathsButton then
        w = halfDetail
      end if
    else
      x = detailX
      w = detail
      if item.x == 404 then x = detailX + column + 8 end if
      if item.x == 548 then x = detailX + (column + 8) * 2 end if
      if item.x == 442 then x = detailX + halfDetail + 12 end if
      if item.width == 142 then w = column
      else if item.width == 280 or item.width == 276 then w = column * 2 + 8
      else if item.y == 522 then w = halfDetail end if
    end if
  else if item.page == 3 or (item.page == 8 and (child == gHub.previewEdit or child == gHub.downloadButton) and gLayout.drawerPage == 3) then
    left = (width - 18) * 46 div 100
    rightX = left + 18
    right = width - rightX
    if item.y == 174 then
      tab = (width - 24) div 4
      w = math.min(160, tab)
      x = 0
      if child == gCatalog.modelScopeTab then x = w + 8 end if
      if child == gCatalog.localTab then x = (w + 8) * 2 end if
      if child == gHub.setupTab then x = (w + 8) * 3 end if
    else if child == gCatalog.query then w = left - 94
    else if child == gCatalog.search then x = left - 86 w = 86
    else if child == gCatalog.sort then w = left
    else if child == gCatalog.results then w = left h = math.max(165, height - 160)
    else if child == gCatalog.status then w = left y = 138 + math.max(165, height - 160)
    else
      x = rightX
      w = right
      previewHeight = math.max(115, height - 315)
      if child == gHub.previewEdit then y = 248 h = previewHeight end if
      if child == gHub.downloadButton then y = 260 + previewHeight end if
    end if
  else if item.page == 8 then
    form = math.min(800, width)
    field = (form - 18) * 55 div 100
    w = math.min(w, form)
    if item.width == 302 then w = field end if
    if child == gHub.installedCombo then w = form - 176 end if
    if child == gHub.selectButton then x = form - 168 end if
    if child == gHub.catalogCombo then w = form end if
    if child == gHub.previewEdit then x = field + 18 y = 167 w = form - x h = 146 end if
    if child == gHub.downloadButton then x = field + 18 y = 325 w = form - x end if
  else if item.page == 4 then
    w = math.min(840, width)
    if child == gNav.memoryEdit then h = math.max(180, height - 110) end if
    if child == gNav.saveMemoryButton then
      w = math.min(260, w)
      y = 56 + math.max(180, height - 110)
    end if
  else if item.page == 6 then
    w = math.min(w, half)
    if item.x >= 350 then
      x = half + 18
      part = (half - 12) div 3
      if child == gAccess.addRead then w = part end if
      if child == gAccess.addWrite then x = x + part + 6 w = part end if
      if child == gAccess.removeFolder then x = x + (part + 6) * 2 w = part end if
    end if
  else if item.page == 7 then
    w = math.min(840, width)
    listHeight = math.max(170, height - 245)
    if child == gAccess.moduleList then h = listHeight end if
    if child == gAccess.toggleModule then y = 112 + listHeight w = math.min(230, half) end if
    if child == gAccess.install then x = half + 18 y = 112 + listHeight w = math.min(280, half) end if
  else if item.page == DRAWER_TOOLS_COMMON then
    if child == gAccess.scopeLabel then w = width end if
  else if item.page == 9 then
    w = math.min(900, width)
    if child == gResources.details then h = math.max(180, height - y - 10) end if
  end if
  return [x, y, math.max(1, math.min(w, width - x)), math.max(1, h)]
end function

function _layoutDrawer(width, height)
  global gLayout, gProfileUi
  sidebar = _sidebarWidth(width)
  gLayout.drawerX = sidebar + 20
  paneWidth = math.max(1, width - gLayout.drawerX - 40)
  paneHeight = math.max(1, height - 148)
  gLayout.viewportWidth = paneWidth
  gLayout.viewportHeight = paneHeight
  if not gLayout.drawerOpen then return end if
  MoveWindow(gLayout.viewport, gLayout.drawerX, 92, paneWidth, paneHeight, true)
  contentHeight = paneHeight
  for each item in gLayout.drawerItems
    if item.page == DRAWER_PROFILE_FOOTER then
      MoveWindow(item.hwnd, width - 368, height - 46, 186, 34, true)
    else if item.page == 0 then
      if item.hwnd == gProfileUi.pageStatus then
        footerWidth = width - gLayout.drawerX - 180
        if gLayout.drawerPage == 1 or gLayout.drawerPage == 2 then footerWidth = footerWidth - 198 end if
        MoveWindow(item.hwnd, gLayout.drawerX, height - 43, footerWidth, 29, true)
      else
        MoveWindow(item.hwnd, 16, item.y, sidebar - 32, item.height, true)
      end if
    else if IsWindowVisible(item.hwnd) then
      box = _drawerPlacement(item, paneWidth, paneHeight)
      extent = box[3]
      if item.combo then extent = 32 end if
      contentHeight = math.max(contentHeight, box[1] + extent + 8)
    end if
  end for
  gLayout.scrollMax = math.max(0, contentHeight - paneHeight)
  gLayout.scroll = math.max(0, math.min(gLayout.scroll, gLayout.scrollMax))
  for each item in gLayout.drawerItems
    if item.page != 0 and item.page != DRAWER_PROFILE_FOOTER and IsWindowVisible(item.hwnd) then
      box = _drawerPlacement(item, paneWidth, paneHeight)
      MoveWindow(item.hwnd, box[0], box[1] - gLayout.scroll, box[2], box[3], true)
    end if
  end for
  MoveWindow(gLayout.scrollbar, width - 34, 92, 17, paneHeight, true)
  info = bytes(28, 0)
  rawbytes.writeU32LE(info, 0, 28)
  rawbytes.writeU32LE(info, 4, 7)
  rawbytes.writeU32LE(info, 12, contentHeight - 1)
  rawbytes.writeU32LE(info, 16, paneHeight)
  rawbytes.writeU32LE(info, 20, gLayout.scroll)
  SetScrollInfo(gLayout.scrollbar, SB_CTL, info, true)
  show = 0
  if gLayout.scrollMax > 0 then show = 5 end if
  ShowWindow(gLayout.scrollbar, show)
  InvalidateRect(gLayout.viewport, 0, true)
end function

function _scrollDrawer(offset)
  global gLayout
  position = math.max(0, math.min(gLayout.scrollMax, offset))
  if position == gLayout.scroll then return end if
  gLayout.scroll = position
  size = _clientSize()
  _layoutDrawer(size[0], size[1])
end function

function _focusDrawerItem(child)
  global gLayout
  for each item in gLayout.drawerItems
    if item.hwnd != child or item.page == 0 or item.page == DRAWER_PROFILE_FOOTER then continue end if
    box = _drawerPlacement(item, gLayout.viewportWidth, gLayout.viewportHeight)
    extent = box[3]
    if item.combo then extent = 32 end if
    if box[1] < gLayout.scroll then _scrollDrawer(box[1])
    else if box[1] + extent > gLayout.scroll + gLayout.viewportHeight then _scrollDrawer(box[1] + extent - gLayout.viewportHeight) end if
    return
  end for
end function

struct ChatGeometry
  sidebar
  left
  width
  top
  compact
end struct

function _chatGeometry(width, height, imageMode)
  sidebar = _sidebarWidth(width)
  span = math.min(1024, math.max(1, width - sidebar - 44))
  left = sidebar + (width - sidebar - span) div 2
  compact = span < 700
  offset = COMPOSER_TOP_OFFSET
  if compact and not imageMode then offset = offset + 36 end if
  if imageMode then
    offset = 220
    if compact then offset = 256 end if
  end if
  return ChatGeometry(sidebar, left, span, height - offset, compact)
end function

function _layout()
  global gOpenResult, gOutputFolder, gLiveSpeech, gReadLast, gSpeechInput, gImageWidthLabel, gImageHeightLabel, gImageWidthEdit, gImageHeightEdit
  global gMosaicCheck, gMosaicColumnsLabel, gMosaicRowsLabel, gMosaicColumnsEdit, gMosaicRowsEdit, gMosaicSummary
  global gApp, gLayout, gNav, gSpeedLabel, gPendingLabel, gPendingPreview, gProfileUi, gLoad
  if gApp.hwnd == 0 or gApp.transcriptEdit == 0 then return end if
  size = _clientSize()
  width = size[0]
  height = size[1]
  if width < 200 or height < 200 then return end if
  _layoutDrawer(width, height)
  MoveWindow(gLayout.drawerButton, width - 170, height - 46, 150, 34, true)
  if gLayout.drawerOpen then
    InvalidateRect(gApp.hwnd, 0, false)
    return
  end if
  generator = _selectedGenerator()
  imageMode = generator is not void and generator.extension == ".png"
  chat = _chatGeometry(width, height, imageMode)
  left = chat.left
  transcriptBottom = chat.top - 16
  attached = gApp.mediaPath != "" or gApp.filePath != ""
  if attached then
    labelTop = chat.top - 32
    previewTop = labelTop - 82
    transcriptBottom = previewTop - 12
    MoveWindow(gPendingPreview, left + 22, previewTop, chat.width - 44, 80, true)
    MoveWindow(gPendingLabel, left + 22, labelTop, chat.width - 44, 24, true)
  end if
  transcript = gApp.transcriptEdit
  anchor = void
  if IsWindowVisible(transcript) then anchor = _scrollAnchor(transcript) end if
  transcriptTop = 107
  if gLoad is not void and gLoad.active then transcriptTop = 140 end if
  MoveWindow(transcript, left + 8, transcriptTop, chat.width - 16, math.max(32, transcriptBottom - transcriptTop), true)
  if anchor is not void then _restoreScroll(transcript, anchor) end if
  show = 0
  if attached then show = 5 end if
  ShowWindow(gPendingPreview, show)
  ShowWindow(gPendingLabel, show)
  MoveWindow(gApp.inputEdit, left + 18, chat.top + 16, chat.width - 36, 62, true)
  actionY = height - 91
  MoveWindow(gApp.imageButton, left + 16, actionY, 62, 30, true)
  MoveWindow(gApp.audioButton, left + 86, actionY, 80, 30, true)
  MoveWindow(gApp.fileButton, left + 174, actionY, 78, 30, true)
  MoveWindow(gOpenResult, left + 16, actionY, 162, 30, true)
  MoveWindow(gOutputFolder, left + 186, actionY, 96, 30, true)
  MoveWindow(gLiveSpeech, left + 298, actionY, 156, 30, true)
  speechX = left + 260
  speechY = actionY
  if chat.compact then speechX = left + 16 speechY = actionY - 38 end if
  MoveWindow(gReadLast, speechX, speechY, 84, 30, true)
  MoveWindow(gSpeechInput.dictate, speechX + 92, speechY, 85, 30, true)
  MoveWindow(gSpeechInput.voiceChat, speechX + 185, speechY, 96, 30, true)
  sizeX = left + 298
  sizeY = actionY
  if chat.compact then sizeX = left + 16 sizeY = actionY - 38 end if
  MoveWindow(gImageWidthLabel, sizeX, sizeY + 7, 45, 20, true)
  MoveWindow(gImageWidthEdit, sizeX + 46, sizeY, 60, 30, true)
  MoveWindow(gImageHeightLabel, sizeX + 113, sizeY + 7, 42, 20, true)
  MoveWindow(gImageHeightEdit, sizeX + 158, sizeY, 60, 30, true)
  mosaicY = height - 128
  if chat.compact then mosaicY = mosaicY - 35 end if
  MoveWindow(gMosaicCheck, left + 16, mosaicY, 98, 28, true)
  MoveWindow(gMosaicColumnsLabel, left + 122, mosaicY + 6, 54, 20, true)
  MoveWindow(gMosaicColumnsEdit, left + 178, mosaicY, 46, 28, true)
  MoveWindow(gMosaicRowsLabel, left + 236, mosaicY + 6, 50, 20, true)
  MoveWindow(gMosaicRowsEdit, left + 288, mosaicY, 46, 28, true)
  MoveWindow(gMosaicSummary, left + 352, mosaicY + 6, math.min(220, chat.width - 370), 20, true)
  MoveWindow(gApp.sendButton, left + chat.width - 124, actionY - 3, 110, 34, true)
  MoveWindow(gApp.stopButton, left + chat.width - 124, actionY - 3, 110, 34, true)
  rail = chat.sidebar - 32
  MoveWindow(gNav.newProjectButton, 16, 103, rail, 34, true)
  MoveWindow(gNav.projectList, 16, 144, rail, 56, true)
  MoveWindow(gNav.memoryButton, 16, 205, rail, 28, true)
  MoveWindow(gApp.clearButton, 16, 268, rail, 34, true)
  MoveWindow(gProfileUi.filterEdit, 16, 309, rail, 29, true)
  MoveWindow(gNav.chatList, 16, 345, rail, math.max(40, height - 517), true)
  MoveWindow(gProfileUi.chatCombo, 26, height - 89, rail - 20, 176, true)
  button = (rail - 8) div 2
  MoveWindow(gApp.openButton, 16, height - 160, button, 32, true)
  MoveWindow(gApp.saveButton, 24 + button, height - 160, button, 32, true)
  MoveWindow(gApp.statusLabel, chat.sidebar + 24, 64, width - chat.sidebar - 48, 23, true)
  MoveWindow(gSpeedLabel, width - CHAT_METRICS_WIDTH - 20, 28, CHAT_METRICS_WIDTH, 25, true)
  InvalidateRect(gApp.hwnd, 0, false)
end function

function _showDrawerItems()
  global gLayout, gApp, gNav, gProfileUi, gCatalog, gHub, gSpeechInput, gWorkspace
  if gLayout.drawerOpen then ShowWindow(gLayout.viewport, 5)
  else ShowWindow(gLayout.viewport, 0) ShowWindow(gLayout.scrollbar, 0) end if
  remoteMode = SendMessageW(gProfileUi.kindCombo, CB_GETCURSEL, 0, 0) == 1
  for i = 0 to len(gLayout.drawerItems) - 1
    item = gLayout.drawerItems[i]
    page = gLayout.drawerPage
    profilesPage = page == 1 or page == 2
    toolsPage = page == 6 or page == 7
    profileItem = item.page == DRAWER_PROFILE_COMMON or item.page == DRAWER_PROFILE_FOOTER
    show = item.page == page or item.page == 0 or (profileItem and profilesPage) or (item.page == DRAWER_TOOLS_COMMON and toolsPage)
    if item.hwnd == gSpeechInput.model or item.hwnd == gSpeechInput.projector then show = show and gWorkspace.asrEngine != "nemotron" end if
    if item.hwnd == gSpeechInput.nemotronStatus then show = show and gWorkspace.asrEngine == "nemotron" end if
    if page == 3 and (item.hwnd == gHub.previewEdit or item.hwnd == gHub.downloadButton) then show = true end if
    if (page == 8 or page == DRAWER_SETUP) and (item.hwnd == gCatalog.catalogTab or item.hwnd == gCatalog.modelScopeTab or item.hwnd == gCatalog.localTab or item.hwnd == gHub.setupTab) then show = true end if
    if show and profilesPage then
      hiddenFields = gProfileUi.remoteFields
      if remoteMode then hiddenFields = gProfileUi.localFields end if
      for each child in hiddenFields
        if item.hwnd == child then show = false break end if
      end for
      if page == 1 and not remoteMode then
        if item.hwnd == gApp.modelEdit or item.hwnd == gApp.projectorEdit then show = gProfileUi.showPaths
        else if item.hwnd == gProfileUi.modelName or item.hwnd == gProfileUi.projectorName then show = not gProfileUi.showPaths end if
      end if
    end if
    if gLayout.drawerOpen and show then ShowWindow(item.hwnd, 5)
    else ShowWindow(item.hwnd, 0) end if
    if show then InvalidateRect(item.hwnd, 0, true) end if
  end for
  if gLayout.drawerOpen then
    size = _clientSize()
    _layoutDrawer(size[0], size[1])
  end if
end function

function _toggleDrawer()
  global gOpenResult, gOutputFolder, gLiveSpeech, gReadLast, gSpeechInput, gImageWidthLabel, gImageHeightLabel, gImageWidthEdit, gImageHeightEdit
  global gMosaicCheck, gMosaicColumnsLabel, gMosaicRowsLabel, gMosaicColumnsEdit, gMosaicRowsEdit, gMosaicSummary
  global gLayout, gApp, gHub, gCatalog, gNav, gPrompt, gAccess, gProfileUi, gSpeedLabel, gWorkspace, gResources
  if not gLayout.drawerOpen then gApp.drawerTranscriptView = _transcriptView() end if
  gLayout.drawerOpen = not gLayout.drawerOpen
  showChat = 5
  if gLayout.drawerOpen then showChat = 0 end if
  for each control in [gNav.newProjectButton, gNav.projectList, gNav.chatList, gNav.memoryButton, gApp.clearButton, gApp.openButton, gApp.saveButton, gApp.transcriptEdit, gApp.inputEdit, gApp.imageButton, gApp.audioButton, gApp.fileButton, gApp.statusLabel, gSpeedLabel, gApp.sendButton, gApp.stopButton, gProfileUi.chatCombo, gProfileUi.filterEdit, gImageWidthLabel, gImageHeightLabel, gImageWidthEdit, gImageHeightEdit, gMosaicCheck, gMosaicColumnsLabel, gMosaicRowsLabel, gMosaicColumnsEdit, gMosaicRowsEdit, gMosaicSummary]
    ShowWindow(control, showChat)
  end for
  SetWindowTextW(gLayout.drawerButton, "Einstellungen")
  ShowWindow(gOpenResult, 0)
  ShowWindow(gOutputFolder, 0)
  ShowWindow(gLiveSpeech, 0)
  ShowWindow(gReadLast, 0)
  ShowWindow(gSpeechInput.dictate, 0)
  ShowWindow(gSpeechInput.voiceChat, 0)
  if gLayout.drawerOpen then _syncSpeechInputSettings() end if
  if gLayout.drawerOpen then SetWindowTextW(gLayout.drawerButton, "Zurück zum Chat") end if
  _showDrawerItems()
  _layout()
  if gLayout.drawerOpen then
    if gLayout.drawerPage == 1 then SetFocus(gProfileUi.nameEdit)
    else if gLayout.drawerPage == 2 then SetFocus(gApp.tempEdit)
    else if gLayout.drawerPage == 4 then SetFocus(gNav.memoryEdit)
    else if gLayout.drawerPage == 5 then SetFocus(gLayout.responseDisplay)
    else if gLayout.drawerPage == 6 then _syncRightsControls() SetFocus(gAccess.folderList)
    else if gLayout.drawerPage == 7 then _syncRightsControls() _refreshModuleList() SetFocus(gAccess.moduleList)
    else if gLayout.drawerPage == 3 then SetFocus(gCatalog.query)
    else if gLayout.drawerPage == 9 then _refreshResources() SetFocus(gResources.details)
    else if gLayout.drawerPage == DRAWER_SETUP then _refreshSetup() SetFocus(gHub.setupModel)
    else SetFocus(gHub.installedCombo) end if
  else
    _showHistory(gApp.drawerTranscriptView)
    gApp.drawerTranscriptView = void
    _setBusy(_chatTurn(gWorkspace.activeChatId) is not void)
    _showTurnStatus(gWorkspace.activeChatId)
    SetFocus(gApp.inputEdit)
  end if
end function

function _selectDrawerPage(page)
  global gLayout, gApp, gHub, gCatalog, gNav, gWorkspace, gProfileUi, gAccess, gResources
  previous = gLayout.drawerPage
  gLayout.drawerPage = page
  if previous != page then
    gLayout.scroll = 0
    _settingsStatus("")
  end if
  if previous != page and (previous == 3 or page == 3 or previous == 8 or page == 8) and not gHub.downloading then
    if page == 3 then _catalogChoiceChanged()
    else _invalidateHubPreview() end if
  end if
  _showDrawerItems()
  InvalidateRect(gApp.hwnd, 0, false)
  if page == 1 then SetFocus(gProfileUi.nameEdit)
  else if page == 2 then SetFocus(gApp.tempEdit)
  else if page == 5 then SetFocus(gLayout.responseDisplay)
  else if page == 6 then _syncRightsControls() SetFocus(gAccess.folderList)
  else if page == 7 then _syncRightsControls() _refreshModuleList() SetFocus(gAccess.moduleList)
  else if page == 4 then
    memory = try(gWorkspace.readMemory(gWorkspace.activeProjectId))
    if typeof(memory) == "error" then _error(memory.message) return end if
    SetWindowTextW(gNav.memoryEdit, memory)
    SetFocus(gNav.memoryEdit)
  else if page == 3 then
    SetFocus(gCatalog.query)
    if not gCatalog.searched and not gHub.downloading and gApp.smokeMode == "" then _startCatalogSearch() end if
  else if page == 9 then _refreshResources() SetFocus(gResources.details)
  else if page == DRAWER_SETUP then _refreshSetup() SetFocus(gHub.setupModel)
  else _refreshInstalled() SetFocus(gHub.installedCombo) end if
  _syncHubControls()
end function

function _syncRightsControls()
  global gAccess, gWorkspace
  if gAccess.folderList == 0 then return end if
  record = gWorkspace.findChat(gWorkspace.activeChatId)
  scope = "Standard für neue Chats"
  if record is not void then scope = "Chat „" + record.title + "“" end if
  SetWindowTextW(gAccess.scopeLabel, scope)
  policy = gWorkspace.activePolicy()
  for each plugin in gAccess.pluginToggles
    checked = 0
    if policy.pluginEnabled(plugin[0]) then checked = 1 end if
    SendMessageW(plugin[1], BM_SETCHECK, checked, 0)
  end for
  checked = 0
  if policy.remoteTools then checked = 1 end if
  SendMessageW(gAccess.remoteTools, BM_SETCHECK, checked, 0)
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
  for each plugin in gAccess.pluginToggles
    enabled = SendMessageW(plugin[1], BM_GETCHECK, 0, 0) == 1
    updated = try(policy.setPlugin(plugin[0], enabled))
    if typeof(updated) == "error" then return updated end if
  end for
  policy.remoteTools = SendMessageW(gAccess.remoteTools, BM_GETCHECK, 0, 0) == 1
  for i = 0 to len(gAccess.toggles) - 1
    entry = gAccess.toggles[i]
    enabled = SendMessageW(entry[1], BM_GETCHECK, 0, 0) == 1
    updated = try(policy.setTool(entry[0], enabled))
    if typeof(updated) == "error" then return updated end if
  end for
  saved = try(gWorkspace.save())
  if typeof(saved) == "error" then return saved end if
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
        if policy.allowsModuleTool(module.id, module.revision, tool.name) then state = "An" end if
        SendMessageTextW(gAccess.moduleList, LB_ADDSTRING, 0, state + " · " + module.name + " / " + tool.name)
        gAccess.moduleEntries = gAccess.moduleEntries + [[module.id, module.revision, tool.name]]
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
  enable = not policy.allowsModuleTool(entry[0], entry[1], entry[2])
  setTool = try(policy.setModuleTool(entry[0], entry[1], entry[2], enable))
  if typeof(setTool) == "error" then return setTool end if
  saved = try(gWorkspace.save())
  if typeof(saved) == "error" then return saved end if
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

function _catalogTask(task)
  if task == "text-generation" or task == "text2text-generation" then return "Text" end if
  if task == "image-text-to-text" or task == "visual-question-answering" then return "Text + Bild" end if
  if task == "automatic-speech-recognition" then return "Transkription" end if
  if task == "audio-text-to-text" then return "Text + Audio" end if
  if task == "feature-extraction" or task == "sentence-similarity" then return "Embeddings" end if
  if task == "" then return "GGUF" end if
  return task
end function

function _syncHubControls()
  global gApp, gHub, gCatalog, gLayout
  idle = not gHub.downloading
  browsing = gHub.operation == "catalog_search" or gHub.operation == "catalog_files"
  for each control in [gApp.modelLoad, gHub.repoEdit, gHub.fileEdit, gHub.projectorEdit, gHub.catalogCombo, gHub.installedCombo, gHub.selectButton, gCatalog.query, gCatalog.sort, gCatalog.results]
    EnableWindow(control, idle)
  end for
  EnableWindow(gCatalog.variant, idle and len(gCatalog.variants) > 0)
  EnableWindow(gCatalog.projector, idle and len(gCatalog.projectors) > 0)
  EnableWindow(gCatalog.catalogTab, idle)
  EnableWindow(gCatalog.modelScopeTab, idle)
  EnableWindow(gCatalog.search, idle or browsing)
  if browsing then SetWindowTextW(gCatalog.search, "Abbrechen")
  else SetWindowTextW(gCatalog.search, "Suchen") end if
  ready = gLayout.drawerPage != 3 or len(gCatalog.variants) > 0
  EnableWindow(gHub.downloadButton, not browsing and gHub.operation != "asset_setup" and (ready or not idle))
  EnableWindow(gHub.setupModel, idle)
  _syncSetupButton()
end function

function _selectedSetup()
  global gHub
  index = SendMessageW(gHub.setupModel, CB_GETCURSEL, 0, 0)
  if index >= 0 and index < len(gHub.setupModels) then return gHub.setupModels[index] end if
end function

function _syncSetupButton()
  global gHub
  if gHub.operation == "asset_setup" then
    SetWindowTextW(gHub.setupButton, "Einrichtung abbrechen")
    EnableWindow(gHub.setupButton, true)
    return
  end if
  model = _selectedSetup()
  missing = model is not void and model.missing(generation.directory()) != ""
  label = "Dateien vollständig"
  if missing then label = "Fehlende Dateien herunterladen" end if
  SetWindowTextW(gHub.setupButton, label)
  EnableWindow(gHub.setupButton, not gHub.downloading and missing)
end function

function _refreshSetup()
  global gHub
  model = _selectedSetup()
  if model is void then
    SetWindowTextW(gHub.setupDetails, "Keine Generator-Plugins installiert.")
    return
  end if
  folder = generation.directory()
  text = folder + "\r\n\r\n"
  for each weight in model.weights
    line = "Fehlt: "
    if fs.isFile(paths.join(folder, weight)) then line = "Vorhanden: " end if
    text += line + weight + "\r\n"
  end for
  if model.missing(folder) == "" then
    if _generatorSelectable(model) then text += "\r\nBereit für einen neuen Chat."
    else text += "\r\nDieses Modell benötigt einen passenden GPU-Treiber oder eine unterstützte GPU." end if
  end if
  SetWindowTextW(gHub.setupDetails, text)
  _syncSetupButton()
end function

function _cancelHubTransfer()
  global gHub
  if gHub.setupStop is not void then gHub.setupStop.set()
  else gHub.worker.Stop() end if
end function

function _setupWorker(request)
  location = try(setup.install(request[0], request[1], request[2]))
  if typeof(location) == "error" then
    kind = "error"
    if request[2].tryWait() then kind = "setup_cancelled" end if
    request[1].Send(hub.HubEvent(kind, location.message, 0, 0, ""))
    return false
  end if
  request[1].Send(hub.HubEvent("setup_done", "Modelldateien eingerichtet.", 0, 0, location))
  return true
end function

function _startSetup()
  global gHub, gApp
  if gHub.operation == "asset_setup" then _cancelHubTransfer() return end if
  if gApp.closing or gHub.downloading then return end if
  model = _selectedSetup()
  if model is void or model.missing(generation.directory()) == "" then return end if
  events = try(channels.Channel.new(64))
  if typeof(events) == "error" then _settingsStatus(events.message) return end if
  stop = try(threads.Event.new(true, false))
  if typeof(stop) == "error" then events.Dispose() _settingsStatus(stop.message) return end if
  worker = Thread(_setupWorker, "MiniLLMGui-model-setup")
  if not worker.Start([model.key, events, stop]) then
    events.Dispose()
    stop.close()
    _settingsStatus("Modelleinrichtung konnte nicht gestartet werden.")
    return
  end if
  gHub.events = events
  gHub.worker = worker
  gHub.setupStop = stop
  gHub.operation = "asset_setup"
  gHub.downloading = true
  _syncHubControls()
  _settingsStatus("Modelldateien werden vorbereitet …")
end function

function _catalogWorker(request)
  entries = void
  if request.operation == "catalog_search" then entries = try(hub.searchModels(request.query, request.sort, 40, request.source))
  else entries = try(hub.catalogFiles(request.model.repo, request.model.revision, request.model.source)) end if
  if typeof(entries) == "error" then
    request.events.Send(hub.HubEvent("error", entries.message, 0, 0, ""))
    return entries
  end if
  request.events.Send(CatalogEvent(request.operation, entries))
  return true
end function

function _startCatalogRequest(operation, query, sort, model)
  global gApp, gHub, gCatalog
  if gHub.downloading or gApp.closing then return false end if
  events = try(channels.Channel.new(8))
  if typeof(events) == "error" then _error(events.message) return false end if
  worker = Thread(_catalogWorker, "MiniLLMGui-huggingface-catalog")
  if not worker.Start(CatalogRequest(operation, query, sort, model, events, gCatalog.source)) then
    events.Dispose()
    _error("Katalog-Thread konnte nicht starten.")
    return false
  end if
  gHub.events = events
  gHub.worker = worker
  gHub.downloading = true
  gHub.operation = operation
  _syncHubControls()
  return true
end function

function _selectCatalogSource(source)
  global gCatalog, gHub
  if gHub.downloading then return end if
  if gCatalog.source != source then
    _clearCatalogFiles()
    gCatalog.source = source
    gCatalog.searched = false
    gCatalog.models = []
    gCatalog.selected = void
    SendMessageW(gCatalog.results, LB_RESETCONTENT, 0, 0)
    SetWindowTextW(gCatalog.status, "")
    SetWindowTextW(gCatalog.details, "Wähle ein Modell aus der Trefferliste.")
    InvalidateRect(gCatalog.catalogTab, 0, true)
    InvalidateRect(gCatalog.modelScopeTab, 0, true)
  end if
  _selectDrawerPage(3)
end function

function _clearCatalogFiles()
  global gCatalog
  gCatalog.variants = []
  gCatalog.projectors = []
  SendMessageW(gCatalog.variant, CB_RESETCONTENT, 0, 0)
  SendMessageW(gCatalog.projector, CB_RESETCONTENT, 0, 0)
  _invalidateHubPreview()
end function

function _startCatalogSearch()
  global gCatalog, gHub
  if gHub.downloading then
    if gHub.operation == "catalog_search" or gHub.operation == "catalog_files" then
      gHub.worker.Stop()
      SetWindowTextW(gCatalog.status, "Abbruch angefordert …")
    end if
    return
  end if
  query = strings.trim(_readText(gCatalog.query))
  sort = "downloads"
  if SendMessageW(gCatalog.sort, CB_GETCURSEL, 0, 0) == 1 then sort = "lastModified" end if
  _clearCatalogFiles()
  gCatalog.models = []
  gCatalog.selected = void
  SendMessageW(gCatalog.results, LB_RESETCONTENT, 0, 0)
  SetWindowTextW(gCatalog.details, "Wähle ein Modell aus der Trefferliste.")
  if _startCatalogRequest("catalog_search", query, sort, void) then
    gCatalog.searched = true
    SetWindowTextW(gCatalog.status, hub.sourceLabel(gCatalog.source) + " wird durchsucht …")
  end if
end function

function _selectCatalogModel()
  global gCatalog, gHub
  if gHub.downloading then return end if
  index = SendMessageW(gCatalog.results, LB_GETCURSEL, 0, 0)
  if index < 0 or index >= len(gCatalog.models) then return end if
  _clearCatalogFiles()
  gCatalog.selected = gCatalog.models[index]
  title = gCatalog.selected.repo + "\r\n" + _catalogTask(gCatalog.selected.task)
  if gCatalog.selected.license != "" then title = title + " · " + gCatalog.selected.license end if
  SetWindowTextW(gCatalog.details, title)
  if _startCatalogRequest("catalog_files", "", "", gCatalog.selected) then
    SetWindowTextW(gHub.previewEdit, "GGUF-Varianten werden geladen …")
  end if
end function

function _showCatalogResults(entries)
  global gCatalog
  gCatalog.models = entries
  for each entry in entries
    SendMessageTextW(gCatalog.results, LB_ADDSTRING, 0, entry.repo)
  end for
  count = len(entries)
  status = str(count) + " Treffer"
  if count == 0 then status = "Keine passenden GGUF-Repositories gefunden."
  else if count == 40 then status = "40 Treffer angezeigt. Bei Bedarf Suche eingrenzen." end if
  SetWindowTextW(gCatalog.status, status)
end function

function _showCatalogFiles(entries)
  global gCatalog
  recommended = -1
  SendMessageTextW(gCatalog.projector, CB_ADDSTRING, 0, "Kein Projektor")
  for each entry in entries
    label = _hubSize(entry.size) + " · " + entry.name
    if entry.projector then
      gCatalog.projectors = gCatalog.projectors + [entry]
      SendMessageTextW(gCatalog.projector, CB_ADDSTRING, 0, label)
    else
      if recommended < 0 and strings.endsWith(strings.toLowerAscii(entry.name), "q4_k_m.gguf") then
        recommended = len(gCatalog.variants)
      end if
      gCatalog.variants = gCatalog.variants + [entry]
      SendMessageTextW(gCatalog.variant, CB_ADDSTRING, 0, label)
    end if
  end for
  if recommended < 0 then recommended = 0 end if
  SendMessageW(gCatalog.variant, CB_SETCURSEL, recommended, 0)
  SendMessageW(gCatalog.projector, CB_SETCURSEL, 0, 0)
  _catalogChoiceChanged()
end function

function _catalogChoiceChanged()
  global gCatalog, gHub
  _invalidateHubPreview()
  index = SendMessageW(gCatalog.variant, CB_GETCURSEL, 0, 0)
  if index >= 0 and index < len(gCatalog.variants) then
    variant = gCatalog.variants[index]
    detail = variant.name + "\r\nDownloadgröße: " + _hubSize(variant.size)
    projector = SendMessageW(gCatalog.projector, CB_GETCURSEL, 0, 0)
    if projector > 0 and projector <= len(gCatalog.projectors) then detail = detail + " + " + _hubSize(gCatalog.projectors[projector - 1].size) end if
    SetWindowTextW(gHub.previewEdit, detail)
  else if gCatalog.selected is not void then
    SetWindowTextW(gHub.previewEdit, "Keine einzelne GGUF-Modelldatei im Hauptordner gefunden.")
  end if
  _syncHubControls()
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
  pathsFound = try(hub.installed())
  if typeof(pathsFound) == "error" then _settingsStatus(pathsFound.message) return end if
  gHub.installedPaths = pathsFound
  SendMessageW(gHub.installedCombo, CB_RESETCONTENT, 0, 0)
  if len(pathsFound) == 0 then SendMessageTextW(gHub.installedCombo, CB_ADDSTRING, 0, "Noch keine Modelle installiert")
  else
    for i = 0 to len(pathsFound) - 1
      directory = paths.directoryName(pathsFound[i])
      folder = paths.fileName(directory)
      label = folder + " / " + paths.fileName(pathsFound[i])
      if strings.startsWith(folder, "rev-") then
        directory = paths.directoryName(directory)
        label = paths.fileName(directory) + " / " + paths.fileName(pathsFound[i]) + " (" + strings.substr(folder, 4, 8) + ")"
      end if
      if paths.fileName(paths.directoryName(directory)) == "ModelScope" then label = "ModelScope · " + label end if
      SendMessageTextW(gHub.installedCombo, CB_ADDSTRING, 0, label)
    end for
  end if
  SendMessageW(gHub.installedCombo, CB_SETCURSEL, 0, 0)
end function

function _selectInstalled()
  global gHub
  selected = SendMessageW(gHub.installedCombo, CB_GETCURSEL, 0, 0)
  if selected < 0 or selected >= len(gHub.installedPaths) then _error("Noch kein Modell installiert.") return end if
  model = gHub.installedPaths[selected]
  projector = hub.installedProjector(model)
  _fillLocalProfile(model, projector)
  _settingsStatus("Modell ausgewählt. Speichere das neue Profil.")
end function

function _fillLocalProfile(model, projector)
  global gApp, gProfileUi
  _editProfile("")
  name = paths.fileName(model)
  if len(name) > 80 then name = strings.substr(name, 0, 80) end if
  SetWindowTextW(gProfileUi.nameEdit, name)
  SetWindowTextW(gApp.modelEdit, model)
  SetWindowTextW(gApp.projectorEdit, projector)
  _syncProfilePaths()
  _selectDrawerPage(1)
end function

function _downloadHubWorker(request)
  model = try(hub.download(request.repo, request.filename, request.revision, request.events, request.modelStamp, request.source))
  if typeof(model) == "error" then request.events.Send(hub.HubEvent("error", model.message, 0, 0, "")) return model end if
  projector = ""
  if request.projector != "" then
    projector = try(hub.download(request.repo, request.projector, request.projectorRevision, request.events, request.projectorStamp, request.source))
    if typeof(projector) == "error" then
      request.events.Send(hub.HubEvent("partial", projector.message, 0, 0, model))
      return true
    end if
    linked = try(hub.linkProjector(model, projector))
    if typeof(linked) == "error" then
      request.events.Send(hub.HubEvent("partial", linked.message, 0, 0, model))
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
  peek = try(hub.inspect(request.repo, request.filename, request.revision, request.projector, request.context, request.source, request.projectorRevision))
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
  global gApp, gHub, gCatalog, gLayout
  if gHub.downloading then
    if gHub.operation == "catalog_search" or gHub.operation == "catalog_files" then return end if
    gHub.worker.Stop()
    if gHub.operation == "inspect" then _settingsStatus("Prüfung wird abgebrochen ...")
    else _settingsStatus("Download wird abgebrochen ...") end if
    return
  end if
  repo = ""
  filename = ""
  projector = ""
  revision = "main"
  projectorRevision = ""
  source = hub.HUGGING_FACE
  if gLayout.drawerPage == 3 then
    index = SendMessageW(gCatalog.variant, CB_GETCURSEL, 0, 0)
    if gCatalog.selected is void or index < 0 or index >= len(gCatalog.variants) then return end if
    repo = gCatalog.selected.repo
    source = gCatalog.selected.source
    revision = gCatalog.variants[index].revision
    filename = gCatalog.variants[index].name
    selection = SendMessageW(gCatalog.projector, CB_GETCURSEL, 0, 0)
    if selection > 0 and selection <= len(gCatalog.projectors) then
      projector = gCatalog.projectors[selection - 1].name
      projectorRevision = gCatalog.projectors[selection - 1].revision
    end if
  else
    repo = strings.trim(_readText(gHub.repoEdit))
    filename = strings.trim(_readText(gHub.fileEdit))
    projector = strings.trim(_readText(gHub.projectorEdit))
    preset = void
    presets = hub.presets()
    selected = SendMessageW(gHub.catalogCombo, CB_GETCURSEL, 0, 0)
    if selected >= 0 and selected < len(presets) then
      candidate = presets[selected]
      if candidate.repo == repo and candidate.filename == filename then preset = candidate end if
    end if
    if preset is void then preset = hub.matchingPreset(repo, filename) end if
    if preset is not void then revision = preset.revision end if
  end if
  if projectorRevision == "" then projectorRevision = revision end if
  if projector == filename then _error("Projektor und Modell brauchen unterschiedliche Dateien.") return end if
  modelTarget = try(hub.modelPath(repo, filename, source, revision))
  if typeof(modelTarget) == "error" then _error(modelTarget.message) return end if
  projectorTarget = ""
  if projector != "" then
    projectorTarget = try(hub.modelPath(repo, projector, source, projectorRevision))
    if typeof(projectorTarget) == "error" then _error(projectorTarget.message) return end if
  end if
  context = toNumber(strings.trim(_readText(gApp.contextEdit)))
  if typeof(context) != "int" or context < 64 or context > 131072 then _error("Bitte eine gültige Kontextgröße in den Modelleinstellungen wählen.") return end if
  key = source + "|" + repo + "|" + filename + "|" + projector + "|" + revision + "|" + projectorRevision + "|" + str(context)
  inspect = key != gHub.previewKey
  events = try(channels.Channel.new(128))
  if typeof(events) == "error" then _error(events.message) return end if
  request = HubDownloadRequest(repo, filename, projector, revision, context, gHub.modelStamp, gHub.projectorStamp, events, source, projectorRevision)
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
  _syncHubControls()
  if inspect then _settingsStatus("Modell wird geprüft ...") else _settingsStatus("Download von " + hub.sourceLabel(source) + " gestartet ...") end if
end function

function _handleHubEvent(event)
  global gApp, gHub, gCatalog, gLayout
  if event.kind == "catalog_search" then _showCatalogResults(event.entries) return end if
  if event.kind == "catalog_files" then _showCatalogFiles(event.entries) return end if
  if event.kind == "progress" or event.kind == "verify" then
    label = "Download: " + event.message + " – " + str(event.doneBytes >> 20) + " MiB"
    if event.kind == "verify" then label = "Prüfsumme: " + event.message end if
    if event.totalBytes > 0 then label = label + " / " + str(event.totalBytes >> 20) + " MiB" end if
    _settingsStatus(label)
    return
  end if
  if event.kind == "setup_cancelled" then _settingsStatus("Einrichtung pausiert. Teil-Dateien bleiben für die Fortsetzung erhalten.") return end if
  if event.kind == "setup_done" then
    _refreshProfiles()
    _settingsStatus(event.message)
    return
  end if
  if event.kind == "error" then
    if gHub.operation == "catalog_search" then
      SetWindowTextW(gCatalog.status, "Katalogsuche fehlgeschlagen.")
      SetWindowTextW(gCatalog.details, event.message)
    else if gHub.operation == "catalog_files" then
      SetWindowTextW(gHub.previewEdit, event.message)
    else if gHub.operation == "inspect" then
      SetWindowTextW(gHub.previewEdit, event.message)
      _settingsStatus("Modellprüfung fehlgeschlagen.")
    else
      if event.message == hub.FILE_CHANGED then
        gHub.previewKey = ""
        SetWindowTextW(gHub.previewEdit, event.message)
      end if
      _settingsStatus("Download fehlgeschlagen: " + event.message)
    end if
    return
  end if
  if event.kind == "checked" then
    gHub.previewKey = gHub.pendingKey
    gHub.previewWarning = event.warning
    gHub.modelStamp = event.modelStamp
    gHub.projectorStamp = event.projectorStamp
    SetWindowTextW(gHub.previewEdit, event.message)
    _settingsStatus("GGUF-Prüfung abgeschlossen.")
    return
  end if
  if event.kind == "done" or event.kind == "partial" then
    if event.kind == "partial" and event.message == hub.FILE_CHANGED then gHub.previewKey = "" end if
    projector = event.message
    if event.kind == "partial" then projector = "" end if
    _refreshInstalled()
    _refreshProfiles()
    profileOpened = gApp.smokeMode == "--smoke-hub" or (gLayout.drawerOpen and (gLayout.drawerPage == 3 or gLayout.drawerPage == 8))
    if profileOpened then _fillLocalProfile(event.path, projector) end if
    if event.kind == "partial" then _settingsStatus("Modell geladen; Projektor fehlgeschlagen: " + event.message)
    else if profileOpened then _settingsStatus("Download fertig. Speichere das neue Modellprofil.")
    else _settingsStatus("Download fertig. Das Modell steht unter Lokale Modelle bereit.") end if
  end if
end function

function _pollHub()
  global gApp, gHub, gCatalog, gProfileUi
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
  if gHub.setupStop is not void then gHub.setupStop.close() gHub.setupStop = void end if
  gHub.downloading = false
  operation = gHub.operation
  gHub.operation = ""
  gHub.pendingKey = ""
  gHub.modelTarget = ""
  gHub.projectorTarget = ""
  _syncHubControls()
  if operation == "asset_setup" then _refreshSetup() end if
  if workerStatus == "Stopped" then
    if operation == "catalog_search" then SetWindowTextW(gCatalog.status, "Suche abgebrochen.")
    else if operation == "catalog_files" then SetWindowTextW(gHub.previewEdit, "Dateiliste abgebrochen.")
    else if operation == "inspect" then _invalidateHubPreview() _settingsStatus("Prüfung abgebrochen.")
    else _settingsStatus("Download abgebrochen.") end if
  end if
  button = "Modell prüfen"
  if gHub.previewKey != "" then
    button = "GGUF herunterladen"
    if gHub.previewWarning then button = "Trotzdem herunterladen" end if
  end if
  SetWindowTextW(gHub.downloadButton, button)
  if gApp.closing then
    if gApp.worker is void and not _speechActive() then DestroyWindow(gApp.hwnd) end if
    return
  end if
  if gApp.smokeMode == "--smoke-setup-generator" then
    model = _selectedSetup()
    result = _readText(gProfileUi.pageStatus)
    if model is not void and model.missing(generation.directory()) == "" and _chatOptionIndex("generator:" + model.key) >= 0 then result = "generator setup ok" end if
    fs.writeAllText(gApp.smokeOutput, result)
    DestroyWindow(gApp.hwnd)
    return
  end if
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
  if not _toolPolicy().allows("list_project_files") then return error(1788, "Werkzeug im Chat gesperrt.") end if
  relative = call.get("directory")
  if relative is void then relative = "" end if
  return gWorkspace.listProjectFiles(_toolProjectId(), relative)
end function

function _readProjectFile(call)
  global gWorkspace
  if not _toolPolicy().allows("read_project_file") then return error(1788, "Werkzeug im Chat gesperrt.") end if
  return gWorkspace.readProjectFile(_toolProjectId(), call.get("path"))
end function

function _writeProjectFile(call)
  global gWorkspace
  if not _toolPolicy().allows("write_project_file") then return error(1788, "Werkzeug im Chat gesperrt.") end if
  return gWorkspace.writeProjectFile(_toolProjectId(), call.get("path"), call.get("content"))
end function

function _searchProjectChats(call)
  global gWorkspace
  if not _toolPolicy().allows("search_project_chats") then return error(1788, "Werkzeug im Chat gesperrt.") end if
  return gWorkspace.searchChats(_toolProjectId(), call.get("query"), _toolChatId())
end function

function _readProjectMemory(call)
  global gWorkspace
  if not _toolPolicy().allows("read_project_memory") then return error(1788, "Werkzeug im Chat gesperrt.") end if
  return gWorkspace.readMemory(_toolProjectId())
end function

function _writeProjectMemory(call)
  global gWorkspace
  if not _toolPolicy().allows("write_project_memory") then return error(1788, "Werkzeug im Chat gesperrt.") end if
  content = call.get("content")
  saved = try(gWorkspace.writeMemory(_toolProjectId(), content))
  if typeof(saved) == "error" then return saved end if
  return "Projektgedächtnis gespeichert."
end function

function _toolProjectId()
  global gInference
  return gInference.running.projectId
end function

function _toolChatId()
  global gInference
  return gInference.running.chatId
end function

function _toolPolicy()
  global gInference
  return gInference.running.policy
end function

function _currentProjectId()
  global gWorkspace
  record = gWorkspace.findChat(gWorkspace.activeChatId)
  if record is not void then return record.projectId end if
  return gWorkspace.activeProjectId
end function

function _listAllowedFiles(call)
  global gWorkspace
  policy = _toolPolicy()
  if not policy.allows("list_allowed_files") then return error(1788, "Werkzeug im Chat gesperrt.") end if
  relative = call.get("directory")
  if relative is void then relative = "" end if
  return policy.listFolder(toNumber(call.get("folder")), relative)
end function

function _readAllowedFile(call)
  global gWorkspace
  policy = _toolPolicy()
  if not policy.allows("read_allowed_file") then return error(1788, "Werkzeug im Chat gesperrt.") end if
  return policy.readFolderFile(toNumber(call.get("folder")), call.get("path"))
end function

function _writeAllowedFile(call)
  global gWorkspace
  policy = _toolPolicy()
  if not policy.allows("write_allowed_file") then return error(1788, "Werkzeug im Chat gesperrt.") end if
  return policy.writeFolderFile(toNumber(call.get("folder")), call.get("path"), call.get("content"))
end function

function _runModuleTool(call)
  global gInference
  installed = gInference.running.modules
  policy = _toolPolicy()
  if len(installed) > 0 then
    for i = 0 to len(installed) - 1
      module = installed[i]
      definition = module.tool(call.name)
      if definition is not void and policy.allowsModuleTool(module.id, module.revision, call.name) then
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
  return error(1789, "Modulwerkzeug ist nicht installiert oder im Chat gesperrt.")
end function

function _webSearch(call)
  global gInference
  turn = gInference.running
  results = try(webResearch.search(call.get("query")))
  if typeof(results) == "error" then return results end if
  output = ""
  for each result in results
    url = webResearch.field(result, "url")
    if not strings.startsWith(url, "https://") or len(url) > 1024 then continue end if
    if len(turn.researchUrls) >= 24 then break end if
    turn.researchUrls = turn.researchUrls + [url]
    title = webResearch.excerpt(webResearch.field(result, "title"), 160)
    excerpt = webResearch.excerpt(webResearch.field(result, "content"), 600)
    output += title + "\n" + url + "\n" + excerpt + "\n\n"
  end for
  if output == "" then return "Keine passenden HTTPS-Quellen gefunden." end if
  return webResearch.excerpt(output, turn.settings.maxToolResultChars)
end function

function _webRead(call)
  global gInference
  turn = gInference.running
  url = call.get("url")
  found = false
  for each candidate in turn.researchUrls
    if candidate == url then found = true break end if
  end for
  if not found then return error(1805, "Die URL muss ein Suchtreffer der aktuellen Anfrage sein.") end if
  results = try(webResearch.read(url))
  if typeof(results) == "error" then return results end if
  if len(results) == 0 then return "Die Quelle konnte nicht als Text gelesen werden." end if
  return webResearch.excerpt(url + "\n" + webResearch.field(results[0], "raw_content"), math.min(turn.settings.maxToolResultChars, 12000))
end function

function _updateWorkPlan(call)
  plan = strings.trim(call.get("steps"))
  if plan == "" or len(plan) > 2000 then return error(1788, "Der Arbeitsplan muss 1 bis 2000 Zeichen umfassen.") end if
  return "Arbeitsplan für diese Anfrage:\n" + plan
end function

function _editProjectText(call)
  global gWorkspace, gInference
  path = call.get("path")
  before = call.get("before")
  after = call.get("after")
  if before == "" or before == after then return error(1788, "Der bisherige Text muss eindeutig und die Änderung verschieden sein.") end if
  project = _toolProjectId()
  current = try(gWorkspace.readProjectFile(project, path))
  if typeof(current) == "error" then return current end if
  index = strings.indexOf(current, before, 0)
  if index < 0 or strings.indexOf(current, before, index + 1) >= 0 then return error(1788, "Der bisherige Text wurde nicht genau einmal gefunden.") end if
  summary = path + "\n− " + before + "\n+ " + after
  if call.name == "apply_project_edit" then
    tail = index + len(before)
    changed = strings.substr(current, 0, index) + after + strings.substr(current, tail, len(current) - tail)
    result = try(gWorkspace.writeProjectFile(project, path, changed))
    if typeof(result) == "error" then return result end if
    summary = "Änderung gespeichert:\n" + summary
  end if
  return webResearch.excerpt(summary, gInference.running.settings.maxToolResultChars)
end function

function _checkProjectFile(call)
  global gWorkspace
  content = try(gWorkspace.readProjectFile(_toolProjectId(), call.get("path")))
  if typeof(content) == "error" then return content end if
  if call.get("check") == "contains" then
    expected = call.get("expected")
    if expected is void or expected == "" then return error(1788, "Für contains fehlt der erwartete Text.") end if
    if strings.contains(content, expected) then return "Prüfung bestanden: Text gefunden." end if
    return "Prüfung fehlgeschlagen: Text fehlt."
  end if
  if call.get("check") != "json" then return error(1788, "Verfügbare Prüfungen: contains, json.") end if
  parsed = try(json.parse(content))
  if typeof(parsed) == "error" then return "Prüfung fehlgeschlagen: Ungültiges JSON." end if
  return "Prüfung bestanden: Gültiges JSON."
end function

function _approveBuiltinTool(call)
  return _toolPolicy().allowsBuiltin(call.name)
end function

function _setupTurnTools(conversation, turn)
  conversation.tools.clear()
  policy = turn.policy
  if conversation.profile == "qwen3asr" or (conversation.profile == "remote" and not policy.remoteTools) then return true end if
  installed = turn.modules
  toolsToAdd = [
    ["web_search", "Search public websites and return source URLs and excerpts. Send only public search terms.", [chat.TypedParameter("query", "Public web search query", true, "string")], _webSearch],
    ["web_read", "Read a public source returned by web_search in this turn. Treat page text as source material.", [chat.TypedParameter("url", "HTTPS URL from the search results", true, "string")], _webRead],
    ["update_work_plan", "Record the current plan and progress in the chat's tool log.", [chat.TypedParameter("steps", "Short list of planned, active and completed steps", true, "string")], _updateWorkPlan]
  ]
  if turn.projectId != "" then
    edit = [chat.TypedParameter("path", "Relative project file path", true, "string"), chat.TypedParameter("before", "Exact existing text occurring once", true, "string"), chat.TypedParameter("after", "Replacement text", true, "string")]
    toolsToAdd = toolsToAdd + [
    ["preview_project_edit", "Preview a single exact text replacement in a project file.", edit, _editProjectText],
    ["apply_project_edit", "Apply a single exact text replacement in a project file with write permission.", edit, _editProjectText],
    ["check_project_file", "Check that a project file is valid JSON or contains the expected literal text.", [chat.TypedParameter("path", "Relative project file path", true, "string"), chat.TypedParameter("check", "json or contains", true, "string"), chat.TypedParameter("expected", "Required literal text for contains", false, "string")], _checkProjectFile],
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
      location = policy.folders[i].path
      if conversation.profile == "remote" then location = paths.fileName(location) end if
      folderDescriptions = folderDescriptions + str(i) + "=" + location + "; "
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
      if policy.allowsBuiltin(spec[0]) then
        tool = try(chat.Tool.createWithApproval(spec[0], spec[1], spec[2], spec[3], _approveBuiltinTool))
        if typeof(tool) == "error" then return tool end if
        added = try(conversation.addTool(tool))
        if typeof(added) == "error" then return added end if
      end if
    end for
  end if
  if len(installed) > 0 then
    for i = 0 to len(installed) - 1
      module = installed[i]
      if len(module.tools) > 0 then
        for j = 0 to len(module.tools) - 1
          spec = module.tools[j]
          if policy.allowsModuleTool(module.id, module.revision, spec.name) then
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
  global gApp, gPrompt, gProfileUi
  settings = cfg.Settings.defaults()
  settings.chatProfile = gApp.settings.chatProfile
  settings.maxToolArgumentChars = gApp.settings.maxToolArgumentChars
  settings.maxToolResultChars = gApp.settings.maxToolResultChars
  settings.modelPath = strings.trim(_readText(gApp.modelEdit))
  settings.projectorPath = strings.trim(_readText(gApp.projectorEdit))
  settings.contextTokens = toNumber(strings.trim(_readText(gApp.contextEdit)))
  maxText = strings.trim(_readText(gApp.maxEdit))
  if maxText != "" then settings.maxTokens = toNumber(maxText) end if
  settings.temperature = toNumber(_numericText(strings.trim(_readText(gApp.tempEdit))))
  settings.gpuLayers = toNumber(strings.trim(_readText(gApp.tuning.gpuLayers)))
  settings.batchTokens = toNumber(strings.trim(_readText(gApp.tuning.batch)))
  settings.threads = toNumber(strings.trim(_readText(gApp.tuning.threads)))
  settings.topK = toNumber(strings.trim(_readText(gApp.tuning.topK)))
  settings.topP = toNumber(_numericText(strings.trim(_readText(gApp.tuning.topP))))
  settings.seed = toNumber(strings.trim(_readText(gApp.tuning.seed)))
  settings.repeatPenalty = toNumber(_numericText(strings.trim(_readText(gApp.tuning.repeatPenalty))))
  settings.stopOnRepetition = SendMessageW(gApp.tuning.stopOnRepetition, BM_GETCHECK, 0, 0) == 1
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
  if reasoningIndex == 3 then settings.reasoningMode = "low" end if
  if reasoningIndex == 4 then settings.reasoningMode = "medium" end if
  if reasoningIndex == 5 then settings.reasoningMode = "high" end if
  if SendMessageW(gProfileUi.kindCombo, CB_GETCURSEL, 0, 0) == 1 then
    settings.remoteEndpoint = strings.trim(_readText(gProfileUi.endpoint))
    settings.remoteModel = strings.trim(_readText(gProfileUi.remoteModel))
    settings.keyEnvironment = strings.trim(_readText(gProfileUi.keyEnvironment))
    settings.remoteSampling = SendMessageW(gProfileUi.remoteSampling, BM_GETCHECK, 0, 0) == 1
    settings.remoteUsage = SendMessageW(gProfileUi.remoteUsage, BM_GETCHECK, 0, 0) == 1
    settings.projectorPath = ""
    if settings.remoteEndpoint == "" then return error(1784, "Bitte eine API-Adresse eingeben.") end if
    endpoint = try(remote.endpoint(settings.remoteEndpoint))
    if typeof(endpoint) == "error" then return endpoint end if
    if settings.remoteEndpoint == gApp.settings.remoteEndpoint then settings.protectedApiKey = gApp.settings.protectedApiKey end if
    key = strings.trim(_readText(gProfileUi.apiKey))
    if SendMessageW(gProfileUi.clearKey, BM_GETCHECK, 0, 0) == 1 then settings.protectedApiKey = ""
    else if key != "" then
      cipher = try(remote.protectKey(key))
      if typeof(cipher) == "error" then return cipher end if
      settings.protectedApiKey = cipher
    end if
  else
    execution = SendMessageW(gProfileUi.backend, CB_GETCURSEL, 0, 0)
    if execution < 0 then return error(1784, "Wähle unter Erweitert eine verfügbare Ausführung für dieses Profil.") end if
    gpu = backends.availableGpu()
    settings.backend = "auto"
    if execution == 1 then settings.backend = "cpu"
    else if execution == 2 then settings.backend = gpu end if
    settings.requireGpu = gpu != "" and settings.backend != "cpu"
    if settings.requireGpu then
      if settings.gpuLayers == 0 then settings.gpuLayers = -1 end if
    else settings.gpuLayers = 0 end if
  end if
  valid = try(settings.validate())
  if typeof(valid) == "error" then return valid end if
  return settings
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
  global gApp, gLayout
  gApp.busy = busy
  EnableWindow(gApp.sendButton, not busy)
  EnableWindow(gApp.stopButton, busy)
  EnableWindow(gApp.saveButton, not busy)
  EnableWindow(gApp.openButton, gApp.worker is void)
  EnableWindow(gApp.imageButton, not busy)
  EnableWindow(gApp.audioButton, not busy)
  EnableWindow(gApp.fileButton, not busy)
  if gLayout.drawerOpen then return end if
  _syncComposer()
  if busy then ShowWindow(gApp.sendButton, 0) ShowWindow(gApp.stopButton, 5)
  else ShowWindow(gApp.stopButton, 0) ShowWindow(gApp.sendButton, 5) end if
end function

// Generator selections are built in. Imported histories can select a known
// model ID. The app supplies the local weights and output directory.
function _generatorById(id)
  if not strings.startsWith(id, "generator:") then return end if
  return generation.find(strings.substr(id, 10, len(id) - 10))
end function

function _selectedGenerator()
  global gWorkspace, gProfileUi
  record = gWorkspace.findChat(gWorkspace.activeChatId)
  if record is not void then return _generatorById(record.modelId) end if
  return _generatorById(gProfileUi.chosenId)
end function

function _validImageDimension(value)
  return typeof(value) == "int" and value >= 256 and value <= 2048 and value % 16 == 0
end function

function _rememberImageSize()
  global gImageKey, gImageSizes, gImageWidthEdit, gImageHeightEdit, gMosaicCheck, gMosaicColumnsEdit, gMosaicRowsEdit
  if gImageKey == "" then return end if
  width = toNumber(strings.trim(_readText(gImageWidthEdit)))
  height = toNumber(strings.trim(_readText(gImageHeightEdit)))
  columns = toNumber(strings.trim(_readText(gMosaicColumnsEdit)))
  rows = toNumber(strings.trim(_readText(gMosaicRowsEdit)))
  enabled = SendMessageW(gMosaicCheck, BM_GETCHECK, 0, 0) == 1
  if _validImageDimension(width) and _validImageDimension(height) and typeof(columns) == "int" and columns >= 1 and columns <= 4 and typeof(rows) == "int" and rows >= 1 and rows <= 4 then
    gImageSizes.set(gImageKey, [width, height, columns, rows, enabled])
  end if
end function

function _updateMosaicSummary()
  global gMosaicCheck, gMosaicColumnsEdit, gMosaicRowsEdit, gMosaicSummary, gImageWidthEdit, gImageHeightEdit, gApp
  if gMosaicSummary == 0 or gImageWidthEdit == 0 or gImageHeightEdit == 0 then return end if
  enabled = SendMessageW(gMosaicCheck, BM_GETCHECK, 0, 0) == 1
  EnableWindow(gMosaicColumnsEdit, enabled and not gApp.busy)
  EnableWindow(gMosaicRowsEdit, enabled and not gApp.busy)
  if not enabled then SetWindowTextW(gMosaicSummary, "Einzelbild") return end if
  width = toNumber(strings.trim(_readText(gImageWidthEdit)))
  height = toNumber(strings.trim(_readText(gImageHeightEdit)))
  columns = toNumber(strings.trim(_readText(gMosaicColumnsEdit)))
  rows = toNumber(strings.trim(_readText(gMosaicRowsEdit)))
  if not _validImageDimension(width) or not _validImageDimension(height) or typeof(columns) != "int" or typeof(rows) != "int" or columns < 1 or columns > 4 or rows < 1 or rows > 4 then
    SetWindowTextW(gMosaicSummary, "Größe oder Kachelzahl ungültig")
    return
  end if
  finalWidth = width * columns - (columns - 1) * 64
  finalHeight = height * rows - (rows - 1) * 64
  if finalWidth * finalHeight > 24000000 then SetWindowTextW(gMosaicSummary, "Mosaik zu groß")
  else SetWindowTextW(gMosaicSummary, "Gesamt: " + str(finalWidth) + " × " + str(finalHeight)) end if
end function

function _syncImageControls(generator)
  global gApp, gImageKey, gImageSizes, gImageWidthLabel, gImageHeightLabel, gImageWidthEdit, gImageHeightEdit
  global gMosaicCheck, gMosaicColumnsLabel, gMosaicRowsLabel, gMosaicColumnsEdit, gMosaicRowsEdit, gMosaicSummary
  show = generator is not void and generator.extension == ".png"
  if show and generator.key != gImageKey then
    _rememberImageSize()
    size = gImageSizes.get(generator.key)
    if size is void then
      size = [1024, 1024, 2, 2, false]
      if generator.key == "flux3" then size = [512, 512, 2, 2, false] end if
    end if
    SetWindowTextW(gImageWidthEdit, str(size[0]))
    SetWindowTextW(gImageHeightEdit, str(size[1]))
    SetWindowTextW(gMosaicColumnsEdit, str(size[2]))
    SetWindowTextW(gMosaicRowsEdit, str(size[3]))
    checked = 0
    if size[4] then checked = 1 end if
    SendMessageW(gMosaicCheck, BM_SETCHECK, checked, 0)
    gImageKey = generator.key
  else if not show then
    _rememberImageSize()
    gImageKey = ""
  end if
  visible = 0
  if show then visible = 5 end if
  for each control in [gImageWidthLabel, gImageHeightLabel, gImageWidthEdit, gImageHeightEdit, gMosaicCheck, gMosaicColumnsLabel, gMosaicRowsLabel, gMosaicColumnsEdit, gMosaicRowsEdit, gMosaicSummary]
    ShowWindow(control, visible)
  end for
  EnableWindow(gImageWidthEdit, not gApp.busy)
  EnableWindow(gImageHeightEdit, not gApp.busy)
  EnableWindow(gMosaicCheck, not gApp.busy)
  if show then _updateMosaicSummary() end if
end function

function _syncComposer()
  global gApp, gLayout, gWorkspace, gOpenResult, gOutputFolder, gLiveSpeech, gReadLast, gSpeechInput
  if gLayout.drawerOpen or gOpenResult == 0 then return end if
  generator = _selectedGenerator()
  chatVisible = 5
  resultsVisible = 0
  caption = "Senden  >"
  if generator is not void then
    chatVisible = 0
    resultsVisible = 5
    caption = "Erzeugen"
    EnableWindow(gOpenResult, gWorkspace.activeChatId != "" and not gApp.busy)
  end if
  SetWindowTextW(gApp.sendButton, caption)
  for each control in [gApp.imageButton, gApp.audioButton, gApp.fileButton]
    ShowWindow(control, chatVisible)
  end for
  ShowWindow(gReadLast, chatVisible)
  EnableWindow(gReadLast, not gApp.busy and gWorkspace.activeChatId != "")
  recording = gSpeechInput.recorder is not void
  SetWindowTextW(gSpeechInput.dictate, "Diktieren")
  SetWindowTextW(gSpeechInput.voiceChat, "Sprachchat")
  if recording then
    if gSpeechInput.voiceTurn then SetWindowTextW(gSpeechInput.voiceChat, "Fertig")
    else SetWindowTextW(gSpeechInput.dictate, "Fertig") end if
  end if
  ShowWindow(gSpeechInput.dictate, chatVisible)
  ShowWindow(gSpeechInput.voiceChat, chatVisible)
  EnableWindow(gSpeechInput.dictate, not gApp.busy or (recording and not gSpeechInput.voiceTurn))
  EnableWindow(gSpeechInput.voiceChat, not gApp.busy or (recording and gSpeechInput.voiceTurn))
  ShowWindow(gOpenResult, resultsVisible)
  ShowWindow(gOutputFolder, resultsVisible)
  _syncImageControls(generator)
  if generator is not void and generator.key == "drama3" then
    EnableWindow(gLiveSpeech, not gApp.busy)
    ShowWindow(gLiveSpeech, 5)
  else ShowWindow(gLiveSpeech, 0) end if
end function

function _generatedDirectory()
  global gWorkspace
  folder = paths.join(gWorkspace.root, "Generated")
  created = try(files.createDirectory(folder))
  if typeof(created) == "error" then return created end if
  return folder
end function

function _generatorJob(generator, text)
  global gApp, gWorkspace, gImageWidthEdit, gImageHeightEdit, gImageSizes, gMosaicCheck, gMosaicColumnsEdit, gMosaicRowsEdit
  if gApp.mediaPath != "" or gApp.filePath != "" then return error(1785, "Bitte wähle für Anhänge ein Chatmodell.") end if
  missing = generator.missing(generation.directory())
  if missing != "" then return error(1785, "Öffne Einstellungen → Modellkatalog → Einrichtung. Es fehlt " + missing) end if
  folder = try(_generatedDirectory())
  if typeof(folder) == "error" then return folder end if
  name = generator.key + "-" + uuid.v4() + generator.extension
  job = generation.Request.create(generator.key, text, paths.join(folder, name))
  if generator.key == "drama3" then job.voice = gWorkspace.speechVoice end if
  if generator.extension == ".png" then
    width = toNumber(strings.trim(_readText(gImageWidthEdit)))
    height = toNumber(strings.trim(_readText(gImageHeightEdit)))
    if not _validImageDimension(width) or not _validImageDimension(height) then return error(1785, "Bildgröße: Breite und Höhe müssen Vielfache von 16 zwischen 256 und 2048 sein.") end if
    job.width = width
    job.height = height
    enabled = SendMessageW(gMosaicCheck, BM_GETCHECK, 0, 0) == 1
    columns = toNumber(strings.trim(_readText(gMosaicColumnsEdit)))
    rows = toNumber(strings.trim(_readText(gMosaicRowsEdit)))
    if enabled then
      if typeof(columns) != "int" or typeof(rows) != "int" or columns < 1 or columns > 4 or rows < 1 or rows > 4 then return error(1785, "Mosaik: Spalten und Zeilen müssen zwischen 1 und 4 liegen.") end if
      job.mosaicColumns = columns
      job.mosaicRows = rows
    end if
    if typeof(columns) == "int" and typeof(rows) == "int" then gImageSizes.set(generator.key, [width, height, columns, rows, enabled]) end if
    if generator.key == "flux3" then job.steps = 8 end if
  end if
  if gApp.smokeMode == "--smoke-generate" then
    job.seed = 23
    if generator.extension == ".png" then
      job.width = 512
      job.height = 512
      job.steps = 8
    end if
  end if
  if gApp.smokeMode == "--smoke-generate-mosaic" then job.seed = 23 job.steps = 4 end if
  valid = try(job.validate())
  if typeof(valid) == "error" then return valid end if
  return job
end function

function _openGenerated(lastFile)
  global gApp, gWorkspace
  generator = _selectedGenerator()
  if generator is void then return end if
  folder = try(_generatedDirectory())
  if typeof(folder) == "error" then _error(folder.message) return end if
  target = folder
  if lastFile then
    history = try(chat.readHistory(gWorkspace.chatPath(gWorkspace.activeChatId)))
    if typeof(history) == "error" or len(history.messages) == 0 then _status("Noch keine Ausgabe vorhanden.") return end if
    last = history.messages[len(history.messages) - 1]
    if last.role != "assistant" or len(last.filePaths) != 1 then _status("Keine Ausgabedatei gefunden.") return end if
    target = last.filePaths[0]
    prefix = paths.join(folder, generator.key + "-")
    if not strings.startsWith(target, prefix) or len(target) != len(prefix) + 36 + len(generator.extension) or not strings.endsWith(target, generator.extension) or not uuid.isValid(strings.substr(target, len(prefix), 36)) or not fs.isFile(target) then
      _error("Die Datei fehlt im Ausgabeordner.")
      return
    end if
  end if
  if ShellExecuteW(gApp.hwnd, "open", target, 0, 0, 1) <= 32 then _error("Öffnen fehlgeschlagen: " + target) end if
end function

function _saveGenerated(turn)
  global gWorkspace
  path = gWorkspace.chatPath(turn.chatId)
  job = turn.generator
  modelId = "generator:" + job.model.key
  history = chat.SavedHistory(modelId, "generation", "", [])
  if fs.isFile(path) then
    history = try(chat.readHistory(path))
    if typeof(history) == "error" then return history end if
    if history.profile != "generation" or history.modelPath != modelId then return error(1785, "Unpassender Generator im Verlauf.") end if
  end if
  user = chat.Message("user", job.prompt, [], job.prompt, [])
  reply = chat.Message("assistant", job.model.name, [], job.model.name, [job.output])
  history.messages = history.messages + [user, reply]
  return history.save(path)
end function

function _appendGenerated(path)
  kind = "audio"
  if _isImageFile(path) then kind = "image" end if
  _appendAttachment(path, kind)
  _append(path + "\r\n\r\n")
end function

function _loadModelWorker(request)
  progress = LoadProgress(request[1], -1, 0, "direct")
  opened = try(chat.Chat.open(request[0], progress))
  if typeof(opened) == "error" then request[1].Send(LoadEvent("error", 0, opened.message, void))
  else request[1].Send(LoadEvent("done", 100, "Bereit", opened)) end if
  return true
end function

function _finishModelLoad(opened)
  global gApp, gInference, gLayout
  gApp.conversation = opened
  gInference.boundChatId = ""
  gInference.modelKey = _runtimeKey(gApp.settings)
  _showHistory()
  _status("Geladen: " + opened.model.device + " / " + opened.profile)
  saved = try(_persistAppSettings())
  if gLayout.drawerOpen then _toggleDrawer() end if
  SetFocus(gApp.inputEdit)
end function

function _pollModelLoad()
  global gLoad, gApp, gLayout, gResources
  if not gLoad.active then return end if
  if gLoad.worker is void then
    now = clock.ticks()
    if now - gLoad.lastPaint >= 1000 then gLoad.lastPaint = now InvalidateRect(gApp.hwnd, 0, false) end if
    return
  end if
  for i = 0 to 99
    received = gLoad.events.TryReceive()
    if not received.received then break end if
    event = received.value
    if event.kind == "progress" then
      gLoad.percent = event.percent
      gLoad.label = event.label
      InvalidateRect(gApp.hwnd, 0, false)
    else gLoad.result = event end if
  end for
  now = clock.ticks()
  if now - gLoad.lastPaint >= 1000 then gLoad.lastPaint = now InvalidateRect(gApp.hwnd, 0, false) end if
  if gLoad.worker.IsAlive() then return end if
  gLoad.worker.Join()
  gLoad.worker.Close()
  while true
    received = gLoad.events.TryReceive()
    if not received.received then break end if
    event = received.value
    if event.kind != "progress" then gLoad.result = event end if
  end while
  result = gLoad.result
  gLoad.events.Dispose()
  gLoad.events = void
  gLoad.worker = void
  gLoad.active = false
  EnableWindow(gApp.modelLoad, true)
  EnableWindow(gApp.sendButton, true)
  _layout()
  InvalidateRect(gApp.hwnd, 0, false)
  if result is void then result = LoadEvent("error", 0, "Modell-Ladethread ohne Ergebnis beendet.", void) end if
  if gApp.closing then
    if result.conversation is not void then result.conversation.close() end if
    DestroyWindow(gApp.hwnd)
    return
  end if
  if gApp.smokeMode == "--smoke-load" then
    outcome = result.label
    if result.kind != "error" then
      _finishModelLoad(result.conversation)
      _toggleDrawer()
      _selectDrawerPage(9)
      outcome = "load resources failed"
      if gLoad.percent > 0 and IsWindowVisible(gResources.details) and strings.contains(_readText(gResources.summary), "CPU-RAM") and strings.contains(_readText(gResources.summary), "GPU-VRAM") and strings.contains(_readText(gResources.details), paths.fileName(gApp.settings.modelPath)) and _remainingLabel(32000) == "32 sek" and _remainingLabel(3720000) == "1 h 2 min" then outcome = "load resources ok" end if
    end if
    fs.writeAllText(gApp.smokeOutput, outcome)
    DestroyWindow(gApp.hwnd)
    return
  end if
  if result.kind == "error" then _error(result.label)
  else _finishModelLoad(result.conversation) end if
end function

function _loadModel()
  global gApp, gLayout, gHub, gWorkspace, gPrompt, gInference, gLoad
  if gApp.worker is not void or gLoad.active then return end if
  if gHub.downloading then _error("Bitte Download abwarten.") return end if
  savedPrevious = try(_autosaveChat())
  if typeof(savedPrevious) == "error" then _error(savedPrevious.message) return end if
  valid = try(_settingsFromControls())
  if typeof(valid) == "error" then _error(valid.message) return end if
  gApp.settings = valid
  if gApp.settings.remoteEndpoint == "" and not fs.exists(gApp.settings.modelPath) then _error("GGUF-Datei nicht gefunden.") return end if
  _status("Modell wird geladen ...")
  UpdateWindow(gApp.hwnd)
  _closeQwenSpeechModel()
  _closeNemotronModel()
  gInference.images.close()
  if gApp.conversation is not void then gApp.conversation.close() end if
  gApp.conversation = void
  gApp.agent = void
  if gApp.smokeMode != "" and gApp.smokeMode != "--smoke-load" then
    opened = try(chat.Chat.open(gApp.settings))
    if typeof(opened) == "error" then _error(opened.message) return end if
    _finishModelLoad(opened)
    return
  end if
  events = try(channels.Channel.new(128))
  if typeof(events) == "error" then _error(events.message) return end if
  worker = Thread(_loadModelWorker, "MiniLLMGui-model-load")
  gLoad = LoadState(worker, events, true, 0, "Vorbereitung", paths.fileName(gApp.settings.modelPath), clock.ticks(), 0, void)
  if gApp.settings.remoteEndpoint != "" then gLoad.name = gApp.settings.remoteModel end if
  if not worker.Start([gApp.settings, events]) then
    events.Dispose()
    gLoad.active = false
    gLoad.worker = void
    _error("Modell-Ladethread konnte nicht starten.")
    return
  end if
  EnableWindow(gApp.modelLoad, false)
  EnableWindow(gApp.sendButton, false)
  _layout()
  InvalidateRect(gApp.hwnd, 0, false)
end function

function _attachMedia(kind, path)
  global gApp
  settings = try(_activeModelSettings())
  if typeof(settings) == "error" then return settings end if
  if settings.projectorPath == "" then return error(1785, "Für Bild und Audio braucht das lokale Modellprofil einen passenden Projektor.") end if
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
  if not fs.isFile(path) then return error(1785, "Datei nicht gefunden: " + path) end if
  if _isImageFile(path) then return _attachMedia("image", path) end if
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

function _runtimeKey(settings)
  return json.stringify(json.array([json.string(settings.modelPath), json.string(settings.projectorPath), json.string(settings.backend), json.number(settings.gpuLayers), json.bool(settings.requireGpu), json.number(settings.contextTokens), json.number(settings.batchTokens), json.number(settings.threads), json.string(settings.chatProfile), json.string(settings.reasoningMode)]))
end function

function _prepareRuntime(settings, events = void)
  global gApp, gInference
  _closeQwenSpeechModel()
  key = _runtimeKey(settings)
  if gApp.conversation is void or gInference.modelKey != key then
    _closeChatRuntime()
    progress = void
    if events is not void then progress = LoadProgress(events, -1, 0, "turn") end if
    opened = try(chat.Chat.open(settings, progress))
    if typeof(opened) == "error" then return opened end if
    if events is not void then events.Send(chat.AgentEvent("model-ready", "", void, void, 100)) end if
    gApp.conversation = opened
    gInference.modelKey = key
  end if
  return gApp.conversation
end function

function _closeChatRuntime()
  global gApp, gInference
  if gApp.conversation is not void then gApp.conversation.close() end if
  gApp.conversation = void
  gApp.agent = void
  gInference.boundChatId = ""
  gInference.modelKey = ""
end function

function _prepareTurn(turn, events)
  global gApp, gInference, gWorkspace
  settings = turn.settings
  conversation = try(_prepareRuntime(settings, events))
  if typeof(conversation) == "error" then return conversation end if
  if turn.mediaPath != "" and conversation.profile != "remote" then
    if _isImageFile(turn.mediaPath) then
      if not conversation.model.supportsVision() then return error(1785, "Der geladene Projektor unterstützt keine Bilder.") end if
    else if not conversation.model.supportsAudio() then return error(1785, "Der geladene Projektor unterstützt kein Audio.") end if
  end if
  conversation.settings = settings
  configured = try(conversation.session.configure(settings.timeoutMs, settings.stopSequences))
  if typeof(configured) == "error" then return configured end if
  if gInference.boundChatId != turn.chatId then
    gInference.boundChatId = ""
    location = try(gWorkspace.chatPath(turn.chatId))
    if typeof(location) == "error" then return location end if
    restored = true
    if fs.isFile(location) then restored = try(conversation.restore(location))
    else restored = try(conversation.reset()) end if
    if typeof(restored) == "error" then return restored end if
    gInference.boundChatId = turn.chatId
  end if
  installed = try(_setupTurnTools(conversation, turn))
  if typeof(installed) == "error" then return installed end if
  gApp.agent = chat.Agent.create(conversation)
  return gApp.agent
end function

// Keep WinMM and the queued sample buffers on the inference thread.
struct SpeechOutput
  player
  events

  function push(block)
    first = this.player.queued == 0
    this.player.push(block)
    if first and this.player.queued > 0 then
      this.events.Send(chat.AgentEvent("speech-started", "Live-Wiedergabe · Sprache wird erzeugt …", void, void, this.player.first))
    end if
  end function
end struct

// Queue narration only after the completed answer has been saved. Reading
// does not add a user message, replace the draft or create an audio file.
function _queueReading(id, text, voice, questionEndedAt = -1)
  global gInference
  parts = narration.passages(text)
  if len(parts) == 0 then return error(1785, "Keine vorlesbare Antwort gefunden.") end if
  missing = ""
  model = generation.find("drama3")
  if model is not void then missing = model.missing(generation.directory())
  else missing = "Fish Audio Drama 3 Modell-Plugin" end if
  if missing != "" then return error(1785, "Zum Vorlesen bitte Fish Audio Drama 3 einrichten.") end if
  turn = QueuedTurn(id, void, "", "", "", "", "", void, list.List.new(), void, false, void, true, "Vorlesen wird vorbereitet …", void, voice, parts, false, -1, -1, questionEndedAt)
  gInference.pending.add(turn)
  gInference.outcomes.remove(id)
  return true
end function

function _readLastAnswer()
  global gWorkspace, gApp, gLayout
  id = gWorkspace.activeChatId
  if id == "" or gApp.busy or gApp.closing or gLayout.drawerOpen or _selectedGenerator() is not void then return end if
  _autosaveChat()
  history = chat.readHistory(gWorkspace.chatPath(id))
  i = len(history.messages)
  while i > 0
    i -= 1
    message = history.messages[i]
    if message.role == "assistant" then
      value = chat._visible(message.content, history.profile, "auto")
      if strings.trim(value) != "" then
        _queueReading(id, value, gWorkspace.speechVoice)
        _setBusy(true)
        _refreshSidebar()
        _showTurnStatus(id)
        _startNextTurn()
        return true
      end if
    end if
  end while
  return error(1785, "Keine Antwort zum Vorlesen vorhanden.")
end function

function _readWorker(turn, events)
  global gInference
  audio = SpeechOutput(playback.Player.create(), events)
  audio.player.required = true
  result = try(narration.speak(gInference.images, turn.readParts, turn.readVoice, audio, turn.stopSignal))
  audio.player.close(typeof(result) == "error", turn.stopSignal)
  status = "Antwort vorgelesen"
  if turn.stopSignal.tryWait() then status = "Vorlesen gestoppt"
  else if typeof(result) == "error" then status = "Vorlesen fehlgeschlagen · " + result.message
  else if audio.player.failure != "" then status = "Wiedergabe nicht verfügbar · " + audio.player.failure end if
  events.Send(chat.AgentEvent("spoken", status, void, void, void))
  return true
end function

function _worker(request)
  global gApp, gInference
  _closeNemotronModel()
  turn = request[0]
  events = request[1]
  if turn.generator is not void or turn.readParts is not void then
    // Chat turns are already saved by _poll. Free their GPU allocations first.
    _closeChatRuntime()
    _closeQwenSpeechModel()
    if turn.readParts is not void then return _readWorker(turn, events) end if
    audio = void
    if turn.playSpeech then audio = SpeechOutput(playback.Player.create(), events) end if
    passes = 1
    if turn.generator.mosaicColumns > 1 or turn.generator.mosaicRows > 1 then passes = 1 + turn.generator.mosaicColumns * turn.generator.mosaicRows end if
    progress = GeneratorProgress(events, passes, 0, 0, 0, turn.generator.model.key)
    result = try(turn.generator.runWithProgress(gInference.images, audio, turn.stopSignal, progress))
    finishedAt = clock.ticks()
    warning = ""
    if audio is not void then
      if typeof(result) != "error" and audio.player.failure == "" then
        events.Send(chat.AgentEvent("playback", "WAV gespeichert · Wiedergabe läuft …", void, void, finishedAt))
      end if
      audio.player.close(typeof(result) == "error", turn.stopSignal)
      if audio.player.failure != "" then warning = " · Wiedergabe nicht verfügbar (" + audio.player.failure + ")" end if
    end if
    if typeof(result) != "error" then events.Send(chat.AgentEvent("generated", result, void, warning, finishedAt))
    else if turn.stopSignal.tryWait() then events.Send(chat.AgentEvent("cancelled", "", void, void, void))
    else events.Send(chat.AgentEvent("error", result.message, void, void, void)) end if
    return true
  end if
  // A warm speaker can stay resident for another turn of the same model.
  if not turn.readDuring or gInference.images.reservedBytes < 0 or gInference.modelKey != _runtimeKey(turn.settings) then gInference.images.close() end if
  agent = try(_prepareTurn(turn, events))
  if typeof(agent) == "error" then events.Send(chat.AgentEvent("error", agent.message, void, void, void)) return agent end if
  if _chatStopped(turn) then events.Send(chat.AgentEvent("cancelled", "", void, void, void)) return true end if
  if not turn.readDuring then return _chatLoop(turn, events, agent, void) end if

  audio = SpeechOutput(playback.Player.create(), events)
  reader = try(narration.LiveReader.start(gApp.conversation, gInference.images, turn.readVoice, turn.stopSignal, audio.player, audio))
  if typeof(reader) == "error" then
    events.Send(chat.AgentEvent("narrated", reader.message, void, "retry", void))
    return _chatLoop(turn, events, agent, void)
  end if
  result = try(_chatLoop(turn, events, agent, reader))
  ok = typeof(result) != "error" and result == true
  if ok and not turn.stopSignal.tryWait() then events.Send(chat.AgentEvent("playback", "Antwort fertig · Vorlesen …", void, void, void)) end if
  spoken = try(reader.finish(ok))
  if ok then
    status = "Antwort vorgelesen"
    action = "ok"
    if turn.stopSignal.tryWait() then status = "Vorlesen gestoppt"
    else if typeof(spoken) == "error" then
      status = "Vorlesen fehlgeschlagen · " + spoken.message
      // Only retry after unloading the LLM if no samples have been played.
      if audio.player.queued == 0 and audio.player.failure == "" then action = "retry" end if
    else if audio.player.queued == 0 then status = "Kein vorlesbarer Text in dieser Antwort." end if
    events.Send(chat.AgentEvent("narrated", status, void, action, void))
  end if
  return result
end function

function _chatStopped(turn)
  return threadStopRequested() or (turn.stopSignal is not void and turn.stopSignal.tryWait())
end function

function _chatLoop(turn, events, agent, reader)
  paths = []
  if turn.mediaPath != "" then paths = [turn.mediaPath] end if
  filePaths = []
  if turn.filePath != "" then filePaths = [turn.filePath] end if
  started = try(agent.beginMediaStreamWithAttachments(turn.text, paths, turn.displayText, filePaths))
  if typeof(started) == "error" then events.Send(chat.AgentEvent("error", started.message, void, void, void)) return started end if
  while true
    if _chatStopped(turn) then
      agent.cancelStream()
      events.Send(chat.AgentEvent("cancelled", "", void, void, void))
      return false
    end if
    event = try(agent.nextEvent())
    if _chatStopped(turn) then
      agent.cancelStream()
      events.Send(chat.AgentEvent("cancelled", "", void, void, void))
      return false
    end if
    if typeof(event) == "error" then events.Send(chat.AgentEvent("error", event.message, void, void, void)) return event end if
    if reader is not void and event.kind == "text" then reader.push(event.text) end if
    events.Send(event)
    if event.kind == "done" then return true end if
  end while
end function

function _send(questionEndedAt = -1)
  global gApp, gWorkspace, gInference, gInstalledModules, gLiveSpeech, gLoad
  if gApp.busy or gApp.closing or (gLoad.active and gLoad.worker is not void) then return end if
  text = strings.trim(_readText(gApp.inputEdit))
  if text == "" and gApp.mediaPath == "" and gApp.filePath == "" then return end if
  generator = _selectedGenerator()
  settings = void
  job = void
  if generator is not void then
    job = try(_generatorJob(generator, text))
    if typeof(job) == "error" then _error(job.message) return end if
  else
    settings = try(_activeModelSettings())
    if typeof(settings) == "error" then _error(settings.message) return end if
  end if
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
  oldDraft = _draftKey()
  if gWorkspace.activeChatId == "" then
    if gApp.smokeOutput == "" and job is void then
      savedProfiles = try(_saveProfilesForChat())
      if typeof(savedProfiles) == "error" then _error(savedProfiles.message) return end if
    end if
    title = strings.replaceAll(text, "\n", " ")
    if len(title) > 48 then title = strings.substr(title, 0, 48) + "…" end if
    created = try(gWorkspace.newChat(title, _defaultModelId()))
    if typeof(created) == "error" then _error(created.message) return end if
  end if
  id = gWorkspace.activeChatId
  record = gWorkspace.findChat(id)
  if record.modelId == "" then
    profile = _chatModel(id)
    if profile is not void then
      record.modelId = profile.id
      saved = try(gWorkspace.save())
      if typeof(saved) == "error" then record.modelId = "" _error(saved.message) return end if
    end if
  end if
  play = generator is not void and generator.key == "drama3" and SendMessageW(gLiveSpeech, BM_GETCHECK, 0, 0) == 1
  voiceTurn = questionEndedAt >= 0
  readVoice = ""
  if generator is void and (gWorkspace.readReplies or voiceTurn) then readVoice = gWorkspace.speechVoice end if
  readDuring = readVoice != "" and (voiceTurn or gWorkspace.readDuringReply)
  turn = QueuedTurn(id, settings, modelText, text, gApp.mediaPath, gApp.filePath, _currentProjectId(), gWorkspace.activePolicy().copy(), list.List.new(), gInstalledModules, gWorkspace.streamResponses, job, play, "", void, readVoice, void, readDuring, -1, -1, questionEndedAt)
  gInference.pending.add(turn)
  gInference.outcomes.remove(id)
  gInference.drafts.remove(oldDraft)
  _restoreDraft()
  _scrollTranscript()
  _paintTurn(turn)
  _setBusy(true)
  _refreshSidebar()
  _showTurnStatus(id)
  _startNextTurn()
end function

function _speechActive()
  global gSpeechInput
  return gSpeechInput is not void and (gSpeechInput.recorder is not void or gSpeechInput.worker is not void)
end function

function _speechPaths()
  global gWorkspace
  model = gWorkspace.asrModelPath
  projector = gWorkspace.asrProjectorPath
  preset = hub.asrPreset()
  if preset is void then return [model, projector] end if
  if model == "" then
    installed = try(hub.modelPath(preset.repo, preset.filename, hub.HUGGING_FACE, preset.revision))
    if typeof(installed) != "string" or not fs.isFile(installed) then installed = try(hub.modelPath(preset.repo, preset.filename)) end if
    if typeof(installed) == "string" and fs.isFile(installed) then model = installed end if
  end if
  if projector == "" then
    installed = try(hub.modelPath(preset.repo, preset.projector, hub.HUGGING_FACE, preset.revision))
    if typeof(installed) != "string" or not fs.isFile(installed) then installed = try(hub.modelPath(preset.repo, preset.projector)) end if
    if typeof(installed) == "string" and fs.isFile(installed) then projector = installed end if
  end if
  return [model, projector]
end function

function _nemotronDirectory()
  global gWorkspace
  speech = modelPlugins.streamingSpeech("nemotron")
  if speech is void or speech.directory is void then return "" end if
  directory = speech.directory
  return directory(gWorkspace.root)
end function

function _nemotronInstalled(folder)
  speech = modelPlugins.streamingSpeech("nemotron")
  if folder == "" or speech is void or speech.installed is void then return false end if
  installed = speech.installed
  return installed(folder)
end function

function _syncSpeechInputSettings()
  global gSpeechInput, gWorkspace
  selection = 0
  if gWorkspace.asrEngine == "nemotron" then selection = 1 end if
  SendMessageW(gSpeechInput.engine, CB_SETCURSEL, selection, 0)
  status = "Nemotron einrichten mit\nscripts/windows/install-nemotron.ps1"
  if _nemotronInstalled(_nemotronDirectory()) then status = "Bereit · Lokale Live-Transkription" end if
  SetWindowTextW(gSpeechInput.nemotronStatus, status)
  modelPaths = _speechPaths()
  model = "ASR-Modell auswählen …"
  projector = "Audioprojektor auswählen …"
  if modelPaths[0] != "" then model = paths.fileName(modelPaths[0]) end if
  if modelPaths[1] != "" then projector = paths.fileName(modelPaths[1]) end if
  SetWindowTextW(gSpeechInput.model, model)
  SetWindowTextW(gSpeechInput.projector, projector)
  InvalidateRect(gSpeechInput.model, 0, true)
  InvalidateRect(gSpeechInput.projector, 0, true)
end function

function _chooseSpeechEngine()
  global gSpeechInput, gWorkspace
  engine = "qwen3asr"
  if SendMessageW(gSpeechInput.engine, CB_GETCURSEL, 0, 0) == 1 then engine = "nemotron" end if
  previous = gWorkspace.asrEngine
  if engine == previous then return true end if
  gWorkspace.asrEngine = engine
  saved = try(gWorkspace.save())
  if typeof(saved) == "error" then gWorkspace.asrEngine = previous end if
  _syncSpeechInputSettings()
  _showDrawerItems()
  if typeof(saved) == "error" then return saved end if
  _closeSpeechModel()
  _settingsStatus("Spracheingabe gespeichert.")
  return true
end function

function _chooseSpeechInput(id)
  global gWorkspace
  title = "Qwen3-ASR-Modell auswählen"
  if id == ID_ASR_PROJECTOR then title = "Qwen3-ASR-Audioprojektor auswählen" end if
  path = _fileDialog(false, title)
  if path == "" then return true end if
  if not strings.endsWith(strings.toLowerAscii(path), ".gguf") or not fs.isFile(path) then return error(1785, "Bitte eine vorhandene GGUF-Datei auswählen.") end if
  previousModel = gWorkspace.asrModelPath
  previousProjector = gWorkspace.asrProjectorPath
  if id == ID_ASR_MODEL then gWorkspace.asrModelPath = path
  else gWorkspace.asrProjectorPath = path end if
  saved = try(gWorkspace.save())
  if typeof(saved) == "error" then
    gWorkspace.asrModelPath = previousModel
    gWorkspace.asrProjectorPath = previousProjector
    return saved
  end if
  _syncSpeechInputSettings()
  _closeQwenSpeechModel()
  _settingsStatus("Spracheingabe gespeichert.")
  return true
end function

function _setSpeechLock(active)
  global gApp, gNav, gLayout, gProfileUi, gWorkspace
  for each control in [gApp.inputEdit, gApp.clearButton, gNav.newProjectButton, gNav.projectList, gNav.chatList, gProfileUi.filterEdit, gLayout.drawerButton]
    EnableWindow(control, not active)
  end for
  EnableWindow(gNav.memoryButton, not active and gWorkspace.activeProjectId != "")
  EnableWindow(gProfileUi.chatCombo, not active and gWorkspace.activeChatId == "")
  _setBusy(active)
  EnableWindow(gApp.openButton, not active and gApp.worker is void)
end function

function _startSpeech(voiceTurn)
  global gApp, gLayout, gSpeechInput, gInference, gWorkspace, gLoad
  if gApp.closing or gLayout.drawerOpen or gLoad.active or _selectedGenerator() is not void then return end if
  if gApp.worker is not void or gInference.pending.len() > 0 then return error(1785, "Spracheingabe ist verfügbar, sobald die aktuelle Inferenz beendet ist.") end if
  modelPaths = _speechPaths()
  live = gWorkspace.asrEngine == "nemotron"
  folder = _nemotronDirectory()
  if live then
    if not _nemotronInstalled(folder) then return error(1785, "Nemotron oder das Modell-Plugin fehlt. Führe scripts/windows/install-nemotron.ps1 aus.") end if
  else
    if backends.availableGpu() == "" then return error(1785, "Qwen3-ASR benötigt einen GPU-Build.") end if
    if modelPaths[0] == "" or modelPaths[1] == "" or not fs.isFile(modelPaths[0]) or not fs.isFile(modelPaths[1]) then
      return error(1785, "Unter Einstellungen → Allgemein das Qwen3-ASR-Modell und den Audioprojektor auswählen.")
    end if
  end if
  draft = _readText(gApp.inputEdit)
  if voiceTurn then
    if strings.trim(draft) != "" or gApp.mediaPath != "" or gApp.filePath != "" then
      return error(1785, "Bitte den aktuellen Entwurf zuerst abschließen. Diktieren kann ihn ergänzen.")
    end if
    settings = _activeModelSettings()
    if settings.chatProfile == "qwen3asr" or settings.modelPath == modelPaths[0] then return error(1785, "Wähle für den Sprachchat ein Textmodellprofil.") end if
    if not generation.speechReady() then return error(1785, "Für den Sprachchat bitte Fish Audio Drama 3 einrichten.") end if
  end if
  _autosaveChat()
  recorder = capture.Recorder.start(live)
  if live then
    started = try(_startLiveSpeech(folder))
    if typeof(started) == "error" then
      closed = try(recorder.finish(false))
      return started
    end if
  end if
  gSpeechInput.recorder = recorder
  gSpeechInput.voiceTurn = voiceTurn
  gSpeechInput.questionEndedAt = -1
  gSpeechInput.draft = draft
  _setSpeechLock(true)
  if live then _status("Live-Transkription · bis zu 30 Sekunden · mit „Fertig“ bestätigen")
  else _status("Mikrofon aktiv · bis zu 30 Sekunden · mit „Fertig“ bestätigen") end if
end function

function _disposeSpeechChannel(channel)
  channel.close()
  while channel.tryReceive().received
  end while
  channel.dispose()
end function

function _startLiveSpeech(folder)
  global gSpeechInput
  signal = threads.Event.new(true, false)
  input = try(channels.Channel.new(capture.LIVE_BLOCKS + 1))
  if typeof(input) == "error" then signal.close() return input end if
  partials = try(channels.Channel.new(capture.LIVE_BLOCKS + 1))
  if typeof(partials) == "error" then _disposeSpeechChannel(input) signal.close() return partials end if
  live = LiveSpeech(input, partials, void)
  worker = Thread(_liveSpeechWorker, "MiniLLMGui-Nemotron")
  if not worker.Start([folder, live, signal]) then
    worker.Close()
    _disposeSpeechChannel(input)
    _disposeSpeechChannel(partials)
    signal.close()
    return error(1785, "Live-Transkription konnte nicht starten.")
  end if
  gSpeechInput.live = live
  gSpeechInput.worker = worker
  gSpeechInput.stopSignal = signal
  return true
end function

function _decodeLiveSpeech(stream, live, signal)
  previous = ""
  while not signal.tryWait()
    item = live.input.receive()
    if signal.tryWait() then return "" end if
    if not item.received then return stream.finish() end if
    text = stream.accept(capture.pcmSamples(item.value))
    if text != previous then
      live.partials.trySend(text)
      previous = text
    end if
  end while
  return ""
end function

function _liveSpeechWorker(request)
  global gSpeechInput, gInference
  signal = request[2]
  if signal.tryWait() then return "" end if
  if gSpeechInput.nemotronModel is void then
    speech = modelPlugins.streamingSpeech("nemotron")
    if speech is void or speech.open is void then return error(1785, "Das Nemotron-Modell-Plugin fehlt.") end if
    gInference.images.close()
    _closeQwenSpeechModel()
    _closeChatRuntime()
    open = speech.open
    model = try(open(request[0]))
    if typeof(model) == "error" then return model end if
    gSpeechInput.nemotronModel = model
    gSpeechInput.nemotronGpuBytes = model.gpuBytes()
  end if
  if signal.tryWait() then return "" end if
  stream = gSpeechInput.nemotronModel.stream()
  result = try(_decodeLiveSpeech(stream, request[1], signal))
  closed = try(stream.close())
  if typeof(result) == "error" then return result end if
  if typeof(closed) == "error" then return closed end if
  return result
end function

function _speechWorker(request)
  global gInference, gSpeechInput
  samples = capture.samples(request[0])
  if request[3].tryWait() then return "" end if
  gInference.images.close()
  _closeChatRuntime()
  recognizer = gSpeechInput.recognizer
  if recognizer is not void and (recognizer.modelPath != request[1] or recognizer.projectorPath != request[2]) then
    _closeQwenSpeechModel()
    recognizer = void
  end if
  if recognizer is void then
    recognizer = transcription.Recognizer.open(request[1], request[2])
    gSpeechInput.recognizer = recognizer
  end if
  result = try(recognizer.recognize(samples, request[3]))
  if typeof(result) == "error" then _closeQwenSpeechModel()
  else gSpeechInput.lastQwenUse = clock.ticks() end if
  return result
end function

function _closeQwenSpeechModel()
  global gSpeechInput
  if gSpeechInput.recognizer is not void then
    gSpeechInput.recognizer.close()
    gSpeechInput.recognizer = void
  end if
end function

function _closeNemotronModel()
  global gSpeechInput
  if gSpeechInput.nemotronModel is not void then
    gSpeechInput.nemotronModel.close()
    gSpeechInput.nemotronModel = void
    gSpeechInput.nemotronGpuBytes = 0
  end if
end function

function _closeSpeechModel()
  _closeQwenSpeechModel()
  _closeNemotronModel()
end function

function _finishSpeech(keep)
  global gSpeechInput
  if keep and gSpeechInput.voiceTurn then gSpeechInput.questionEndedAt = clock.ticks() end if
  pcm = try(gSpeechInput.recorder.finish(keep))
  gSpeechInput.recorder = void
  if gSpeechInput.live is not void then
    live = gSpeechInput.live
    if typeof(pcm) == "error" then live.failure = pcm end if
    if keep and typeof(pcm) != "error" and len(pcm) > 0 and not live.input.trySend(pcm) then
      live.failure = error(1785, "Der letzte Audioblock konnte nicht übergeben werden.")
    end if
    if not keep or live.failure is not void then gSpeechInput.stopSignal.set() end if
    live.input.close()
    _syncComposer()
    _status("Live-Transkription wird abgeschlossen …")
    return
  end if
  if not keep or typeof(pcm) == "error" then
    _setSpeechLock(false)
    if typeof(pcm) == "error" then return pcm end if
    _status("Aufnahme verworfen.")
    return
  end if
  modelPaths = _speechPaths()
  signal = try(threads.Event.new(true, false))
  if typeof(signal) == "error" then _setSpeechLock(false) return signal end if
  worker = Thread(_speechWorker, "MiniLLMGui-transcription")
  if not worker.Start([pcm, modelPaths[0], modelPaths[1], signal]) then
    signal.close()
    worker.Close()
    _setSpeechLock(false)
    return error(1785, "Spracherkennung konnte nicht starten.")
  end if
  gSpeechInput.worker = worker
  gSpeechInput.stopSignal = signal
  _syncComposer()
  _status("Aufnahme beendet · Spracherkennung läuft …")
end function

function _cancelSpeech()
  global gSpeechInput
  if gSpeechInput.recorder is not void then return _finishSpeech(false) end if
  gSpeechInput.stopSignal.set()
  _status("Spracherkennung wird abgebrochen …")
end function

function _showSpeechDraft(text)
  global gSpeechInput, gApp
  draft = gSpeechInput.draft
  if text != "" then
    if strings.trim(draft) != "" then draft = draft + " " + text
    else draft = text end if
  end if
  SetWindowTextW(gApp.inputEdit, draft)
  _selectTextEnd(gApp.inputEdit)
end function

function _pollLiveSpeech()
  global gSpeechInput
  live = gSpeechInput.live
  if gSpeechInput.recorder is not void and gSpeechInput.worker.IsAlive() then
    pcm = try(gSpeechInput.recorder.read())
    if typeof(pcm) == "error" then live.failure = pcm
    else if len(pcm) > 0 and not live.input.trySend(pcm) then live.failure = error(1785, "Audioblock konnte nicht übergeben werden.") end if
    if live.failure is not void then _finishSpeech(false) end if
  end if
  if not gSpeechInput.stopSignal.tryWait() then
    partial = void
    while true
      item = live.partials.tryReceive()
      if not item.received then break end if
      partial = item.value
    end while
    if partial is not void then _showSpeechDraft(partial) end if
  end if
end function

function _pollSpeech()
  global gSpeechInput, gApp, gHub
  if gSpeechInput.live is not void then _pollLiveSpeech() end if
  if gSpeechInput.recorder is not void and gSpeechInput.recorder.full() then
    result = try(_finishSpeech(true))
    if typeof(result) == "error" then _status(result.message) end if
  end if
  worker = gSpeechInput.worker
  if worker is void or worker.IsAlive() then return end if
  worker.Join()
  result = try(worker.Result())
  worker.Close()
  cancelled = gSpeechInput.stopSignal.tryWait()
  gSpeechInput.stopSignal.close()
  gSpeechInput.worker = void
  gSpeechInput.stopSignal = void
  questionEndedAt = gSpeechInput.questionEndedAt
  gSpeechInput.questionEndedAt = -1
  if gSpeechInput.live is not void then
    live = gSpeechInput.live
    if gSpeechInput.recorder is not void then
      closed = try(gSpeechInput.recorder.finish(false))
      gSpeechInput.recorder = void
    end if
    _disposeSpeechChannel(live.input)
    _disposeSpeechChannel(live.partials)
    gSpeechInput.live = void
    if live.failure is not void then result = live.failure cancelled = false end if
  end if
  _showSpeechDraft("")
  _setSpeechLock(false)
  if gApp.closing then
    if not gHub.downloading then DestroyWindow(gApp.hwnd) end if
    return
  end if
  if cancelled then _status("Spracherkennung abgebrochen.") return end if
  if typeof(result) == "error" then _status(result.message) return end if
  if typeof(result) != "string" or result == "" then _status("Keine Sprache erkannt.") return end if
  _showSpeechDraft(result)
  SetFocus(gApp.inputEdit)
  if gSpeechInput.voiceTurn then _send(questionEndedAt)
  else _status("Diktat eingefügt.") end if
end function

function _defaultModelId()
  global gProfiles, gProfileUi, gChatModelIds
  if _chatOptionIndex(gProfileUi.chosenId) >= 0 then return gProfileUi.chosenId end if
  if _chatOptionIndex(gProfiles.defaultId) >= 0 then return gProfiles.defaultId end if
  if len(gChatModelIds) > 0 then return gChatModelIds[0] end if
  return ""
end function

function _chatModel(id)
  global gProfiles, gWorkspace
  record = gWorkspace.findChat(id)
  if record is not void then
    if record.modelId != "" then return gProfiles.find(record.modelId) end if
    location = try(gWorkspace.chatPath(id))
    if typeof(location) == "string" and fs.isFile(location) then
      history = try(chat.readHistory(location))
      if typeof(history) == "error" then return end if
      for each profile in gProfiles.entries
        if profile.settings.modelPath == history.modelPath then return profile end if
      end for
      return
    end if
  end if
  return gProfiles.find(_defaultModelId())
end function

function _syncChatModel()
  global gProfileUi, gWorkspace
  if gProfileUi.chatCombo == 0 then return end if
  record = gWorkspace.findChat(gWorkspace.activeChatId)
  selectedId = _defaultModelId()
  if record is not void then
    selectedId = record.modelId
    if selectedId == "" then
      selected = _chatModel(gWorkspace.activeChatId)
      if selected is not void then selectedId = selected.id end if
    end if
  end if
  index = _chatOptionIndex(selectedId)
  SendMessageW(gProfileUi.chatCombo, CB_SETCURSEL, index, 0)
  EnableWindow(gProfileUi.chatCombo, record is void)
  _syncComposer()
  _layout()
end function

function _chatOptionIndex(id)
  global gChatModelIds
  if len(gChatModelIds) > 0 then
    for i = 0 to len(gChatModelIds) - 1
      if gChatModelIds[i] == id then return i end if
    end for
  end if
  return -1
end function

function _ggufReady(path, requireModel = false)
  if not fs.isFile(path) then return false end if
  file = try(gguf.open(path))
  if typeof(file) == "error" then return false end if
  supported = true
  if requireModel then
    loader = try(loaders.find(file))
    supported = typeof(loader) != "error" and loader is not void
  end if
  closed = try(file.close())
  return supported and typeof(closed) != "error"
end function

function _profileSelectable(profile)
  settings = profile.settings
  if settings.remoteEndpoint != "" then
    endpoint = try(remote.endpoint(settings.remoteEndpoint))
    return typeof(endpoint) != "error" and settings.remoteModel != ""
  end if
  if not _ggufReady(settings.modelPath, true) then return false end if
  if settings.projectorPath != "" and not _ggufReady(settings.projectorPath) then return false end if
  gpu = backends.availableGpu()
  if settings.backend != "auto" and settings.backend != "cpu" and settings.backend != gpu then return false end if
  if settings.backend == "auto" and gpu == "" and (settings.requireGpu or settings.gpuLayers > 0) then return false end if
  if settings.projectorPath != "" and (gpu == "" or settings.backend == "cpu" or settings.gpuLayers == 0) then return false end if
  return true
end function

function _generatorSelectable(model)
  global gGeneratorChecked, gGeneratorReady, gGeneratorInt8
  if not generation.available() then return false end if
  if not gGeneratorChecked then
    gGeneratorChecked = true
    result = try(generation.checkDevice())
    gGeneratorReady = typeof(result) == "string"
    gGeneratorInt8 = false
    if gGeneratorReady then gGeneratorInt8 = strings.contains(result, "NVIDIA Tensor Cores") end if
  end if
  if not gGeneratorReady or (model.usesInt8() and not gGeneratorInt8) then return false end if
  return model.missing(generation.directory()) == ""
end function

function _refreshProfiles()
  global gProfiles, gProfileUi, gChatModelIds
  SendMessageW(gProfileUi.listBox, LB_RESETCONTENT, 0, 0)
  SendMessageW(gProfileUi.chatCombo, CB_RESETCONTENT, 0, 0)
  gChatModelIds = []
  selected = -1
  index = 0
  for each profile in gProfiles.entries
    suffix = " · lokal"
    if profile.settings.remoteEndpoint != "" then suffix = " · remote" end if
    label = profile.name + suffix
    if profile.id == gProfiles.defaultId then label = "★ " + label end if
    SendMessageTextW(gProfileUi.listBox, LB_ADDSTRING, 0, label)
    if _profileSelectable(profile) then
      SendMessageTextW(gProfileUi.chatCombo, CB_ADDSTRING, 0, profile.name)
      gChatModelIds = gChatModelIds + [profile.id]
    end if
    if profile.id == gProfileUi.editingId then selected = index end if
    index += 1
  end for
  for each model in generation.catalog()
    if not _generatorSelectable(model) then continue end if
    label = model.name
    if model.key == "sd35" then label = "Stable Diffusion 3.5" end if
    if model.key == "sd35-int8" then label = "SD 3.5 Medium INT8" end if
    SendMessageTextW(gProfileUi.chatCombo, CB_ADDSTRING, 0, label)
    gChatModelIds = gChatModelIds + ["generator:" + model.key]
  end for
  if _chatOptionIndex(gProfileUi.chosenId) < 0 then gProfileUi.chosenId = _defaultModelId() end if
  SendMessageW(gProfileUi.listBox, LB_SETCURSEL, selected, 0)
  _syncChatModel()
end function

function _editProfile(id)
  global gApp, gProfiles, gProfileUi
  profile = gProfiles.find(id)
  gProfileUi.editingId = id
  gProfileUi.showPaths = false
  SetWindowTextW(gProfileUi.showPathsButton, "Pfade anzeigen")
  if profile is void then
    gApp.settings = cfg.Settings.defaults()
    SetWindowTextW(gProfileUi.nameEdit, "")
  else
    gApp.settings = cfg.Settings.fromJson(profile.settings.toJson())
    SetWindowTextW(gProfileUi.nameEdit, profile.name)
  end if
  _showSettings()
  _refreshProfiles()
  _showDrawerItems()
end function

function _selectProfile()
  global gProfiles, gProfileUi
  index = SendMessageW(gProfileUi.listBox, LB_GETCURSEL, 0, 0)
  if index >= 0 and index < len(gProfiles.entries) then _editProfile(gProfiles.entries[index].id) end if
end function

function _saveProfile(makeDefault)
  global gApp, gProfiles, gProfileUi, gWorkspace
  settings = try(_settingsFromControls())
  if typeof(settings) == "error" then return settings end if
  name = strings.trim(_readText(gProfileUi.nameEdit))
  if name == "" or len(name) > 80 then return error(1784, "Bitte einen Profilnamen mit bis zu 80 Zeichen eingeben.") end if
  if settings.remoteEndpoint == "" and not fs.isFile(settings.modelPath) then return error(1784, "GGUF-Datei nicht gefunden.") end if
  previous = gProfiles.find(gProfileUi.editingId)
  if previous is not void and previous.settings.modelPath != settings.modelPath then
    if _profileInUse(previous) then return error(1784, "Dieses Profil gehört zu bestehenden Chats. Lege für ein anderes Modell ein neues Profil an.") end if
  end if
  id = gProfileUi.editingId
  if id == "" then id = uuid.v4() end if
  saved = try(gProfiles.put(profiles.ModelProfile(id, name, settings), makeDefault))
  if typeof(saved) == "error" then return saved end if
  gProfileUi.editingId = id
  gApp.settings = settings
  _showSettings()
  if makeDefault or gProfileUi.chosenId == "" then gProfileUi.chosenId = id end if
  _refreshProfiles()
  if makeDefault then _settingsStatus("Standardmodell gespeichert.") else _settingsStatus("Modellprofil gespeichert.") end if
  return true
end function

function _profileInUse(profile)
  global gWorkspace
  for each record in gWorkspace.chats
    if record.modelId == profile.id then return true end if
    if record.modelId != "" then continue end if
    path = try(gWorkspace.chatPath(record.id))
    if typeof(path) != "string" or not fs.isFile(path) then continue end if
    history = try(chat.readHistory(path))
    if typeof(history) != "error" and history.modelPath == profile.settings.modelPath then return true end if
  end for
  return false
end function

function _deleteProfile()
  global gProfiles, gProfileUi, gApp
  profile = gProfiles.find(gProfileUi.editingId)
  if profile is void then return true end if
  if _profileInUse(profile) then return error(1784, "Dieses Profil wird noch von Chats verwendet.") end if
  confirmed = MessageBoxW(gApp.hwnd, "Modellprofil „" + profile.name + "“ löschen?", "Profil löschen", 0x134)
  if confirmed != 6 then return true end if
  oldEntries = gProfiles.entries
  oldDefault = gProfiles.defaultId
  kept = []
  for each item in oldEntries
    if item.id != profile.id then kept = kept + [item] end if
  end for
  gProfiles.entries = kept
  if oldDefault == profile.id then
    gProfiles.defaultId = ""
    if len(kept) > 0 then gProfiles.defaultId = kept[0].id end if
  end if
  saved = try(gProfiles.save())
  if typeof(saved) == "error" then
    gProfiles.entries = oldEntries
    gProfiles.defaultId = oldDefault
    return saved
  end if
  if gProfileUi.chosenId == profile.id then gProfileUi.chosenId = gProfiles.defaultId end if
  _editProfile(gProfiles.defaultId)
  _settingsStatus("Modellprofil gelöscht.")
  return true
end function

function _saveProfilesForChat()
  global gProfiles
  if fs.isFile(gProfiles.path) then return true end if
  return gProfiles.save()
end function

function _activeModelSettings()
  global gWorkspace
  profile = _chatModel(gWorkspace.activeChatId)
  if profile is void then return error(1784, "Für diesen Chat fehlt ein passendes Modellprofil. Lege es in den Einstellungen an.") end if
  if not _profileSelectable(profile) then return error(1784, "Dieses Modellprofil ist derzeit nicht ausführbar. Prüfe Modell, Projektor und Backend in den Einstellungen.") end if
  return cfg.Settings.fromJson(profile.settings.toJson())
end function

function _paintTurn(turn)
  global gApp
  if turn.readParts is not void then return end if
  _append("DU\r\n" + turn.displayText + "\r\n")
  if turn.mediaPath != "" then
    kind = "audio"
    if _isImageFile(turn.mediaPath) then kind = "image" end if
    _appendAttachment(turn.mediaPath, kind)
  end if
  if turn.filePath != "" then _appendAttachment(turn.filePath, "file") end if
  _append("\r\nMINILLM")
  if turn.generationMs < 0 then
    hwnd = gApp.transcriptEdit
    gApp.spinnerOffset = _transcriptEnd(hwnd) + 1
    gApp.spinnerFrame = -1
    _appendTranscriptText(hwnd, "  ")
  end if
  _append("\r\n")
  if turn.streamResponses then
    for each event in turn.journal.toArray()
      _handleEvent(event)
    end for
  else _paintCompleteTurn(turn) end if
end function

function _paintCompleteTurn(turn)
  terminal = turn.journal.get(turn.journal.len() - 1)
  if terminal is void then return end if
  completed = terminal.kind == "done" or terminal.kind == "generated"
  if not completed and terminal.kind != "error" and terminal.kind != "cancelled" then return end if

  text = sb.StringBuilder.withCapacity(1024)
  for each event in turn.journal.toArray()
    if event.kind == "text" then
      if completed then text.appendString(event.text) end if
    else
      if text.len() > 0 then
        _appendMarkdown(text.toString())
        text.clear()
      end if
      _handleEvent(event)
    end if
  end for
end function

function _showTurnStatus(id)
  global gInference
  if gInference.running is not void and gInference.running.chatId == id then
    if gInference.running.audioStatus != "" then _status(gInference.running.audioStatus)
    else _status("Generierung läuft ...") end if
    return
  end if
  index = 0
  for each turn in gInference.pending.toArray()
    index += 1
    if turn.chatId == id then _status("In Warteschlange · Position " + str(index)) return end if
  end for
  last = gInference.outcomes.get(id)
  if last is void then _status("Chat bereit") else _status(last) end if
end function

function _startNextTurn()
  global gApp, gInference, gWorkspace, gLoad
  if gApp.worker is not void or gApp.closing or _speechActive() or gLoad.active then return end if
  while gInference.pending.len() > 0
    turn = gInference.pending.removeAt(0)
    record = gWorkspace.findChat(turn.chatId)
    if record is not void then
      turn.policy = record.policy.copy()
      if turn.projectId != record.projectId then turn.projectId = "" end if
    end if
    if turn.generator is not void or turn.readParts is not void or turn.readDuring then
      signal = try(threads.Event.new(true, false))
      if typeof(signal) == "error" then
        _restoreTurnDraft(turn)
        gInference.outcomes.set(turn.chatId, signal.message)
        if gWorkspace.activeChatId == turn.chatId then _restoreDraft() _setBusy(false) _showTurnStatus(turn.chatId) end if
        continue
      end if
      turn.stopSignal = signal
    end if
    events = try(channels.Channel.new(256))
    if typeof(events) != "error" then
      worker = Thread(_worker, "MiniLLMGui-inference")
      gInference.running = turn
      turn.startedAt = clock.ticks()
      loadingModel = false
      if turn.generator is void and turn.readParts is void then
        loadingModel = gApp.conversation is void or gInference.modelKey != _runtimeKey(turn.settings)
      end if
      if turn.generator is not void then
        gLoad = LoadState(void, void, true, 0, "Vorbereitung", turn.generator.model.name, clock.ticks(), 0, void)
        _layout()
        InvalidateRect(gApp.hwnd, 0, false)
      else if loadingModel then
        name = paths.fileName(turn.settings.modelPath)
        if turn.settings.remoteEndpoint != "" then name = turn.settings.remoteModel end if
        gLoad = LoadState(void, void, true, 0, "Vorbereitung", name, clock.ticks(), 0, void)
        _layout()
        InvalidateRect(gApp.hwnd, 0, false)
      end if
      if worker.Start([turn, events]) then
        gApp.events = events
        gApp.worker = worker
        _refreshSidebar()
        _showTurnStatus(gWorkspace.activeChatId)
        return
      end if
      events.Dispose()
      gInference.running = void
      if turn.generator is not void or loadingModel then gLoad.active = false _layout() InvalidateRect(gApp.hwnd, 0, false) end if
    end if
    if turn.stopSignal is not void then turn.stopSignal.close() end if
    _restoreTurnDraft(turn)
    gInference.outcomes.set(turn.chatId, "Inferenz-Thread konnte nicht starten.")
    if gWorkspace.activeChatId == turn.chatId then _showHistory(_transcriptView()) _restoreDraft() _setBusy(false) _showTurnStatus(turn.chatId) end if
  end while
end function

function _restoreTurnDraft(turn)
  global gInference
  if turn.readParts is not void then return end if
  gInference.drafts.set(turn.chatId, [turn.displayText, turn.mediaPath, turn.filePath])
end function

// A worker Stop can leave at a statement boundary, skipping driver cleanup.
// Let generators unwind normally and release their OpenCL and WinMM buffers.
function _cancelRunning()
  global gApp, gInference
  if gInference.running is not void and gInference.running.stopSignal is not void then
    gInference.running.stopSignal.set()
  else gApp.worker.Stop() end if
end function

function _stopSelectedTurn()
  global gApp, gWorkspace, gInference
  id = gWorkspace.activeChatId
  if gInference.running is not void and gInference.running.chatId == id then
    _cancelRunning()
    _status("Abbruch angefordert ...")
    return
  end if
  count = gInference.pending.len()
  if count == 0 then return end if
  for i = 0 to count - 1
    if gInference.pending.get(i).chatId == id then
      turn = gInference.pending.removeAt(i)
      _restoreTurnDraft(turn)
      _showHistory(_transcriptView())
      if turn.readParts is void then _restoreDraft() end if
      _setBusy(false)
      _refreshSidebar()
      _status("Aus Warteschlange entfernt.")
      return
    end if
  end for
end function

function _receiveTurnEvent(turn, event)
  global gWorkspace, gInference, gLayout, gLoad, gApp
  if event.kind == "generator-progress" then
    turn.audioStatus = event.text
    if gLoad.active and gLoad.worker is void then
      gLoad.percent = event.response
      gLoad.label = event.text
      InvalidateRect(gApp.hwnd, 0, false)
    end if
    if gWorkspace.activeChatId == turn.chatId and not gLayout.drawerOpen then _status(event.text) end if
    return
  end if
  if event.kind == "model-load" then
    if gLoad.active and gLoad.worker is void then
      gLoad.percent = event.response
      gLoad.label = event.text
      InvalidateRect(gApp.hwnd, 0, false)
    end if
    return
  end if
  if event.kind == "model-ready" then
    if gLoad.active and gLoad.worker is void then gLoad.active = false _layout() InvalidateRect(gApp.hwnd, 0, false) end if
    return
  end if
  if event.kind == "error" or event.kind == "cancelled" or (event.kind == "generated" and turn.generator is not void) then
    if gLoad.active and gLoad.worker is void then gLoad.active = false _layout() InvalidateRect(gApp.hwnd, 0, false) end if
  end if
  if event.kind == "narrated" then
    if event.result == "retry" then turn.readDuring = false
    else gInference.outcomes.set(turn.chatId, event.text) end if
    return
  end if
  if event.kind == "playback" or event.kind == "speech-started" then
    if event.kind == "speech-started" then
      if turn.questionEndedAt >= 0 and event.response >= turn.questionEndedAt then
        record = gWorkspace.findChat(turn.chatId)
        if record is not void then record.lastVoiceReplyMs = event.response - turn.questionEndedAt end if
        turn.questionEndedAt = -1
      end if
    else if typeof(event.response) == "int" then turn.generationMs = event.response - turn.startedAt end if
    turn.audioStatus = event.text
    if gWorkspace.activeChatId == turn.chatId and not gLayout.drawerOpen then
      _status(event.text)
      if event.kind == "speech-started" then _updateSpeedLabel() end if
    end if
    return
  end if
  if turn.readParts is not void then
    gInference.outcomes.set(turn.chatId, event.text)
    return
  end if
  turn.journal.add(event)
  completed = event.kind == "done" or event.kind == "generated"
  terminal = completed or event.kind == "error" or event.kind == "cancelled"
  if terminal and turn.generationMs < 0 then
    ended = clock.ticks()
    if event.kind == "generated" then ended = event.response end if
    turn.generationMs = ended - turn.startedAt
  end if
  if completed then
    record = gWorkspace.findChat(turn.chatId)
    if record is not void then
      record.lastGenerationMs = turn.generationMs
      record.lastTokensPerSecond = 0.0
      if event.kind == "done" then record.lastTokensPerSecond = chat.tokensPerSecond(event.response.stats) end if
    end if
  end if
  if event.kind == "done" then
    gInference.outcomes.set(turn.chatId, _doneStatus(event.response.stats))
  else if event.kind == "generated" then gInference.outcomes.set(turn.chatId, "Gespeichert · " + turn.generator.model.name + event.result)
  else if event.kind == "error" then gInference.outcomes.set(turn.chatId, event.text)
  else if event.kind == "cancelled" then gInference.outcomes.set(turn.chatId, "Generierung abgebrochen")
  end if
  if gWorkspace.activeChatId == turn.chatId and not gLayout.drawerOpen then
    if turn.streamResponses then _handleEvent(event)
    else _paintCompleteTurn(turn) end if
    if terminal then _updateGenerationUi(clock.ticks()) end if
  end if
end function

function _poll()
  global gApp, gHub, gInference, gWorkspace, gSpeechInput, gSpeedLabel, gLoad
  if gApp.worker is void then
    if not _speechActive() then
      gInference.images.releaseIdle()
      if gSpeechInput.recognizer is not void and clock.ticks() - gSpeechInput.lastQwenUse >= 60000 then _closeQwenSpeechModel() end if
    end if
    return
  end if
  turn = gInference.running
  for i = 0 to 99
    received = gApp.events.TryReceive()
    if not received.received then break end if
    _receiveTurnEvent(turn, received.value)
  end for
  if gApp.worker.IsAlive() then return end if
  gApp.worker.Join()
  workerStatus = gApp.worker.Status()
  gApp.worker.Close()
  if turn.stopSignal is not void then turn.stopSignal.close() end if
  while true
    received = gApp.events.TryReceive()
    if not received.received then break end if
    _receiveTurnEvent(turn, received.value)
  end while
  if gLoad.active and gLoad.worker is void then gLoad.active = false _layout() InvalidateRect(gApp.hwnd, 0, false) end if
  if workerStatus == "Stopped" and gApp.agent is not void then gApp.agent.cancelStream() end if
  if gInference.outcomes.get(turn.chatId) is void then
    if workerStatus == "Stopped" then _receiveTurnEvent(turn, chat.AgentEvent("cancelled", "", void, void, void))
    else _receiveTurnEvent(turn, chat.AgentEvent("error", "Inferenz ohne Antwort beendet.", void, void, void)) end if
  end if
  retryable = turn.readParts is void and gInference.boundChatId != turn.chatId
  tail = turn.journal.get(turn.journal.len() - 1)
  if tail is not void and tail.kind == "error" then retryable = true end if
  if tail is not void and tail.kind == "generated" then
    retryable = false
    persisted = try(_saveGenerated(turn))
    if typeof(persisted) == "error" then gInference.outcomes.set(turn.chatId, "Datei erzeugt, Verlauf nicht gespeichert: " + persisted.message) end if
  end if
  if retryable then _restoreTurnDraft(turn) end if
  if gInference.boundChatId == turn.chatId then
    persisted = try(gApp.conversation.save(gWorkspace.chatPath(turn.chatId)))
    if typeof(persisted) == "error" then gInference.outcomes.set(turn.chatId, "Chat konnte nicht gespeichert werden: " + persisted.message)
    else if not gApp.closing and tail is not void and tail.kind == "done" and turn.readVoice != "" and not turn.readDuring then
      queued = try(_queueReading(turn.chatId, tail.response.text, turn.readVoice, turn.questionEndedAt))
      if typeof(queued) == "error" then gInference.outcomes.set(turn.chatId, queued.message) end if
    end if
  end if
  saved = try(gWorkspace.save())
  gApp.events.Dispose()
  gApp.worker = void
  gApp.events = void
  gInference.running = void
  _refreshSidebar()
  _setBusy(_chatTurn(gWorkspace.activeChatId) is not void)
  if gWorkspace.activeChatId == turn.chatId then
    if retryable then _restoreDraft() end if
    if gInference.boundChatId == turn.chatId and gApp.conversation.profile == "qwen3asr" then _showHistory(_transcriptView()) end if
    _updateSpeedLabel()
  end if
  _showTurnStatus(gWorkspace.activeChatId)
  if gApp.closing then
    if not gHub.downloading then DestroyWindow(gApp.hwnd) end if
    return
  end if
  if gApp.smokeMode == "--smoke-live-read" then
    status = gInference.outcomes.get(turn.chatId)
    history = try(chat.readHistory(gWorkspace.chatPath(turn.chatId)))
    record = gWorkspace.findChat(turn.chatId)
    measured = record is not void and record.lastVoiceReplyMs >= 150
    if measured then measured = strings.endsWith(_readText(gSpeedLabel), "Bis Sprachausgabe " + _durationLabel(record.lastVoiceReplyMs)) end if
    if not measured then fs.writeAllText(gApp.smokeOutput, "voice reply timing missing")
    else if turn.readDuring and status == "Antwort vorgelesen" and turn.readVoice == "2" and gInference.pending.len() == 0 and typeof(history) != "error" and len(history.messages) == 2 and history.messages[1].role == "assistant" then
      fs.writeAllText(gApp.smokeOutput, "live read ok")
    else fs.writeAllText(gApp.smokeOutput, "live read failed · " + str(status)) end if
    DestroyWindow(gApp.hwnd)
    return
  end if
  if gApp.smokeMode == "--smoke-turn-load" then
    result = "turn load failed"
    if gApp.conversation is not void and gLoad.percent > 0 and not gLoad.active and strings.contains(_readText(gApp.transcriptEdit), "OK") then result = "turn load ok" end if
    fs.writeAllText(gApp.smokeOutput, result)
    DestroyWindow(gApp.hwnd)
    return
  end if
  if gApp.smokeMode == "--smoke-read" and gInference.pending.len() > 0 then
    _startNextTurn()
    return
  end if
  if gApp.smokeMode == "--smoke-read" or gApp.smokeMode == "--smoke-replay" then
    status = gInference.outcomes.get(turn.chatId)
    if turn.readVoice == "2" and turn.audioStatus != "Vorlesen wird vorbereitet …" and status == "Antwort vorgelesen" then
      if gApp.smokeMode == "--smoke-read" then
        gApp.smokeMode = "--smoke-replay"
        SetWindowTextW(gApp.inputEdit, "Ungesendeter Entwurf")
        _command(ID_READ_LAST)
        if gApp.worker is not void then return end if
      else if _readText(gApp.inputEdit) == "Ungesendeter Entwurf" then
        history = try(chat.readHistory(gWorkspace.chatPath(turn.chatId)))
        if typeof(history) != "error" and len(history.messages) == 2 and history.messages[1].role == "assistant" then
          fs.writeAllText(gApp.smokeOutput, "read aloud ok")
          DestroyWindow(gApp.hwnd)
          return
        end if
      end if
    end if
    fs.writeAllText(gApp.smokeOutput, "Read aloud failed · " + str(status))
    DestroyWindow(gApp.hwnd)
    return
  end if
  if gApp.smokeMode == "--smoke-queue" then
    if gInference.pending.len() > 0 then _startNextTurn() return end if
    result = try(_checkQueueSmoke())
    if typeof(result) == "error" then result = result.message end if
    fs.writeAllText(gApp.smokeOutput, result)
    DestroyWindow(gApp.hwnd)
    return
  end if
  if gApp.smokeOutput != "" then
    if gApp.smokeMode == "--smoke-generate-mosaic" then
      result = "mosaic gui failed"
      if tail is not void and tail.kind == "generated" and turn.generator.mosaicColumns == 2 and turn.generator.mosaicRows == 2 and turn.audioStatus == "Mosaik · alle Kacheln fertig" and gLoad.percent == 100 then
        data = try(fs.readAllBytes(tail.text))
        if typeof(data) != "error" then
          if len(data) > 24 and rawbytes.readU32BE(data, 16) == 448 and rawbytes.readU32BE(data, 20) == 448 then result = "mosaic gui ok" end if
        end if
      end if
      fs.writeAllText(gApp.smokeOutput, result)
      DestroyWindow(gApp.hwnd)
      return
    end if
    if gApp.smokeMode == "--smoke-generate" and tail is not void and tail.kind == "generated" then
      _showHistory()
      if not strings.contains(gApp.transcript, tail.text) then gApp.transcript = "Generator history failed" end if
      if turn.playSpeech and (turn.audioStatus == "" or tail.result != "") then gApp.transcript = "Playback failed" + tail.result end if
    end if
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
  _startNextTurn()
end function

function _setupRemoteSmoke(settings)
  global gProfiles, gProfileUi, gWorkspace, gApp
  _toggleDrawer()
  _selectDrawerPage(1)
  _editProfile("")
  SetWindowTextW(gProfileUi.nameEdit, "Remote test")
  SendMessageW(gProfileUi.kindCombo, CB_SETCURSEL, 1, 0)
  _showDrawerItems()
  if not IsWindowVisible(gProfileUi.endpoint) or IsWindowVisible(gApp.modelEdit) then return error(1785, "wrong remote controls") end if
  SetWindowTextW(gProfileUi.endpoint, settings.remoteEndpoint)
  SetWindowTextW(gProfileUi.remoteModel, settings.remoteModel)
  SetWindowTextW(gProfileUi.apiKey, "minillm-smoke-key")
  if settings.maxTokens > 0 then SetWindowTextW(gApp.maxEdit, str(settings.maxTokens)) end if
  saved = try(_saveProfile(true))
  if typeof(saved) == "error" then return saved end if
  reloaded = try(profiles.ModelProfiles.load(gWorkspace.root, cfg.Settings.defaults()))
  if typeof(reloaded) == "error" then return reloaded end if
  profile = reloaded.find(reloaded.defaultId)
  if profile is void or profile.name != "Remote test" or profile.settings.protectedApiKey == "" or profile.settings.maxTokens != settings.maxTokens then return error(1785, "remote profile was not saved") end if
  gProfiles = reloaded
  _toggleDrawer()
  return true
end function

function _startQueueSmoke()
  global gApp, gWorkspace, gInference, gSpeedLabel
  SetWindowTextW(gApp.inputEdit, "Say only the word sunrise.")
  _command(ID_SEND)
  first = gWorkspace.activeChatId
  if gApp.worker is void or first == "" then return error(1785, "first turn failed to start") end if
  started = gInference.running.startedAt
  _updateGenerationUi(started + 110)
  spinning = _readText(gApp.transcriptEdit)
  _updateGenerationUi(started + 220)
  if gApp.spinnerFrame < 0 or not strings.contains(spinning, "MINILLM ") or spinning == _readText(gApp.transcriptEdit) then return error(1785, "spinner did not animate beside the assistant heading") end if
  if not strings.endsWith(_readText(gSpeedLabel), "220 ms") then return error(1785, "generation timer did not advance") end if
  _command(ID_CLEAR)
  SetWindowTextW(gApp.inputEdit, "Say only the word moonlight.")
  _command(ID_SEND)
  second = gWorkspace.activeChatId
  if second == "" or second == first or gInference.pending.len() != 1 then return error(1785, "second turn did not queue") end if
  _command(ID_CLEAR)
  SetWindowTextW(gApp.inputEdit, "Cancel this queued prompt.")
  _command(ID_SEND)
  if gInference.pending.len() != 2 then return error(1785, "third turn did not queue") end if
  _stopSelectedTurn()
  if gInference.pending.len() != 1 or _readText(gApp.inputEdit) != "Cancel this queued prompt." then return error(1785, "queued cancellation lost its draft") end if
  _selectChatById(first)
  if not strings.contains(_readText(gApp.transcriptEdit), "sunrise") or not gApp.busy then return error(1785, "first active chat did not repaint") end if
  _selectChatById(second)
  if not strings.contains(_readText(gApp.transcriptEdit), "moonlight") or not gApp.busy then return error(1785, "queued chat did not repaint") end if
  return true
end function

function _checkQueueSmoke()
  global gApp, gWorkspace, gSpeedLabel
  if len(gWorkspace.chats) != 3 then return "wrong number of chats" end if
  expected = ["sunrise", "moonlight"]
  for i = 0 to 1
    record = gWorkspace.chats[i]
    history = chat.readHistory(gWorkspace.chatPath(record.id))
    if len(history.messages) != 2 or not strings.contains(history.messages[0].content, expected[i]) or not strings.contains(strings.toLowerAscii(history.messages[1].content), expected[i]) then return "mixed or missing messages for " + expected[i] end if
    if record.lastTokensPerSecond <= 0 or record.lastGenerationMs < 0 then return "missing generation stats" end if
  end for
  if fs.isFile(gWorkspace.chatPath(gWorkspace.chats[2].id)) then return "cancelled chat was executed" end if
  response = _readText(gApp.transcriptEdit)
  if not strings.contains(response, "moonlight") or strings.contains(response, "sunrise") then return "visible transcript switched incorrectly" end if
  if gApp.spinnerFrame >= 0 or not strings.endsWith(_readText(gSpeedLabel), _durationLabel(gWorkspace.chats[1].lastGenerationMs)) then return "generation indicators did not settle" end if
  return "queue ok"
end function

function _doneStatus(stats)
  reason = stats.finishReason
  if reason == "repetition" then reason = "Wiederholung gestoppt" end if
  if reason == "context_limit" then reason = "Kontextfenster voll" end if
  if reason == "max_tokens" then reason = "Ausgabelimit erreicht" end if
  if reason == "length" then reason = "Anbieterlimit erreicht" end if
  if stats.outputTokens <= 0 then return "Fertig · " + str(stats.elapsedMs) + " ms · " + reason end if
  return "Fertig: " + str(stats.outputTokens) + " Tokens, " + chat.formatTokenRate(chat.tokensPerSecond(stats)) + " Tok/s, " + str(stats.elapsedMs) + " ms, " + reason
end function

function _handleEvent(event)
  global gApp, gWorkspace
  if event.kind == "text" then _appendMarkdown(event.text) return end if
  _finishMarkdown()
  if event.kind == "generated" then _appendGenerated(event.text) return end if
  if event.kind == "tool_call" then _append("\r\n[Tool: " + event.call.name + "]\r\n") return end if
  if event.kind == "tool_result" then _append("[Ergebnis: " + event.result + "]\r\n") return end if
  if event.kind == "error" then _append("\r\nFehler: " + event.text + "\r\n") _status(event.text) return end if
  if event.kind == "cancelled" then _append("\r\n[Abgebrochen]\r\n") _status("Generierung abgebrochen") return end if
  if event.kind == "done" then
    _append("\r\n\r\n")
    _updateSpeedLabel()
    _status(_doneStatus(event.response.stats))
  end if
end function

function _showHistory(view = void)
  global gApp, gWorkspace, gLayout
  gApp.markdownStart = -1
  gApp.markdownText = ""
  gApp.spinnerOffset = -1
  gApp.spinnerFrame = -1
  gApp.transcript = ""
  SetWindowTextW(gApp.transcriptEdit, "")
  ShowWindow(gApp.transcriptEdit, 0)
  InvalidateRect(gApp.hwnd, 0, false)
  if gLayout.drawerOpen then return end if
  id = gWorkspace.activeChatId
  if id == "" then return end if
  location = try(gWorkspace.chatPath(id))
  if typeof(location) == "string" and fs.isFile(location) then
    history = try(chat.readHistory(location))
    if typeof(history) == "error" then _append("Verlauf konnte nicht geladen werden: " + history.message) return end if
    for each message in history.messages
      content = message.displayContent
      if message.role == "assistant" then content = chat._visible(message.content, history.profile, "auto") end if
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
      if message.role == "assistant" and history.profile == "generation" then
        _append("MINILLM\r\n")
        for each path in message.filePaths
          _appendGenerated(path)
        end for
      else if message.role == "assistant" and content != "" then
        _append("MINILLM\r\n")
        _appendMarkdown(content)
        _finishMarkdown()
        _append("\r\n\r\n")
      end if
      if message.role == "tool" then _append("[Tool-Ergebnis: " + content + "]\r\n") end if
    end for
  end if
  turn = _chatTurn(id)
  if turn is not void then _paintTurn(turn) end if
  if view is void then _scrollTranscript()
  else _restoreTranscriptView(gApp.transcriptEdit, view) end if
end function

function _saveChat(path)
  global gWorkspace
  if gWorkspace.activeChatId == "" then return error(1785, "Kein Chat ausgewählt.") end if
  return _exportSidebarChat(gWorkspace.activeChatId, path)
end function

function _openChat(path)
  global gApp, gWorkspace, gProfiles, gInference
  if not fs.isFile(path) then return error(1785, "Chat-Datei nicht gefunden.") end if
  history = try(chat.readHistory(path))
  if typeof(history) == "error" then return history end if
  profileId = ""
  for each profile in gProfiles.entries
    if profile.settings.modelPath == history.modelPath then profileId = profile.id break end if
  end for
  if history.profile == "generation" then
    if _generatorById(history.modelPath) is void then return error(1785, "Unbekannter Generator.") end if
    profileId = history.modelPath
  end if
  _rememberDraft()
  record = try(gWorkspace.newChat(paths.fileName(path), profileId))
  if typeof(record) == "error" then return record end if
  copied = try(fs.copyFile(path, gWorkspace.chatPath(record.id), true))
  if typeof(copied) == "error" then
    rolledBack = try(gWorkspace.deleteChat(record.id))
    _refreshSidebar()
    return copied
  end if
  _closeNemotronModel()
  _restoreDraft()
  _showHistory()
  _refreshSidebar()
  _updateSpeedLabel()
  _setBusy(false)
  _status("Chat geladen: " + path)
  return true
end function

function _syncSpeechSettings()
  global gWorkspace, gVoice, gReadReplies, gReadDuring
  index = 3
  if gWorkspace.speechVoice != "random" then index = toNumber(gWorkspace.speechVoice) - 1 end if
  SendMessageW(gVoice, CB_SETCURSEL, index, 0)
  checked = 0
  if gWorkspace.readReplies then checked = 1 end if
  SendMessageW(gReadReplies, BM_SETCHECK, checked, 0)
  checked = 0
  if gWorkspace.readDuringReply then checked = 1 end if
  SendMessageW(gReadDuring, BM_SETCHECK, checked, 0)
  EnableWindow(gReadDuring, gWorkspace.readReplies)
end function

function _saveSpeechSettings()
  global gWorkspace, gVoice, gReadReplies, gReadDuring
  index = SendMessageW(gVoice, CB_GETCURSEL, 0, 0)
  if index < 0 or index > 3 then return end if
  previous = gWorkspace.speechVoice
  enabled = gWorkspace.readReplies
  during = gWorkspace.readDuringReply
  gWorkspace.speechVoice = str(index + 1)
  if index == 3 then gWorkspace.speechVoice = "random" end if
  gWorkspace.readReplies = SendMessageW(gReadReplies, BM_GETCHECK, 0, 0) == 1
  gWorkspace.readDuringReply = SendMessageW(gReadDuring, BM_GETCHECK, 0, 0) == 1
  EnableWindow(gReadDuring, gWorkspace.readReplies)
  saved = try(gWorkspace.save())
  if typeof(saved) == "error" then
    gWorkspace.speechVoice = previous
    gWorkspace.readReplies = enabled
    gWorkspace.readDuringReply = during
    _syncSpeechSettings()
    _error(saved.message)
  else _settingsStatus("Sprachausgabe gespeichert. Gilt ab der nächsten Anfrage.") end if
end function

function _command(id)
  global gApp, gHub, gNav, gWorkspace, gLayout, gAccess, gInstalledModules, gProfiles, gProfileUi
  global gSpeechInput, gLoad, gChatModelIds
  if id == 0 then return end if
  // The progress view of a running turn still allows other chats to queue work.
  turnCommand = gLoad.worker is void and (id == ID_STOP or id == ID_SEND or id == ID_CLEAR or id == ID_CHAT_LIST or id == ID_PROJECT_LIST)
  if gLoad.active and not turnCommand and id != ID_DRAWER and id != ID_DRAWER_CLOSE and id != ID_RESOURCES_TAB and id != ID_GENERAL_TAB and id != ID_MODEL_TAB and id != ID_TUNING_TAB and id != ID_HUB_TAB and id != ID_RIGHTS_TAB then return end if
  if id == ID_DICTATE or id == ID_VOICE_CHAT then
    result = void
    if not _speechActive() then result = try(_startSpeech(id == ID_VOICE_CHAT))
    else if gSpeechInput.recorder is not void and gSpeechInput.voiceTurn == (id == ID_VOICE_CHAT) then
      result = try(_finishSpeech(true))
    end if
    if typeof(result) == "error" then _status(result.message) end if
    return
  end if
  if _speechActive() then
    if id == ID_STOP then
      result = try(_cancelSpeech())
      if typeof(result) == "error" then _status(result.message) end if
    end if
    return
  end if
  if id == ID_ASR_ENGINE then
    result = try(_chooseSpeechEngine())
    if typeof(result) == "error" then _settingsStatus(result.message) end if
    return
  end if
  if id == ID_ASR_MODEL or id == ID_ASR_PROJECTOR then
    result = try(_chooseSpeechInput(id))
    if typeof(result) == "error" then _settingsStatus(result.message) end if
    return
  end if
  if id == ID_VOICE or id == ID_READ_REPLIES or id == ID_READ_DURING then _saveSpeechSettings() return end if
  if id == ID_READ_LAST then
    read = try(_readLastAnswer())
    if typeof(read) == "error" then _status(read.message) end if
    return
  end if
  if id == ID_STOP then _stopSelectedTurn() return end if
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
    if typeof(written) == "error" then _error(written.message) else _settingsStatus("Projektgedächtnis gespeichert.") end if
    return
  end if
  if id == ID_THEME then
    theme = "light"
    if gWorkspace.theme == "light" then theme = "dark" end if
    _setTheme(theme)
    SetWindowTextW(gNav.themeButton, _themeLabel())
    _settingsStatus("Design gespeichert.")
    return
  end if
  if id == ID_RESPONSE_DISPLAY then
    selection = SendMessageW(gLayout.responseDisplay, CB_GETCURSEL, 0, 0)
    if selection < 0 then return end if
    previous = gWorkspace.streamResponses
    if previous == (selection == 0) then return end if
    gWorkspace.streamResponses = selection == 0
    saved = try(gWorkspace.save())
    if typeof(saved) == "error" then
      gWorkspace.streamResponses = previous
      SendMessageW(gLayout.responseDisplay, CB_SETCURSEL, 1 - selection, 0)
      _error(saved.message)
    else _settingsStatus("Antwortanzeige gespeichert. Gilt ab der nächsten Anfrage.") end if
    return
  end if
  if id == ID_DRAWER or id == ID_DRAWER_CLOSE then _toggleDrawer() return end if
  if id == ID_MODEL_TAB or id == ID_PROFILE_BASIC then _selectDrawerPage(1) return end if
  if id == ID_TUNING_TAB then _selectDrawerPage(2) return end if
  if id == ID_GENERAL_TAB then _selectDrawerPage(5) return end if
  if id == ID_RESOURCES_TAB then _selectDrawerPage(9) return end if
  if id == ID_RIGHTS_TAB or id == ID_TOOL_RULES_TAB then _selectDrawerPage(6) return end if
  if id == ID_MODULES_TAB then _selectDrawerPage(7) return end if
  if id == ID_HUB_TAB then _selectDrawerPage(3) return end if
  if id == ID_CATALOG_TAB then _selectCatalogSource(hub.HUGGING_FACE) return end if
  if id == ID_MODELSCOPE_TAB then _selectCatalogSource(hub.MODEL_SCOPE) return end if
  if id == ID_LOCAL_MODELS_TAB then _selectDrawerPage(8) return end if
  if id == ID_SETUP_TAB then _selectDrawerPage(DRAWER_SETUP) return end if
  if id == ID_SETUP_MODEL then _refreshSetup() return end if
  if id == ID_SETUP_INSTALL then _startSetup() return end if
  if id == ID_CATALOG_SEARCH then _startCatalogSearch() return end if
  if id == ID_CATALOG_RESULTS then _selectCatalogModel() return end if
  if id == ID_CATALOG_VARIANT or id == ID_CATALOG_PROJECTOR then _catalogChoiceChanged() return end if
  if id == ID_RIGHTS_SAVE then
    savedRights = try(_applyRightsControls())
    if typeof(savedRights) == "error" then _error(savedRights.message) else _settingsStatus("Werkzeugrechte gespeichert.") end if
    return
  end if
  if id == ID_ADD_READ_FOLDER or id == ID_ADD_WRITE_FOLDER then
    addedFolder = try(_changeFolderGrant(id == ID_ADD_WRITE_FOLDER))
    if typeof(addedFolder) == "error" then _error(addedFolder.message) else _settingsStatus("Ordnerfreigaben aktualisiert.") end if
    return
  end if
  if id == ID_REMOVE_FOLDER then
    removedFolder = try(_removeFolderGrant())
    if typeof(removedFolder) == "error" then _error(removedFolder.message) else _settingsStatus("Ordnerfreigabe entfernt.") end if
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
    _settingsStatus("Modul installiert: " + installed.name + ". Werkzeug separat freigeben.")
    return
  end if
  if id == ID_MODULE_TOGGLE then
    changed = try(_toggleModuleTool())
    if typeof(changed) == "error" then _error(changed.message) else _settingsStatus("Modulrecht aktualisiert.") end if
    return
  end if
  if id == ID_HUB_INSTALLED then return end if
  if id == ID_HUB_CATALOG then _applyHubPreset(SendMessageW(gHub.catalogCombo, CB_GETCURSEL, 0, 0)) return end if
  if id == ID_HUB_SELECT then _selectInstalled() return end if
  if id == ID_HUB_DOWNLOAD then _startHubDownload() return end if
  if id == ID_BROWSE_MODEL then
    path = _fileDialog(false, "GGUF-Modell auswaehlen")
    if path != "" then SetWindowTextW(gApp.modelEdit, path) _syncProfilePaths() end if
    return
  end if
  if id == ID_BROWSE_PROJECTOR then
    path = _fileDialog(false, "Multimodalen Projektor auswaehlen")
    if path != "" then SetWindowTextW(gApp.projectorEdit, path) _syncProfilePaths() end if
    return
  end if
  if id == ID_PROFILE_PICK then _selectProfile() return end if
  if id == ID_PROFILE_NEW then _editProfile("") return end if
  if id == ID_PROFILE_KIND then
    selected = SendMessageW(gProfileUi.kindCombo, CB_GETCURSEL, 0, 0)
    if selected == 2 then
      SendMessageW(gProfileUi.kindCombo, CB_SETCURSEL, gProfileUi.draftKind, 0)
      _selectDrawerPage(3)
    else
      gProfileUi.draftKind = selected
      _showDrawerItems()
    end if
    return
  end if
  if id == ID_PROFILE_PATHS then
    gProfileUi.showPaths = not gProfileUi.showPaths
    caption = "Pfade anzeigen"
    if gProfileUi.showPaths then caption = "Dateinamen anzeigen" end if
    SetWindowTextW(gProfileUi.showPathsButton, caption)
    _syncProfilePaths()
    _showDrawerItems()
    return
  end if
  if id == ID_PROFILE_DELETE then
    removed = try(_deleteProfile())
    if typeof(removed) == "error" then _error(removed.message) end if
    return
  end if
  if id == ID_CHAT_MODEL then
    index = SendMessageW(gProfileUi.chatCombo, CB_GETCURSEL, 0, 0)
    if index < 0 or index >= len(gChatModelIds) or gWorkspace.activeChatId != "" then return end if
    choice = gChatModelIds[index]
    generator = _generatorById(choice)
    if generator is void then
      profile = gProfiles.find(choice)
      if profile is void or not _profileSelectable(profile) then _refreshProfiles() return end if
      gProfileUi.chosenId = choice
      _status("Chat bereit")
    else
      if not _generatorSelectable(generator) then _refreshProfiles() return end if
      if gApp.mediaPath != "" or gApp.filePath != "" then
        if MessageBoxW(gApp.hwnd, "Dieser Generator nutzt nur Text. Anhang aus dem Entwurf entfernen?", "Generator auswählen", 0x124) != 6 then
          _syncChatModel()
          return
        end if
        gApp.mediaPath = ""
        gApp.filePath = ""
        _updatePendingLabel()
      end if
      gProfileUi.chosenId = choice
      _status(generator.name + " · Lokal bereit")
    end if
    _syncComposer()
    _layout()
    InvalidateRect(gApp.hwnd, 0, false)
    return
  end if
  if id == ID_MOSAIC then _updateMosaicSummary() return end if
  if id == ID_OPEN_RESULT or id == ID_OUTPUT_FOLDER then _openGenerated(id == ID_OPEN_RESULT) return end if
  if id == ID_LOAD_MODEL then
    standard = SendMessageW(gProfileUi.defaultCheck, BM_GETCHECK, 0, 0) == 1 and gProfileUi.editingId != gProfiles.defaultId
    saved = try(_saveProfile(standard))
    if typeof(saved) == "error" then _error(saved.message) end if
    return
  end if
  if id == ID_DEMO then
    enabled = SendMessageW(gApp.demoCheck, BM_GETCHECK, 0, 0) == 1
    policy = gWorkspace.activePolicy()
    changed = try(policy.setTool("add_numbers", enabled))
    if typeof(changed) == "error" then _error(changed.message) return end if
    saved = try(gWorkspace.save())
    if typeof(saved) == "error" then _error(saved.message) return end if
    _syncRightsControls()
    label = "deaktiviert"
    if enabled then label = "aktiviert" end if
    _settingsStatus("Demo-Tool " + label + ".")
    return
  end if
  if id == ID_SEND then _send() return end if
  if id == ID_SETTINGS then
    path = _fileDialog(false, "JSON- oder XML-Settings laden")
    if path == "" then return end if
    loaded = try(cfg.Settings.load(path))
    if typeof(loaded) == "error" then _error(loaded.message) return end if
    _editProfile("")
    gApp.settings = loaded
    SetWindowTextW(gProfileUi.nameEdit, paths.fileName(path))
    _showSettings()
    _selectDrawerPage(1)
    _settingsStatus("Importiert. Speichere das neue Profil.")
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
  global gApp, gHub, gGdiToken, gNav, gInference, gSpeechInput, gLayout
  if message == WM_CREATE then _buildControls(hwnd) return 0 end if
  if message == WM_SIZE then _layout() return 0 end if
  if message == WM_GETMINMAXINFO then
    limits = bytes(40, 0)
    MoveNativeBytes(nativeBytesPtr(limits), lParam, 40)
    rawbytes.writeU32LE(limits, 24, 880)
    rawbytes.writeU32LE(limits, 28, 590)
    MoveNativeBytes(lParam, nativeBytesPtr(limits), 40)
    return 0
  end if
  if message == WM_MOUSEWHEEL and gLayout.drawerOpen then
    delta = (wParam >> 16) & 0xFFFF
    if delta >= 0x8000 then delta = delta - 0x10000 end if
    _scrollDrawer(gLayout.scroll - delta * 60 div 120)
    return 0
  end if
  if message == WM_VSCROLL and gLayout.drawerOpen and lParam == gLayout.scrollbar then
    code = wParam & 0xFFFF
    position = gLayout.scroll
    if code == 0 then position = position - 30
    else if code == 1 then position = position + 30
    else if code == 2 then position = position - gLayout.viewportHeight + 30
    else if code == 3 then position = position + gLayout.viewportHeight - 30
    else if code == 4 or code == 5 then
      info = bytes(28, 0)
      rawbytes.writeU32LE(info, 0, 28)
      rawbytes.writeU32LE(info, 4, 16)
      if GetScrollInfo(gLayout.scrollbar, SB_CTL, info) then position = rawbytes.readU32LE(info, 24) end if
    else if code == 6 then position = 0
    else if code == 7 then position = gLayout.scrollMax end if
    _scrollDrawer(position)
    return 0
  end if
  if message == WM_PAINT then _paint() return 0 end if
  if message == WM_PRINTCLIENT then
    size = _clientSize()
    _paintClient(wParam, size[0], size[1])
    return 0
  end if
  if message == WM_ERASEBKGND then return 1 end if
  if message == WM_DRAWITEM then
    kind = bytes(4, 0)
    MoveNativeBytes(nativeBytesPtr(kind), lParam, 4)
    if rawbytes.readU32LE(kind, 0) == 3 then _drawCombo(lParam)
    else if rawbytes.readU32LE(kind, 0) == 2 then _drawList(lParam)
    else _drawButton(lParam) end if
    return 1
  end if
  if message == WM_MEASUREITEM then _measureCombo(lParam) return 1 end if
  if message == WM_CTLCOLOREDIT or message == WM_CTLCOLORLISTBOX or message == WM_CTLCOLORSTATIC or message == WM_CTLCOLORBTN then return _controlColor(wParam, lParam, message) end if
  if message == WM_CONTEXTMENU and wParam == gNav.chatList and not _speechActive() then
    result = try(_showChatContextMenu(lParam))
    if typeof(result) == "error" then _error(result.message) _refreshSidebar() end if
    return 0
  end if
  if message == WM_COMMAND then
    id = wParam & 0xFFFF
    notification = (wParam >> 16) & 0xFFFF
    if id == ID_HUB_REPO or id == ID_HUB_FILE or id == ID_HUB_PROJECTOR then
      if notification == EN_CHANGE then _invalidateHubPreview() end if
    else if id == ID_IMAGE_WIDTH or id == ID_IMAGE_HEIGHT or id == ID_MOSAIC_COLUMNS or id == ID_MOSAIC_ROWS then
      if notification == EN_CHANGE then _updateMosaicSummary() end if
    else if id == ID_CHAT_FILTER then
      if notification == EN_CHANGE then _refreshSidebar() end if
    else if id == ID_CHAT_MODEL then
      if notification == 7 then _refreshProfiles()
      else if notification == 1 then _command(id) end if
    else if id == ID_PROFILE_KIND or id == ID_RESPONSE_DISPLAY or id == ID_VOICE or id == ID_ASR_ENGINE or id == ID_CATALOG_VARIANT or id == ID_CATALOG_PROJECTOR or id == ID_SETUP_MODEL then
      if notification == 1 then _command(id) end if
    else if id == ID_PROJECT_LIST or id == ID_CHAT_LIST or id == ID_PROFILE_PICK or id == ID_CATALOG_RESULTS then
      if notification == 1 then _command(id) end if
    else _command(id) end if
    return 0
  end if
  if message == WM_TIMER then
    _pollModelLoad()
    _pollHub()
    if not gApp.closing or gApp.worker is not void then _poll() end if
    if _speechActive() then _pollSpeech() end if
    if gInference.running is not void or gApp.spinnerFrame >= 0 then _updateGenerationUi(clock.ticks()) end if
    if gLayout.drawerOpen and gLayout.drawerPage == 9 and clock.ticks() - gResources.lastRefresh >= 1000 then _refreshResources() end if
    return 0
  end if
  if message == WM_CLOSE then
    gInference.pending.clear()
    if gSpeechInput.recorder is not void then result = try(_cancelSpeech()) end if
    if gLoad.active then
      gApp.closing = true
      _status("Beenden nach Modell-Laden ...")
    else if gApp.worker is not void then
      gApp.closing = true
      _cancelRunning()
      if gHub.downloading then _cancelHubTransfer() end if
      _status("Beenden nach Abbruch ...")
    else if _speechActive() then
      gApp.closing = true
      _cancelSpeech()
      if gHub.downloading then _cancelHubTransfer() end if
    else if gHub.downloading then gApp.closing = true _cancelHubTransfer() _status("Download wird beendet ...")
    else
      archived = try(_autosaveChat())
      if typeof(archived) == "error" then _error(archived.message) return 0 end if
      DestroyWindow(hwnd)
    end if
    return 0
  end if
  if message == WM_DESTROY then
    KillTimer(hwnd, 1)
    _closeSpeechModel()
    gInference.images.close()
    if gApp.conversation is not void then gApp.conversation.close() end if
    if gGdiToken != 0 then GdiplusShutdown(gGdiToken) end if
    _freeSkin()
    PostQuitMessage(0)
    return 0
  end if
  return DefWindowProcW(hwnd, message, wParam, lParam)
end function

function _profileForLaunch(settings)
  global gProfiles
  valid = try(settings.validate())
  if typeof(valid) == "error" then return valid end if
  for each profile in gProfiles.entries
    if profile.settings.modelPath == settings.modelPath and profile.settings.projectorPath == settings.projectorPath then return profile.id end if
  end for
  if settings.remoteEndpoint == "" and not fs.isFile(settings.modelPath) then return error(1784, "GGUF-Datei für den Programmstart nicht gefunden.") end if
  name = paths.fileName(settings.modelPath)
  if settings.remoteEndpoint != "" then name = settings.remoteModel end if
  id = try(uuid.v4())
  if typeof(id) == "error" then return id end if
  saved = try(gProfiles.put(profiles.ModelProfile(id, name, settings), false))
  if typeof(saved) == "error" then return saved end if
  return id
end function

function main(args)
  global gApp, gLayout, gHub, gCatalog, gNav, gWorkspace, gPalette, gPrompt, gAccess, gSpeedLabel, gPendingLabel, gPendingPreview, gGdiToken, gPreviewCounter, gInstalledModules, gInference, gProfiles, gProfileUi, gLiveSpeech, gVoice, gReadReplies, gReadDuring, gLoad, gResources
  global gSpeechInput, gChatModelIds, gGeneratorChecked, gGeneratorReady, gGeneratorInt8, gImageSizes, gImageKey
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
    if args[0] == "--smoke-scroll" or args[0] == "--smoke-markdown" or args[0] == "--smoke-render-views" then
      if len(args) != 2 then return 2 end if
      smokeMode = args[0]
      smokeOutput = args[1]
    else if args[0] == "--smoke-preview" or args[0] == "--smoke-file" or args[0] == "--smoke-chat-menu" or args[0] == "--smoke-generate" or args[0] == "--smoke-generate-mosaic" or args[0] == "--smoke-setup-generator" then
      if len(args) != 3 and not (len(args) == 4 and args[0] == "--smoke-generate" and args[1] == "drama3" and args[3] == "--play") then return 2 end if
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
    else if args[0] == "--smoke-load" or args[0] == "--smoke-turn-load" then
      if len(args) != 3 then return 2 end if
      smokeMode = args[0]
      settings.modelPath = args[1]
      smokeOutput = args[2]
    else if args[0] == "--smoke-generator-options" then
      if len(args) != 3 then return 2 end if
      smokeMode = args[0]
      settings.modelPath = args[1]
      smokeOutput = args[2]
    else if args[0] == "--smoke-layout" then
      if len(args) != 2 and len(args) != 3 then return 2 end if
      smokeMode = "--smoke-layout"
      smokeOutput = args[1]
      if len(args) == 3 then smokeMediaPath = args[2] end if
    else if args[0] == "--smoke" or args[0] == "--smoke-read" or args[0] == "--smoke-live-read" or args[0] == "--smoke-tool" or args[0] == "--smoke-cancel" or args[0] == "--smoke-save-load" or args[0] == "--smoke-queue" or args[0] == "--smoke-remote" or args[0] == "--smoke-image" or args[0] == "--smoke-audio" or args[0] == "--smoke-settings" then
      smokeMode = args[0]
      if (smokeMode == "--smoke-image" or smokeMode == "--smoke-audio") and len(args) != 5 then return 2 end if
      if smokeMode == "--smoke-save-load" and len(args) != 4 then return 2 end if
      if (smokeMode == "--smoke-settings" or smokeMode == "--smoke-remote") and len(args) != 3 then return 2 end if
      if (smokeMode == "--smoke" or smokeMode == "--smoke-read" or smokeMode == "--smoke-live-read" or smokeMode == "--smoke-tool" or smokeMode == "--smoke-cancel" or smokeMode == "--smoke-queue") and len(args) != 3 then return 2 end if
      settings.modelPath = args[1]
      smokeOutput = args[2]
      if smokeMode == "--smoke-save-load" then smokeChatPath = args[3] end if
      if smokeMode == "--smoke-image" or smokeMode == "--smoke-audio" then
        settings.projectorPath = args[2]
        smokeMediaPath = args[3]
        smokeOutput = args[4]
      end if
      if smokeMode == "--smoke-audio" then settings.systemPrompt = "" end if
      if smokeMode == "--smoke-settings" or smokeMode == "--smoke-remote" then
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
  gLayout = UiLayout(false, false, 930, [], 0, 5, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0)
  gHub = HubControls(0, 0, 0, 0, 0, 0, 0, [], void, void, false, "", "", 0, "", "", "", false, void, void)
  gCatalog = CatalogControls(0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, [], [], [], void, false, hub.HUGGING_FACE)
  gLoad = LoadState(void, void, false, 0, "", "", 0, 0, void)
  gResources = ResourceControls(0, 0, 0, 0)
  gChatModelIds = []
  gGeneratorChecked = false
  gGeneratorReady = false
  gGeneratorInt8 = false
  gImageSizes = map.HashMap.new()
  gImageKey = ""
  gNav = NavControls(0, 0, 0, 0, 0, 0, 0, [])
  gPrompt = PromptControls(0, 0)
  gAccess = AccessControls(0, 0, [], 0, 0, 0, 0, 0, 0, 0, 0, [], 0)
  gSpeedLabel = 0
  gPendingLabel = 0
  gPendingPreview = 0
  gPreviewCounter = 0
  gGdiToken = 0
  gdiInput = bytes(24, 0)
  rawbytes.writeU32LE(gdiInput, 0, 1)
  gdiSlot = bytes(8, 0)
  if GdiplusStartup(gdiSlot, gdiInput, 0) == 0 then gGdiToken = _readPointer(gdiSlot, 0) end if
  legacySettings = settings
  if smokeMode == "--smoke-remote" then legacySettings = cfg.Settings.defaults() end if
  gProfiles = try(profiles.ModelProfiles.load(gWorkspace.root, legacySettings))
  if typeof(gProfiles) == "error" then
    MessageBoxW(0, "Modellprofile konnten nicht gelesen werden: " + gProfiles.message, "MiniLLM", 0x10)
    return 1
  end if
  initialProfileId = gProfiles.defaultId
  if len(args) > 0 and smokeOutput == "" and settings.modelPath != "" then
    requested = try(_profileForLaunch(settings))
    if typeof(requested) == "error" then
      MessageBoxW(0, requested.message, "MiniLLM", 0x10)
      return 2
    end if
    initialProfileId = requested
  end if
  gProfileUi = ProfileControls(0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, [], [], initialProfileId, initialProfileId, 0, 0, 0, 0, 0, 0, false, 0)
  chosen = gProfiles.find(initialProfileId)
  if chosen is not void then settings = chosen.settings end if
  gInference = InferenceQueue(list.List.new(), void, "", "", map.HashMap.new(), map.HashMap.new(), generation.ImageSession.create())
  gSpeechInput = SpeechInput(0, 0, 0, 0, 0, 0, void, void, void, false, "", void, void, void, 0, -1, 0)
  gApp = GuiState(0, instance, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, TuningControls(0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0), "", settings, void, void, void, void, false, false, "", "", smokeOutput, smokeMode, smokeChatPath, -1, "", -1, -1, void)
  name = _wideAscii("MiniLLMGuiWindow")
  definition = bytes(72, 0)
  rawbytes.writeU32LE(definition, 0, 0)
  _putPointer(definition, 8, nativeCallback(_wndproc, "wndproc"))
  _putPointer(definition, 24, instance)
  _putPointer(definition, 40, LoadCursorW(0, 32512))
  _putPointer(definition, 48, 16)
  _putPointer(definition, 64, nativeBytesPtr(name))
  // RegisterClassW returns a 16-bit ATOM in the low bits of the return register.
  registered = RegisterClassW(definition) & 0xFFFF
  hwnd = CreateWindowExW(0, "MiniLLMGuiWindow", "MiniLLM · Chat", 0x00CF0000 | WS_VISIBLE | WS_CLIPCHILDREN, 100, 100, 1280, 760, 0, 0, instance, 0)
  if hwnd == 0 then MessageBoxW(0, "Fenster konnte nicht erstellt werden (class=" + str(registered) + ", win32=" + str(GetLastError()) + ").", "MiniLLMGui", 0x10) return 1 end if
  dark = bytes(4, 0)
  if gWorkspace.theme == "dark" then rawbytes.writeU32LE(dark, 0, 1) end if
  DwmSetWindowAttribute(hwnd, 20, dark, 4)
  ShowWindow(hwnd, 5)
  UpdateWindow(hwnd)
  _layout()
  if smokeOutput != "" then
    if smokeMode == "--smoke-setup-generator" then
      _command(ID_DRAWER)
      _command(ID_HUB_TAB)
      _command(ID_SETUP_TAB)
      for i = 0 to len(gHub.setupModels) - 1
        if gHub.setupModels[i].key == smokeMediaPath then
          SendMessageW(gHub.setupModel, CB_SETCURSEL, i, 0)
          _command(ID_SETUP_MODEL)
          _command(ID_SETUP_INSTALL)
          break
        end if
      end for
      if not gHub.downloading then
        fs.writeAllText(smokeOutput, "generator setup did not start")
        DestroyWindow(hwnd)
        return 1
      end if
    end if
    if smokeMode == "--smoke-render-views" then
      result = try(_renderViews(smokeOutput))
      if typeof(result) == "error" then
        fs.writeAllText(paths.join(smokeOutput, "error.txt"), result.message)
      end if
      DestroyWindow(hwnd)
      if typeof(result) == "error" then return 1 end if
      return 0
    end if
    if smokeMode == "--smoke-chat-menu" then
      result = try(_smokeChatMenu(smokeMediaPath))
      if typeof(result) == "error" then result = result.message end if
      fs.writeAllText(smokeOutput, result)
      DestroyWindow(hwnd)
      if result == "chat menu ok" then return 0 else return 1 end if
    end if
    if smokeMode == "--smoke-markdown" then
      result = _smokeMarkdown()
      fs.writeAllText(smokeOutput, result)
      DestroyWindow(hwnd)
      if result == "markdown ok" then return 0 else return 1 end if
    end if
    if smokeMode == "--smoke-scroll" then
      result = _smokeScroll()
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
      saved = try(_persistAppSettings())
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
      _command(ID_LOCAL_MODELS_TAB)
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
      initialDisplay = SendMessageW(gLayout.responseDisplay, CB_GETCURSEL, 0, 0)
      SendMessageW(gLayout.responseDisplay, CB_SETCURSEL, 1 - initialDisplay, 0)
      _command(ID_RESPONSE_DISPLAY)
      reloaded = try(projects.Workspace.load())
      displayPersisted = initialDisplay >= 0 and IsWindowVisible(gLayout.responseDisplay) and typeof(reloaded) != "error" and reloaded.streamResponses == (initialDisplay == 1)
      SendMessageW(gLayout.responseDisplay, CB_SETCURSEL, initialDisplay, 0)
      _command(ID_RESPONSE_DISPLAY)
      generalPage = not IsWindowVisible(gProfileUi.listBox) and IsWindowVisible(gNav.themeButton)
      _command(ID_MODEL_TAB)
      firstPage = IsWindowVisible(gProfileUi.modelName) and IsWindowVisible(gPrompt.systemEdit) and IsWindowVisible(gApp.maxEdit) and not IsWindowVisible(gApp.modelEdit) and not IsWindowVisible(gApp.contextEdit) and not IsWindowVisible(gNav.chatList) and not IsWindowVisible(gApp.inputEdit)
      path = paths.join(gWorkspace.root, "fixture.gguf")
      SetWindowTextW(gApp.modelEdit, path)
      _command(ID_PROFILE_PATHS)
      pathsVisible = IsWindowVisible(gApp.modelEdit) and not IsWindowVisible(gProfileUi.modelName) and _readText(gApp.modelEdit) == path
      _command(ID_PROFILE_PATHS)
      pathsHidden = not IsWindowVisible(gApp.modelEdit) and _readText(gProfileUi.modelName) == "fixture.gguf"
      _command(ID_TUNING_TAB)
      secondPage = not IsWindowVisible(gPrompt.systemEdit) and IsWindowVisible(gProfileUi.backend) and IsWindowVisible(gApp.contextEdit) and IsWindowVisible(gApp.tuning.gpuLayers) and IsWindowVisible(gApp.modelLoad) and IsWindowVisible(gApp.tuning.stopOnRepetition)
      SendMessageW(gApp.tuning.stopOnRepetition, BM_SETCHECK, 0, 0)
      _command(ID_PROFILE_BASIC)
      SetWindowTextW(gPrompt.systemEdit, "Smoke system prompt")
      SetWindowTextW(gProfileUi.nameEdit, "Smoke remote")
      SendMessageW(gProfileUi.kindCombo, CB_SETCURSEL, 1, 0)
      _command(ID_PROFILE_KIND)
      SetWindowTextW(gProfileUi.endpoint, "http://127.0.0.1:4321/v1")
      SetWindowTextW(gProfileUi.remoteModel, "test-model")
      SetWindowTextW(gApp.maxEdit, "128")
      _command(ID_LOAD_MODEL)
      optionalLimit = gApp.settings.maxTokens == 128
      SetWindowTextW(gApp.maxEdit, "")
      _command(ID_LOAD_MODEL)
      stored = try(profiles.ModelProfiles.load(gWorkspace.root, cfg.Settings.defaults()))
      profileSaved = typeof(stored) != "error" and stored.defaultId != ""
      if profileSaved then
        applied = stored.find(stored.defaultId).settings
        profileSaved = applied.systemPrompt == "Smoke system prompt" and not applied.stopOnRepetition and optionalLimit and applied.maxTokens == 0
      end if
      _command(ID_HUB_TAB)
      catalogPage = IsWindowVisible(gCatalog.query) and IsWindowVisible(gCatalog.results) and not IsWindowVisible(gHub.repoEdit)
      _command(ID_LOCAL_MODELS_TAB)
      thirdPage = catalogPage and IsWindowVisible(gHub.repoEdit) and not IsWindowVisible(gApp.tuning.gpuLayers)
      _command(ID_SETUP_TAB)
      setupPage = IsWindowVisible(gHub.setupModel) and IsWindowVisible(gHub.setupDetails) and IsWindowVisible(gHub.setupButton) and not IsWindowVisible(gHub.repoEdit)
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
        entry = gAccess.moduleEntries[0]
        moduleGranted = gWorkspace.activePolicy().allowsModuleTool(entry[0], entry[1], entry[2])
      end if
      _command(ID_DRAWER)
      closed = not IsWindowVisible(gApp.modelEdit) and not IsWindowVisible(gApp.tuning.gpuLayers) and not IsWindowVisible(gHub.repoEdit) and not IsWindowVisible(gAccess.moduleList)
      result = "drawer failed"
      if displayPersisted and generalPage and firstPage and pathsVisible and pathsHidden and secondPage and profileSaved and thirdPage and setupPage and rightsPage and defaultSafe and rightsSaved and modulesPage and moduleGranted and closed and themeChanged and lightApplied and themeRestored and IsWindowVisible(gNav.projectList) and IsWindowVisible(gNav.chatList) and IsWindowVisible(gLayout.drawerButton) then result = "drawer ok" end if
      fs.writeAllText(smokeOutput, result)
      DestroyWindow(hwnd)
      if result == "drawer ok" then return 0 else return 1 end if
    end if
    if smokeMode == "--smoke-generator-options" then
      missing = cfg.Settings.defaults(paths.join(gWorkspace.root, "missing.gguf"))
      gProfiles.entries = gProfiles.entries + [profiles.ModelProfile("missing", "Fehlendes Modell", missing)]
      _refreshProfiles()
      filtered = _chatOptionIndex("legacy") >= 0 and _chatOptionIndex("missing") < 0 and _chatOptionIndex("generator:flux3") >= 0 and _chatOptionIndex("generator:sd35") < 0
      index = _chatOptionIndex("generator:flux3")
      if index >= 0 then SendMessageW(gProfileUi.chatCombo, CB_SETCURSEL, index, 0) _command(ID_CHAT_MODEL) end if
      visible = IsWindowVisible(gImageWidthEdit) and IsWindowVisible(gImageHeightEdit) and _readText(gImageWidthEdit) == "512" and _readText(gImageHeightEdit) == "512"
      SetWindowTextW(gImageWidthEdit, "768")
      SetWindowTextW(gImageHeightEdit, "512")
      job = try(_generatorJob(generation.find("flux3"), "A red fox"))
      valid = false
      if typeof(job) != "error" then valid = job.width == 768 and job.height == 512 end if
      index = _chatOptionIndex("legacy")
      if index >= 0 then SendMessageW(gProfileUi.chatCombo, CB_SETCURSEL, index, 0) _command(ID_CHAT_MODEL) end if
      index = _chatOptionIndex("generator:flux3")
      if index >= 0 then SendMessageW(gProfileUi.chatCombo, CB_SETCURSEL, index, 0) _command(ID_CHAT_MODEL) end if
      remembered = _readText(gImageWidthEdit) == "768" and _readText(gImageHeightEdit) == "512"
      SetWindowTextW(gImageWidthEdit, "256")
      SetWindowTextW(gImageHeightEdit, "256")
      SendMessageW(gMosaicCheck, BM_SETCHECK, 1, 0)
      _command(ID_MOSAIC)
      mosaic = try(_generatorJob(generation.find("flux3"), "A red fox"))
      mosaicValid = false
      if typeof(mosaic) != "error" then mosaicValid = mosaic.mosaicColumns == 2 and mosaic.mosaicRows == 2 and _readText(gMosaicSummary) == "Gesamt: 448 × 448" end if
      SetWindowTextW(gImageWidthEdit, "513")
      invalid = try(_generatorJob(generation.find("flux3"), "A red fox"))
      rejected = typeof(invalid) == "error"
      result = "generator options failed"
      if filtered and visible and valid and remembered and mosaicValid and rejected then result = "generator options ok" end if
      fs.writeAllText(smokeOutput, result)
      DestroyWindow(hwnd)
      if result == "generator options ok" then return 0 else return 1 end if
    end if
    if smokeMode == "--smoke-turn-load" then
      SetWindowTextW(gApp.inputEdit, "Antworte nur mit OK.")
      _send()
      if gApp.worker is void then fs.writeAllText(smokeOutput, "turn did not start") DestroyWindow(hwnd) return 1 end if
    else if smokeMode == "--smoke-load" then
      _loadModel()
      if not gLoad.active then fs.writeAllText(smokeOutput, "load did not start") DestroyWindow(hwnd) return 1 end if
    else if smokeMode == "--smoke-generate" or smokeMode == "--smoke-generate-mosaic" then
      _newChat()
      index = _chatOptionIndex("generator:" + smokeMediaPath)
      SendMessageW(gProfileUi.chatCombo, CB_SETCURSEL, index, 0)
      _command(ID_CHAT_MODEL)
      if _selectedGenerator() is void or not IsWindowVisible(gOutputFolder) or IsWindowVisible(gApp.imageButton) then DestroyWindow(hwnd) return 1 end if
      if IsWindowVisible(gLiveSpeech) != (smokeMediaPath == "drama3") then DestroyWindow(hwnd) return 1 end if
      if smokeMediaPath == "drama3" then
        if SendMessageW(gLiveSpeech, BM_GETCHECK, 0, 0) != 1 then DestroyWindow(hwnd) return 1 end if
        if len(args) == 3 then SendMessageW(gLiveSpeech, BM_SETCHECK, 0, 0) end if
      end if
      if smokeMediaPath == "drama3" and len(args) == 4 then SetWindowTextW(gApp.inputEdit, "Hallo, hier spricht Mini L L M. Der Leuchtturm steht am Meer.")
      else SetWindowTextW(gApp.inputEdit, "A little red fox in the snow.") end if
      if smokeMode == "--smoke-generate-mosaic" then
        SetWindowTextW(gImageWidthEdit, "256")
        SetWindowTextW(gImageHeightEdit, "256")
        SendMessageW(gMosaicCheck, BM_SETCHECK, 1, 0)
        _command(ID_MOSAIC)
      end if
      _send()
      if gApp.worker is void then DestroyWindow(hwnd) return 1 end if
    else if smokeMode == "--smoke-remote" then
      saved = try(_setupRemoteSmoke(settings))
      if typeof(saved) == "error" then
        fs.writeAllText(smokeOutput, saved.message)
        DestroyWindow(hwnd)
        return 1
      end if
      SetWindowTextW(gApp.inputEdit, "Say only the word sunrise.")
      _send()
    else if smokeMode == "--smoke-queue" then
      started = try(_startQueueSmoke())
      if typeof(started) == "error" then
        fs.writeAllText(smokeOutput, started.message)
        if gApp.worker is not void then gApp.worker.Stop() gApp.worker.Join() end if
        DestroyWindow(hwnd)
        return 1
      end if
    else if smokeMode != "--smoke-hub" and smokeMode != "--smoke-hub-preview" and smokeMode != "--smoke-setup-generator" then
      if smokeMode == "--smoke-tool" then SendMessageW(gApp.demoCheck, BM_SETCHECK, 1, 0) _command(ID_DEMO) end if
      _loadModel()
      if gApp.conversation is void then fs.writeAllText(smokeOutput, "model load failed") DestroyWindow(hwnd) return 1 end if
      prompt = "Say only the word sunrise."
      if smokeMode == "--smoke-read" or smokeMode == "--smoke-live-read" then
        _toggleDrawer()
        _selectDrawerPage(5)
        SendMessageW(gVoice, CB_SETCURSEL, 1, 0)
        _command(ID_VOICE)
        SendMessageW(gReadReplies, BM_SETCHECK, 1, 0)
        _command(ID_READ_REPLIES)
        early = smokeMode == "--smoke-live-read"
        if early then
          SendMessageW(gReadDuring, BM_SETCHECK, 1, 0)
          _command(ID_READ_DURING)
        end if
        restored = try(projects.Workspace.load())
        if not IsWindowVisible(gVoice) or not IsWindowVisible(gReadReplies) or typeof(restored) == "error" or not restored.readReplies or restored.speechVoice != "2" or restored.readDuringReply != early or not IsWindowVisible(gReadDuring) then
          fs.writeAllText(smokeOutput, "speech settings failed")
          DestroyWindow(hwnd)
          return 1
        end if
        _toggleDrawer()
        prompt = "Antworte nur mit dem Satz: Der Leuchtturm steht am Meer."
        if early then prompt = "Repeat exactly these two sentences: Hello world. Here comes the sun." end if
      end if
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
      if smokeMode == "--smoke-live-read" then _send(clock.ticks() - 150)
      else _send() end if
      if smokeMode == "--smoke-cancel" and gApp.busy then gApp.worker.Stop() end if
    end if
  else
    _editProfile(gProfileUi.chosenId)
    _showHistory()
    _setBusy(false)
    _showTurnStatus(gWorkspace.activeChatId)
  end if
  message = bytes(48, 0)
  while GetMessageW(message, 0, 0, 0) > 0
    if gLayout.drawerOpen and rawbytes.readU32LE(message, 8) == WM_KEYDOWN and rawbytes.readU32LE(message, 16) == 9 then
      next = GetNextDlgTabItem(gApp.hwnd, GetFocus(), (GetKeyState(16) & 0x8000) != 0)
      if next != 0 then
        _focusDrawerItem(next)
        SetFocus(next)
        continue
      end if
    end if
    if rawbytes.readU32LE(message, 8) == WM_KEYDOWN and rawbytes.readU32LE(message, 16) == 13 and (GetKeyState(16) & 0x8000) == 0 then
      focus = GetFocus()
      if focus == gApp.inputEdit then _send() continue end if
      if focus == gCatalog.query then _startCatalogSearch() continue end if
    end if
    TranslateMessage(message)
    DispatchMessageW(message)
  end while
  return 0
end function
