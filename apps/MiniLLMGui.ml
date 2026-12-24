// SPDX-License-Identifier: Apache-2.0
// MiniGui desktop client.
import MiniGuiLib.minigui as gui
import std.llm_gui_strings as guiStrings
import std.llm_gui_windows as winui
import std.llm_chat as chat
import std.llm_settings as cfg
import std.llm_model_profiles as profiles
import std.llm_remote as remote
import std.uuid as uuid
import std.llm_backend as backends
import std.concurrent.channel as channels
import std.threading as threads
import std.ds.list as list
import std.ds.hashmap as map
import std.string as strings
import std.string_builder as sb
import std.fs as fs
import std.llm_hub as hub
import std.io.file as files
import std.path as paths
import std.llm_projects as projects
import std.math as math
import std.llm_access as access
import std.llm_modules as modules
import std.llm_json as json
import std.llm_markdown_rtf as markdown
import std.llm_generation as generation
import std.llm_playback as playback
import std.llm_narration as narration
import std.llm_capture_windows as capture
import std.llm_transcription as transcription
import std.llm_nemotron_windows as nemotron
import std.llm_server as server
import std.time as clock
import std.llm_gui_dialogs_windows as guiDialogs
import std.llm_gui_chat_menu_windows as chatMenu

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
const ID_CATALOG_SEARCH = 260
const ID_CATALOG_RESULTS = 261
const ID_CATALOG_VARIANT = 262
const ID_CATALOG_PROJECTOR = 263
const ID_MODELSCOPE_TAB = 264
const ID_PROFILE_BASIC = 265
const ID_PROFILE_PATHS = 266
const ID_TOOL_RULES_TAB = 267
const ID_API_SERVER = 272
const ID_VOICE = 273
const ID_READ_REPLIES = 274
const ID_READ_LAST = 275
const ID_READ_DURING = 276
const ID_DICTATE = 277
const ID_VOICE_CHAT = 278
const ID_ASR_MODEL = 279
const ID_ASR_PROJECTOR = 280
const ID_ASR_ENGINE = 281
const ID_GUI_LANGUAGE = 282
const COLOR_CANVAS = 0x0023211F
const COMPOSER_TOP_OFFSET = 180

struct DrawerItem
  control
  x
  y
  width
  height
  page
end struct

struct ThemedControl
  control
  role
end struct

struct UiLayout
  drawerOpen
  buildingDrawer
  drawerX
  drawerItems
  themedControls
  drawerButton
  drawerPage
  buildingPage
  modelTab
  tuningTab
  hubTab
  responseDisplay
  generalTab
  languageCombo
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

struct ApiServerControls
  button
  port
  address
  status
  listener
  worker
  requests
  replies
  pending
  busy
  stopping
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
end struct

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
  deviceOptions = []
end struct

gProfiles = void
gProfileUi = void
gInference = void
gApi = void
gOpenResult = 0
gOutputFolder = 0
gLiveSpeech = 0
gReadLast = 0
gVoice = 0
gReadReplies = 0
gReadDuring = 0
gSpeechInput = void
gGui = void
gMainWindow = void
gImagePreview = void
gCaptions = void
gPlaceholders = void
gChoiceLabels = void
gWorkspace = void

function _tr(english, german)
  global gWorkspace
  if gWorkspace is void or typeof(gWorkspace) == "error" then return english end if
  return guiStrings.choose(gWorkspace.guiLanguage, english, german)
end function

function _localized(value)
  if typeof(value) == "array" then return _tr(value[0], value[1]) end if
  return value
end function

function _setCaption(control, value)
  global gCaptions
  key = str(control.handle)
  if typeof(value) == "array" then gCaptions.set(key, [control, value])
  else gCaptions.remove(key) end if
  gui.Control.setText(control, _localized(value))
end function

function _setPlaceholder(control, value)
  global gPlaceholders
  key = str(control.handle)
  if typeof(value) == "array" then gPlaceholders.set(key, [control, value])
  else gPlaceholders.remove(key) end if
  winui.setPlaceholder(control.handle, _localized(value))
end function

function _setChoices(control, choices)
  global gChoiceLabels
  gChoiceLabels.set(str(control.handle), [control, choices])
  labels = []
  for each choice in choices
    labels = labels + [_localized(choice)]
  end for
  selected = gui.Control.getSelectedIndex(control)
  gui.Control.setItems(control, labels)
  if selected >= 0 then gui.Control.setSelectedIndex(control, selected) end if
end function

function _setDeviceChoices(settings)
  global gProfileUi
  labels = [["Automatic", "Automatisch"], "CPU"]
  options = [["auto", ""], ["cpu", ""]]
  for each device in backends.discover().devices
    options = options + [[device.backend, device.id]]
    labels = labels + [device.displayName()]
  end for
  selected = -1
  requestedBackend = settings.backend
  requestedDevice = settings.device
  if requestedDevice == "cpu" then requestedBackend = "cpu" requestedDevice = "" end if
  if settings.backend == "auto" and settings.device == "" and settings.gpuLayers == 0 then requestedBackend = "cpu" end if
  for i = 0 to len(options) - 1
    if (options[i][0] == requestedBackend or requestedDevice != "") and options[i][1] == requestedDevice then selected = i break end if
  end for
  if selected < 0 then
    selected = len(options)
    options = options + [[requestedBackend, settings.device]]
    label = backends.label(requestedBackend)
    if settings.device != "" then label = label + " · " + settings.device + _tr(" (unavailable)", " (nicht verfügbar)")
    else label = label + _tr(" (default device)", " (Standardgerät)") end if
    labels = labels + [label]
  end if
  gProfileUi.deviceOptions = options
  _setChoices(gProfileUi.backend, labels)
  gui.Control.setSelectedIndex(gProfileUi.backend, selected)
end function

function _changeLanguage()
  global gGui, gWorkspace, gLayout, gCaptions, gPlaceholders, gChoiceLabels
  languages = ["en", "de"]
  selected = gui.Control.getSelectedIndex(gLayout.languageCombo)
  if selected < 0 or selected >= len(languages) then return end if
  previous = gWorkspace.guiLanguage
  language = languages[selected]
  if previous == language then return end if
  gWorkspace.guiLanguage = language
  saved = try(gWorkspace.save())
  if typeof(saved) == "error" then
    gWorkspace.guiLanguage = previous
    index = 0
    if previous == "de" then index = 1 end if
    gui.Control.setSelectedIndex(gLayout.languageCombo, index)
    _error(saved.message)
    return
  end if
  for each entry in gCaptions.valuesArray()
    gui.Control.setText(entry[0], _localized(entry[1]))
  end for
  for each entry in gPlaceholders.valuesArray()
    winui.setPlaceholder(entry[0].handle, _localized(entry[1]))
  end for
  for each entry in gChoiceLabels.valuesArray()
    _setChoices(entry[0], entry[1])
  end for
  _refreshSidebar(true)
  _refreshProfiles()
  _refreshHubLanguage()
  _updatePendingLabel()
  _updateSpeedLabel()
  _layout()
  gui.Application.redrawAll(gGui)
end function

function _handle(control)
  if control is void or control == 0 then return 0 end if
  return control.handle
end function

function _visible(control)
  return winui.isVisible(_handle(control))
end function

function _numericText(value)
  result = str(value)
  if strings.endsWith(result, ".") then result = result + "0" end if
  return result
end function

function _clientSize()
  global gMainWindow
  return [gui.Window.getClientWidth(gMainWindow), gui.Window.getClientHeight(gMainWindow)]
end function

function _setTheme(theme)
  global gGui, gApp, gPalette, gSkin, gWorkspace, gPendingPreview
  gPalette = winui.palette(theme)
  gSkin.setPalette(gPalette)
  _applyControlPalette()
  winui.setDarkFrame(gApp.hwnd, theme == "dark")
  _formatTranscript()
  _formatTranscript(gPendingPreview)
  gWorkspace.theme = theme
  saved = try(gWorkspace.save())
  gui.Application.redrawAll(gGui)
end function

function _paint()
  global gApp, gSkin, gLayout, gPalette, gWorkspace
  size = _clientSize()
  if gLayout.drawerOpen then
    titles = [_tr("Model profiles", "Modellprofile"), _tr("Model profiles", "Modellprofile"), _tr("Model catalog", "Modellkatalog"), _tr("Project memory", "Projektgedächtnis"), _tr("General", "Allgemein"), _tr("Tools and permissions", "Werkzeuge und Rechte"), _tr("Tools and permissions", "Werkzeuge und Rechte"), _tr("Local models and direct download", "Lokale Modelle und Direktdownload")]
    hints = [_tr("Set the source, response length and system prompt for each profile.", "Quelle, Antwortlänge und System-Prompt pro Profil festlegen."), _tr("Backend, context and sampling for the selected profile.", "Ausführung, Kontext und Sampling für das ausgewählte Profil."), _tr("Find, inspect and download GGUF models.", "GGUF-Modelle finden, prüfen und herunterladen."), _tr("Shared notes for all chats in this project.", "Gemeinsame Notizen für alle Chats des Projekts."), _tr("Choose the language, appearance and response display.", "Design und Antwortanzeige für die Chat-Anwendung."), _tr("Set access to files and chat context.", "Zugriff auf Dateien und Gesprächskontext festlegen."), _tr("Manage installed modules and allow their tools.", "Installierte Module verwalten und ihre Werkzeuge freigeben."), _tr("Use installed models or choose files directly from Hugging Face.", "Installierte Modelle nutzen oder Hugging-Face-Dateien direkt auswählen.")]
    index = gLayout.drawerPage - 1
    winui.paint(gApp.hwnd, gSkin, gPalette, size[0], size[1], gLayout.drawerPage, titles[index], hints[index], "", "", gWorkspace.guiLanguage)
    return
  end if
  profile = _chatModel(gWorkspace.activeChatId)
  generator = _selectedGenerator()
  device = _tr("Add in settings", "In Einstellungen hinzufügen")
  if generator is not void then
    device = _tr("Generate image · PNG", "Bild erzeugen · PNG")
    if generator.extension == ".wav" then device = _tr("Read text aloud · WAV", "Text vorlesen · WAV") end if
  else if profile is not void then
    device = _tr("Local · ", "Lokal · ") + profile.settings.backend
    if profile.settings.remoteEndpoint != "" then device = profile.settings.remoteModel + " · Remote" end if
  end if
  title = _tr("New chat", "Neuer Chat")
  selected = gWorkspace.findChat(gWorkspace.activeChatId)
  if selected is not void then title = selected.title
  else if gWorkspace.activeProjectId != "" then
    project = gWorkspace.findProject(gWorkspace.activeProjectId)
    if project is not void then title = project.name end if
  end if
  heading = ""
  hint = ""
  if gApp.transcript == "" then
    heading = _tr("What would you like to know?", "Was möchtest du wissen?")
    hint = _tr("Choose a model on the left and send a message.", "Wähle links ein Modell und sende eine Nachricht.")
    if profile is void then hint = _tr("Choose a generator on the left or set up a chat model in Settings.", "Wähle links einen Generator oder richte ein Chatmodell in den Einstellungen ein.") end if
    if generator is not void then
      heading = generator.name
      hint = _tr("Describe your image. Each message generates a new PNG.", "Beschreibe dein Bild. Jede Nachricht erzeugt ein neues PNG.")
      if generator.extension == ".wav" then hint = _tr("Enter the text to read. Use [laughs] or [whispers] to direct the voice.", "Gib den Sprechtext ein. Mit [laughs] oder [whispers] steuerst du den Vortrag.") end if
    end if
  end if
  winui.paint(gApp.hwnd, gSkin, gPalette, size[0], size[1], 0, title, device, heading, hint, gWorkspace.guiLanguage)
end function

function _buttonStyle(hwnd, nativeId)
  global gGui, gLayout, gCatalog
  control = gui.Events.controlByHandle(gGui, hwnd)
  if control is void then return [false, false, false] end if
  id = control.id
  primaryNav = id == ID_GENERAL_TAB or id == ID_MODEL_TAB or id == ID_HUB_TAB or id == ID_RIGHTS_TAB
  accent = id == ID_CLEAR or id == ID_SEND or id == ID_LOAD_MODEL or id == ID_HUB_DOWNLOAD or id == ID_SAVE_MEMORY or id == ID_RIGHTS_SAVE or id == ID_MODULE_INSTALL
  muted = id == ID_IMAGE or id == ID_AUDIO or id == ID_FILE
  page = gLayout.drawerPage
  selected = (id == ID_GENERAL_TAB and page == 5) or (id == ID_MODEL_TAB and (page == 1 or page == 2)) or (id == ID_HUB_TAB and (page == 3 or page == 8)) or (id == ID_RIGHTS_TAB and (page == 6 or page == 7))
  selected = selected or (id == ID_PROFILE_BASIC and page == 1) or (id == ID_TUNING_TAB and page == 2) or (id == ID_TOOL_RULES_TAB and page == 6) or (id == ID_MODULES_TAB and page == 7)
  selected = selected or (id == ID_CATALOG_TAB and page == 3 and gCatalog.source == hub.HUGGING_FACE) or (id == ID_MODELSCOPE_TAB and page == 3 and gCatalog.source == hub.MODEL_SCOPE) or (id == ID_LOCAL_MODELS_TAB and page == 8)
  return [primaryNav, accent or selected, muted]
end function

function _listRow(hwnd, index)
  global gNav, gCatalog
  if hwnd == _handle(gNav.chatList) and index < len(gNav.chatIds) and gNav.chatIds[index] == "" then return [true, "", ""] end if
  if hwnd == _handle(gCatalog.results) and index < len(gCatalog.models) then
    model = gCatalog.models[index]
    slash = strings.indexOf(model.repo, "/", 0)
    title = strings.substr(model.repo, slash + 1, len(model.repo) - slash - 1)
    subtitle = strings.substr(model.repo, 0, slash) + "  ·  " + _catalogTask(model.task) + "  ·  " + str(model.downloads) + " Downloads"
    return [false, title, subtitle]
  end if
  return void
end function

function _applyControlPalette()
  global gLayout, gPalette
  sidebar = winui.colorHex(gPalette.sidebar)
  canvas = winui.colorHex(gPalette.canvas)
  input = winui.colorHex(gPalette.input)
  text = winui.colorHex(gPalette.text)
  muted = winui.colorHex(gPalette.muted)
  for each entry in gLayout.themedControls
    control = entry.control
    background = canvas
    foreground = text
    if entry.role == "sidebar" then background = sidebar foreground = muted
    else if entry.role == "canvasMuted" then foreground = muted
    else if entry.role == "inputMuted" then background = input foreground = muted
    else if entry.role == "input" or (entry.role == "drawerEdit" and control.enabled) then background = input end if
    gui.Control.setForeground(control, foreground)
    gui.Control.setBackground(control, background)
    if control.kind == "ComboBox" then winui.styleComboPopup(control, muted, input) end if
  end for
end function

function _setDrawerEditEnabled(control, enabled)
  global gPalette
  if control.enabled == enabled then return end if
  gui.Control.setEnabled(control, enabled)
  background = gPalette.canvas
  if enabled then background = gPalette.input end if
  gui.Control.setBackground(control, winui.colorHex(background))
end function

function _status(value)
  global gApp
  if _handle(gApp.statusLabel) != 0 then _setCaption(gApp.statusLabel, value) end if
end function

function _settingsStatus(value)
  global gProfileUi
  if _handle(gProfileUi.pageStatus) != 0 then _setCaption(gProfileUi.pageStatus, value) end if
end function

function _formatTranscript(target = void)
  global gApp, gPalette
  if target is void then target = gApp.transcriptEdit end if
  if _handle(target) != 0 then winui.formatRichText(target.handle, gPalette.canvas, gPalette.text) end if
end function

function _scrollTranscript()
  global gApp
  if _handle(gApp.transcriptEdit) != 0 then winui.scrollToEnd(gApp.transcriptEdit.handle) end if
end function

function _transcriptView()
  global gApp
  if _visible(gApp.transcriptEdit) then return winui.captureRichTextView(gApp.transcriptEdit.handle) end if
end function

function _error(value)
  global gGui, gLayout
  if gLayout.drawerOpen then _settingsStatus(value) else _status(value) end if
  gui.Dialog.errorMessage(gGui, "MiniLLMGui", _localized(value))
end function

function _append(value)
  global gApp
  wasEmpty = gApp.transcript == ""
  gApp.transcript = gApp.transcript + value
  if len(gApp.transcript) > 60000 then gApp.transcript = strings.substr(gApp.transcript, len(gApp.transcript) - 50000, 50000) end if
  if wasEmpty then gui.Control.setVisible(gApp.transcriptEdit, true) end if
  winui.appendText(gApp.transcriptEdit.handle, value)
  if wasEmpty then winui.invalidate(gApp.hwnd, false) end if
end function

function _insertRtf(rtf, target = void, replaceFrom = -1)
  global gApp
  if target is void then target = gApp.transcriptEdit end if
  view = void
  if target == gApp.transcriptEdit then view = _transcriptView() end if
  inserted = winui.insertRtf(target.handle, rtf, replaceFrom)
  _formatTranscript(target)
  if view is not void then winui.restoreRichTextView(target.handle, view) end if
  return inserted
end function

function _appendMarkdown(value)
  global gApp
  if gApp.markdownStart < 0 then
    gApp.markdownStart = winui.textEnd(gApp.transcriptEdit.handle)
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
  width = math.max(120, gApp.transcriptEdit.width - 48)
  formatted = markdown.render(text, width * 15)
  if formatted is void then return end if
  if not _insertRtf(formatted, gApp.transcriptEdit, start) then
    winui.replaceText(gApp.transcriptEdit.handle, start, text)
  end if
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
  winui.refresh(gApp.transcriptEdit.handle)
  content = gui.Control.getText(gApp.transcriptEdit)
  first = winui.textPosition(gApp.transcriptEdit.handle, "Planet")
  second = winui.textPosition(gApp.transcriptEdit.handle, "Typ")
  bold = winui.isBold(gApp.transcriptEdit.handle, start)
  table = first is not void and second is not void and first[1] == second[1] and second[0] > first[0]
  clean = not strings.contains(content, "**") and not strings.contains(content, ":---:") and strings.contains(content, "Übersicht 🌍") and strings.contains(content, "Heiß und kalt") and strings.contains(content, "{\\rtf1}") and strings.contains(content, "a|b") and strings.contains(content, "Nächste Nachricht.")
  if bold and table and clean then return "markdown ok" end if
  return "markdown failed, bold=" + str(bold) + ", table=" + str(table) + "\n" + content
end function

function _smokeScroll()
  global gApp, gPendingLabel, gPendingPreview
  hwnd = gApp.transcriptEdit.handle
  _append("DU\r\nHello from the user.\r\n\r\nMINILLM\r\n")
  _handleEvent(chat.AgentEvent("text", "Hello from MiniLLM.", void, void, void))
  _finishMarkdown()
  _append("\r\n\r\n")
  content = gui.Control.getText(gApp.transcriptEdit)
  if not _visible(gApp.transcriptEdit) or winui.firstVisibleLine(hwnd) != 0 or not strings.contains(content, "Hello from the user.") or not strings.contains(content, "Hello from MiniLLM.") then return "short chat is not visible" end if
  if _visible(gPendingLabel) or _visible(gPendingPreview) then return "empty attachment preview is visible" end if

  lines = sb.StringBuilder.withCapacity(30000)
  for i = 1 to 3000
    lines.appendString("Line " + str(i) + "\r\n")
  end for
  wasAtBottom = winui.scrollAtBottom(hwnd)
  _append(lines.toString())
  firstLine = winui.firstVisibleLine(hwnd)
  atBottom = winui.scrollAtBottom(hwnd)
  if not atBottom or firstLine < 2800 then
    beforeForced = firstLine
    winui.scrollToEnd(hwnd)
    return "long chat did not scroll to the last reply · before append " + str(wasAtBottom) + " · at bottom " + str(atBottom) + " · first line " + str(beforeForced) + " · forced line " + str(winui.firstVisibleLine(hwnd)) + " · length " + str(winui.textEnd(hwnd))
  end if

  winui.SendMessageW(hwnd, winui.EM_SETSEL, 0, 2)
  winui.scrollToEnd(hwnd)
  winui.SendMessageW(hwnd, winui.WM_VSCROLL, 2, 0)
  before = winui.captureRichTextView(hwnd)
  if before.anchor < 0 or winui.firstVisibleLine(hwnd) < 2800 then return "could not scroll up from the newest reply" end if
  _handleEvent(chat.AgentEvent("text", "**First streamed piece.**\r\n", void, void, void))
  _handleEvent(chat.AgentEvent("text", "Second streamed piece.\r\n", void, void, void))
  if winui.scrollAnchor(hwnd) != before.anchor then return "streaming moved the reading position" end if
  _finishMarkdown()
  winui.replaceCharacter(hwnd, winui.textEnd(hwnd) - 2, "!")
  gApp.filePath = "scroll-test.txt"
  _updatePendingLabel()
  gApp.filePath = ""
  _updatePendingLabel()
  after = winui.captureRichTextView(hwnd)
  if after.anchor != before.anchor then return "formatting or layout moved the reading position" end if
  if after.selection[0] != before.selection[0] or after.selection[4] != before.selection[4] then return "generation cleared the user's selection" end if

  winui.scrollToEnd(hwnd)
  _handleEvent(chat.AgentEvent("text", lines.toString(), void, void, void))
  if not winui.scrollAtBottom(hwnd) or winui.firstVisibleLine(hwnd) < 5800 then return "scrolling to the end did not resume following" end if
  return "scroll ok"
end function

function _isImageFile(path)
  lower = strings.toLowerAscii(path)
  return strings.endsWith(lower, ".png") or strings.endsWith(lower, ".jpg") or strings.endsWith(lower, ".jpeg") or strings.endsWith(lower, ".gif") or strings.endsWith(lower, ".bmp") or strings.endsWith(lower, ".tif") or strings.endsWith(lower, ".tiff")
end function

function _appendAttachment(path, kind)
  global gImagePreview
  if kind == "file" and _isImageFile(path) then kind = "image" end if
  name = paths.fileName(path)
  if name == "" then name = path end if
  if kind == "image" then
    _append("🖼  " + name + "\r\n")
    if fs.isFile(path) then
      rtf = try(gImagePreview.rtf(path, 420, 260))
      if typeof(rtf) == "string" and _insertRtf(rtf) then _append("\r\n") return true end if
    end if
    _append(_tr("[Image preview unavailable]\r\n", "[Bildvorschau nicht verfügbar]\r\n"))
    return false
  end if
  if kind == "audio" then _append("♫  Audio: " + name + "\r\n") return true end if
  _append(_tr("▣  File: ", "▣  Datei: ") + name + "\r\n")
  return true
end function

function _updatePendingLabel()
  global gImagePreview
  global gApp, gPendingLabel, gPendingPreview
  if _handle(gPendingLabel) == 0 then return end if
  label = ""
  if gApp.mediaPath != "" then label = _tr("Attached: ", "Angehängt: ") + paths.fileName(gApp.mediaPath) end if
  if gApp.filePath != "" then label = _tr("File: ", "Datei: ") + paths.fileName(gApp.filePath) end if
  gui.Control.setText(gPendingLabel, label)
  if _handle(gPendingPreview) != 0 then
    path = gApp.mediaPath
    if gApp.filePath != "" then path = gApp.filePath end if
    gui.Control.setText(gPendingPreview, "")
    if path != "" then
      shown = false
      if _isImageFile(path) and fs.isFile(path) then
        preview = try(gImagePreview.rtf(path, 280, 62))
        if typeof(preview) == "string" then shown = _insertRtf(preview, gPendingPreview) end if
      end if
      if not shown then
        caption = _tr("▣ File: ", "▣ Datei: ") + paths.fileName(path)
        if gApp.mediaPath != "" then caption = "♫ Audio: " + paths.fileName(path) end if
        gui.Control.setText(gPendingPreview, caption)
      end if
    end if
    _layout()
  end if
end function

function _fileDialog(saveFile, title)
  global gGui
  filter = _tr("All files (*.*)|*.*", "Alle Dateien (*.*)|*.*")
  selected = ""
  if saveFile then selected = try(gui.Dialog.pickSaveFile(gGui, _localized(title), filter))
  else selected = try(gui.Dialog.pickOpenFile(gGui, _localized(title), filter)) end if
  if typeof(selected) == "error" then _error(selected.message) return "" end if
  return selected
end function

function _chooseFolder()
  global gGui
  return gui.Dialog.pickFolder(gGui, _tr("Choose project folder", "Projektverzeichnis auswählen"))
end function

function _themeLabel()
  global gWorkspace
  if gWorkspace.theme == "dark" then return ["Enable light mode", "Tagmodus einschalten"] end if
  return ["Enable dark mode", "Nachtmodus einschalten"]
end function

function _durationLabel(milliseconds)
  if milliseconds < 0 then return "– s" end if
  if milliseconds < 1000 then return str(milliseconds) + " ms" end if
  tenths = (milliseconds + 50) div 100
  return str(tenths div 10) + _tr(".", ",") + str(tenths % 10) + " s"
end function

function _updateSpeedLabel(now = -1)
  global gSpeedLabel, gWorkspace, gInference
  if _handle(gSpeedLabel) == 0 then return end if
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
  label = chat.formatTokenRate(rate) + _tr(" tok/s · ", " Tok/s · ") + _durationLabel(elapsed)
  if record is not void and record.lastVoiceReplyMs >= 0 then
    label = label + _tr(" · Time to speech ", " · Bis Sprachausgabe ") + _durationLabel(record.lastVoiceReplyMs)
  end if
  if gSpeedLabel.text != label then gui.Control.setText(gSpeedLabel, label) end if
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
  winui.replaceCharacter(gApp.transcriptEdit.handle, gApp.spinnerOffset, glyph)
  gApp.spinnerFrame = frame
end function

function _refreshSidebar(captionsOnly = false)
  global gWorkspace, gNav, gAccess, gInference, gProfileUi
  if _handle(gNav.projectList) == 0 then return end if
  gui.Control.clearItems(gNav.projectList)
  gui.Control.addItem(gNav.projectList, _tr("All chats", "Alle Chats"))
  projectSelected = 0
  if len(gWorkspace.projects) > 0 then
    for i = 0 to len(gWorkspace.projects) - 1
      project = gWorkspace.projects[i]
      gui.Control.addItem(gNav.projectList, project.name)
      if project.id == gWorkspace.activeProjectId then projectSelected = i + 1 end if
    end for
  end if
  gui.Control.setSelectedIndex(gNav.projectList, projectSelected)
  gui.Control.setEnabled(gNav.memoryButton, projectSelected != 0)
  gui.Control.clearItems(gNav.chatList)
  gNav.chatIds = []
  chatSelected = -1
  query = strings.toLowerAscii(strings.trim(gui.Control.getText(gProfileUi.filterEdit)))
  groups = [[gWorkspace.activeProjectId, ""]]
  if gWorkspace.activeProjectId == "" then
    groups = []
    for each project in gWorkspace.projects
      groups = groups + [[project.id, project.name]]
    end for
    groups = groups + [["", _tr("No project", "Ohne Projekt")]]
  end if
  for each group in groups
    showedGroup = false
    for each record in gWorkspace.chats
      if record.projectId != group[0] then continue end if
      if query != "" and not strings.contains(strings.toLowerAscii(record.title), query) then continue end if
      if not showedGroup and group[1] != "" then
        gNav.chatIds = gNav.chatIds + [""]
        gui.Control.addItem(gNav.chatList, group[1])
        showedGroup = true
      end if
      label = "   " + record.title
      if gInference.running is not void and gInference.running.chatId == record.id then label = "●  " + record.title
      else if _chatTurn(record.id) is not void then label = "◷  " + record.title end if
      if record.id == gWorkspace.activeChatId then chatSelected = len(gNav.chatIds) end if
      gNav.chatIds = gNav.chatIds + [record.id]
      gui.Control.addItem(gNav.chatList, label)
    end for
  end for
  gui.Control.setSelectedIndex(gNav.chatList, chatSelected)
  _syncChatModel()
  if not captionsOnly then
    if _handle(gAccess.folderList) != 0 then _syncRightsControls() end if
    if _handle(gAccess.moduleList) != 0 then _refreshModuleList() end if
  end if
end function

function _autosaveChat()
  global gWorkspace, gApp, gInference, gApi
  if gApi.busy or gWorkspace.activeChatId == "" or gApp.conversation is void or gApp.worker is not void or gInference.boundChatId != gWorkspace.activeChatId then return true end if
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
  value = gui.Control.getText(gApp.inputEdit)
  if value == "" and gApp.mediaPath == "" and gApp.filePath == "" then gInference.drafts.remove(key)
  else gInference.drafts.set(key, [value, gApp.mediaPath, gApp.filePath]) end if
end function

function _restoreDraft()
  global gApp, gInference
  draft = gInference.drafts.get(_draftKey())
  if draft is void then draft = ["", "", ""] end if
  gui.Control.setText(gApp.inputEdit, draft[0])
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
  gui.Control.setText(gApp.transcriptEdit, "")
  gui.Control.setVisible(gApp.transcriptEdit, false)
  _refreshSidebar()
  _updateSpeedLabel()
  _setBusy(false)
  _status(["New chat", "Neuer Chat"])
  winui.invalidate(gApp.hwnd, false)
  return true
end function

function _selectProject()
  global gWorkspace, gNav
  index = gui.Control.getSelectedIndex(gNav.projectList)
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
  index = gui.Control.getSelectedIndex(gNav.chatList)
  if index < 0 or index >= len(gNav.chatIds) then return true end if
  if gNav.chatIds[index] == "" then _refreshSidebar() return true end if
  return _selectChatById(gNav.chatIds[index])
end function

function _selectChatById(id)
  global gWorkspace
  if id == gWorkspace.activeChatId then return true end if
  if gWorkspace.findChat(id) is void then return error(1785, _tr("Chat not found.", "Chat nicht gefunden.")) end if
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

gRenameDialog = void

function _askChatName(current)
  global gGui, gRenameDialog, gWorkspace
  if gRenameDialog is void then
    dialog = try(guiDialogs.createRename(gGui, gWorkspace.guiLanguage))
    if typeof(dialog) == "error" then return dialog end if
    gRenameDialog = dialog
  end if
  return guiDialogs.rename(gGui, gRenameDialog, current, gWorkspace.guiLanguage)
end function

function _moveSidebarChat(id, projectId)
  global gApp, gWorkspace, gLayout
  moved = gWorkspace.moveChat(id, projectId)
  _refreshSidebar()
  winui.invalidate(gApp.hwnd, false)
  if id == gWorkspace.activeChatId then
    if gLayout.drawerOpen and gLayout.drawerPage == 4 then
      if gWorkspace.activeProjectId == "" then _selectDrawerPage(1)
      else _selectDrawerPage(4) end if
    end if
  end if
  _status(["Chat moved.", "Chat verschoben."])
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
  _status(["Chat deleted.", "Chat gelöscht."])
  return true
end function

function _exportSidebarChat(id, destination)
  global gApp, gWorkspace
  source = gWorkspace.chatPath(id)
  if not fs.isFile(source) then return error(1785, _tr("This chat has no saved history yet.", "Dieser Chat enthält noch keinen gespeicherten Verlauf.")) end if
  if strings.toLowerAscii(source) != strings.toLowerAscii(destination) then copied = fs.copyFile(source, destination, true) end if
  _status(["Chat saved: " + destination, "Chat gespeichert: " + destination])
  return true
end function

function _runChatMenu(id, action)
  global gGui, gWorkspace
  if action == 0 then return end if
  record = gWorkspace.findChat(id)
  if record is void then return end if
  if action == chatMenu.OPEN then return _selectChatById(id) end if
  if action == chatMenu.RENAME then
    title = _askChatName(record.title)
    if title is void then return end if
    saved = gWorkspace.renameChat(id, title)
    _refreshSidebar()
    _status(["Chat renamed.", "Chat umbenannt."])
    return saved
  end if
  if _chatTurn(id) is not void then return error(1785, _tr("Finish or cancel this chat first.", "Bitte diesen Chat zuerst beenden oder abbrechen.")) end if
  if action == chatMenu.EXPORT then
    destination = _fileDialog(true, ["Export chat as JSON", "Chat als JSON exportieren"])
    if destination == "" then return end if
    return _exportSidebarChat(id, destination)
  end if
  if action == chatMenu.DELETE then
    if guiDialogs.confirm(gGui, _tr("Delete chat", "Chat löschen"), _tr("Permanently delete “" + record.title + "” from the chat history?", "„" + record.title + "“ endgültig aus dem Chatverlauf löschen?")) then return _deleteSidebarChat(id) end if
    return
  end if
  index = action - chatMenu.PROJECT
  if index == 0 then return _moveSidebarChat(id, "") end if
  if index > 0 and index <= len(gWorkspace.projects) then return _moveSidebarChat(id, gWorkspace.projects[index - 1].id) end if
end function

function _showChatContextMenu(position)
  global gApp, gNav, gWorkspace
  target = chatMenu.target(gNav.chatList, gNav.chatIds, position)
  if target is void then return end if
  record = gWorkspace.findChat(target[0])
  if record is void then return end if
  action = chatMenu.show(gApp.hwnd, record, gWorkspace.activeChatId, gWorkspace.projects, _chatTurn(record.id) is not void, target[1], target[2], gWorkspace.guiLanguage)
  return _runChatMenu(record.id, action)
end function

function _smokeChatMenu(folder)
  global gWorkspace, gNav
  unassigned = gWorkspace.newChat("Chat ohne Projekt", "")
  actions = chatMenu.moveActions(unassigned, gWorkspace.activeChatId, gWorkspace.projects, 0)
  if actions is void then return "empty projects menu failed" end if
  if actions[0] != chatMenu.PROJECT then return "empty projects submenu failed" end if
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
  keyboard = chatMenu.target(gNav.chatList, gNav.chatIds, -1)
  if keyboard is void or keyboard[0] != active.id then return "keyboard target failed" end if
  position = chatMenu.rowPosition(gNav.chatList, 1)
  if position is void then return "chat row missing" end if
  clicked = chatMenu.target(gNav.chatList, gNav.chatIds, position)
  if clicked is void or clicked[0] != other.id then return "mouse target failed" end if
  actions = chatMenu.moveActions(other, gWorkspace.activeChatId, gWorkspace.projects, 2)
  if actions is void or actions[1] != chatMenu.PROJECT + 2 or actions[0] != chatMenu.PROJECT then return "project submenu failed" end if
  removeAssignment = actions[0]
  action = actions[1]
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

function _controlCommand(id, event)
  _command(id)
  return 0
end function

function _hubFieldChanged(context, event)
  _invalidateHubPreview()
  return 0
end function

function _chatFilterChanged(context, event)
  _refreshSidebar()
  return 0
end function

function _control(kind, title, x, y, width, height, id, role = "")
  global gGui, gMainWindow, gSkin, gLayout
  actualX = x
  if gLayout.buildingDrawer then actualX = gLayout.drawerX + x end if
  name = id
  if id == 0 then name = "control" + str(len(gGui.controls)) end if
  caption = _localized(title)
  control = void
  if kind == "Button" then
    control = gui.Button.create(gGui, gMainWindow, name, caption, actualX, y, width, height)
    winui.makeOwnerDrawButton(control.handle)
  else if kind == "CheckBox" then
    control = gui.CheckBox.create(gGui, gMainWindow, name, caption, actualX, y, width, height, false)
  else if kind == "Label" or kind == "RightLabel" then
    control = gui.Label.create(gGui, gMainWindow, name, caption, actualX, y, width, height)
  else if kind == "ComboBox" then
    control = winui.createOwnerDrawCombo(gGui, gMainWindow, name, caption, actualX, y, width, height)
  else if kind == "ListBox" then
    control = winui.createOwnerDrawList(gGui, gMainWindow, name, caption, actualX, y, width, height)
  else if kind == "Transcript" or kind == "Preview" then
    control = winui.createRichText(gGui, gMainWindow, name, actualX, y, width, height, kind == "Transcript")
  else if kind == "TextArea" or kind == "Composer" or kind == "ReadOnlyTextArea" then
    control = gui.TextArea.create(gGui, gMainWindow, name, caption, actualX, y, width, height)
  else if kind == "PasswordBox" then
    control = gui.PasswordBox.create(gGui, gMainWindow, name, caption, actualX, y, width, height)
  else if kind == "NumberBox" then
    control = gui.NumberBox.create(gGui, gMainWindow, name, caption, actualX, y, width, height, 1, 65535, 8080, 1)
  else
    control = gui.TextBox.create(gGui, gMainWindow, name, caption, actualX, y, width, height)
  end if
  if control.handle == 0 then return error(1788, _tr("Could not create control: ", "Steuerelement konnte nicht erstellt werden: ") + str(name)) end if
  if typeof(title) == "array" then _setCaption(control, title) end if
  winui.configureControl(control, kind)
  if kind == "ReadOnlyTextArea" or kind == "ReadOnlyTextBox" or kind == "ReadOnlyPath" then gui.Control.setReadOnly(control, true) end if
  if id != 0 then
    if kind == "Button" or kind == "CheckBox" then gui.Events.bindClick(gGui, control, _controlCommand, id)
    else if kind == "ComboBox" or kind == "ListBox" then gui.Events.bindSelectionChanged(gGui, control, _controlCommand, id)
    else if id == ID_HUB_REPO or id == ID_HUB_FILE or id == ID_HUB_PROJECTOR then gui.Events.bindTextChanged(gGui, control, _hubFieldChanged, void)
    else if id == ID_CHAT_FILTER then gui.Events.bindTextChanged(gGui, control, _chatFilterChanged, void)
    end if
  end if
  gSkin.setFont(control.handle, control.kind)
  if role == "" then
    role = "sidebar"
    if kind == "Transcript" or kind == "Preview" then role = "canvas"
    else if kind == "Composer" then role = "input"
    else if gLayout.buildingDrawer then
      role = "canvas"
      if kind == "ListBox" then role = "input"
      else if kind == "TextBox" or kind == "TextArea" or kind == "PasswordBox" or kind == "NumberBox" then role = "drawerEdit" end if
    end if
  end if
  gLayout.themedControls = gLayout.themedControls + [ThemedControl(control, role)]
  if gLayout.buildingDrawer then gLayout.drawerItems = gLayout.drawerItems + [DrawerItem(control, x, y, width, height, gLayout.buildingPage)] end if
  return control
end function

function _tuningField(label, value, x, y)
  _control("Label", label, x, y, 142, 20, 0)
  return _control("TextBox", value, x, y + 21, 142, 28, 0)
end function

function _syncProfilePaths()
  global gApp, gProfileUi
  model = gui.Control.getText(gApp.modelEdit)
  projector = gui.Control.getText(gApp.projectorEdit)
  modelName = ["No file selected", "Keine Datei gewählt"]
  projectorName = ["No projector", "Kein Projektor"]
  if model != "" then modelName = paths.fileName(model) end if
  if projector != "" then projectorName = paths.fileName(projector) end if
  _setCaption(gProfileUi.modelName, modelName)
  _setCaption(gProfileUi.projectorName, projectorName)
end function

function _showSettings()
  global gApp, gPrompt, gProfileUi, gProfiles
  settings = gApp.settings
  kind = 0
  if settings.remoteEndpoint != "" then kind = 1 end if
  gProfileUi.draftKind = kind
  gui.Control.setSelectedIndex(gProfileUi.kindCombo, kind)
  first = len(gProfiles.entries) == 0
  currentDefault = gProfileUi.editingId != "" and gProfileUi.editingId == gProfiles.defaultId
  check = 0
  if first or currentDefault then check = 1 end if
  gui.Control.setChecked(gProfileUi.defaultCheck, check == 1)
  gui.Control.setEnabled(gProfileUi.defaultCheck, not first and not currentDefault)
  gui.Control.setText(gProfileUi.endpoint, gApp.settings.remoteEndpoint)
  gui.Control.setText(gProfileUi.remoteModel, gApp.settings.remoteModel)
  gui.Control.setText(gProfileUi.keyEnvironment, gApp.settings.keyEnvironment)
  gui.Control.setText(gProfileUi.apiKey, "")
  cue = ["Optional for local servers", "Optional bei lokalen Servern"]
  if gApp.settings.protectedApiKey != "" then cue = ["Key saved", "Schlüssel gespeichert"]
  end if
  _setPlaceholder(gProfileUi.apiKey, cue)
  gui.Control.setChecked(gProfileUi.clearKey, false)
  sampling = 0
  usage = 0
  if settings.remoteSampling then sampling = 1 end if
  if settings.remoteUsage then usage = 1 end if
  gui.Control.setChecked(gProfileUi.remoteSampling, sampling == 1)
  gui.Control.setChecked(gProfileUi.remoteUsage, usage == 1)
  _setDeviceChoices(settings)
  localPath = settings.modelPath
  if kind == 1 then localPath = "" end if
  gui.Control.setText(gApp.modelEdit, localPath)
  gui.Control.setText(gApp.projectorEdit, settings.projectorPath)
  gui.Control.setText(gApp.contextEdit, str(settings.contextTokens))
  maxText = ""
  if settings.maxTokens > 0 then maxText = str(settings.maxTokens) end if
  gui.Control.setText(gApp.maxEdit, maxText)
  gui.Control.setText(gApp.tempEdit, _numericText(settings.temperature))
  _syncProfilePaths()
  gui.Control.setText(gApp.tuning.gpuLayers, str(settings.gpuLayers))
  gui.Control.setText(gApp.tuning.batch, str(settings.batchTokens))
  gui.Control.setText(gApp.tuning.threads, str(settings.threads))
  gui.Control.setText(gApp.tuning.topK, str(settings.topK))
  gui.Control.setText(gApp.tuning.topP, _numericText(settings.topP))
  gui.Control.setText(gApp.tuning.seed, str(settings.seed))
  gui.Control.setText(gApp.tuning.repeatPenalty, _numericText(settings.repeatPenalty))
  gui.Control.setText(gApp.tuning.timeout, str(settings.timeoutMs))
  gui.Control.setText(gApp.tuning.stopSequences, strings.join(settings.stopSequences, "|"))
  gui.Control.setText(gApp.tuning.contextOverflow, settings.contextOverflow)
  gui.Control.setText(gApp.tuning.maxToolCalls, str(settings.maxToolCalls))
  gui.Control.setText(gApp.tuning.maxSummaryChars, str(settings.maxSummaryChars))
  repeatState = 0
  if settings.stopOnRepetition then repeatState = 1 end if
  gui.Control.setChecked(gApp.tuning.stopOnRepetition, repeatState == 1)
  gui.Control.setText(gPrompt.systemEdit, settings.systemPrompt)
  reasoningIndex = 0
  if settings.reasoningMode == "off" then reasoningIndex = 1 end if
  if settings.reasoningMode == "on" then reasoningIndex = 2 end if
  if settings.reasoningMode == "low" then reasoningIndex = 3 end if
  if settings.reasoningMode == "medium" then reasoningIndex = 4 end if
  if settings.reasoningMode == "high" then reasoningIndex = 5 end if
  gui.Control.setSelectedIndex(gPrompt.reasoningCombo, reasoningIndex)
end function

function _buildControls()
  global gVoice, gReadReplies, gReadDuring, gSpeechInput
  global gOpenResult, gOutputFolder, gLiveSpeech, gReadLast
  global gApp, gLayout, gHub, gCatalog, gNav, gPrompt, gAccess, gSpeedLabel, gPendingLabel, gPendingPreview, gProfileUi, gWorkspace, gApi
  gNav.newProjectButton = _control("Button", ["+ Project", "+ Projekt"], 16, 112, 213, 36, ID_NEW_PROJECT)
  gNav.projectList = _control("ListBox", "", 16, 157, 213, 86, ID_PROJECT_LIST)
  gNav.memoryButton = _control("Button", ["Project memory", "Projektgedächtnis"], 16, 249, 213, 32, ID_PROJECT_MEMORY)
  gApp.clearButton = _control("Button", ["+ New chat", "+ Neuer Chat"], 16, 316, 213, 38, ID_CLEAR)
  gNav.chatList = _control("ListBox", "", 16, 362, 213, 180, ID_CHAT_LIST)
  gProfileUi.filterEdit = _control("TextBox", "", 16, 362, 213, 30, ID_CHAT_FILTER, "inputMuted")
  _setPlaceholder(gProfileUi.filterEdit, ["Search chats", "Chats suchen"])
  gProfileUi.chatCombo = _control("ComboBox", "", 26, 550, 192, 175, ID_CHAT_MODEL)
  gApp.openButton = _control("Button", ["Load chat", "Chat laden"], 16, 548, 103, 32, ID_OPEN)
  gApp.saveButton = _control("Button", ["Export", "Exportieren"], 126, 548, 103, 32, ID_SAVE)
  gLayout.drawerButton = _control("Button", ["Settings", "Einstellungen"], 980, 710, 150, 36, ID_DRAWER)
  gApp.transcriptEdit = _control("Transcript", "", 280, 112, 830, 420, 0)
  winui.setTextLimit(gApp.transcriptEdit.handle, 10000000)
  _formatTranscript()
  gPendingPreview = _control("Preview", "", 300, 450, 830, 86, 0)
  _formatTranscript(gPendingPreview)
  gui.Control.setVisible(gPendingPreview, false)
  gApp.inputEdit = _control("Composer", "", 300, 630, 640, 66, 0)
  gApp.imageButton = _control("Button", ["+ Image", "+ Bild"], 300, 710, 84, 30, ID_IMAGE)
  gApp.audioButton = _control("Button", "+ Audio", 390, 710, 84, 30, ID_AUDIO)
  gApp.fileButton = _control("Button", ["+ File", "+ Datei"], 480, 710, 84, 30, ID_FILE)
  gOpenResult = _control("Button", ["Open last file", "Letzte Datei öffnen"], 300, 710, 162, 30, ID_OPEN_RESULT)
  gOutputFolder = _control("Button", ["Folder", "Ordner"], 470, 710, 96, 30, ID_OUTPUT_FOLDER)
  gLiveSpeech = _control("CheckBox", ["Read aloud live", "Live vorlesen"], 578, 710, 156, 30, 0)
  gui.Control.setChecked(gLiveSpeech, true)
  gui.Control.setVisible(gLiveSpeech, false)
  gReadLast = _control("Button", ["Read aloud", "Vorlesen"], 578, 710, 106, 30, ID_READ_LAST)
  gSpeechInput.dictate = _control("Button", ["Dictate", "Diktieren"], 617, 710, 85, 30, ID_DICTATE)
  gSpeechInput.voiceChat = _control("Button", ["Voice chat", "Sprachchat"], 710, 710, 96, 30, ID_VOICE_CHAT)
  gPendingLabel = _control("Label", "", 300, 600, 650, 22, 0, "canvasMuted")
  gApp.sendButton = _control("Button", ["Send  >", "Senden  >"], 980, 710, 110, 34, ID_SEND)
  gApp.stopButton = _control("Button", "Stop", 980, 710, 110, 34, ID_STOP)
  gApp.statusLabel = _control("Label", ["No model loaded", "Kein Modell geladen"], 278, 64, 800, 22, 0, "canvasMuted")
  gSpeedLabel = _control("RightLabel", ["– tok/s · – s", "– Tok/s · – s"], 960, 29, 240, 24, 0, "canvasMuted")
  winui.setMargins(gApp.transcriptEdit.handle, 24, 24)
  winui.setMargins(gApp.inputEdit.handle, 8, 8)
  gLayout.buildingDrawer = true
  gLayout.buildingPage = 0
  gLayout.generalTab = _control("Button", ["General", "Allgemein"], 20, 96, 210, 40, ID_GENERAL_TAB)
  gLayout.modelTab = _control("Button", ["Model profiles", "Modellprofile"], 20, 142, 210, 40, ID_MODEL_TAB)
  gLayout.hubTab = _control("Button", ["Model catalog", "Modellkatalog"], 20, 188, 210, 40, ID_HUB_TAB)
  gAccess.rightsTab = _control("Button", ["Tools and permissions", "Werkzeuge und Rechte"], 20, 234, 210, 40, ID_RIGHTS_TAB)
  gProfileUi.pageStatus = _control("Label", "", 0, 0, 480, 40, 0)
  gLayout.buildingPage = 5
  _control("Label", ["Language", "Sprache"], 22, 174, 280, 23, 0)
  gLayout.languageCombo = _control("ComboBox", "", 22, 198, 280, 110, ID_GUI_LANGUAGE)
  gui.Control.setItems(gLayout.languageCombo, ["English", "Deutsch"])
  languageIndex = 0
  if gWorkspace.guiLanguage == "de" then languageIndex = 1 end if
  gui.Control.setSelectedIndex(gLayout.languageCombo, languageIndex)
  _control("Label", ["Appearance", "Darstellung"], 22, 240, 280, 23, 0)
  gNav.themeButton = _control("Button", _themeLabel(), 22, 264, 280, 36, ID_THEME)
  _control("Label", ["Response display", "Antwortanzeige"], 22, 309, 280, 23, 0)
  gLayout.responseDisplay = _control("ComboBox", "", 22, 333, 280, 110, ID_RESPONSE_DISPLAY)
  _setChoices(gLayout.responseDisplay, [["Show live", "Live anzeigen"], ["After completion", "Nach Abschluss"]])
  displayIndex = 0
  if not gWorkspace.streamResponses then displayIndex = 1 end if
  gui.Control.setSelectedIndex(gLayout.responseDisplay, displayIndex)

  _control("Label", ["Speech output · Fish Audio Drama 3", "Sprachausgabe · Fish Audio Drama 3"], 360, 193, 320, 23, 0)
  gVoice = _control("ComboBox", "", 360, 221, 294, 180, ID_VOICE)
  _setChoices(gVoice, [["Voice 1 · Clear", "Stimme 1 · Klar"], ["Voice 2 · Deep", "Stimme 2 · Tief"], ["Voice 3 · Calm", "Stimme 3 · Ruhig"], ["Random voice", "Zufällige Stimme"]])
  gReadReplies = _control("CheckBox", ["Read replies aloud automatically", "Antworten automatisch vorlesen"], 360, 266, 306, 30, ID_READ_REPLIES)
  gReadDuring = _control("CheckBox", ["Start with the first sentence", "Schon ab dem ersten Satz"], 378, 297, 288, 30, ID_READ_DURING)
  _control("Label", ["This voice is used for chats and audio files.", "Die Stimme gilt für Chats und Sprachdateien."], 360, 334, 306, 42, 0)
  _syncSpeechSettings()
  _control("Label", ["Local OpenAI-compatible server", "Lokaler OpenAI-kompatibler Server"], 22, 380, 410, 23, 0)
  _control("Label", "Port", 22, 416, 54, 23, 0)
  gApi.port = _control("NumberBox", "8080", 78, 410, 78, 32, 0)
  gApi.button = _control("Button", ["Start server", "Server starten"], 169, 410, 174, 32, ID_API_SERVER)
  gApi.address = _control("ReadOnlyTextBox", "", 22, 454, 321, 30, 0)
  gApi.status = _control("Label", ["Server off · Local text model profiles", "Server aus · Lokale Textmodellprofile"], 22, 494, 460, 45, 0)
  _control("Label", ["Speech input", "Spracheingabe"], 360, 380, 294, 23, 0)
  gSpeechInput.engine = _control("ComboBox", "", 360, 410, 294, 125, ID_ASR_ENGINE)
  _setChoices(gSpeechInput.engine, [["Qwen3-ASR · After recording", "Qwen3-ASR · Nach der Aufnahme"], "Nemotron 3.5 · Live"])
  gSpeechInput.model = _control("Button", "", 360, 454, 294, 32, ID_ASR_MODEL)
  gSpeechInput.projector = _control("Button", "", 360, 494, 294, 32, ID_ASR_PROJECTOR)
  gSpeechInput.nemotronStatus = _control("Label", "", 360, 458, 294, 57, 0)
  _syncSpeechInputSettings()

  gLayout.buildingPage = 9
  _control("Label", ["Saved profiles", "Gespeicherte Profile"], 22, 174, 210, 20, 0)
  gProfileUi.listBox = _control("ListBox", "", 22, 200, 210, 225, ID_PROFILE_PICK)
  _control("Button", ["+ New profile", "+ Neues Profil"], 22, 437, 210, 34, ID_PROFILE_NEW)
  gApp.settingsButton = _control("Button", ["Import JSON / XML", "JSON / XML importieren"], 22, 479, 210, 34, ID_SETTINGS)
  _control("Button", ["Delete profile", "Profil löschen"], 22, 521, 210, 34, ID_PROFILE_DELETE)
  _control("Button", ["Basics", "Grundlagen"], 260, 174, 128, 34, ID_PROFILE_BASIC)
  gLayout.tuningTab = _control("Button", ["Advanced", "Erweitert"], 400, 174, 128, 34, ID_TUNING_TAB)
  gProfileUi.defaultCheck = _control("CheckBox", ["Default for new chats", "Als Standard für neue Chats"], 260, 577, 282, 27, ID_PROFILE_DEFAULT)
  gApp.modelLoad = _control("Button", ["Save profile", "Profil speichern"], 260, 612, 220, 38, ID_LOAD_MODEL)

  gLayout.buildingPage = 1
  _control("Label", ["Profile name", "Profilname"], 260, 224, 192, 20, 0)
  gProfileUi.nameEdit = _control("TextBox", "", 260, 247, 192, 30, 0)
  _control("Label", ["Model source", "Modellquelle"], 470, 224, 200, 20, 0)
  gProfileUi.kindCombo = _control("ComboBox", "", 470, 247, 200, 146, ID_PROFILE_KIND)
  _setChoices(gProfileUi.kindCombo, [["Local file", "Lokale Datei"], ["Remote endpoint", "Remote-Adresse"], ["From catalog", "Aus dem Katalog"]])
  localLabel = _control("Label", ["GGUF file", "GGUF-Datei"], 260, 288, 400, 20, 0)
  gApp.modelEdit = _control("TextBox", "", 260, 309, 282, 30, 0)
  gProfileUi.modelName = _control("ReadOnlyPath", "", 260, 309, 282, 30, 0)
  gApp.modelBrowse = _control("Button", ["Browse", "Auswählen"], 552, 309, 108, 30, ID_BROWSE_MODEL)
  projectorLabel = _control("Label", ["Image and audio projector", "Projektor für Bild und Audio"], 260, 347, 400, 20, 0)
  gApp.projectorEdit = _control("TextBox", "", 260, 368, 282, 30, 0)
  gProfileUi.projectorName = _control("ReadOnlyPath", "", 260, 368, 282, 30, 0)
  gApp.projectorBrowse = _control("Button", ["Browse", "Auswählen"], 552, 368, 108, 30, ID_BROWSE_PROJECTOR)
  gProfileUi.showPathsButton = _control("Button", ["Show paths", "Pfade anzeigen"], 260, 421, 192, 32, ID_PROFILE_PATHS)
  gProfileUi.localFields = [localLabel, gApp.modelEdit, gProfileUi.modelName, gApp.modelBrowse, projectorLabel, gApp.projectorEdit, gProfileUi.projectorName, gApp.projectorBrowse, gProfileUi.showPathsButton]
  endpointLabel = _control("Label", ["OpenAI-compatible API URL", "OpenAI-kompatible API-Adresse"], 260, 288, 400, 20, 0)
  gProfileUi.endpoint = _control("TextBox", "", 260, 309, 400, 30, 0)
  winui.setPlaceholder(gProfileUi.endpoint.handle, "https://api.openai.com/v1")
  remoteModelLabel = _control("Label", ["Provider model ID", "Modell-ID beim Anbieter"], 260, 347, 192, 20, 0)
  gProfileUi.remoteModel = _control("TextBox", "", 260, 368, 192, 30, 0)
  keyLabel = _control("Label", ["API key", "API-Schlüssel"], 470, 347, 200, 20, 0)
  gProfileUi.apiKey = _control("PasswordBox", "", 470, 368, 200, 30, 0)
  gProfileUi.remoteFields = [endpointLabel, gProfileUi.endpoint, remoteModelLabel, gProfileUi.remoteModel, keyLabel, gProfileUi.apiKey]
  _control("Label", ["Output limit (optional)", "Ausgabelimit (optional)"], 470, 407, 200, 20, 0)
  gApp.maxEdit = _control("TextBox", "", 470, 429, 200, 28, 0)
  _setPlaceholder(gApp.maxEdit, ["No fixed limit", "Kein festes Limit"])
  _control("Label", ["System prompt", "System-Prompt"], 260, 462, 400, 20, 0)
  gPrompt.systemEdit = _control("TextArea", "", 260, 485, 400, 76, 0)

  gLayout.buildingPage = 2
  backendLabel = _control("Label", ["Execution device", "Ausführungsgerät"], 260, 224, 400, 20, 0)
  gProfileUi.backend = _control("ComboBox", "", 260, 247, 400, 210, 0)
  gApp.tempEdit = _tuningField(["Temperature", "Temperatur"], "0.0", 260, 288)
  gApp.tuning = TuningControls(
    _tuningField(["GPU layers", "GPU-Layer"], "-1", 260, 459),
    _tuningField("Batch", "512", 404, 459),
    _tuningField("Threads", "0", 548, 459),
    _tuningField("Top-K", "40", 404, 288),
    _tuningField("Top-P", "0.95", 548, 288),
    _tuningField("Seed", "0", 260, 345),
    _tuningField(["Repeat penalty", "Repeat-Penalty"], "1.0", 404, 345),
    _tuningField("Timeout (ms)", "0", 548, 345),
    _tuningField(["Stop sequences (|)", "Stop-Sequenzen (|)"], "", 260, 402),
    _tuningField(["Context overflow", "Kontextüberlauf"], "drop_oldest", 404, 516),
    _tuningField(["Max. tool calls", "Max. Tool-Aufrufe"], "4", 404, 402),
    _tuningField(["Summary", "Zusammenfassung"], "2000", 548, 516),
    _control("CheckBox", ["Stop repetitions", "Schleifen stoppen"], 548, 247, 142, 29, 0)
  )
  contextLabel = _control("Label", ["Context tokens", "Kontext-Tokens"], 260, 516, 142, 20, 0)
  gApp.contextEdit = _control("TextBox", "4096", 260, 537, 142, 28, 0)
  reasoningLabel = _control("Label", "Reasoning", 548, 402, 142, 20, 0)
  gPrompt.reasoningCombo = _control("ComboBox", "", 548, 423, 142, 128, 0)
  _setChoices(gPrompt.reasoningCombo, [["Automatic", "Automatisch"], ["Off (Qwen)", "Aus (Qwen)"], ["On (Qwen)", "An (Qwen)"], ["Low (gpt-oss)", "Niedrig (gpt-oss)"], ["Medium (gpt-oss)", "Mittel (gpt-oss)"], ["High (gpt-oss)", "Hoch (gpt-oss)"]])
  for each item in gLayout.drawerItems
    if item.page == 2 and (item.y >= 459 or (item.x == 404 and item.y == 402) or item.control == backendLabel or item.control == gProfileUi.backend or item.control == reasoningLabel or item.control == gPrompt.reasoningCombo or item.control == gApp.tuning.maxToolCalls or item.control == gApp.tuning.stopOnRepetition) then
      gProfileUi.localFields = gProfileUi.localFields + [item.control]
    end if
  end for
  envLabel = _control("Label", ["API key environment variable", "Umgebungsvariable für den API-Schlüssel"], 260, 459, 400, 20, 0)
  gProfileUi.keyEnvironment = _control("TextBox", "", 260, 480, 276, 28, 0)
  winui.setPlaceholder(gProfileUi.keyEnvironment.handle, "OPENAI_API_KEY")
  gProfileUi.clearKey = _control("CheckBox", ["Clear key", "Schlüssel löschen"], 548, 478, 142, 30, 0)
  gProfileUi.remoteSampling = _control("CheckBox", ["Send sampling options", "Sampling senden"], 260, 522, 170, 27, 0)
  gProfileUi.remoteUsage = _control("CheckBox", ["Token statistics", "Tokenstatistik"], 442, 522, 164, 27, 0)
  gProfileUi.remoteFields = gProfileUi.remoteFields + [envLabel, gProfileUi.keyEnvironment, gProfileUi.clearKey, gProfileUi.remoteSampling, gProfileUi.remoteUsage]
  gLayout.buildingPage = 3
  gCatalog.catalogTab = _control("Button", "Hugging Face", 22, 174, 148, 34, ID_CATALOG_TAB)
  gCatalog.modelScopeTab = _control("Button", "ModelScope", 180, 174, 138, 34, ID_MODELSCOPE_TAB)
  gCatalog.localTab = _control("Button", ["Local models", "Lokale Modelle"], 328, 174, 160, 34, ID_LOCAL_MODELS_TAB)
  gCatalog.query = _control("TextBox", "", 22, 224, 242, 32, 0)
  _setPlaceholder(gCatalog.query, ["Model name or author/name", "Modellname oder Autor/Name"])
  gCatalog.search = _control("Button", ["Search", "Suchen"], 265, 224, 102, 32, ID_CATALOG_SEARCH)
  gCatalog.sort = _control("ComboBox", "", 22, 264, 214, 110, 0)
  _setChoices(gCatalog.sort, [["Most downloads", "Nach Downloads"], ["Recently updated", "Zuletzt aktualisiert"]])
  gui.Control.setSelectedIndex(gCatalog.sort, 0)
  gCatalog.results = _control("ListBox", "", 22, 305, 321, 240, ID_CATALOG_RESULTS)
  winui.setListItemHeight(gCatalog.results.handle, 47)
  gCatalog.status = _control("Label", "", 22, 552, 321, 23, 0)
  gCatalog.details = _control("Label", ["Select a model from the results.", "Wähle ein Modell aus der Trefferliste."], 350, 224, 302, 58, 0)
  _control("Label", ["GGUF variant", "GGUF-Variante"], 350, 290, 302, 20, 0)
  gCatalog.variant = _control("ComboBox", "", 350, 313, 302, 280, ID_CATALOG_VARIANT)
  _control("Label", ["Image and audio projector (optional)", "Projektor für Bild und Audio (optional)"], 350, 355, 302, 20, 0)
  gCatalog.projector = _control("ComboBox", "", 350, 378, 302, 240, ID_CATALOG_PROJECTOR)
  gLayout.buildingPage = 8
  _control("Label", ["INSTALLED GGUF MODELS", "INSTALLIERTE GGUF-MODELLE"], 22, 220, 302, 20, 0)
  gHub.installedCombo = _control("ComboBox", "", 22, 242, 334, 200, ID_HUB_INSTALLED)
  gHub.selectButton = _control("Button", ["Create profile", "Profil anlegen"], 368, 242, 168, 32, ID_HUB_SELECT)
  _control("Label", ["RECOMMENDED MODELS", "EMPFOHLENE MODELLE"], 22, 283, 302, 20, 0)
  gHub.catalogCombo = _control("ComboBox", "", 22, 305, 514, 170, ID_HUB_CATALOG)
  _control("Label", ["REPOSITORY (AUTHOR/NAME)", "REPOSITORY (AUTOR/NAME)"], 22, 341, 302, 20, 0)
  gHub.repoEdit = _control("TextBox", "", 22, 360, 302, 28, ID_HUB_REPO)
  _control("Label", ["GGUF FILE NAME", "GGUF-DATEINAME"], 22, 393, 302, 20, 0)
  gHub.fileEdit = _control("TextBox", "", 22, 412, 302, 28, ID_HUB_FILE)
  _control("Label", ["PROJECTOR (OPTIONAL)", "PROJEKTOR (OPTIONAL)"], 22, 445, 302, 20, 0)
  gHub.projectorEdit = _control("TextBox", "", 22, 464, 302, 28, ID_HUB_PROJECTOR)
  gHub.previewEdit = _control("ReadOnlyTextArea", "", 22, 501, 302, 75, 0)
  gHub.downloadButton = _control("Button", ["Check model", "Modell prüfen"], 22, 583, 302, 40, ID_HUB_DOWNLOAD)
  gLayout.buildingPage = 4
  _control("Label", ["PROJECT NOTES", "PROJEKTNOTIZEN"], 22, 191, 302, 20, 0)
  gNav.memoryEdit = _control("TextArea", "", 22, 217, 302, 330, 0)
  gNav.saveMemoryButton = _control("Button", ["Save memory", "Gedächtnis speichern"], 22, 583, 302, 40, ID_SAVE_MEMORY)
  gLayout.buildingPage = 10
  _control("Button", ["Permissions", "Berechtigungen"], 22, 174, 156, 34, ID_TOOL_RULES_TAB)
  gAccess.modulesTab = _control("Button", ["Modules", "Module"], 190, 174, 126, 34, ID_MODULES_TAB)
  gAccess.scopeLabel = _control("Label", "", 22, 218, 302, 26, 0)
  gLayout.buildingPage = 6
  _control("Label", ["Files and chat context", "Dateien und Chat-Kontext"], 22, 252, 302, 19, 0)
  rights = [
    ["list_project_files", ["List project files", "Projektdateien auflisten"]],
    ["read_project_file", ["Read project files", "Projektdateien lesen"]],
    ["write_project_file", ["Write project files", "Projektdateien schreiben"]],
    ["search_project_chats", ["Search other project chats", "Andere Projektchats durchsuchen"]],
    ["read_project_memory", ["Read project memory", "Projektgedächtnis lesen"]],
    ["write_project_memory", ["Write project memory", "Projektgedächtnis schreiben"]],
    ["list_allowed_files", ["List allowed folders", "Freigabeordner auflisten"]],
    ["read_allowed_file", ["Read allowed folders", "Freigabeordner lesen"]],
    ["write_allowed_file", ["Write allowed folders", "Freigabeordner schreiben"]],
    ["add_numbers", ["Demo: add numbers", "Demo: Zahlen addieren"]]
  ]
  for i = 0 to len(rights) - 1
    entry = rights[i]
    control = _control("CheckBox", entry[1], 22, 274 + i * 21, 302, 21, 140 + i)
    gAccess.toggles = gAccess.toggles + [[entry[0], control]]
    if entry[0] == "add_numbers" then gApp.demoCheck = control end if
  end for
  _control("Label", ["Allowed folders (0–15)", "Freigabeordner (0–15)"], 350, 252, 302, 19, 0)
  gAccess.folderList = _control("ListBox", "", 350, 276, 302, 150, 0)
  gAccess.addRead = _control("Button", ["+ Read", "+ Lesen"], 350, 436, 82, 30, ID_ADD_READ_FOLDER)
  gAccess.addWrite = _control("Button", ["+ Write", "+ Schreiben"], 440, 436, 107, 30, ID_ADD_WRITE_FOLDER)
  gAccess.removeFolder = _control("Button", ["Remove", "Entfernen"], 555, 436, 93, 30, ID_REMOVE_FOLDER)
  gAccess.apply = _control("Button", ["Save permissions", "Rechte speichern"], 22, 583, 302, 40, ID_RIGHTS_SAVE)
  gLayout.buildingPage = 7
  _control("Label", ["Installed module tools", "Installierte Modulwerkzeuge"], 22, 252, 302, 20, 0)
  gAccess.moduleList = _control("ListBox", "", 22, 276, 302, 184, 0)
  gAccess.toggleModule = _control("Button", ["Toggle permission", "Freigabe umschalten"], 22, 468, 302, 34, ID_MODULE_TOGGLE)
  gAccess.install = _control("Button", ["Install MiniLang module", "MiniLang-Modul installieren"], 22, 583, 302, 40, ID_MODULE_INSTALL)
  gLayout.buildingPage = 0
  gLayout.buildingDrawer = false
  for i = 0 to len(gLayout.drawerItems) - 1
    gui.Control.setVisible(gLayout.drawerItems[i].control, false)
  end for
  gui.Control.setEnabled(gApp.stopButton, false)
  gui.Control.setVisible(gApp.stopButton, false)
  gui.Control.setVisible(gApp.transcriptEdit, false)
  _showSettings()
  _refreshProfiles()
  _populateHubCatalog()
  _refreshInstalled()
  _syncHubControls()
  _refreshSidebar()
  _syncRightsControls()
  _refreshModuleList()
  _updateSpeedLabel()
  _layout()
end function

function _layout()
  global gOpenResult, gOutputFolder, gLiveSpeech, gReadLast, gSpeechInput
  global gApp, gLayout, gNav, gSpeedLabel, gPendingLabel, gPendingPreview, gProfileUi, gHub, gCatalog
  if gApp.hwnd == 0 or _handle(gApp.transcriptEdit) == 0 then return end if
  size = _clientSize()
  width = size[0]
  height = size[1]
  if width < 960 then width = 960 end if
  if height < 620 then height = 620 end if
  gLayout.drawerX = 258
  mainRight = width
  contentWidth = mainRight - 247 - 56
  contentLeft = 247 + ((mainRight - 247 - contentWidth) >> 1)
  composerTop = height - COMPOSER_TOP_OFFSET
  transcriptBottom = composerTop - 16
  attached = not gLayout.drawerOpen and (gApp.mediaPath != "" or gApp.filePath != "")
  if attached then
    labelTop = composerTop - 32
    previewTop = labelTop - 82
    transcriptBottom = previewTop - 12
    gui.Control.moveCurrent(gPendingPreview, contentLeft + 22, previewTop, contentWidth - 44, 80)
    gui.Control.moveCurrent(gPendingLabel, contentLeft + 22, labelTop, contentWidth - 44, 24)
  end if
  transcript = gApp.transcriptEdit
  anchor = void
  if _visible(transcript) then anchor = winui.scrollAnchor(transcript.handle) end if
  gui.Control.moveCurrent(transcript, contentLeft + 8, 108, contentWidth - 16, transcriptBottom - 108)
  if anchor is not void then winui.restoreScroll(transcript.handle, anchor) end if
  if _handle(gPendingPreview) != 0 then
    if attached then gui.Control.setVisible(gPendingPreview, true) else gui.Control.setVisible(gPendingPreview, false) end if
  end if
  if attached then gui.Control.setVisible(gPendingLabel, true) else gui.Control.setVisible(gPendingLabel, false) end if
  gui.Control.moveCurrent(gApp.inputEdit, contentLeft + 22, composerTop + 18, contentWidth - 44, 62)
  gui.Control.moveCurrent(gApp.imageButton, contentLeft + 16, height - 91, 62, 30)
  gui.Control.moveCurrent(gApp.audioButton, contentLeft + 86, height - 91, 70, 30)
  gui.Control.moveCurrent(gApp.fileButton, contentLeft + 164, height - 91, 70, 30)
  gui.Control.moveCurrent(gOpenResult, contentLeft + 16, height - 91, 162, 30)
  gui.Control.moveCurrent(gOutputFolder, contentLeft + 186, height - 91, 96, 30)
  gui.Control.moveCurrent(gLiveSpeech, contentLeft + 298, height - 91, 156, 30)
  gui.Control.moveCurrent(gReadLast, contentLeft + 242, height - 91, 75, 30)
  gui.Control.moveCurrent(gSpeechInput.dictate, contentLeft + 325, height - 91, 85, 30)
  gui.Control.moveCurrent(gSpeechInput.voiceChat, contentLeft + 418, height - 91, 96, 30)
  gui.Control.moveCurrent(gApp.sendButton, contentLeft + contentWidth - 124, height - 94, 110, 34)
  gui.Control.moveCurrent(gApp.stopButton, contentLeft + contentWidth - 124, height - 94, 110, 34)
  gui.Control.moveCurrent(gLayout.drawerButton, mainRight - 170, height - 47, 150, 36)
  gui.Control.moveCurrent(gNav.newProjectButton, 16, 103, 213, 34)
  gui.Control.moveCurrent(gNav.projectList, 16, 144, 213, 56)
  gui.Control.moveCurrent(gNav.memoryButton, 16, 205, 213, 28)
  gui.Control.moveCurrent(gApp.clearButton, 16, 268, 213, 34)
  gui.Control.moveCurrent(gProfileUi.filterEdit, 16, 309, 213, 29)
  gui.Control.moveCurrent(gNav.chatList, 16, 345, 213, height - 517)
  gui.Control.moveCurrent(gProfileUi.chatCombo, 26, height - 89, 193, 176)
  gui.Control.moveCurrent(gApp.openButton, 16, height - 160, 103, 32)
  gui.Control.moveCurrent(gApp.saveButton, 126, height - 160, 103, 32)
  gui.Control.moveCurrent(gApp.statusLabel, 278, 64, mainRight - 308, 23)
  gui.Control.moveCurrent(gSpeedLabel, mainRight - winui.CHAT_METRICS_WIDTH - 20, 28, winui.CHAT_METRICS_WIDTH, 25)
  catalogWidth = math.min(width - 307, 1320)
  catalogColumn = (catalogWidth - 18) div 2
  catalogRight = gLayout.drawerX + 22 + catalogColumn + 18
  previewHeight = math.min(232, height - 472)
  for i = 0 to len(gLayout.drawerItems) - 1
    item = gLayout.drawerItems[i]
    x = gLayout.drawerX + item.x
    y = item.y - 82
    fieldWidth = item.width
    fieldHeight = item.height
    if item.page == 0 then
      x = item.x
      y = item.y
      if item.control == gProfileUi.pageStatus then
        x = gLayout.drawerX + 22
        y = height - 46
        fieldWidth = width - x - 190
      end if
    else if item.page == 1 then
      profileWidth = math.min(730, width - gLayout.drawerX - 284)
      if item.width == 400 then fieldWidth = profileWidth end if
      if item.control == gApp.modelEdit or item.control == gApp.projectorEdit or item.control == gProfileUi.modelName or item.control == gProfileUi.projectorName then fieldWidth = profileWidth - 118 end if
      if item.control == gApp.modelBrowse or item.control == gApp.projectorBrowse then x = gLayout.drawerX + 260 + profileWidth - item.width end if
    else if item.page == 3 then
      if item.x >= 350 then
        x = catalogRight
        fieldWidth = catalogWidth - catalogColumn - 18
      else if item.control == gCatalog.search then
        x = gLayout.drawerX + 22 + catalogColumn - item.width
      else if item.control == gCatalog.query then fieldWidth = catalogColumn - 112
      else if item.control == gCatalog.results then
        fieldWidth = catalogColumn
        fieldHeight = height - 310
      else if item.control == gCatalog.status then
        fieldWidth = catalogColumn
        y = height - 78
      end if
    else if item.page == 8 and item.width == 302 then fieldWidth = 514
    else if item.width == 302 and (item.page == 4 or item.page == 7 or item.page == 10) then
      fieldWidth = width - 330
      if fieldWidth > 840 then fieldWidth = 840 end if
    end if
    if gLayout.drawerPage == 3 then
      if item.control == gHub.previewEdit then
        x = catalogRight
        y = 341
        fieldWidth = catalogWidth - catalogColumn - 18
        fieldHeight = previewHeight
      else if item.control == gHub.downloadButton then
        x = catalogRight
        y = 353 + previewHeight
        fieldWidth = catalogWidth - catalogColumn - 18
      end if
    end if
    gui.Control.moveCurrent(item.control, x, y, fieldWidth, fieldHeight)
  end for
  winui.invalidate(gApp.hwnd, false)
end function

function _showDrawerItems()
  global gLayout, gApp, gNav, gProfileUi, gCatalog, gHub, gSpeechInput, gWorkspace
  remoteMode = gui.Control.getSelectedIndex(gProfileUi.kindCombo) == 1
  for i = 0 to len(gLayout.drawerItems) - 1
    item = gLayout.drawerItems[i]
    page = gLayout.drawerPage
    profilesPage = page == 1 or page == 2
    toolsPage = page == 6 or page == 7
    show = item.page == page or item.page == 0 or (item.page == 9 and profilesPage) or (item.page == 10 and toolsPage)
    if item.control == gSpeechInput.model or item.control == gSpeechInput.projector then show = show and gWorkspace.asrEngine != "nemotron" end if
    if item.control == gSpeechInput.nemotronStatus then show = show and gWorkspace.asrEngine == "nemotron" end if
    if page == 3 and (item.control == gHub.previewEdit or item.control == gHub.downloadButton) then show = true end if
    if page == 8 and (item.control == gCatalog.catalogTab or item.control == gCatalog.modelScopeTab or item.control == gCatalog.localTab) then show = true end if
    if show and profilesPage then
      hiddenFields = gProfileUi.remoteFields
      if remoteMode then hiddenFields = gProfileUi.localFields end if
      for each child in hiddenFields
        if item.control == child then show = false break end if
      end for
      if page == 1 and not remoteMode then
        if item.control == gApp.modelEdit or item.control == gApp.projectorEdit then show = gProfileUi.showPaths
        else if item.control == gProfileUi.modelName or item.control == gProfileUi.projectorName then show = not gProfileUi.showPaths end if
      end if
    end if
    if gLayout.drawerOpen and show then gui.Control.setVisible(item.control, true)
    else gui.Control.setVisible(item.control, false) end if
    if show then winui.invalidate(item.control.handle, true) end if
  end for
end function

function _toggleDrawer()
  global gOpenResult, gOutputFolder, gLiveSpeech, gReadLast, gSpeechInput
  global gLayout, gApp, gHub, gCatalog, gNav, gPrompt, gAccess, gProfileUi, gSpeedLabel, gWorkspace
  if not gLayout.drawerOpen then gApp.drawerTranscriptView = _transcriptView() end if
  gLayout.drawerOpen = not gLayout.drawerOpen
  showChat = not gLayout.drawerOpen
  for each control in [gNav.newProjectButton, gNav.projectList, gNav.chatList, gNav.memoryButton, gApp.clearButton, gApp.openButton, gApp.saveButton, gApp.transcriptEdit, gApp.inputEdit, gApp.imageButton, gApp.audioButton, gApp.fileButton, gApp.statusLabel, gSpeedLabel, gApp.sendButton, gApp.stopButton, gProfileUi.chatCombo, gProfileUi.filterEdit]
    gui.Control.setVisible(control, showChat)
  end for
  _setCaption(gLayout.drawerButton, ["Settings", "Einstellungen"])
  gui.Control.setVisible(gOpenResult, false)
  gui.Control.setVisible(gOutputFolder, false)
  gui.Control.setVisible(gLiveSpeech, false)
  gui.Control.setVisible(gReadLast, false)
  gui.Control.setVisible(gSpeechInput.dictate, false)
  gui.Control.setVisible(gSpeechInput.voiceChat, false)
  if gLayout.drawerOpen then _syncSpeechInputSettings() end if
  if gLayout.drawerOpen then _setCaption(gLayout.drawerButton, ["Back to chat", "Zurück zum Chat"]) end if
  _showDrawerItems()
  _layout()
  if gLayout.drawerOpen then
    if gLayout.drawerPage == 1 then gui.Control.focus(gProfileUi.nameEdit)
    else if gLayout.drawerPage == 2 then gui.Control.focus(gApp.tempEdit)
    else if gLayout.drawerPage == 4 then gui.Control.focus(gNav.memoryEdit)
    else if gLayout.drawerPage == 5 then gui.Control.focus(gLayout.responseDisplay)
    else if gLayout.drawerPage == 6 then _syncRightsControls() gui.Control.focus(gAccess.folderList)
    else if gLayout.drawerPage == 7 then _syncRightsControls() _refreshModuleList() gui.Control.focus(gAccess.moduleList)
    else if gLayout.drawerPage == 3 then gui.Control.focus(gCatalog.query)
    else gui.Control.focus(gHub.installedCombo) end if
  else
    _showHistory(gApp.drawerTranscriptView)
    gApp.drawerTranscriptView = void
    _setBusy(_chatTurn(gWorkspace.activeChatId) is not void)
    _showTurnStatus(gWorkspace.activeChatId)
    gui.Control.focus(gApp.inputEdit)
  end if
end function

function _selectDrawerPage(page)
  global gLayout, gApp, gHub, gCatalog, gNav, gWorkspace, gProfileUi, gAccess
  previous = gLayout.drawerPage
  gLayout.drawerPage = page
  if previous != page then _settingsStatus("") end if
  if previous != page and (previous == 3 or page == 3 or previous == 8 or page == 8) and not gHub.downloading then
    if page == 3 then _catalogChoiceChanged()
    else _invalidateHubPreview() end if
  end if
  _showDrawerItems()
  if previous == 3 or page == 3 then _layout() end if
  winui.invalidate(gApp.hwnd, false)
  if page == 1 then gui.Control.focus(gProfileUi.nameEdit)
  else if page == 2 then gui.Control.focus(gApp.tempEdit)
  else if page == 5 then gui.Control.focus(gLayout.responseDisplay)
  else if page == 6 then _syncRightsControls() gui.Control.focus(gAccess.folderList)
  else if page == 7 then _syncRightsControls() _refreshModuleList() gui.Control.focus(gAccess.moduleList)
  else if page == 4 then
    memory = try(gWorkspace.readMemory(gWorkspace.activeProjectId))
    if typeof(memory) == "error" then _error(memory.message) return end if
    gui.Control.setText(gNav.memoryEdit, memory)
    gui.Control.focus(gNav.memoryEdit)
  else if page == 3 then
    gui.Control.focus(gCatalog.query)
    if not gCatalog.searched and not gHub.downloading and gApp.smokeMode == "" then _startCatalogSearch() end if
  else _refreshInstalled() gui.Control.focus(gHub.installedCombo) end if
  _syncHubControls()
end function

function _syncRightsControls(captionsOnly = false)
  global gAccess, gWorkspace
  if _handle(gAccess.folderList) == 0 then return end if
  record = gWorkspace.findChat(gWorkspace.activeChatId)
  scope = ["Default for new chats", "Standard für neue Chats"]
  if record is not void then scope = ["Chat “" + record.title + "”", "Chat „" + record.title + "“"] end if
  _setCaption(gAccess.scopeLabel, scope)
  policy = gWorkspace.activePolicy()
  selected = gui.Control.getSelectedIndex(gAccess.folderList)
  if not captionsOnly then
    for each entry in gAccess.toggles
      gui.Control.setChecked(entry[1], policy.allows(entry[0]))
    end for
  end if
  gui.Control.clearItems(gAccess.folderList)
  if len(policy.folders) > 0 then
    for i = 0 to len(policy.folders) - 1
      folder = policy.folders[i]
      mode = _tr("Read", "Lesen")
      if folder.canWrite then mode = _tr("Read + write", "Lesen + Schreiben") end if
      gui.Control.addItem(gAccess.folderList, str(i) + "  " + mode + " · " + folder.path)
    end for
  end if
  if captionsOnly then gui.Control.setSelectedIndex(gAccess.folderList, selected) end if
end function

function _applyRightsControls()
  global gAccess, gWorkspace
  policy = gWorkspace.activePolicy()
  for i = 0 to len(gAccess.toggles) - 1
    entry = gAccess.toggles[i]
    enabled = gui.Control.isChecked(entry[1])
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
  if typeof(added) == "error" then return _folderGrantError(added.code, added.message) end if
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
  index = gui.Control.getSelectedIndex(gAccess.folderList)
  if index < 0 then return error(1788, _tr("Select a shared folder.", "Bitte einen Freigabeordner auswählen.")) end if
  policy = gWorkspace.activePolicy()
  removed = try(policy.removeFolder(index))
  if typeof(removed) == "error" then return _folderGrantError(removed.code, removed.message) end if
  saved = try(gWorkspace.save())
  if typeof(saved) == "error" then return saved end if
  _syncRightsControls()
  return true
end function

function _folderGrantError(code, message)
  labels = [
    ["Freigabeordner existiert nicht.", "The shared folder does not exist."],
    ["Lesen oder Schreiben muss erlaubt sein.", "Allow reading or writing."],
    ["Höchstens 16 freigegebene Ordner.", "You can share up to 16 folders."],
    ["Ordner ist bereits freigegeben.", "The folder is already shared."],
    ["Freigabeordner nicht gefunden.", "The shared folder was not found."],
    ["Pfad kann nicht aufgelöst werden.", "Could not resolve the path."],
    ["Pfad ist ungültig.", "The path is invalid."]
  ]
  for each label in labels
    if message == label[0] then return error(code, _tr(label[1], message)) end if
  end for
  prefix = "Pfad kann nicht geöffnet werden: "
  if strings.startsWith(message, prefix) then
    path = strings.substr(message, len(prefix), len(message) - len(prefix))
    return error(code, _tr("Could not open the path: " + path, message))
  end if
  return error(code, message)
end function

function _refreshModuleList(keepSelection = false)
  global gAccess, gInstalledModules, gWorkspace
  if _handle(gAccess.moduleList) == 0 then return end if
  selected = gui.Control.getSelectedIndex(gAccess.moduleList)
  gui.Control.clearItems(gAccess.moduleList)
  gAccess.moduleEntries = []
  policy = gWorkspace.activePolicy()
  if len(gInstalledModules) > 0 then
    for i = 0 to len(gInstalledModules) - 1
      module = gInstalledModules[i]
      for j = 0 to len(module.tools) - 1
        tool = module.tools[j]
        state = _tr("Off", "Aus")
        if policy.allowsModule(module.id) and policy.allows(tool.name) then state = _tr("On", "An") end if
        gui.Control.addItem(gAccess.moduleList, state + " · " + module.name + " / " + tool.name)
        gAccess.moduleEntries = gAccess.moduleEntries + [[module.id, tool.name]]
      end for
    end for
  end if
  if len(gAccess.moduleEntries) == 0 then gui.Control.addItem(gAccess.moduleList, _tr("No modules installed", "Noch keine Module installiert")) end if
  if keepSelection then gui.Control.setSelectedIndex(gAccess.moduleList, selected) end if
  _setCaption(gAccess.toggleModule, ["Toggle access", "Freigabe umschalten"])
  gui.Control.setEnabled(gAccess.toggleModule, len(gAccess.moduleEntries) > 0)
end function

function _toggleModuleTool()
  global gAccess, gWorkspace
  index = gui.Control.getSelectedIndex(gAccess.moduleList)
  if index < 0 or index >= len(gAccess.moduleEntries) then return error(1789, _tr("Select a module tool.", "Bitte ein Modulwerkzeug auswählen.")) end if
  entry = gAccess.moduleEntries[index]
  policy = gWorkspace.activePolicy()
  enable = not (policy.allowsModule(entry[0]) and policy.allows(entry[1]))
  setModule = try(policy.setModule(entry[0], true))
  if typeof(setModule) == "error" then return setModule end if
  setTool = try(policy.setTool(entry[1], enable))
  if typeof(setTool) == "error" then return setTool end if
  saved = try(gWorkspace.save())
  if typeof(saved) == "error" then return saved end if
  _refreshModuleList()
  gui.Control.setSelectedIndex(gAccess.moduleList, index)
  return true
end function

function _populateHubCatalog()
  global gHub
  choices = []
  for each preset in hub.presets()
    choices = choices + [[strings.replaceAll(preset.title, "Chat + Bild", "Chat + Image"), preset.title]]
  end for
  _setChoices(gHub.catalogCombo, choices)
  gui.Control.setSelectedIndex(gHub.catalogCombo, 0)
  _applyHubPreset(0)
end function

function _applyHubPreset(index)
  global gHub
  presets = hub.presets()
  if index < 0 or index >= len(presets) then return end if
  preset = presets[index]
  gui.Control.setText(gHub.repoEdit, preset.repo)
  gui.Control.setText(gHub.fileEdit, preset.filename)
  gui.Control.setText(gHub.projectorEdit, preset.projector)
  _invalidateHubPreview()
end function

function _catalogTaskCaption(task)
  if task == "text-generation" or task == "text2text-generation" then return ["Text", "Text"] end if
  if task == "image-text-to-text" or task == "visual-question-answering" then return ["Text + Image", "Text + Bild"] end if
  if task == "automatic-speech-recognition" then return ["Transcription", "Transkription"] end if
  if task == "audio-text-to-text" then return ["Text + Audio", "Text + Audio"] end if
  if task == "feature-extraction" or task == "sentence-similarity" then return ["Embeddings", "Embeddings"] end if
  if task == "" then return ["GGUF", "GGUF"] end if
  return [task, task]
end function

function _catalogTask(task)
  caption = _catalogTaskCaption(task)
  return _tr(caption[0], caption[1])
end function

function _syncHubControls()
  global gApp, gHub, gCatalog, gLayout
  idle = not gHub.downloading
  browsing = gHub.operation == "catalog_search" or gHub.operation == "catalog_files"
  for each control in [gApp.modelLoad, gHub.catalogCombo, gHub.installedCombo, gHub.selectButton, gCatalog.sort, gCatalog.results]
    gui.Control.setEnabled(control, idle)
  end for
  for each control in [gHub.repoEdit, gHub.fileEdit, gHub.projectorEdit, gCatalog.query]
    _setDrawerEditEnabled(control, idle)
  end for
  gui.Control.setEnabled(gCatalog.variant, idle and len(gCatalog.variants) > 0)
  gui.Control.setEnabled(gCatalog.projector, idle and len(gCatalog.projectors) > 0)
  gui.Control.setEnabled(gCatalog.catalogTab, idle)
  gui.Control.setEnabled(gCatalog.modelScopeTab, idle)
  gui.Control.setEnabled(gCatalog.search, idle or browsing)
  if browsing then _setCaption(gCatalog.search, ["Cancel", "Abbrechen"])
  else _setCaption(gCatalog.search, ["Search", "Suchen"]) end if
  ready = gLayout.drawerPage != 3 or len(gCatalog.variants) > 0
  gui.Control.setEnabled(gHub.downloadButton, not browsing and (ready or not idle))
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
    _error(["Could not start the catalog worker.", "Katalog-Thread konnte nicht starten."])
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
    gui.Control.clearItems(gCatalog.results)
    _setCaption(gCatalog.status, "")
    _setCaption(gCatalog.details, ["Select a model from the results.", "Wähle ein Modell aus der Trefferliste."])
    winui.invalidate(gCatalog.catalogTab.handle, true)
    winui.invalidate(gCatalog.modelScopeTab.handle, true)
  end if
  _selectDrawerPage(3)
end function

function _clearCatalogFiles()
  global gCatalog
  gCatalog.variants = []
  gCatalog.projectors = []
  _setChoices(gCatalog.variant, [])
  _setChoices(gCatalog.projector, [])
  _invalidateHubPreview()
end function

function _startCatalogSearch()
  global gCatalog, gHub
  if gHub.downloading then
    if gHub.operation == "catalog_search" or gHub.operation == "catalog_files" then
      gHub.worker.Stop()
      _setCaption(gCatalog.status, ["Cancel requested …", "Abbruch angefordert …"])
    end if
    return
  end if
  query = strings.trim(gui.Control.getText(gCatalog.query))
  sort = "downloads"
  if gui.Control.getSelectedIndex(gCatalog.sort) == 1 then sort = "lastModified" end if
  _clearCatalogFiles()
  gCatalog.models = []
  gCatalog.selected = void
  gui.Control.clearItems(gCatalog.results)
  _setCaption(gCatalog.details, ["Select a model from the results.", "Wähle ein Modell aus der Trefferliste."])
  if _startCatalogRequest("catalog_search", query, sort, void) then
    gCatalog.searched = true
    source = hub.sourceLabel(gCatalog.source)
    _setCaption(gCatalog.status, ["Searching " + source + " …", source + " wird durchsucht …"])
  end if
end function

function _selectCatalogModel()
  global gCatalog, gHub
  if gHub.downloading then return end if
  index = gui.Control.getSelectedIndex(gCatalog.results)
  if index < 0 or index >= len(gCatalog.models) then return end if
  _clearCatalogFiles()
  gCatalog.selected = gCatalog.models[index]
  model = gCatalog.selected
  task = _catalogTaskCaption(model.task)
  title = model.repo + "\r\n"
  license = ""
  if model.license != "" then license = " · " + model.license end if
  _setCaption(gCatalog.details, [title + task[0] + license, title + task[1] + license])
  if _startCatalogRequest("catalog_files", "", "", gCatalog.selected) then
    _setCaption(gHub.previewEdit, ["Loading GGUF variants …", "GGUF-Varianten werden geladen …"])
  end if
end function

function _showCatalogResults(entries)
  global gCatalog
  gCatalog.models = entries
  for each entry in entries
    gui.Control.addItem(gCatalog.results, entry.repo)
  end for
  count = len(entries)
  status = [str(count) + " results", str(count) + " Treffer"]
  if count == 1 then status[0] = "1 result" end if
  if count == 0 then status = ["No matching GGUF repositories found.", "Keine passenden GGUF-Repositories gefunden."]
  else if count == 40 then status = ["Showing 40 results. Narrow your search to see fewer.", "40 Treffer angezeigt. Bei Bedarf Suche eingrenzen."] end if
  _setCaption(gCatalog.status, status)
end function

function _showCatalogFiles(entries)
  global gCatalog
  recommended = -1
  projectorChoices = [["No projector", "Kein Projektor"]]
  variantChoices = []
  for each entry in entries
    title = " · " + entry.name
    label = [_hubSize(entry.size, "en") + title, _hubSize(entry.size, "de") + title]
    if entry.projector then
      gCatalog.projectors = gCatalog.projectors + [entry]
      projectorChoices = projectorChoices + [label]
    else
      if recommended < 0 and strings.endsWith(strings.toLowerAscii(entry.name), "q4_k_m.gguf") then
        recommended = len(gCatalog.variants)
      end if
      gCatalog.variants = gCatalog.variants + [entry]
      variantChoices = variantChoices + [label]
    end if
  end for
  _setChoices(gCatalog.projector, projectorChoices)
  _setChoices(gCatalog.variant, variantChoices)
  if recommended < 0 then recommended = 0 end if
  gui.Control.setSelectedIndex(gCatalog.variant, recommended)
  gui.Control.setSelectedIndex(gCatalog.projector, 0)
  _catalogChoiceChanged()
end function

function _catalogChoiceChanged()
  global gCatalog, gHub
  _invalidateHubPreview()
  index = gui.Control.getSelectedIndex(gCatalog.variant)
  if index >= 0 and index < len(gCatalog.variants) then
    variant = gCatalog.variants[index]
    sizeEn = _hubSize(variant.size, "en")
    sizeDe = _hubSize(variant.size, "de")
    projector = gui.Control.getSelectedIndex(gCatalog.projector)
    if projector > 0 and projector <= len(gCatalog.projectors) then
      projectorBytes = gCatalog.projectors[projector - 1].size
      sizeEn = sizeEn + " + " + _hubSize(projectorBytes, "en")
      sizeDe = sizeDe + " + " + _hubSize(projectorBytes, "de")
    end if
    _setCaption(gHub.previewEdit, [variant.name + "\r\nDownload size: " + sizeEn, variant.name + "\r\nDownloadgröße: " + sizeDe])
  else if gCatalog.selected is not void then
    _setCaption(gHub.previewEdit, ["No single-file GGUF model found in the repository root.", "Keine einzelne GGUF-Modelldatei im Hauptordner gefunden."])
  end if
  _syncHubControls()
end function

function _invalidateHubPreview()
  global gHub
  if gHub.downloading or _handle(gHub.previewEdit) == 0 then return end if
  gHub.previewKey = ""
  gHub.previewWarning = false
  gHub.modelStamp = void
  gHub.projectorStamp = void
  _setCaption(gHub.previewEdit, "")
  _setCaption(gHub.downloadButton, ["Check model", "Modell prüfen"])
end function

function _refreshInstalled()
  global gHub
  pathsFound = hub.installed()
  if typeof(pathsFound) == "error" then _settingsStatus(_hubErrorCaption(pathsFound.message)) return end if
  gHub.installedPaths = pathsFound
  choices = []
  if len(pathsFound) == 0 then choices = [["No models installed", "Noch keine Modelle installiert"]]
  else
    for i = 0 to len(pathsFound) - 1
      directory = paths.directoryName(pathsFound[i])
      label = paths.fileName(directory) + " / " + paths.fileName(pathsFound[i])
      if paths.fileName(paths.directoryName(directory)) == "ModelScope" then label = "ModelScope · " + label end if
      choices = choices + [label]
    end for
  end if
  _setChoices(gHub.installedCombo, choices)
  gui.Control.setSelectedIndex(gHub.installedCombo, 0)
end function

function _selectInstalled()
  global gHub
  selected = gui.Control.getSelectedIndex(gHub.installedCombo)
  if selected < 0 or selected >= len(gHub.installedPaths) then _error(["No model installed yet.", "Noch kein Modell installiert."]) return end if
  model = gHub.installedPaths[selected]
  projector = ""
  folder = paths.directoryName(model)
  names = fs.listDir(folder)
  if typeof(names) == "array" and len(names) > 0 then
    for i = 0 to len(names) - 1
      lower = strings.toLowerAscii(names[i])
      if hub.isProjector(lower) and strings.endsWith(lower, ".gguf") then
        if projector != "" then projector = "" break end if
        projector = paths.join(folder, names[i])
      end if
    end for
  end if
  _fillLocalProfile(model, projector)
  _settingsStatus(["Model selected. Save the new profile.", "Modell ausgewählt. Speichere das neue Profil."])
end function

function _refreshHubLanguage()
  _syncRightsControls(true)
  _refreshModuleList(true)
end function

function _fillLocalProfile(model, projector)
  global gApp, gProfileUi
  _editProfile("")
  name = paths.fileName(model)
  if len(name) > 80 then name = strings.substr(name, 0, 80) end if
  gui.Control.setText(gProfileUi.nameEdit, name)
  gui.Control.setText(gApp.modelEdit, model)
  gui.Control.setText(gApp.projectorEdit, projector)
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
  end if
  request.events.Send(hub.HubEvent("done", projector, 0, 0, model))
  return true
end function

function _hubSize(bytes, language = "")
  if bytes <= 0 then
    if language == "en" then return "unknown" end if
    if language == "de" then return "unbekannt" end if
    return _tr("unknown", "unbekannt")
  end if
  return str((bytes + 1048575) div 1048576) + " MiB"
end function

function _hubErrorCaption(message)
  labels = [
    [hub.FILE_CHANGED, "The file changed since it was checked. Check it again."],
    ["APPDATA ist nicht verfügbar.", "APPDATA is unavailable."],
    ["Repository als Autor/Name angeben.", "Enter the repository as author/name."],
    ["Dateiname muss eine GGUF-Datei ohne Unterordner sein.", "Enter a GGUF file name without a folder."],
    ["Ungültige Modellrevision.", "Invalid model revision."],
    ["Unbekannte Modellquelle.", "Unknown model source."],
    ["Ungültiges Modell-Repository.", "Invalid model repository."],
    ["Suche auf 160 UTF-8-Bytes begrenzen.", "Limit your search to 160 UTF-8 bytes."],
    ["Ungültige Katalogsortierung.", "Invalid catalog sort order."],
    ["Ungültige Trefferzahl.", "Invalid number of results."],
    ["WinHTTP konnte nicht gestartet werden.", "Could not start WinHTTP."],
    ["GGUF-Header-Anfrage konnte nicht vorbereitet werden.", "Could not prepare the GGUF header request."],
    ["HTTP-Status konnte nicht gelesen werden.", "Could not read the HTTP status."],
    ["Ungültige Kodierung der Katalogantwort.", "Invalid encoding in the catalog response."],
    ["Ungültige Suchantwort von ModelScope.", "Invalid search response from ModelScope."],
    ["Die Downloadquelle lieferte keinen gültigen GGUF-Dateianfang.", "The download source did not return a valid GGUF file header."],
    ["Ungültige Länge der GGUF-Teilantwort.", "Invalid length for the partial GGUF response."],
    ["GGUF-Datei ist zu kurz.", "The GGUF file is too short."],
    ["GGUF-Prüfung abgebrochen.", "GGUF check canceled."],
    ["Netzwerkfehler beim Lesen des GGUF-Headers.", "Network error while reading the GGUF header."],
    ["GGUF-Metadaten sind unvollständig oder der Index ist größer als 64 MiB.", "The GGUF metadata is incomplete or the index exceeds 64 MiB."],
    ["Kontextgröße zwischen 64 und 131072 wählen.", "Choose a context size between 64 and 131072."],
    ["Temporäre Modelldatei konnte nicht angelegt werden.", "Could not create the temporary model file."],
    ["Download abgebrochen.", "Download canceled."],
    ["Netzwerkfehler beim Herunterladen.", "Network error during the download."],
    ["Modelldatei konnte nicht geschrieben werden.", "Could not write the model file."],
    ["Download ist unvollständig.", "The download is incomplete."],
    ["Antwort enthält keine gültige GGUF-Datei.", "The response does not contain a valid GGUF file."],
    ["Antwort ist keine GGUF-Datei.", "The response is not a GGUF file."],
    ["Modelldatei konnte nicht gesichert werden.", "Could not save the model file."],
    ["Modelldatei konnte nicht fertiggestellt werden.", "Could not finalize the model file."]
  ]
  for each label in labels
    if message == label[0] then return [label[1], message] end if
  end for
  for each source in ["Hugging Face", "ModelScope"]
    if message == source + " ist nicht erreichbar." then return [source + " is unreachable.", message] end if
    if message == "Anfrage an " + source + " konnte nicht erstellt werden." then return ["Could not create the request to " + source + ".", message] end if
    if message == "Anfrage an " + source + " konnte nicht gestartet werden." then return ["Could not start the request to " + source + ".", message] end if
    if message == source + " begrenzt gerade die Anzahl der Anfragen. Versuche es in Kürze erneut." then return [source + " is rate limiting requests. Try again shortly.", message] end if
    if message == "Ungültige Katalogantwort von " + source + "." then return ["Invalid catalog response from " + source + ".", message] end if
    if message == "Ungültige Dateiliste von " + source + "." then return ["Invalid file list from " + source + ".", message] end if
    prefix = source + " antwortete mit HTTP "
    if strings.startsWith(message, prefix) then
      detail = strings.substr(message, len(prefix), len(message) - len(prefix))
      detail = strings.replaceAll(detail, "Geschützte Modelle benötigen eine Freigabe.", "Restricted models require access permission.")
      return [source + " responded with HTTP " + detail, message]
    end if
  end for
  return [message, message]
end function

function _englishInspectionProblem(problem)
  labels = [
    ["Kein MiniLLM-Loader für diese Architektur oder Variante.", "MiniLLM has no loader for this architecture or variant."],
    ["Tokenizer wird von MiniLLM nicht unterstützt.", "MiniLLM does not support this tokenizer."],
    ["Tensorlimit von 1 GiB überschritten.", "The 1 GiB tensor limit was exceeded."],
    ["Dieses Modell besteht aus mehreren GGUF-Teilen.", "This model consists of multiple GGUF parts."],
    ["Projektor passt nicht zum Modell.", "The projector is incompatible with the model."],
    ["Dem Modell fehlen die Positionsdaten für Bildtokens.", "The model lacks position data for image tokens."],
    ["Bild- und Audioverarbeitung benötigen einen GPU-Build.", "Image and audio processing require a GPU build."],
    ["Projektor enthält ein nicht unterstütztes Tensorformat oder einen zu großen Tensor.", "The projector contains an unsupported tensor format or an oversized tensor."],
    ["Für Transkription wird ein passender Audioprojektor benötigt.", "Transcription requires a compatible audio projector."]
  ]
  for each label in labels
    if problem == label[0] then return label[1] end if
  end for
  prefix = "Tensorformate nicht unterstützt: "
  if strings.startsWith(problem, prefix) then return "Unsupported tensor formats: " + strings.substr(problem, len(prefix), len(problem) - len(prefix)) end if
  prefix = "Gewählter Kontext überschreitet das Modelllimit "
  if strings.startsWith(problem, prefix) then return "The selected context exceeds the model limit " + strings.substr(problem, len(prefix), len(problem) - len(prefix)) end if
  return problem
end function

function _inspectionDetails(peek, language)
  report = peek.report
  english = language == "en"
  verdict = "GGUF-Index geprüft"
  if english then verdict = "GGUF index checked" end if
  if len(report.problems) > 0 then
    if english then verdict = "Limited compatibility" else verdict = "Kompatibilität eingeschränkt" end if
  end if
  architecture = report.architecture
  if architecture == "" then
    if english then architecture = "unknown" else architecture = "unbekannt" end if
  end if
  if report.loader is not void then architecture = report.loader + " (" + architecture + ")" end if
  detail = verdict + "\r\n" + architecture + " · " + _hubSize(report.fileBytes, language)
  projector = " + Projektor "
  tensors = "\r\nTensoren: "
  if english then projector = " + projector " tensors = "\r\nTensors: " end if
  if peek.projectorBytes > 0 then detail = detail + projector + _hubSize(peek.projectorBytes, language) end if
  for each problem in report.problems
    if english then problem = _englishInspectionProblem(problem) end if
    detail = detail + "\r\n" + problem
  end for
  if len(report.formats) > 0 then detail = detail + tensors + strings.join(report.formats, ", ") end if
  if report.vramBytes > 0 then
    size = _hubSize(report.vramBytes, language)
    if english then detail = detail + "\r\nEstimated VRAM: " + size + " for " + str(report.context) + " tokens with full GPU offload."
    else detail = detail + "\r\nVRAM geschätzt: " + size + " bei " + str(report.context) + " Tokens und Vollauslagerung." end if
  end if
  noTests = "\r\nFür diese Datei sind keine Referenztests hinterlegt."
  if english then noTests = "\r\nNo reference tests are recorded for this file." end if
  if len(peek.tested) > 0 then
    tests = strings.join(peek.tested, ", ")
    if english then
      tests = strings.replaceAll(strings.replaceAll(tests, "Bildfragen", "Image questions"), "Transkription", "Transcription")
      return detail + "\r\nReference tests: " + tests
    end if
    return detail + "\r\nReferenztests: " + tests
  end if
  return detail + noTests
end function

function _inspectHubWorker(request)
  peek = try(hub.inspect(request.repo, request.filename, request.revision, request.projector, request.context, request.source, request.projectorRevision))
  if typeof(peek) == "error" then
    request.events.Send(hub.HubEvent("error", peek.message, 0, 0, ""))
    return peek
  end if
  details = [_inspectionDetails(peek, "en"), _inspectionDetails(peek, "de")]
  warning = len(peek.report.problems) > 0
  request.events.Send(HubCheckEvent("checked", details, warning, peek.modelStamp, peek.projectorStamp))
  return true
end function

function _startHubDownload()
  global gApp, gHub, gCatalog, gLayout
  if gHub.downloading then
    if gHub.operation == "catalog_search" or gHub.operation == "catalog_files" then return end if
    gHub.worker.Stop()
    if gHub.operation == "inspect" then _settingsStatus(["Canceling check …", "Prüfung wird abgebrochen ..."])
    else _settingsStatus(["Canceling download …", "Download wird abgebrochen ..."]) end if
    return
  end if
  repo = ""
  filename = ""
  projector = ""
  revision = "main"
  projectorRevision = ""
  source = hub.HUGGING_FACE
  if gLayout.drawerPage == 3 then
    index = gui.Control.getSelectedIndex(gCatalog.variant)
    if gCatalog.selected is void or index < 0 or index >= len(gCatalog.variants) then return end if
    repo = gCatalog.selected.repo
    source = gCatalog.selected.source
    revision = gCatalog.variants[index].revision
    filename = gCatalog.variants[index].name
    selection = gui.Control.getSelectedIndex(gCatalog.projector)
    if selection > 0 and selection <= len(gCatalog.projectors) then
      projector = gCatalog.projectors[selection - 1].name
      projectorRevision = gCatalog.projectors[selection - 1].revision
    end if
  else
    repo = strings.trim(gui.Control.getText(gHub.repoEdit))
    filename = strings.trim(gui.Control.getText(gHub.fileEdit))
    projector = strings.trim(gui.Control.getText(gHub.projectorEdit))
    preset = hub.matchingPreset(repo, filename)
    if preset is not void then revision = preset.revision end if
  end if
  if projectorRevision == "" then projectorRevision = revision end if
  if projector == filename then _error(["Choose different files for the projector and the model.", "Projektor und Modell brauchen unterschiedliche Dateien."]) return end if
  modelTarget = try(hub.modelPath(repo, filename, source))
  if typeof(modelTarget) == "error" then _error(_hubErrorCaption(modelTarget.message)) return end if
  projectorTarget = ""
  if projector != "" then
    projectorTarget = try(hub.modelPath(repo, projector, source))
    if typeof(projectorTarget) == "error" then _error(_hubErrorCaption(projectorTarget.message)) return end if
  end if
  context = toNumber(strings.trim(gui.Control.getText(gApp.contextEdit)))
  if typeof(context) != "int" or context < 64 or context > 131072 then _error(["Choose a valid context size in the model settings.", "Bitte eine gültige Kontextgröße in den Modelleinstellungen wählen."]) return end if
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
  if not worker.Start(request) then events.Dispose() _error(["Could not start the download worker.", "Hugging-Face-Thread konnte nicht starten."]) return end if
  gHub.events = events
  gHub.worker = worker
  gHub.downloading = true
  gHub.operation = operation
  gHub.pendingKey = key
  if inspect then
    gHub.previewKey = ""
    _setCaption(gHub.previewEdit, ["Reading the GGUF index …", "GGUF-Index wird gelesen ..."])
    _setCaption(gHub.downloadButton, ["Cancel check", "Prüfung abbrechen"])
  else
    gHub.modelTarget = modelTarget
    gHub.projectorTarget = projectorTarget
    _setCaption(gHub.downloadButton, ["Cancel download", "Download abbrechen"])
  end if
  _syncHubControls()
  if inspect then _settingsStatus(["Checking the model …", "Modell wird geprüft ..."])
  else
    label = hub.sourceLabel(source)
    _settingsStatus(["Download from " + label + " started …", "Download von " + label + " gestartet ..."])
  end if
end function

function _handleHubEvent(event)
  global gApp, gHub, gCatalog, gLayout
  if event.kind == "catalog_search" then _showCatalogResults(event.entries) return end if
  if event.kind == "catalog_files" then _showCatalogFiles(event.entries) return end if
  if event.kind == "progress" then
    label = "Download: " + event.message + " – " + str(event.doneBytes >> 20) + " MiB"
    if event.totalBytes > 0 then label = label + " / " + str(event.totalBytes >> 20) + " MiB" end if
    _settingsStatus(label)
    return
  end if
  if event.kind == "error" then
    message = _hubErrorCaption(event.message)
    if gHub.operation == "catalog_search" then
      _setCaption(gCatalog.status, ["Catalog search failed.", "Katalogsuche fehlgeschlagen."])
      _setCaption(gCatalog.details, message)
    else if gHub.operation == "catalog_files" then
      _setCaption(gHub.previewEdit, message)
    else if gHub.operation == "inspect" then
      _setCaption(gHub.previewEdit, message)
      _settingsStatus(["Model check failed.", "Modellprüfung fehlgeschlagen."])
    else
      if event.message == hub.FILE_CHANGED then
        gHub.previewKey = ""
        _setCaption(gHub.previewEdit, message)
      end if
      _settingsStatus(["Download failed: " + message[0], "Download fehlgeschlagen: " + message[1]])
    end if
    return
  end if
  if event.kind == "checked" then
    gHub.previewKey = gHub.pendingKey
    gHub.previewWarning = event.warning
    gHub.modelStamp = event.modelStamp
    gHub.projectorStamp = event.projectorStamp
    _setCaption(gHub.previewEdit, event.message)
    _settingsStatus(["GGUF check complete.", "GGUF-Prüfung abgeschlossen."])
    return
  end if
  if event.kind == "done" or event.kind == "partial" then
    if event.kind == "partial" and event.message == hub.FILE_CHANGED then gHub.previewKey = "" end if
    projector = event.message
    if event.kind == "partial" then projector = "" end if
    _refreshInstalled()
    profileOpened = gApp.smokeMode == "--smoke-hub" or (gLayout.drawerOpen and (gLayout.drawerPage == 3 or gLayout.drawerPage == 8))
    if profileOpened then _fillLocalProfile(event.path, projector) end if
    if event.kind == "partial" then
      message = _hubErrorCaption(event.message)
      _settingsStatus(["Model downloaded. Projector download failed: " + message[0], "Modell geladen; Projektor fehlgeschlagen: " + message[1]])
    else if profileOpened then _settingsStatus(["Download complete. Save the new model profile.", "Download fertig. Speichere das neue Modellprofil."])
    else _settingsStatus(["Download complete. Find the model under Local Models.", "Download fertig. Das Modell steht unter Lokale Modelle bereit."]) end if
  end if
end function

function _pollHub()
  global gApp, gHub, gCatalog, gApi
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
  _syncHubControls()
  if workerStatus == "Stopped" then
    if operation == "catalog_search" then _setCaption(gCatalog.status, ["Search canceled.", "Suche abgebrochen."])
    else if operation == "catalog_files" then _setCaption(gHub.previewEdit, ["File list canceled.", "Dateiliste abgebrochen."])
    else if operation == "inspect" then _invalidateHubPreview() _settingsStatus(["Check canceled.", "Prüfung abgebrochen."])
    else _settingsStatus(["Download canceled.", "Download abgebrochen."]) end if
  end if
  button = ["Check model", "Modell prüfen"]
  if gHub.previewKey != "" then
    button = ["Download GGUF", "GGUF herunterladen"]
    if gHub.previewWarning then button = ["Download anyway", "Trotzdem herunterladen"] end if
  end if
  _setCaption(gHub.downloadButton, button)
  if gApp.closing then
    if gApp.worker is void and not _speechActive() and gApi.worker is void then _closeWindow() end if
    return
  end if
  if gApp.smokeMode == "--smoke-hub" or gApp.smokeMode == "--smoke-hub-preview" then
    if gApp.smokeMode == "--smoke-hub-preview" then
      fs.writeAllText(gApp.smokeOutput, gui.Control.getText(gHub.previewEdit))
      _closeWindow()
      return
    end if
    if operation == "inspect" and gHub.previewKey != "" then
      _startHubDownload()
      if gHub.downloading then return end if
    end if
    result = gui.Control.getText(gApp.modelEdit)
    if result == "" then result = "download failed: " + gui.Control.getText(gApp.statusLabel) end if
    fs.writeAllText(gApp.smokeOutput, gui.Control.getText(gHub.previewEdit) + "\n" + result)
    _closeWindow()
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
  if not policy.allows(call.name) then return error(1788, "Modulwerkzeug im Chat gesperrt.") end if
  if len(installed) > 0 then
    for i = 0 to len(installed) - 1
      module = installed[i]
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

function _setupTurnTools(conversation, turn)
  conversation.tools.clear()
  if conversation.profile == "qwen3asr" or conversation.profile == "remote" then return true end if
  policy = turn.policy
  installed = turn.modules
  toolsToAdd = []
  if turn.projectId != "" then toolsToAdd = [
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
  if len(installed) > 0 then
    for i = 0 to len(installed) - 1
      module = installed[i]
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
  global gApp, gPrompt, gProfileUi
  settings = cfg.Settings.defaults()
  settings.chatProfile = gApp.settings.chatProfile
  settings.maxToolArgumentChars = gApp.settings.maxToolArgumentChars
  settings.maxToolResultChars = gApp.settings.maxToolResultChars
  settings.modelPath = strings.trim(gui.Control.getText(gApp.modelEdit))
  settings.projectorPath = strings.trim(gui.Control.getText(gApp.projectorEdit))
  settings.contextTokens = toNumber(strings.trim(gui.Control.getText(gApp.contextEdit)))
  maxText = strings.trim(gui.Control.getText(gApp.maxEdit))
  if maxText != "" then settings.maxTokens = toNumber(maxText) end if
  settings.temperature = toNumber(_numericText(strings.trim(gui.Control.getText(gApp.tempEdit))))
  settings.gpuLayers = toNumber(strings.trim(gui.Control.getText(gApp.tuning.gpuLayers)))
  settings.batchTokens = toNumber(strings.trim(gui.Control.getText(gApp.tuning.batch)))
  settings.threads = toNumber(strings.trim(gui.Control.getText(gApp.tuning.threads)))
  settings.topK = toNumber(strings.trim(gui.Control.getText(gApp.tuning.topK)))
  settings.topP = toNumber(_numericText(strings.trim(gui.Control.getText(gApp.tuning.topP))))
  settings.seed = toNumber(strings.trim(gui.Control.getText(gApp.tuning.seed)))
  settings.repeatPenalty = toNumber(_numericText(strings.trim(gui.Control.getText(gApp.tuning.repeatPenalty))))
  settings.stopOnRepetition = gui.Control.isChecked(gApp.tuning.stopOnRepetition)
  settings.timeoutMs = toNumber(strings.trim(gui.Control.getText(gApp.tuning.timeout)))
  stopText = strings.trim(gui.Control.getText(gApp.tuning.stopSequences))
  if stopText == "" then settings.stopSequences = [] else settings.stopSequences = strings.split(stopText, "|") end if
  settings.contextOverflow = strings.trim(gui.Control.getText(gApp.tuning.contextOverflow))
  settings.maxToolCalls = toNumber(strings.trim(gui.Control.getText(gApp.tuning.maxToolCalls)))
  settings.maxSummaryChars = toNumber(strings.trim(gui.Control.getText(gApp.tuning.maxSummaryChars)))
  settings.systemPrompt = gui.Control.getText(gPrompt.systemEdit)
  reasoningIndex = gui.Control.getSelectedIndex(gPrompt.reasoningCombo)
  settings.reasoningMode = "auto"
  if reasoningIndex == 1 then settings.reasoningMode = "off" end if
  if reasoningIndex == 2 then settings.reasoningMode = "on" end if
  if reasoningIndex == 3 then settings.reasoningMode = "low" end if
  if reasoningIndex == 4 then settings.reasoningMode = "medium" end if
  if reasoningIndex == 5 then settings.reasoningMode = "high" end if
  if gui.Control.getSelectedIndex(gProfileUi.kindCombo) == 1 then
    settings.remoteEndpoint = strings.trim(gui.Control.getText(gProfileUi.endpoint))
    settings.remoteModel = strings.trim(gui.Control.getText(gProfileUi.remoteModel))
    settings.keyEnvironment = strings.trim(gui.Control.getText(gProfileUi.keyEnvironment))
    settings.remoteSampling = gui.Control.isChecked(gProfileUi.remoteSampling)
    settings.remoteUsage = gui.Control.isChecked(gProfileUi.remoteUsage)
    settings.projectorPath = ""
    if settings.remoteEndpoint == "" then return error(1784, _tr("Enter an API address.", "Bitte eine API-Adresse eingeben.")) end if
    endpoint = try(remote.endpoint(settings.remoteEndpoint))
    if typeof(endpoint) == "error" then return endpoint end if
    if settings.remoteEndpoint == gApp.settings.remoteEndpoint then settings.protectedApiKey = gApp.settings.protectedApiKey end if
    key = strings.trim(gui.Control.getText(gProfileUi.apiKey))
    if gui.Control.isChecked(gProfileUi.clearKey) then settings.protectedApiKey = ""
    else if key != "" then
      cipher = try(remote.protectKey(key))
      if typeof(cipher) == "error" then return cipher end if
      settings.protectedApiKey = cipher
    end if
  else
    execution = gui.Control.getSelectedIndex(gProfileUi.backend)
    if execution < 0 or execution >= len(gProfileUi.deviceOptions) then return error(1784, _tr("Select an execution device under Advanced.", "Wähle unter Erweitert ein Ausführungsgerät.")) end if
    selection = gProfileUi.deviceOptions[execution]
    settings.backend = selection[0]
    settings.device = selection[1]
    settings.requireGpu = false
    if settings.backend != "cpu" and settings.gpuLayers == 0 then settings.gpuLayers = -1 end if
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
  gui.Control.setEnabled(gApp.sendButton, not busy)
  gui.Control.setEnabled(gApp.stopButton, busy)
  gui.Control.setEnabled(gApp.saveButton, not busy)
  gui.Control.setEnabled(gApp.openButton, gApp.worker is void)
  gui.Control.setEnabled(gApp.imageButton, not busy)
  gui.Control.setEnabled(gApp.audioButton, not busy)
  gui.Control.setEnabled(gApp.fileButton, not busy)
  if gLayout.drawerOpen then return end if
  _syncComposer()
  if busy then gui.Control.setVisible(gApp.sendButton, false) gui.Control.setVisible(gApp.stopButton, true)
  else gui.Control.setVisible(gApp.stopButton, false) gui.Control.setVisible(gApp.sendButton, true) end if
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

function _syncComposer()
  global gApp, gLayout, gWorkspace, gOpenResult, gOutputFolder, gLiveSpeech, gReadLast, gSpeechInput
  if gLayout.drawerOpen or _handle(gOpenResult) == 0 then return end if
  generator = _selectedGenerator()
  chatVisible = true
  resultsVisible = false
  caption = ["Send  >", "Senden  >"]
  if generator is not void then
    chatVisible = false
    resultsVisible = true
    caption = ["Generate", "Erzeugen"]
    gui.Control.setEnabled(gOpenResult, gWorkspace.activeChatId != "" and not gApp.busy)
  end if
  _setCaption(gApp.sendButton, caption)
  for each control in [gApp.imageButton, gApp.audioButton, gApp.fileButton]
    gui.Control.setVisible(control, chatVisible)
  end for
  gui.Control.setVisible(gReadLast, chatVisible)
  gui.Control.setEnabled(gReadLast, not gApp.busy and gWorkspace.activeChatId != "")
  recording = gSpeechInput.recorder is not void
  _setCaption(gSpeechInput.dictate, ["Dictate", "Diktieren"])
  _setCaption(gSpeechInput.voiceChat, ["Voice chat", "Sprachchat"])
  if recording then
    if gSpeechInput.voiceTurn then _setCaption(gSpeechInput.voiceChat, ["Done", "Fertig"])
    else _setCaption(gSpeechInput.dictate, ["Done", "Fertig"]) end if
  end if
  gui.Control.setVisible(gSpeechInput.dictate, chatVisible)
  gui.Control.setVisible(gSpeechInput.voiceChat, chatVisible)
  gui.Control.setEnabled(gSpeechInput.dictate, not gApp.busy or (recording and not gSpeechInput.voiceTurn))
  gui.Control.setEnabled(gSpeechInput.voiceChat, not gApp.busy or (recording and gSpeechInput.voiceTurn))
  gui.Control.setVisible(gOpenResult, resultsVisible)
  gui.Control.setVisible(gOutputFolder, resultsVisible)
  if generator is not void and generator.key == "drama3" then
    gui.Control.setEnabled(gLiveSpeech, not gApp.busy)
    gui.Control.setVisible(gLiveSpeech, true)
  else gui.Control.setVisible(gLiveSpeech, false) end if
end function

function _generatedDirectory()
  global gWorkspace
  folder = paths.join(gWorkspace.root, "Generated")
  created = try(files.createDirectory(folder))
  if typeof(created) == "error" then return created end if
  return folder
end function

function _generatorJob(generator, text)
  global gApp, gWorkspace
  if gApp.mediaPath != "" or gApp.filePath != "" then return error(1785, _tr("Select a chat model to use attachments.", "Bitte wähle für Anhänge ein Chatmodell.")) end if
  missing = generator.missing(generation.directory())
  if missing != "" then return error(1785, _tr("Run scripts/windows/setup-generators.ps1 -Model " + generator.key + " to install " + missing + ".", "Zum Einrichten scripts/windows/setup-generators.ps1 -Model " + generator.key + " starten. Es fehlt " + missing)) end if
  folder = try(_generatedDirectory())
  if typeof(folder) == "error" then return folder end if
  name = generator.key + "-" + uuid.v4() + generator.extension
  job = generation.Request.create(generator.key, text, paths.join(folder, name))
  if generator.key == "drama3" then job.voice = gWorkspace.speechVoice end if
  if gApp.smokeMode == "--smoke-generate" then
    job.seed = 23
    if generator.extension == ".png" then
      job.width = 512
      job.height = 512
      job.steps = 8
    end if
  end if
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
    if typeof(history) == "error" or len(history.messages) == 0 then _status(["No output yet.", "Noch keine Ausgabe vorhanden."]) return end if
    last = history.messages[len(history.messages) - 1]
    if last.role != "assistant" or len(last.filePaths) != 1 then _status(["No output file found.", "Keine Ausgabedatei gefunden."]) return end if
    target = last.filePaths[0]
    prefix = paths.join(folder, generator.key + "-")
    if not strings.startsWith(target, prefix) or len(target) != len(prefix) + 36 + len(generator.extension) or not strings.endsWith(target, generator.extension) or not uuid.isValid(strings.substr(target, len(prefix), 36)) or not fs.isFile(target) then
      _error(["The file is missing from the output folder.", "Die Datei fehlt im Ausgabeordner."])
      return
    end if
  end if
  if not winui.openDocument(gApp.hwnd, target) then _error(_tr("Could not open: ", "Öffnen fehlgeschlagen: ") + target) end if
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
    if history.profile != "generation" or history.modelPath != modelId then return error(1785, _tr("The chat history uses a different generator.", "Unpassender Generator im Verlauf.")) end if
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

function _loadModel()
  global gApp, gLayout, gHub, gWorkspace, gPrompt, gInference, gApi
  if gApp.worker is not void or gApi.busy then return end if
  if gHub.downloading then _error(["Wait for the download to finish.", "Bitte Download abwarten."]) return end if
  savedPrevious = try(_autosaveChat())
  if typeof(savedPrevious) == "error" then _error(savedPrevious.message) return end if
  valid = try(_settingsFromControls())
  if typeof(valid) == "error" then _error(valid.message) return end if
  gApp.settings = valid
  if gApp.settings.remoteEndpoint == "" and not fs.exists(gApp.settings.modelPath) then _error(["GGUF file not found.", "GGUF-Datei nicht gefunden."]) return end if
  _status(["Loading model …", "Modell wird geladen ..."])
  winui.refresh(gApp.hwnd)
  _closeQwenSpeechModel()
  gInference.images.close()
  if gApp.conversation is not void then gApp.conversation.close() end if
  gApp.conversation = void
  gApp.agent = void
  opened = try(chat.Chat.open(gApp.settings))
  if typeof(opened) == "error" then _error(opened.message) return end if
  gApp.conversation = opened
  gInference.boundChatId = ""
  gInference.modelKey = _runtimeKey(gApp.settings)
  _showHistory()
  _status(_tr("Loaded: ", "Geladen: ") + _effectiveExecution(opened) + " / " + opened.profile)
  saved = try(_persistAppSettings())
  if gLayout.drawerOpen then _toggleDrawer() end if
  gui.Control.focus(gApp.inputEdit)
end function

function _attachMedia(kind, path)
  global gApp
  settings = try(_activeModelSettings())
  if typeof(settings) == "error" then return settings end if
  if settings.projectorPath == "" then return error(1785, _tr("This local model profile needs a compatible projector for images and audio.", "Für Bild und Audio braucht das lokale Modellprofil einen passenden Projektor.")) end if
  if path != "" then
    if not fs.exists(path) then return error(1785, _tr("Attachment not found: ", "Anhang nicht gefunden: ") + path) end if
    gApp.mediaPath = path
    gApp.filePath = ""
    _updatePendingLabel()
    _status(_tr("Attachment: ", "Anhang: ") + path)
  end if
  return true
end function

function _attachFile(path)
  global gApp
  if not fs.isFile(path) then return error(1785, _tr("File not found: ", "Datei nicht gefunden: ") + path) end if
  if _isImageFile(path) then return _attachMedia("image", path) end if
  gApp.filePath = path
  gApp.mediaPath = ""
  _updatePendingLabel()
  _status(_tr("File attached: ", "Datei angehängt: ") + path)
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
  return json.stringify(json.array([json.string(settings.modelPath), json.string(settings.projectorPath), json.string(settings.backend), json.string(settings.device), json.number(settings.gpuLayers), json.bool(settings.requireGpu), json.number(settings.contextTokens), json.number(settings.batchTokens), json.number(settings.threads), json.string(settings.chatProfile), json.string(settings.reasoningMode)]))
end function

function _effectiveExecution(conversation)
  if conversation is void then return "" end if
  if conversation.profile == "remote" then return "Remote" end if
  active = conversation.model.execution()
  if active.fallbackReason != "" then return _tr("CPU fallback", "CPU-Rückfall") + " · " + active.fallbackReason end if
  return active.deviceName + " · " + conversation.session.executionBackend()
end function

function _prepareRuntime(settings)
  global gApp, gInference
  _closeQwenSpeechModel()
  key = _runtimeKey(settings)
  if gApp.conversation is void or gInference.modelKey != key then
    _closeChatRuntime()
    opened = try(chat.Chat.open(settings))
    if typeof(opened) == "error" then return opened end if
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

function _prepareTurn(turn)
  global gApp, gInference, gWorkspace
  settings = turn.settings
  conversation = try(_prepareRuntime(settings))
  if typeof(conversation) == "error" then return conversation end if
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

function _apiAsk(state, request)
  if not state[0].Send(request) then return error(503, "Desktop server is stopping") end if
  while not threadStopRequested()
    reply = state[1].ReceiveFor(100)
    if reply.received then return reply.value end if
  end while
  return error(503, "Desktop server is stopping")
end function

function _apiCatalog(state)
  return _apiAsk(state, ["models"])
end function

function _apiComplete(client, model, body, id, state)
  global gInference
  settings = try(_apiAsk(state, ["chat", model]))
  if typeof(settings) == "error" then return server.sendError(client, 503, settings.message, "server_unavailable") end if
  if settings is void then return server.sendError(client, 404, "Unknown model ID", "model_not_found") end if
  gInference.images.close()
  conversation = try(_prepareRuntime(settings))
  result = void
  if typeof(conversation) == "error" then
    result = try(server.sendError(client, 503, "Desktop could not load the model profile", "model_unavailable"))
  else if conversation.profile == "qwen3asr" then
    result = try(server.sendError(client, 400, "The model profile requires audio input", "unsupported_model"))
  else result = try(server.complete(client, body, id, conversation, settings)) end if
  state[0].Send(["done"])
  return result
end function

function _apiWorker(startup)
  return server.serve(startup[0], startup[1], _apiCatalog, _apiComplete, startup[2], true)
end function

function _toggleApiServer()
  global gApi
  if gApi.worker is not void then
    gApi.stopping = true
    gApi.worker.Stop()
    gui.Control.setEnabled(gApi.button, false)
    _setCaption(gApi.status, ["Stopping server …", "Server wird beendet …"])
    return
  end if
  port = toNumber(gui.Control.getText(gApi.port))
  key = try(server.apiKey())
  if typeof(key) == "error" then _setCaption(gApi.status, key.message) return end if
  listener = try(server.listen("127.0.0.1", port, key))
  if typeof(listener) == "error" then _setCaption(gApi.status, listener.message) return end if
  requests = try(channels.Channel.new(2))
  replies = try(channels.Channel.new(1))
  worker = Thread(_apiWorker, "MiniLLMGui-server")
  if typeof(requests) == "error" or typeof(replies) == "error" or not worker.Start([listener, key, [requests, replies]]) then
    worker.Close()
    listener.close()
    if typeof(requests) != "error" then requests.Dispose() end if
    if typeof(replies) != "error" then replies.Dispose() end if
    _setCaption(gApi.status, ["Could not start the server.", "Server konnte nicht starten."])
    return
  end if
  gApi.requests = requests
  gApi.replies = replies
  gApi.listener = listener
  gApi.worker = worker
  _setDrawerEditEnabled(gApi.port, false)
  _setCaption(gApi.button, ["Stop server", "Server stoppen"])
  gui.Control.setText(gApi.address, "http://127.0.0.1:" + str(port) + "/v1")
  _setCaption(gApi.status, ["Server running · Local text model profiles", "Server läuft · Lokale Textmodellprofile"])
end function

function _apiModels()
  global gProfiles
  result = []
  for each profile in gProfiles.entries
    settings = profile.settings
    if settings.remoteEndpoint == "" and settings.chatProfile != "qwen3asr" and fs.isFile(settings.modelPath) then
      result = result + [server.ModelConfig(profile.id, settings, profile.name)]
    end if
  end for
  return result
end function

function _pollApi()
  global gApi, gApp, gHub
  if gApi.worker is void then return end if
  if not gApi.worker.IsAlive() then
    gApi.worker.Join()
    result = try(gApi.worker.Result())
    gApi.worker.Close()
    gApi.listener.close()
    gApi.requests.Dispose()
    gApi.replies.Dispose()
    gApi.listener = void
    gApi.worker = void
    gApi.pending = void
    gApi.busy = false
    gApi.stopping = false
    _setDrawerEditEnabled(gApi.port, true)
    gui.Control.setEnabled(gApi.button, true)
    _setCaption(gApi.button, ["Start server", "Server starten"])
    gui.Control.setText(gApi.address, "")
    if typeof(result) == "error" then _setCaption(gApi.status, result.message)
    else _setCaption(gApi.status, ["Server off · Local text model profiles", "Server aus · Lokale Textmodellprofile"]) end if
    if gApp.closing and gApp.worker is void and not _speechActive() and not gHub.downloading then _closeWindow()
    else _startNextTurn() end if
    return
  end if
  if gApi.stopping then return end if
  if gApi.pending is void then
    received = gApi.requests.TryReceive()
    if not received.received then return end if
    gApi.pending = received.value
  end if
  request = gApi.pending
  if request[0] == "chat" and (gApp.worker is not void or _speechActive()) then return end if
  gApi.pending = void
  if request[0] == "done" then
    gApi.busy = false
    _startNextTurn()
    return
  end if
  models = _apiModels()
  if request[0] == "models" then gApi.replies.Send(models) return end if
  for each model in models
    if model.id == request[1] then
      // The API worker can use the desktop session until it reports completion.
      gApi.busy = true
      gApi.replies.Send(model.settings)
      return
    end if
  end for
  gApi.replies.Send(void)
end function

// Keep WinMM and the queued sample buffers on the inference thread.
struct SpeechOutput
  player
  events

  function push(block)
    first = this.player.queued == 0
    this.player.push(block)
    if first and this.player.queued > 0 then
      this.events.Send(chat.AgentEvent("speech-started", ["Live playback · Generating speech …", "Live-Wiedergabe · Sprache wird erzeugt …"], void, void, this.player.first))
    end if
  end function
end struct

// Queue narration only after the completed answer has been saved. Reading
// does not add a user message, replace the draft or create an audio file.
function _queueReading(id, text, voice, questionEndedAt = -1)
  global gInference
  parts = narration.passages(text)
  if len(parts) == 0 then return error(1785, _tr("No reply can be read aloud.", "Keine vorlesbare Antwort gefunden.")) end if
  missing = generation.find("drama3").missing(generation.directory())
  if missing != "" then return error(1785, _tr("Set up Fish Audio Drama 3 to read replies aloud.", "Zum Vorlesen bitte Fish Audio Drama 3 einrichten.")) end if
  turn = QueuedTurn(id, void, "", "", "", "", "", void, list.List.new(), void, false, void, true, ["Preparing to read aloud …", "Vorlesen wird vorbereitet …"], void, voice, parts, false, -1, -1, questionEndedAt)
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
  return error(1785, _tr("No reply to read aloud.", "Keine Antwort zum Vorlesen vorhanden."))
end function

function _readWorker(turn, events)
  global gInference
  audio = SpeechOutput(playback.Player.create(), events)
  audio.player.required = true
  result = try(narration.speak(gInference.images, turn.readParts, turn.readVoice, audio, turn.stopSignal))
  audio.player.close(typeof(result) == "error", turn.stopSignal)
  status = ["Reply read aloud", "Antwort vorgelesen"]
  if turn.stopSignal.tryWait() then status = ["Reading stopped", "Vorlesen gestoppt"]
  else if typeof(result) == "error" then status = ["Could not read aloud · " + result.message, "Vorlesen fehlgeschlagen · " + result.message]
  else if audio.player.failure != "" then status = ["Playback unavailable · " + audio.player.failure, "Wiedergabe nicht verfügbar · " + audio.player.failure] end if
  events.Send(chat.AgentEvent("spoken", status, void, void, void))
  return true
end function

function _worker(request)
  global gApp, gInference
  turn = request[0]
  events = request[1]
  if turn.generator is not void or turn.readParts is not void then
    // Chat turns are already saved by _poll. Free their GPU allocations first.
    _closeChatRuntime()
    _closeQwenSpeechModel()
    if turn.readParts is not void then return _readWorker(turn, events) end if
    audio = void
    if turn.playSpeech then audio = SpeechOutput(playback.Player.create(), events) end if
    result = try(turn.generator.runWithOutput(gInference.images, audio, turn.stopSignal))
    finishedAt = clock.ticks()
    warning = ["", ""]
    if audio is not void then
      if typeof(result) != "error" and audio.player.failure == "" then
        events.Send(chat.AgentEvent("playback", ["WAV saved · Playing …", "WAV gespeichert · Wiedergabe läuft …"], void, void, finishedAt))
      end if
      audio.player.close(typeof(result) == "error", turn.stopSignal)
      if audio.player.failure != "" then warning = [" · Playback unavailable (" + audio.player.failure + ")", " · Wiedergabe nicht verfügbar (" + audio.player.failure + ")"] end if
    end if
    if typeof(result) != "error" then events.Send(chat.AgentEvent("generated", result, void, warning, finishedAt))
    else if turn.stopSignal.tryWait() then events.Send(chat.AgentEvent("cancelled", "", void, void, void))
    else events.Send(chat.AgentEvent("error", result.message, void, void, void)) end if
    return true
  end if
  // A warm speaker can stay resident for another turn of the same model.
  if not turn.readDuring or gInference.images.reservedBytes < 0 or gInference.modelKey != _runtimeKey(turn.settings) then gInference.images.close() end if
  agent = try(_prepareTurn(turn))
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
  if ok and not turn.stopSignal.tryWait() then events.Send(chat.AgentEvent("playback", ["Reply ready · Reading aloud …", "Antwort fertig · Vorlesen …"], void, void, void)) end if
  spoken = try(reader.finish(ok))
  if ok then
    status = ["Reply read aloud", "Antwort vorgelesen"]
    action = "ok"
    if turn.stopSignal.tryWait() then status = ["Reading stopped", "Vorlesen gestoppt"]
    else if typeof(spoken) == "error" then
      status = ["Could not read aloud · " + spoken.message, "Vorlesen fehlgeschlagen · " + spoken.message]
      // Only retry after unloading the LLM if no samples have been played.
      if audio.player.queued == 0 and audio.player.failure == "" then action = "retry" end if
    else if audio.player.queued == 0 then status = ["This reply has no text to read aloud.", "Kein vorlesbarer Text in dieser Antwort."] end if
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
  global gApp, gWorkspace, gInference, gInstalledModules, gLiveSpeech
  if gApp.busy or gApp.closing then return end if
  text = strings.trim(gui.Control.getText(gApp.inputEdit))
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
  if gApp.mediaPath != "" and not fs.exists(gApp.mediaPath) then _error(_tr("Attachment not found: ", "Anhang nicht gefunden: ") + gApp.mediaPath) return end if
  if gApp.filePath != "" and not fs.isFile(gApp.filePath) then _error(_tr("File not found: ", "Datei nicht gefunden: ") + gApp.filePath) return end if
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
  if not chat._safeContent(modelText) then _error(_tr("The message or file contains reserved model control characters.", "Die Nachricht oder Datei enthält reservierte Modell-Steuerzeichen.")) return end if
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
  play = generator is not void and generator.key == "drama3" and gui.Control.isChecked(gLiveSpeech)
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
  if model == "" then
    installed = try(hub.modelPath(preset.repo, preset.filename))
    if typeof(installed) == "string" and fs.isFile(installed) then model = installed end if
  end if
  if projector == "" then
    installed = try(hub.modelPath(preset.repo, preset.projector))
    if typeof(installed) == "string" and fs.isFile(installed) then projector = installed end if
  end if
  return [model, projector]
end function

function _syncSpeechInputSettings()
  global gSpeechInput, gWorkspace
  selection = 0
  if gWorkspace.asrEngine == "nemotron" then selection = 1 end if
  gui.Control.setSelectedIndex(gSpeechInput.engine, selection)
  status = ["Set up Nemotron with\nscripts/windows/install-nemotron.ps1", "Nemotron einrichten mit\nscripts/windows/install-nemotron.ps1"]
  if nemotron.installed(nemotron.directory(gWorkspace.root)) then status = ["Ready · Local live transcription", "Bereit · Lokale Live-Transkription"] end if
  _setCaption(gSpeechInput.nemotronStatus, status)
  modelPaths = _speechPaths()
  model = ["Select ASR model …", "ASR-Modell auswählen …"]
  projector = ["Select audio projector …", "Audioprojektor auswählen …"]
  if modelPaths[0] != "" then model = paths.fileName(modelPaths[0]) end if
  if modelPaths[1] != "" then projector = paths.fileName(modelPaths[1]) end if
  _setCaption(gSpeechInput.model, model)
  _setCaption(gSpeechInput.projector, projector)
  winui.invalidate(gSpeechInput.model.handle, true)
  winui.invalidate(gSpeechInput.projector.handle, true)
end function

function _chooseSpeechEngine()
  global gSpeechInput, gWorkspace
  engine = "qwen3asr"
  if gui.Control.getSelectedIndex(gSpeechInput.engine) == 1 then engine = "nemotron" end if
  previous = gWorkspace.asrEngine
  if engine == previous then return true end if
  gWorkspace.asrEngine = engine
  saved = try(gWorkspace.save())
  if typeof(saved) == "error" then gWorkspace.asrEngine = previous end if
  _syncSpeechInputSettings()
  _showDrawerItems()
  if typeof(saved) == "error" then return saved end if
  _closeSpeechModel()
  _settingsStatus(["Speech input settings saved.", "Spracheingabe gespeichert."])
  return true
end function

function _chooseSpeechInput(id)
  global gWorkspace
  title = _tr("Select Qwen3 ASR model", "Qwen3-ASR-Modell auswählen")
  if id == ID_ASR_PROJECTOR then title = _tr("Select Qwen3 ASR audio projector", "Qwen3-ASR-Audioprojektor auswählen") end if
  path = _fileDialog(false, title)
  if path == "" then return true end if
  if not strings.endsWith(strings.toLowerAscii(path), ".gguf") or not fs.isFile(path) then return error(1785, _tr("Select an existing GGUF file.", "Bitte eine vorhandene GGUF-Datei auswählen.")) end if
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
  _settingsStatus(["Speech input settings saved.", "Spracheingabe gespeichert."])
  return true
end function

function _setSpeechLock(active)
  global gApp, gNav, gLayout, gProfileUi, gWorkspace
  for each control in [gApp.inputEdit, gApp.clearButton, gNav.newProjectButton, gNav.projectList, gNav.chatList, gProfileUi.filterEdit, gLayout.drawerButton]
    gui.Control.setEnabled(control, not active)
  end for
  gui.Control.setEnabled(gNav.memoryButton, not active and gWorkspace.activeProjectId != "")
  gui.Control.setEnabled(gProfileUi.chatCombo, not active and gWorkspace.activeChatId == "")
  _setBusy(active)
  gui.Control.setEnabled(gApp.openButton, not active and gApp.worker is void)
end function

function _startSpeech(voiceTurn)
  global gApp, gLayout, gSpeechInput, gInference, gApi, gWorkspace
  if gApp.closing or gLayout.drawerOpen or _selectedGenerator() is not void then return end if
  if gApp.worker is not void or gInference.pending.len() > 0 or gApi.busy then return error(1785, _tr("Speech input is available after the current inference completes.", "Spracheingabe ist verfügbar, sobald die aktuelle Inferenz beendet ist.")) end if
  modelPaths = _speechPaths()
  live = gWorkspace.asrEngine == "nemotron"
  folder = nemotron.directory(gWorkspace.root)
  if live then
    if not nemotron.installed(folder) then return error(1785, _tr("Nemotron is missing. Run scripts/windows/install-nemotron.ps1.", "Nemotron fehlt. Führe scripts/windows/install-nemotron.ps1 aus.")) end if
  else
    if backends.availableGpu() == "" then return error(1785, _tr("Qwen3 ASR requires a compatible GPU.", "Qwen3-ASR benötigt eine kompatible GPU.")) end if
    if modelPaths[0] == "" or modelPaths[1] == "" or not fs.isFile(modelPaths[0]) or not fs.isFile(modelPaths[1]) then
      return error(1785, _tr("Select the Qwen3 ASR model and audio projector under Settings → General.", "Unter Einstellungen → Allgemein das Qwen3-ASR-Modell und den Audioprojektor auswählen."))
    end if
  end if
  draft = gui.Control.getText(gApp.inputEdit)
  if voiceTurn then
    if strings.trim(draft) != "" or gApp.mediaPath != "" or gApp.filePath != "" then
      return error(1785, _tr("Finish the current draft first. You can use dictation to add to it.", "Bitte den aktuellen Entwurf zuerst abschließen. Diktieren kann ihn ergänzen."))
    end if
    settings = _activeModelSettings()
    if settings.chatProfile == "qwen3asr" or settings.modelPath == modelPaths[0] then return error(1785, _tr("Select a text model profile for voice chat.", "Wähle für den Sprachchat ein Textmodellprofil.")) end if
    if generation.find("drama3").missing(generation.directory()) != "" then return error(1785, _tr("Set up Fish Audio Drama 3 for voice chat.", "Für den Sprachchat bitte Fish Audio Drama 3 einrichten.")) end if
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
  if live then _status(["Live transcription · Up to 30 seconds · Select Done to finish", "Live-Transkription · bis zu 30 Sekunden · mit „Fertig“ bestätigen"])
  else _status(["Microphone active · Up to 30 seconds · Select Done to finish", "Mikrofon aktiv · bis zu 30 Sekunden · mit „Fertig“ bestätigen"]) end if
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
    return error(1785, _tr("Could not start live transcription.", "Live-Transkription konnte nicht starten."))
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
  global gSpeechInput
  signal = request[2]
  if signal.tryWait() then return "" end if
  if gSpeechInput.nemotronModel is void then gSpeechInput.nemotronModel = nemotron.Recognizer.open(request[0]) end if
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
      live.failure = error(1785, _tr("Could not submit the last audio block.", "Der letzte Audioblock konnte nicht übergeben werden."))
    end if
    if not keep or live.failure is not void then gSpeechInput.stopSignal.set() end if
    live.input.close()
    _syncComposer()
    _status(["Finishing live transcription …", "Live-Transkription wird abgeschlossen …"])
    return
  end if
  if not keep or typeof(pcm) == "error" then
    _setSpeechLock(false)
    if typeof(pcm) == "error" then return pcm end if
    _status(["Recording discarded.", "Aufnahme verworfen."])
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
    return error(1785, _tr("Could not start transcription.", "Spracherkennung konnte nicht starten."))
  end if
  gSpeechInput.worker = worker
  gSpeechInput.stopSignal = signal
  _syncComposer()
  _status(["Recording finished · Transcribing …", "Aufnahme beendet · Spracherkennung läuft …"])
end function

function _cancelSpeech()
  global gSpeechInput
  if gSpeechInput.recorder is not void then return _finishSpeech(false) end if
  gSpeechInput.stopSignal.set()
  _status(["Cancelling transcription …", "Spracherkennung wird abgebrochen …"])
end function

function _showSpeechDraft(text)
  global gSpeechInput, gApp
  draft = gSpeechInput.draft
  if text != "" then
    if strings.trim(draft) != "" then draft = draft + " " + text
    else draft = text end if
  end if
  gui.Control.setText(gApp.inputEdit, draft)
  winui.selectEnd(gApp.inputEdit.handle)
end function

function _pollLiveSpeech()
  global gSpeechInput
  live = gSpeechInput.live
  if gSpeechInput.recorder is not void and gSpeechInput.worker.IsAlive() then
    pcm = try(gSpeechInput.recorder.read())
    if typeof(pcm) == "error" then live.failure = pcm
    else if len(pcm) > 0 and not live.input.trySend(pcm) then live.failure = error(1785, _tr("Could not submit the audio block.", "Audioblock konnte nicht übergeben werden.")) end if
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
  global gSpeechInput, gApp, gHub, gApi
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
    if not gHub.downloading and gApi.worker is void then _closeWindow() end if
    return
  end if
  if cancelled then _status(["Transcription cancelled.", "Spracherkennung abgebrochen."]) return end if
  if typeof(result) == "error" then _status(result.message) return end if
  if typeof(result) != "string" or result == "" then _status(["No speech detected.", "Keine Sprache erkannt."]) return end if
  _showSpeechDraft(result)
  gui.Control.focus(gApp.inputEdit)
  if gSpeechInput.voiceTurn then _send(questionEndedAt)
  else _status(["Dictation inserted.", "Diktat eingefügt."]) end if
end function

function _defaultModelId()
  global gProfiles, gProfileUi
  if _generatorById(gProfileUi.chosenId) is not void then return gProfileUi.chosenId end if
  if gProfiles.find(gProfileUi.chosenId) is not void then return gProfileUi.chosenId end if
  return gProfiles.defaultId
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
  global gProfiles, gProfileUi, gWorkspace
  if _handle(gProfileUi.chatCombo) == 0 then return end if
  record = gWorkspace.findChat(gWorkspace.activeChatId)
  selected = _chatModel(gWorkspace.activeChatId)
  index = -1
  if selected is not void and len(gProfiles.entries) > 0 then
    for i = 0 to len(gProfiles.entries) - 1
      if gProfiles.entries[i].id == selected.id then index = i break end if
    end for
  end if
  generator = _selectedGenerator()
  if generator is not void then
    index = len(gProfiles.entries)
    for each model in generation.catalog()
      if model.key == generator.key then break end if
      index += 1
    end for
  end if
  gui.Control.setSelectedIndex(gProfileUi.chatCombo, index)
  gui.Control.setEnabled(gProfileUi.chatCombo, record is void)
  _syncComposer()
end function

function _refreshProfiles()
  global gProfiles, gProfileUi
  gui.Control.clearItems(gProfileUi.listBox)
  gui.Control.clearItems(gProfileUi.chatCombo)
  selected = -1
  index = 0
  for each profile in gProfiles.entries
    suffix = _tr(" · local", " · lokal")
    if profile.settings.remoteEndpoint != "" then suffix = " · remote" end if
    label = profile.name + suffix
    if profile.id == gProfiles.defaultId then label = "★ " + label end if
    gui.Control.addItem(gProfileUi.listBox, label)
    gui.Control.addItem(gProfileUi.chatCombo, profile.name)
    if profile.id == gProfileUi.editingId then selected = index end if
    index += 1
  end for
  for each model in generation.catalog()
    if not generation.available() then break end if
    label = model.name
    if model.key == "sd35" then label = "Stable Diffusion 3.5" end if
    if model.key == "sd35-int8" then label = "SD 3.5 Medium INT8" end if
    gui.Control.addItem(gProfileUi.chatCombo, label)
  end for
  gui.Control.setSelectedIndex(gProfileUi.listBox, selected)
  _syncChatModel()
end function

function _editProfile(id)
  global gApp, gProfiles, gProfileUi
  profile = gProfiles.find(id)
  gProfileUi.editingId = id
  gProfileUi.showPaths = false
  _setCaption(gProfileUi.showPathsButton, ["Show paths", "Pfade anzeigen"])
  if profile is void then
    gApp.settings = cfg.Settings.defaults()
    gui.Control.setText(gProfileUi.nameEdit, "")
  else
    gApp.settings = cfg.Settings.fromJson(profile.settings.toJson())
    gui.Control.setText(gProfileUi.nameEdit, profile.name)
  end if
  _showSettings()
  _refreshProfiles()
  _showDrawerItems()
end function

function _selectProfile()
  global gProfiles, gProfileUi
  index = gui.Control.getSelectedIndex(gProfileUi.listBox)
  if index >= 0 and index < len(gProfiles.entries) then _editProfile(gProfiles.entries[index].id) end if
end function

function _saveProfile(makeDefault)
  global gApp, gProfiles, gProfileUi, gWorkspace
  settings = try(_settingsFromControls())
  if typeof(settings) == "error" then return settings end if
  name = strings.trim(gui.Control.getText(gProfileUi.nameEdit))
  if name == "" or len(name) > 80 then return error(1784, _tr("Enter a profile name of up to 80 characters.", "Bitte einen Profilnamen mit bis zu 80 Zeichen eingeben.")) end if
  if settings.remoteEndpoint == "" and not fs.isFile(settings.modelPath) then return error(1784, _tr("GGUF file not found.", "GGUF-Datei nicht gefunden.")) end if
  previous = gProfiles.find(gProfileUi.editingId)
  if previous is not void and previous.settings.modelPath != settings.modelPath then
    if _profileInUse(previous) then return error(1784, _tr("Existing chats use this profile. Create a new profile for a different model.", "Dieses Profil gehört zu bestehenden Chats. Lege für ein anderes Modell ein neues Profil an.")) end if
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
  if makeDefault then _settingsStatus(["Default model saved.", "Standardmodell gespeichert."]) else _settingsStatus(["Model profile saved.", "Modellprofil gespeichert."]) end if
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
  global gProfiles, gProfileUi, gApp, gGui
  profile = gProfiles.find(gProfileUi.editingId)
  if profile is void then return true end if
  if _profileInUse(profile) then return error(1784, _tr("Chats still use this profile.", "Dieses Profil wird noch von Chats verwendet.")) end if
  if not guiDialogs.confirm(gGui, _tr("Delete profile", "Profil löschen"), _tr("Delete the model profile ‘" + profile.name + "’?", "Modellprofil „" + profile.name + "“ löschen?")) then return true end if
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
  _settingsStatus(["Model profile deleted.", "Modellprofil gelöscht."])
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
  if profile is void then return error(1784, _tr("This chat needs a matching model profile. Create one in Settings.", "Für diesen Chat fehlt ein passendes Modellprofil. Lege es in den Einstellungen an.")) end if
  return cfg.Settings.fromJson(profile.settings.toJson())
end function

function _paintTurn(turn)
  global gApp
  if turn.readParts is not void then return end if
  _append(_tr("YOU\r\n", "DU\r\n") + turn.displayText + "\r\n")
  if turn.mediaPath != "" then
    kind = "audio"
    if _isImageFile(turn.mediaPath) then kind = "image" end if
    _appendAttachment(turn.mediaPath, kind)
  end if
  if turn.filePath != "" then _appendAttachment(turn.filePath, "file") end if
  _append("\r\nMINILLM")
  if turn.generationMs < 0 then
    hwnd = gApp.transcriptEdit.handle
    gApp.spinnerOffset = winui.textEnd(hwnd) + 1
    gApp.spinnerFrame = -1
    winui.appendText(hwnd, "  ")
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
    else _status(["Generating …", "Generierung läuft ..."]) end if
    return
  end if
  index = 0
  for each turn in gInference.pending.toArray()
    index += 1
    if turn.chatId == id then _status(_tr("In queue · Position ", "In Warteschlange · Position ") + str(index)) return end if
  end for
  last = gInference.outcomes.get(id)
  if last is void then _status(["Chat ready", "Chat bereit"]) else _status(last) end if
end function

function _startNextTurn()
  global gApp, gInference, gWorkspace, gApi
  if gApp.worker is not void or gApp.closing or gApi.busy or _speechActive() then return end if
  while gInference.pending.len() > 0
    turn = gInference.pending.removeAt(0)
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
      if worker.Start([turn, events]) then
        gApp.events = events
        gApp.worker = worker
        _refreshSidebar()
        _showTurnStatus(gWorkspace.activeChatId)
        return
      end if
      events.Dispose()
      gInference.running = void
    end if
    if turn.stopSignal is not void then turn.stopSignal.close() end if
    _restoreTurnDraft(turn)
    gInference.outcomes.set(turn.chatId, ["Could not start the inference worker.", "Inferenz-Thread konnte nicht starten."])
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
    _status(["Cancellation requested …", "Abbruch angefordert ..."])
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
      _status(["Removed from queue.", "Aus Warteschlange entfernt."])
      return
    end if
  end for
end function

function _receiveTurnEvent(turn, event)
  global gWorkspace, gInference, gLayout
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
  else if event.kind == "generated" then gInference.outcomes.set(turn.chatId, ["Saved · " + turn.generator.model.name + event.result[0], "Gespeichert · " + turn.generator.model.name + event.result[1]])
  else if event.kind == "error" then gInference.outcomes.set(turn.chatId, event.text)
  else if event.kind == "cancelled" then gInference.outcomes.set(turn.chatId, ["Generation cancelled", "Generierung abgebrochen"])
  end if
  if gWorkspace.activeChatId == turn.chatId and not gLayout.drawerOpen then
    if turn.streamResponses then _handleEvent(event)
    else _paintCompleteTurn(turn) end if
    if terminal then _updateGenerationUi(clock.ticks()) end if
  end if
end function

function _poll()
  global gApp, gHub, gInference, gWorkspace, gApi, gSpeechInput, gSpeedLabel
  if gApp.worker is void then
    if not gApi.busy and not _speechActive() then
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
  if workerStatus == "Stopped" and gApp.agent is not void then gApp.agent.cancelStream() end if
  if gInference.outcomes.get(turn.chatId) is void then
    if workerStatus == "Stopped" then _receiveTurnEvent(turn, chat.AgentEvent("cancelled", "", void, void, void))
    else _receiveTurnEvent(turn, chat.AgentEvent("error", ["Inference ended without a reply.", "Inferenz ohne Antwort beendet."], void, void, void)) end if
  end if
  retryable = turn.readParts is void and gInference.boundChatId != turn.chatId
  tail = turn.journal.get(turn.journal.len() - 1)
  if tail is not void and tail.kind == "error" then retryable = true end if
  if tail is not void and tail.kind == "generated" then
    retryable = false
    persisted = try(_saveGenerated(turn))
    if typeof(persisted) == "error" then gInference.outcomes.set(turn.chatId, ["File created, but the history could not be saved: " + persisted.message, "Datei erzeugt, Verlauf nicht gespeichert: " + persisted.message]) end if
  end if
  if retryable then _restoreTurnDraft(turn) end if
  if gInference.boundChatId == turn.chatId then
    persisted = try(gApp.conversation.save(gWorkspace.chatPath(turn.chatId)))
    if typeof(persisted) == "error" then gInference.outcomes.set(turn.chatId, ["Could not save chat: " + persisted.message, "Chat konnte nicht gespeichert werden: " + persisted.message])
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
    if not gHub.downloading and gApi.worker is void then _closeWindow() end if
    return
  end if
  if gApp.smokeMode == "--smoke-live-read" then
    status = _localized(gInference.outcomes.get(turn.chatId))
    history = try(chat.readHistory(gWorkspace.chatPath(turn.chatId)))
    record = gWorkspace.findChat(turn.chatId)
    measured = record is not void and record.lastVoiceReplyMs >= 150
    if measured then measured = strings.endsWith(gSpeedLabel.text, _tr("Time to speech ", "Bis Sprachausgabe ") + _durationLabel(record.lastVoiceReplyMs)) end if
    if not measured then fs.writeAllText(gApp.smokeOutput, "voice reply timing missing")
    else if turn.readDuring and status == _tr("Reply read aloud", "Antwort vorgelesen") and turn.readVoice == "2" and gInference.pending.len() == 0 and typeof(history) != "error" and len(history.messages) == 2 and history.messages[1].role == "assistant" then
      fs.writeAllText(gApp.smokeOutput, "live read ok")
    else fs.writeAllText(gApp.smokeOutput, "live read failed · " + str(status)) end if
    _closeWindow()
    return
  end if
  if gApp.smokeMode == "--smoke-read" and gInference.pending.len() > 0 then
    _startNextTurn()
    return
  end if
  if gApp.smokeMode == "--smoke-read" or gApp.smokeMode == "--smoke-replay" then
    status = _localized(gInference.outcomes.get(turn.chatId))
    if turn.readVoice == "2" and _localized(turn.audioStatus) != _tr("Preparing to read aloud …", "Vorlesen wird vorbereitet …") and status == _tr("Reply read aloud", "Antwort vorgelesen") then
      if gApp.smokeMode == "--smoke-read" then
        gApp.smokeMode = "--smoke-replay"
        gui.Control.setText(gApp.inputEdit, "Ungesendeter Entwurf")
        _command(ID_READ_LAST)
        if gApp.worker is not void then return end if
      else if gui.Control.getText(gApp.inputEdit) == "Ungesendeter Entwurf" then
        history = try(chat.readHistory(gWorkspace.chatPath(turn.chatId)))
        if typeof(history) != "error" and len(history.messages) == 2 and history.messages[1].role == "assistant" then
          fs.writeAllText(gApp.smokeOutput, "read aloud ok")
          _closeWindow()
          return
        end if
      end if
    end if
    fs.writeAllText(gApp.smokeOutput, "Read aloud failed · " + str(status))
    _closeWindow()
    return
  end if
  if gApp.smokeMode == "--smoke-queue" then
    if gInference.pending.len() > 0 then _startNextTurn() return end if
    result = try(_checkQueueSmoke())
    if typeof(result) == "error" then result = result.message end if
    fs.writeAllText(gApp.smokeOutput, result)
    _closeWindow()
    return
  end if
  if gApp.smokeOutput != "" then
    if gApp.smokeMode == "--smoke-generate" and tail is not void and tail.kind == "generated" then
      _showHistory()
      if not strings.contains(gApp.transcript, tail.text) then gApp.transcript = "Generator history failed" end if
      if turn.playSpeech and (turn.audioStatus == "" or _localized(tail.result) != "") then gApp.transcript = "Playback failed" + _localized(tail.result) end if
    end if
    if gApp.smokeMode == "--smoke-cancel" then
      gApp.smokeMode = "--smoke"
      gui.Control.setText(gApp.inputEdit, "Say only the word sunrise.")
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
    if gApp.smokeMode == "--smoke" then output = gui.Control.getText(gApp.transcriptEdit) end if
    fs.writeAllText(gApp.smokeOutput, output)
    _closeWindow()
    return
  end if
  _startNextTurn()
end function

function _setupRemoteSmoke(settings)
  global gProfiles, gProfileUi, gWorkspace, gApp
  _toggleDrawer()
  _selectDrawerPage(1)
  _editProfile("")
  gui.Control.setText(gProfileUi.nameEdit, "Remote test")
  gui.Control.setSelectedIndex(gProfileUi.kindCombo, 1)
  _showDrawerItems()
  if not _visible(gProfileUi.endpoint) or _visible(gApp.modelEdit) then return error(1785, "wrong remote controls") end if
  gui.Control.setText(gProfileUi.endpoint, settings.remoteEndpoint)
  gui.Control.setText(gProfileUi.remoteModel, settings.remoteModel)
  gui.Control.setText(gProfileUi.apiKey, "minillm-smoke-key")
  if settings.maxTokens > 0 then gui.Control.setText(gApp.maxEdit, str(settings.maxTokens)) end if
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
  gui.Control.setText(gApp.inputEdit, "Say only the word sunrise.")
  _send()
  first = gWorkspace.activeChatId
  if gApp.worker is void or first == "" then return error(1785, "first turn failed to start") end if
  started = gInference.running.startedAt
  _updateGenerationUi(started + 110)
  spinning = gui.Control.getText(gApp.transcriptEdit)
  _updateGenerationUi(started + 220)
  if gApp.spinnerFrame < 0 or not strings.contains(spinning, "MINILLM ") or spinning == gui.Control.getText(gApp.transcriptEdit) then return error(1785, "spinner did not animate beside the assistant heading") end if
  if not strings.endsWith(gui.Control.getText(gSpeedLabel), "220 ms") then return error(1785, "generation timer did not advance") end if
  _newChat()
  gui.Control.setText(gApp.inputEdit, "Say only the word moonlight.")
  _send()
  second = gWorkspace.activeChatId
  if second == "" or second == first or gInference.pending.len() != 1 then return error(1785, "second turn did not queue") end if
  _newChat()
  gui.Control.setText(gApp.inputEdit, "Cancel this queued prompt.")
  _send()
  if gInference.pending.len() != 2 then return error(1785, "third turn did not queue") end if
  _stopSelectedTurn()
  if gInference.pending.len() != 1 or gui.Control.getText(gApp.inputEdit) != "Cancel this queued prompt." then return error(1785, "queued cancellation lost its draft") end if
  _selectChatById(first)
  if not strings.contains(gui.Control.getText(gApp.transcriptEdit), "sunrise") or not gApp.busy then return error(1785, "first active chat did not repaint") end if
  _selectChatById(second)
  if not strings.contains(gui.Control.getText(gApp.transcriptEdit), "moonlight") or not gApp.busy then return error(1785, "queued chat did not repaint") end if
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
  response = gui.Control.getText(gApp.transcriptEdit)
  if not strings.contains(response, "moonlight") or strings.contains(response, "sunrise") then return "visible transcript switched incorrectly" end if
  if gApp.spinnerFrame >= 0 or not strings.endsWith(gui.Control.getText(gSpeedLabel), _durationLabel(gWorkspace.chats[1].lastGenerationMs)) then return "generation indicators did not settle" end if
  return "queue ok"
end function

function _doneStatus(stats)
  global gApp
  reason = [stats.finishReason, stats.finishReason]
  if stats.finishReason == "repetition" then reason = ["Repetition stopped", "Wiederholung gestoppt"] end if
  if stats.finishReason == "context_limit" then reason = ["Context window full", "Kontextfenster voll"] end if
  if stats.finishReason == "max_tokens" then reason = ["Output limit reached", "Ausgabelimit erreicht"] end if
  if stats.finishReason == "length" then reason = ["Provider limit reached", "Anbieterlimit erreicht"] end if
  elapsed = str(stats.elapsedMs) + " ms"
  execution = _effectiveExecution(gApp.conversation)
  if execution != "" then
    reason = [reason[0] + " · " + execution, reason[1] + " · " + execution]
  end if
  if stats.outputTokens <= 0 then return ["Done · " + elapsed + " · " + reason[0], "Fertig · " + elapsed + " · " + reason[1]] end if
  count = str(stats.outputTokens)
  tail = ", " + chat.formatTokenRate(chat.tokensPerSecond(stats)) + " Tok/s, " + elapsed + ", "
  return ["Done: " + count + " tokens" + tail + reason[0], "Fertig: " + count + " Tokens" + tail + reason[1]]
end function

function _handleEvent(event)
  global gApp, gWorkspace
  if event.kind == "text" then _appendMarkdown(event.text) return end if
  _finishMarkdown()
  if event.kind == "generated" then _appendGenerated(event.text) return end if
  if event.kind == "tool_call" then _append("\r\n[Tool: " + event.call.name + "]\r\n") return end if
  if event.kind == "tool_result" then _append(_tr("[Result: ", "[Ergebnis: ") + event.result + "]\r\n") return end if
  if event.kind == "error" then _append(_tr("\r\nError: ", "\r\nFehler: ") + _localized(event.text) + "\r\n") _status(event.text) return end if
  if event.kind == "cancelled" then _append(_tr("\r\n[Cancelled]\r\n", "\r\n[Abgebrochen]\r\n")) _status(["Generation cancelled", "Generierung abgebrochen"]) return end if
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
  gui.Control.setText(gApp.transcriptEdit, "")
  gui.Control.setVisible(gApp.transcriptEdit, false)
  winui.invalidate(gApp.hwnd, false)
  if gLayout.drawerOpen then return end if
  id = gWorkspace.activeChatId
  if id == "" then return end if
  location = try(gWorkspace.chatPath(id))
  if typeof(location) == "string" and fs.isFile(location) then
    history = try(chat.readHistory(location))
    if typeof(history) == "error" then _append(_tr("Could not load chat history: ", "Verlauf konnte nicht geladen werden: ") + history.message) return end if
    for each message in history.messages
      content = message.displayContent
      if message.role == "assistant" then content = chat._visible(message.content, history.profile, "auto") end if
      if message.role == "user" then
        _append(_tr("YOU\r\n", "DU\r\n") + content + "\r\n")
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
      if message.role == "tool" then _append(_tr("[Tool result: ", "[Tool-Ergebnis: ") + content + "]\r\n") end if
    end for
  end if
  turn = _chatTurn(id)
  if turn is not void then _paintTurn(turn) end if
  if view is void then _scrollTranscript()
  else winui.restoreRichTextView(gApp.transcriptEdit.handle, view) end if
end function

function _saveChat(path)
  global gWorkspace
  if gWorkspace.activeChatId == "" then return error(1785, _tr("No chat selected.", "Kein Chat ausgewählt.")) end if
  return _exportSidebarChat(gWorkspace.activeChatId, path)
end function

function _openChat(path)
  global gApp, gWorkspace, gProfiles, gInference
  if not fs.isFile(path) then return error(1785, _tr("Chat file not found.", "Chat-Datei nicht gefunden.")) end if
  history = try(chat.readHistory(path))
  if typeof(history) == "error" then return history end if
  profileId = ""
  for each profile in gProfiles.entries
    if profile.settings.modelPath == history.modelPath then profileId = profile.id break end if
  end for
  if history.profile == "generation" then
    if _generatorById(history.modelPath) is void then return error(1785, _tr("Unknown generator.", "Unbekannter Generator.")) end if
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
  _status(_tr("Chat loaded: ", "Chat geladen: ") + path)
  return true
end function

function _syncSpeechSettings()
  global gWorkspace, gVoice, gReadReplies, gReadDuring
  index = 3
  if gWorkspace.speechVoice != "random" then index = toNumber(gWorkspace.speechVoice) - 1 end if
  gui.Control.setSelectedIndex(gVoice, index)
  checked = 0
  if gWorkspace.readReplies then checked = 1 end if
  gui.Control.setChecked(gReadReplies, checked == 1)
  checked = 0
  if gWorkspace.readDuringReply then checked = 1 end if
  gui.Control.setChecked(gReadDuring, checked == 1)
  gui.Control.setEnabled(gReadDuring, gWorkspace.readReplies)
end function

function _saveSpeechSettings()
  global gWorkspace, gVoice, gReadReplies, gReadDuring
  index = gui.Control.getSelectedIndex(gVoice)
  if index < 0 or index > 3 then return end if
  previous = gWorkspace.speechVoice
  enabled = gWorkspace.readReplies
  during = gWorkspace.readDuringReply
  gWorkspace.speechVoice = str(index + 1)
  if index == 3 then gWorkspace.speechVoice = "random" end if
  gWorkspace.readReplies = gui.Control.isChecked(gReadReplies)
  gWorkspace.readDuringReply = gui.Control.isChecked(gReadDuring)
  gui.Control.setEnabled(gReadDuring, gWorkspace.readReplies)
  saved = try(gWorkspace.save())
  if typeof(saved) == "error" then
    gWorkspace.speechVoice = previous
    gWorkspace.readReplies = enabled
    gWorkspace.readDuringReply = during
    _syncSpeechSettings()
    _error(saved.message)
  else _settingsStatus(["Speech output settings saved. Applies to the next request.", "Sprachausgabe gespeichert. Gilt ab der nächsten Anfrage."]) end if
end function

function _command(id)
  global gApp, gHub, gNav, gWorkspace, gLayout, gAccess, gInstalledModules, gProfiles, gProfileUi
  global gSpeechInput, gGui
  if id == 0 then return end if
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
  if id == ID_API_SERVER then _toggleApiServer() return end if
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
    _status(["Project created: " + added.name, "Projekt angelegt: " + added.name])
    winui.invalidate(gApp.hwnd, false)
    return
  end if
  if id == ID_PROJECT_MEMORY then
    if gWorkspace.activeProjectId == "" then _error(["Select a project first.", "Bitte ein Projekt auswählen."]) return end if
    if not gLayout.drawerOpen then _toggleDrawer() end if
    _selectDrawerPage(4)
    return
  end if
  if id == ID_SAVE_MEMORY then
    written = try(gWorkspace.writeMemory(gWorkspace.activeProjectId, gui.Control.getText(gNav.memoryEdit)))
    if typeof(written) == "error" then _error(written.message) else _settingsStatus(["Project memory saved.", "Projektgedächtnis gespeichert."]) end if
    return
  end if
  if id == ID_THEME then
    theme = "light"
    if gWorkspace.theme == "light" then theme = "dark" end if
    _setTheme(theme)
    _setCaption(gNav.themeButton, _themeLabel())
    _settingsStatus(["Appearance saved.", "Design gespeichert."])
    return
  end if
  if id == ID_GUI_LANGUAGE then _changeLanguage() return end if
  if id == ID_RESPONSE_DISPLAY then
    selection = gui.Control.getSelectedIndex(gLayout.responseDisplay)
    if selection < 0 then return end if
    previous = gWorkspace.streamResponses
    if previous == (selection == 0) then return end if
    gWorkspace.streamResponses = selection == 0
    saved = try(gWorkspace.save())
    if typeof(saved) == "error" then
      gWorkspace.streamResponses = previous
      gui.Control.setSelectedIndex(gLayout.responseDisplay, 1 - selection)
      _error(saved.message)
    else _settingsStatus(["Response display saved. It applies to the next request.", "Antwortanzeige gespeichert. Gilt ab der nächsten Anfrage."]) end if
    return
  end if
  if id == ID_DRAWER or id == ID_DRAWER_CLOSE then _toggleDrawer() return end if
  if id == ID_MODEL_TAB or id == ID_PROFILE_BASIC then _selectDrawerPage(1) return end if
  if id == ID_TUNING_TAB then _selectDrawerPage(2) return end if
  if id == ID_GENERAL_TAB then _selectDrawerPage(5) return end if
  if id == ID_RIGHTS_TAB or id == ID_TOOL_RULES_TAB then _selectDrawerPage(6) return end if
  if id == ID_MODULES_TAB then _selectDrawerPage(7) return end if
  if id == ID_HUB_TAB then _selectDrawerPage(3) return end if
  if id == ID_CATALOG_TAB then _selectCatalogSource(hub.HUGGING_FACE) return end if
  if id == ID_MODELSCOPE_TAB then _selectCatalogSource(hub.MODEL_SCOPE) return end if
  if id == ID_LOCAL_MODELS_TAB then _selectDrawerPage(8) return end if
  if id == ID_CATALOG_SEARCH then _startCatalogSearch() return end if
  if id == ID_CATALOG_RESULTS then _selectCatalogModel() return end if
  if id == ID_CATALOG_VARIANT or id == ID_CATALOG_PROJECTOR then _catalogChoiceChanged() return end if
  if id == ID_RIGHTS_SAVE then
    savedRights = try(_applyRightsControls())
    if typeof(savedRights) == "error" then _error(savedRights.message) else _settingsStatus(["Tool permissions saved.", "Werkzeugrechte gespeichert."]) end if
    return
  end if
  if id == ID_ADD_READ_FOLDER or id == ID_ADD_WRITE_FOLDER then
    addedFolder = try(_changeFolderGrant(id == ID_ADD_WRITE_FOLDER))
    if typeof(addedFolder) == "error" then _error(addedFolder.message) else _settingsStatus(["Folder permissions updated.", "Ordnerfreigaben aktualisiert."]) end if
    return
  end if
  if id == ID_REMOVE_FOLDER then
    removedFolder = try(_removeFolderGrant())
    if typeof(removedFolder) == "error" then _error(removedFolder.message) else _settingsStatus(["Folder permission removed.", "Ordnerfreigabe entfernt."]) end if
    return
  end if
  if id == ID_MODULE_INSTALL then
    manifestPath = _fileDialog(false, ["Choose the MiniLang module manifest (module.json)", "MiniLang-Modul: module.json wählen"])
    if manifestPath == "" then return end if
    installed = try(modules.install(manifestPath))
    if typeof(installed) == "error" then _error(installed.message) return end if
    gInstalledModules = try(modules.loadInstalled())
    if typeof(gInstalledModules) == "error" then _error(gInstalledModules.message) return end if
    _refreshModuleList()
    _settingsStatus(["Module installed: " + installed.name + ". Allow its tools separately.", "Modul installiert: " + installed.name + ". Werkzeug separat freigeben."])
    return
  end if
  if id == ID_MODULE_TOGGLE then
    changed = try(_toggleModuleTool())
    if typeof(changed) == "error" then _error(changed.message) else _settingsStatus(["Module permission updated.", "Modulrecht aktualisiert."]) end if
    return
  end if
  if id == ID_HUB_INSTALLED then return end if
  if id == ID_HUB_CATALOG then _applyHubPreset(gui.Control.getSelectedIndex(gHub.catalogCombo)) return end if
  if id == ID_HUB_SELECT then _selectInstalled() return end if
  if id == ID_HUB_DOWNLOAD then _startHubDownload() return end if
  if id == ID_BROWSE_MODEL then
    path = _fileDialog(false, ["Choose a GGUF model", "GGUF-Modell auswaehlen"])
    if path != "" then gui.Control.setText(gApp.modelEdit, path) _syncProfilePaths() end if
    return
  end if
  if id == ID_BROWSE_PROJECTOR then
    path = _fileDialog(false, ["Choose a multimodal projector", "Multimodalen Projektor auswaehlen"])
    if path != "" then gui.Control.setText(gApp.projectorEdit, path) _syncProfilePaths() end if
    return
  end if
  if id == ID_PROFILE_PICK then _selectProfile() return end if
  if id == ID_PROFILE_NEW then _editProfile("") return end if
  if id == ID_PROFILE_KIND then
    selected = gui.Control.getSelectedIndex(gProfileUi.kindCombo)
    if selected == 2 then
      gui.Control.setSelectedIndex(gProfileUi.kindCombo, gProfileUi.draftKind)
      _selectDrawerPage(3)
    else
      gProfileUi.draftKind = selected
      _showDrawerItems()
    end if
    return
  end if
  if id == ID_PROFILE_PATHS then
    gProfileUi.showPaths = not gProfileUi.showPaths
    caption = ["Show paths", "Pfade anzeigen"]
    if gProfileUi.showPaths then caption = ["Show file names", "Dateinamen anzeigen"] end if
    _setCaption(gProfileUi.showPathsButton, caption)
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
    index = gui.Control.getSelectedIndex(gProfileUi.chatCombo)
    if index < 0 or gWorkspace.activeChatId != "" then return end if
    if index < len(gProfiles.entries) then
      gProfileUi.chosenId = gProfiles.entries[index].id
      _status(["Chat ready", "Chat bereit"])
    else
      models = generation.catalog()
      index -= len(gProfiles.entries)
      if index >= len(models) then return end if
      if gApp.mediaPath != "" or gApp.filePath != "" then
        if not guiDialogs.confirm(gGui, _tr("Choose generator", "Generator auswählen"), _tr("This generator accepts text only. Remove the attachment from the draft?", "Dieser Generator nutzt nur Text. Anhang aus dem Entwurf entfernen?"), false) then
          _syncChatModel()
          return
        end if
        gApp.mediaPath = ""
        gApp.filePath = ""
        _updatePendingLabel()
      end if
      generator = models[index]
      gProfileUi.chosenId = "generator:" + generator.key
      if generator.missing(generation.directory()) == "" then _status([generator.name + " · Ready locally", generator.name + " · Lokal bereit"])
      else _status(["Set up with scripts/windows/setup-generators.ps1 -Model " + generator.key, "Einrichten mit scripts/windows/setup-generators.ps1 -Model " + generator.key]) end if
    end if
    _syncComposer()
    winui.invalidate(gApp.hwnd, false)
    return
  end if
  if id == ID_OPEN_RESULT or id == ID_OUTPUT_FOLDER then _openGenerated(id == ID_OPEN_RESULT) return end if
  if id == ID_LOAD_MODEL then
    standard = gui.Control.isChecked(gProfileUi.defaultCheck) and gProfileUi.editingId != gProfiles.defaultId
    saved = try(_saveProfile(standard))
    if typeof(saved) == "error" then _error(saved.message) end if
    return
  end if
  if id == ID_DEMO then
    enabled = gui.Control.isChecked(gApp.demoCheck)
    policy = gWorkspace.activePolicy()
    changed = try(policy.setTool("add_numbers", enabled))
    if typeof(changed) == "error" then _error(changed.message) return end if
    saved = try(gWorkspace.save())
    if typeof(saved) == "error" then _error(saved.message) return end if
    _syncRightsControls()
    if enabled then _settingsStatus(["Demo tool enabled.", "Demo-Tool aktiviert."])
    else _settingsStatus(["Demo tool disabled.", "Demo-Tool deaktiviert."]) end if
    return
  end if
  if id == ID_SEND then _send() return end if
  if id == ID_SETTINGS then
    path = _fileDialog(false, ["Load JSON or XML settings", "JSON- oder XML-Settings laden"])
    if path == "" then return end if
    loaded = try(cfg.Settings.load(path))
    if typeof(loaded) == "error" then _error(loaded.message) return end if
    _editProfile("")
    gApp.settings = loaded
    gui.Control.setText(gProfileUi.nameEdit, paths.fileName(path))
    _showSettings()
    _selectDrawerPage(1)
    _settingsStatus(["Imported. Save the new profile.", "Importiert. Speichere das neue Profil."])
    return
  end if
  if id == ID_IMAGE or id == ID_AUDIO then
    kind = "image"
    if id == ID_AUDIO then kind = "audio" end if
    available = try(_attachMedia(kind, ""))
    if typeof(available) == "error" then _error(available.message) return end if
    title = ["Choose an image", "Bild auswaehlen"]
    if id == ID_AUDIO then title = ["Choose an audio file", "Audio auswaehlen"] end if
    path = _fileDialog(false, title)
    if path != "" then
      attached = try(_attachMedia(kind, path))
      if typeof(attached) == "error" then _error(attached.message) end if
    end if
    return
  end if
  if id == ID_FILE then
    path = _fileDialog(false, ["Choose a file", "Datei auswählen"])
    if path != "" then
      attached = try(_attachFile(path))
      if typeof(attached) == "error" then _error(attached.message) end if
    end if
    return
  end if
  if id == ID_CLEAR then
    cleared = try(_newChat())
    if typeof(cleared) == "error" then _error(cleared.message) else _status(["New chat", "Neuer Chat"]) end if
    return
  end if
  if id == ID_SAVE then
    path = _fileDialog(true, ["Save chat as JSON", "Chat als JSON speichern"])
    if path == "" then return end if
    saved = try(_saveChat(path))
    if typeof(saved) == "error" then _error(saved.message) end if
    return
  end if
  if id == ID_OPEN then
    path = _fileDialog(false, ["Load chat JSON", "Chat-JSON laden"])
    if path == "" then return end if
    loaded = try(_openChat(path))
    if typeof(loaded) == "error" then _error(loaded.message) end if
    return
  end if
end function

function _resized(context, event)
  _layout()
  return 0
end function

function _submitPrompt()
  _send()
end function

function _pollUi()
  global gApp, gApi, gInference
  _pollHub()
  if not gApp.closing or gApp.worker is not void then _poll() end if
  if gApi.worker is not void then _pollApi() end if
  if _speechActive() then _pollSpeech() end if
  if gInference.running is not void or gApp.spinnerFrame >= 0 then _updateGenerationUi(clock.ticks()) end if
end function

function _closeRequested(context, event)
  global gApp, gHub, gInference, gApi, gSpeechInput
  event.cancel = true
  gInference.pending.clear()
  if gApi.worker is not void and not gApi.stopping then _toggleApiServer() end if
  if gSpeechInput.recorder is not void then result = try(_cancelSpeech()) end if
  if gApp.worker is not void then
    gApp.closing = true
    _cancelRunning()
    if gHub.downloading then gHub.worker.Stop() end if
    _status(["Closing after cancellation …", "Beenden nach Abbruch ..."])
  else if _speechActive() then
    gApp.closing = true
    _cancelSpeech()
    if gHub.downloading then gHub.worker.Stop() end if
  else if gHub.downloading then gApp.closing = true gHub.worker.Stop() _status(["Stopping download …", "Download wird beendet ..."])
  else if gApi.worker is not void then gApp.closing = true _status(["Stopping server …", "Server wird beendet …"])
  else
    archived = try(_autosaveChat())
    if typeof(archived) == "error" then _error(archived.message) return end if
    event.cancel = false
  end if
end function

function _closeWindow()
  global gMainWindow
  gui.Window.close(gMainWindow)
end function

function _drawItem(pointer)
  global gSkin, gPalette
  winui.drawItem(pointer, gSkin, gPalette, _buttonStyle, _listRow)
end function

function _contextMenu(owner, position)
  global gNav
  if owner != _handle(gNav.chatList) or _speechActive() then return false end if
  result = try(_showChatContextMenu(position))
  if typeof(result) == "error" then _error(result.message) _refreshSidebar() end if
  return true
end function

function _windowClosed()
  global gApp, gSkin, gInference, gImagePreview
  _closeSpeechModel()
  gInference.images.close()
  if gApp.conversation is not void then gApp.conversation.close() end if
  gImagePreview.close()
  gSkin.close()
end function

function _profileForLaunch(settings)
  global gProfiles
  valid = try(settings.validate())
  if typeof(valid) == "error" then return valid end if
  for each profile in gProfiles.entries
    if profile.settings.modelPath == settings.modelPath and profile.settings.projectorPath == settings.projectorPath then return profile.id end if
  end for
  if settings.remoteEndpoint == "" and not fs.isFile(settings.modelPath) then return error(1784, _tr("Could not find the GGUF file passed at launch.", "GGUF-Datei für den Programmstart nicht gefunden.")) end if
  name = paths.fileName(settings.modelPath)
  if settings.remoteEndpoint != "" then name = settings.remoteModel end if
  id = try(uuid.v4())
  if typeof(id) == "error" then return id end if
  saved = try(gProfiles.put(profiles.ModelProfile(id, name, settings), false))
  if typeof(saved) == "error" then return saved end if
  return id
end function

function main(args)
  global gApp, gLayout, gHub, gCatalog, gNav, gWorkspace, gPalette, gPrompt, gAccess, gSpeedLabel, gPendingLabel, gPendingPreview, gImagePreview, gInstalledModules, gInference, gProfiles, gProfileUi, gLiveSpeech, gVoice, gReadReplies, gReadDuring
  global gApi, gSpeechInput, gGui, gMainWindow, gSkin, gCaptions, gPlaceholders, gChoiceLabels
  gGui = gui.Application.create()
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
    if args[0] == "--smoke-scroll" or args[0] == "--smoke-markdown" then
      if len(args) != 2 then return 2 end if
      smokeMode = args[0]
      smokeOutput = args[1]
    else if args[0] == "--smoke-preview" or args[0] == "--smoke-file" or args[0] == "--smoke-chat-menu" or args[0] == "--smoke-generate" then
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
    if typeof(loaded) == "error" then gui.Dialog.errorMessage(void, "MiniLLMGui", loaded.message) return 2 end if
    settings = loaded
    if len(args) > 0 and args[0] != "" then settings.modelPath = args[0] end if
  end if
  gWorkspace = try(projects.Workspace.load())
  if typeof(gWorkspace) == "error" then gui.Dialog.errorMessage(void, "MiniLLMGui", gWorkspace.message) return 2 end if
  if smokeMode == "--smoke-layout" and smokeMediaPath != "" then
    installedExample = try(modules.install(smokeMediaPath))
    if typeof(installedExample) == "error" then return 2 end if
  end if
  gInstalledModules = try(modules.loadInstalled())
  if typeof(gInstalledModules) == "error" then gui.Dialog.errorMessage(void, "MiniLLMGui", gInstalledModules.message) return 2 end if
  gLayout = UiLayout(false, false, 930, [], [], 0, 5, 0, 0, 0, 0, 0, 0, 0)
  gCaptions = map.HashMap.new()
  gPlaceholders = map.HashMap.new()
  gChoiceLabels = map.HashMap.new()
  gHub = HubControls(0, 0, 0, 0, 0, 0, 0, [], void, void, false, "", "", 0, "", "", "", false, void, void)
  gCatalog = CatalogControls(0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, [], [], [], void, false, hub.HUGGING_FACE)
  gNav = NavControls(0, 0, 0, 0, 0, 0, 0, [])
  gPrompt = PromptControls(0, 0)
  gAccess = AccessControls(0, 0, [], 0, 0, 0, 0, 0, 0, 0, 0, [], 0)
  gSpeedLabel = 0
  gPendingLabel = 0
  gPendingPreview = 0
  legacySettings = settings
  if smokeMode == "--smoke-remote" then legacySettings = cfg.Settings.defaults() end if
  gProfiles = try(profiles.ModelProfiles.load(gWorkspace.root, legacySettings))
  if typeof(gProfiles) == "error" then
    gui.Dialog.errorMessage(void, "MiniLLM", _tr("Could not read model profiles: ", "Modellprofile konnten nicht gelesen werden: ") + gProfiles.message)
    return 1
  end if
  initialProfileId = gProfiles.defaultId
  if len(args) > 0 and smokeOutput == "" and settings.modelPath != "" then
    requested = try(_profileForLaunch(settings))
    if typeof(requested) == "error" then
      gui.Dialog.errorMessage(void, "MiniLLM", requested.message)
      return 2
    end if
    initialProfileId = requested
  end if
  gProfileUi = ProfileControls(0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, [], [], initialProfileId, initialProfileId, 0, 0, 0, 0, 0, 0, false, 0)
  chosen = gProfiles.find(initialProfileId)
  if chosen is not void then settings = chosen.settings end if
  gInference = InferenceQueue(list.List.new(), void, "", "", map.HashMap.new(), map.HashMap.new(), generation.ImageSession.create())
  gApi = ApiServerControls(0, 0, 0, 0, void, void, void, void, void, false, false)
  gSpeechInput = SpeechInput(0, 0, 0, 0, 0, 0, void, void, void, false, "", void, void, void, 0, -1)
  gApp = GuiState(0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, TuningControls(0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0), "", settings, void, void, void, void, false, false, "", "", smokeOutput, smokeMode, smokeChatPath, -1, "", -1, -1, void)
  gMainWindow = gui.Window.create(gGui, "main", "MiniLLM · Chat", 1280, 760, true)
  if gMainWindow.handle == 0 then
    gui.Dialog.errorMessage(gGui, "MiniLLMGui", _tr("Could not create the window.", "Fenster konnte nicht erstellt werden."))
    return 1
  end if
  gApp.hwnd = gMainWindow.handle
  gPalette = winui.palette(gWorkspace.theme)
  gSkin = winui.Skin.create(gPalette)
  gImagePreview = winui.ImagePreview.create()
  if not winui.installPresentation(gMainWindow, _paint, _drawItem, _contextMenu, _windowClosed) then
    gui.Dialog.errorMessage(gGui, "MiniLLMGui", _tr("Could not initialize window rendering.", "Fensterdarstellung konnte nicht initialisiert werden."))
    _closeWindow()
    _windowClosed()
    return 1
  end if
  gui.Events.bindClose(gGui, gMainWindow, _closeRequested, void)
  built = try(_buildControls())
  if typeof(built) == "error" then
    gui.Dialog.errorMessage(gGui, "MiniLLMGui", built.message)
    _closeWindow()
    return 1
  end if
  _applyControlPalette()
  gui.Events.bindResized(gGui, gMainWindow, _resized, void)
  if not winui.bindEnter(gApp.inputEdit, _submitPrompt) or not winui.bindEnter(gCatalog.query, _startCatalogSearch) then
    gui.Dialog.errorMessage(gGui, "MiniLLMGui", _tr("Could not initialize keyboard controls.", "Tastatursteuerung konnte nicht initialisiert werden."))
    _closeWindow()
    return 1
  end if
  winui.setDarkFrame(gApp.hwnd, gWorkspace.theme == "dark")
  gui.Window.show(gMainWindow)
  // The smoke checks inspect native child visibility even when launched hidden.
  if smokeOutput != "" and not winui.isVisible(gApp.hwnd) then gui.Window.show(gMainWindow) end if
  if not winui.startPolling(gApp.hwnd, _pollUi) then
    gui.Dialog.errorMessage(gGui, "MiniLLMGui", _tr("Could not initialize background events.", "Hintergrundereignisse konnten nicht initialisiert werden."))
    _closeWindow()
    return 1
  end if
  _layout()
  if smokeOutput != "" then
    if smokeMode == "--smoke-chat-menu" then
      result = try(_smokeChatMenu(smokeMediaPath))
      if typeof(result) == "error" then result = result.message end if
      fs.writeAllText(smokeOutput, result)
      _closeWindow()
      if result == "chat menu ok" then return 0 else return 1 end if
    end if
    if smokeMode == "--smoke-markdown" then
      result = _smokeMarkdown()
      fs.writeAllText(smokeOutput, result)
      _closeWindow()
      if result == "markdown ok" then return 0 else return 1 end if
    end if
    if smokeMode == "--smoke-scroll" then
      result = _smokeScroll()
      fs.writeAllText(smokeOutput, result)
      _closeWindow()
      if result == "scroll ok" then return 0 else return 1 end if
    end if
    if smokeMode == "--smoke-preview" or smokeMode == "--smoke-file" then
      if smokeMode == "--smoke-preview" then gApp.mediaPath = smokeMediaPath else gApp.filePath = smokeMediaPath end if
      _updatePendingLabel()
      labelRect = winui.windowRect(gPendingLabel.handle)
      inputRect = winui.windowRect(gApp.inputEdit.handle)
      labelClear = _visible(gPendingLabel) and labelRect is not void and inputRect is not void and labelRect[3] < inputRect[1] - 18
      pendingShown = labelClear and _visible(gPendingPreview) and winui.textLength(gPendingPreview.handle) > 0
      if smokeMode == "--smoke-preview" then pendingShown = pendingShown and winui.textLength(gPendingPreview.handle) == 1 end if
      _append("DU\r\nTest\r\n")
      kind = "file"
      if smokeMode == "--smoke-preview" then kind = "image" end if
      inserted = _appendAttachment(smokeMediaPath, kind)
      result = "attachment failed, inserted=" + str(inserted) + ", pending=" + str(pendingShown) + ", preview length=" + str(winui.textLength(gPendingPreview.handle))
      if inserted and pendingShown and strings.contains(gApp.transcript, paths.fileName(smokeMediaPath)) and winui.textLength(gApp.transcriptEdit.handle) > 10 then result = "attachment ok" end if
      if kind == "file" and not strings.contains(_fileExcerpt(smokeMediaPath), "Project file") then result = "attachment failed" end if
      fs.writeAllText(smokeOutput, result)
      _closeWindow()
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
      _closeWindow()
      if result == "appdata ok" then return 0 else return 1 end if
    end if
    if smokeMode == "--smoke-hub" or smokeMode == "--smoke-hub-preview" then
      _command(ID_DRAWER)
      _command(ID_LOCAL_MODELS_TAB)
      gui.Control.setText(gHub.repoEdit, smokeRepo)
      gui.Control.setText(gHub.fileEdit, smokeFilename)
      gui.Control.setText(gHub.projectorEdit, smokeMediaPath)
      _startHubDownload()
      if not gHub.downloading then fs.writeAllText(smokeOutput, "download failed") _closeWindow() return 1 end if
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
      initialDisplay = gui.Control.getSelectedIndex(gLayout.responseDisplay)
      gui.Control.setSelectedIndex(gLayout.responseDisplay, 1 - initialDisplay)
      _command(ID_RESPONSE_DISPLAY)
      reloaded = try(projects.Workspace.load())
      displayPersisted = initialDisplay >= 0 and _visible(gLayout.responseDisplay) and typeof(reloaded) != "error" and reloaded.streamResponses == (initialDisplay == 1)
      gui.Control.setSelectedIndex(gLayout.responseDisplay, initialDisplay)
      _command(ID_RESPONSE_DISPLAY)
      generalPage = not _visible(gProfileUi.listBox) and _visible(gNav.themeButton)
      _command(ID_MODEL_TAB)
      firstPage = _visible(gProfileUi.modelName) and _visible(gPrompt.systemEdit) and _visible(gApp.maxEdit) and not _visible(gApp.modelEdit) and not _visible(gApp.contextEdit) and not _visible(gNav.chatList) and not _visible(gApp.inputEdit)
      path = paths.join(gWorkspace.root, "fixture.gguf")
      gui.Control.setText(gApp.modelEdit, path)
      _command(ID_PROFILE_PATHS)
      pathsVisible = _visible(gApp.modelEdit) and not _visible(gProfileUi.modelName) and gui.Control.getText(gApp.modelEdit) == path
      _command(ID_PROFILE_PATHS)
      pathsHidden = not _visible(gApp.modelEdit) and gui.Control.getText(gProfileUi.modelName) == "fixture.gguf"
      _command(ID_TUNING_TAB)
      secondPage = not _visible(gPrompt.systemEdit) and _visible(gProfileUi.backend) and _visible(gApp.contextEdit) and _visible(gApp.tuning.gpuLayers) and _visible(gApp.modelLoad) and _visible(gApp.tuning.stopOnRepetition)
      gui.Control.setChecked(gApp.tuning.stopOnRepetition, false)
      _command(ID_PROFILE_BASIC)
      gui.Control.setText(gPrompt.systemEdit, "Smoke system prompt")
      gui.Control.setText(gProfileUi.nameEdit, "Smoke remote")
      gui.Control.setSelectedIndex(gProfileUi.kindCombo, 1)
      _command(ID_PROFILE_KIND)
      gui.Control.setText(gProfileUi.endpoint, "http://127.0.0.1:4321/v1")
      gui.Control.setText(gProfileUi.remoteModel, "test-model")
      gui.Control.setText(gApp.maxEdit, "128")
      _command(ID_LOAD_MODEL)
      optionalLimit = gApp.settings.maxTokens == 128
      gui.Control.setText(gApp.maxEdit, "")
      _command(ID_LOAD_MODEL)
      stored = try(profiles.ModelProfiles.load(gWorkspace.root, cfg.Settings.defaults()))
      profileSaved = typeof(stored) != "error" and stored.defaultId != ""
      if profileSaved then
        applied = stored.find(stored.defaultId).settings
        profileSaved = applied.systemPrompt == "Smoke system prompt" and not applied.stopOnRepetition and optionalLimit and applied.maxTokens == 0
      end if
      _command(ID_HUB_TAB)
      catalogPage = _visible(gCatalog.query) and _visible(gCatalog.results) and not _visible(gHub.repoEdit)
      _command(ID_LOCAL_MODELS_TAB)
      thirdPage = catalogPage and _visible(gHub.repoEdit) and not _visible(gApp.tuning.gpuLayers)
      _command(ID_RIGHTS_TAB)
      rightsPage = _visible(gAccess.folderList) and _visible(gAccess.apply) and not _visible(gHub.repoEdit)
      defaultSafe = gWorkspace.defaultPolicy.allows("read_project_file") and not gWorkspace.defaultPolicy.allows("write_project_file")
      gui.Control.setChecked(gAccess.toggles[2][1], true)
      _command(ID_RIGHTS_SAVE)
      rightsSaved = gWorkspace.defaultPolicy.allows("write_project_file")
      _command(ID_MODULES_TAB)
      modulesPage = _visible(gAccess.moduleList) and _visible(gAccess.install) and not _visible(gAccess.folderList)
      moduleGranted = smokeMediaPath == ""
      if smokeMediaPath != "" and len(gAccess.moduleEntries) > 0 then
        gui.Control.setSelectedIndex(gAccess.moduleList, 0)
        _command(ID_MODULE_TOGGLE)
        moduleGranted = gWorkspace.activePolicy().allowsModule("text_stats") and gWorkspace.activePolicy().allows("module_text_stats_analyze")
      end if
      _command(ID_DRAWER)
      closed = not _visible(gApp.modelEdit) and not _visible(gApp.tuning.gpuLayers) and not _visible(gHub.repoEdit) and not _visible(gAccess.moduleList)
      result = "drawer failed"
      if displayPersisted and generalPage and firstPage and pathsVisible and pathsHidden and secondPage and profileSaved and thirdPage and rightsPage and defaultSafe and rightsSaved and modulesPage and moduleGranted and closed and themeChanged and lightApplied and themeRestored and _visible(gNav.projectList) and _visible(gNav.chatList) and _visible(gLayout.drawerButton) then result = "drawer ok" end if
      fs.writeAllText(smokeOutput, result)
      _closeWindow()
      if result == "drawer ok" then return 0 else return 1 end if
    end if
    if smokeMode == "--smoke-generate" then
      index = len(gProfiles.entries)
      for each model in generation.catalog()
        if model.key == smokeMediaPath then break end if
        index += 1
      end for
      _newChat()
      gui.Control.setSelectedIndex(gProfileUi.chatCombo, index)
      _command(ID_CHAT_MODEL)
      if _selectedGenerator() is void or not _visible(gOutputFolder) or _visible(gApp.imageButton) then _closeWindow() return 1 end if
      if _visible(gLiveSpeech) != (smokeMediaPath == "drama3") then _closeWindow() return 1 end if
      if smokeMediaPath == "drama3" then
        if not gui.Control.isChecked(gLiveSpeech) then _closeWindow() return 1 end if
        if len(args) == 3 then gui.Control.setChecked(gLiveSpeech, false) end if
      end if
      if smokeMediaPath == "drama3" and len(args) == 4 then gui.Control.setText(gApp.inputEdit, "Hallo, hier spricht Mini L L M. Der Leuchtturm steht am Meer.")
      else gui.Control.setText(gApp.inputEdit, "A little red fox in the snow.") end if
      _send()
      if gApp.worker is void then _closeWindow() return 1 end if
    else if smokeMode == "--smoke-remote" then
      saved = try(_setupRemoteSmoke(settings))
      if typeof(saved) == "error" then
        fs.writeAllText(smokeOutput, saved.message)
        _closeWindow()
        return 1
      end if
      gui.Control.setText(gApp.inputEdit, "Say only the word sunrise.")
      _send()
    else if smokeMode == "--smoke-queue" then
      started = try(_startQueueSmoke())
      if typeof(started) == "error" then
        fs.writeAllText(smokeOutput, started.message)
        if gApp.worker is not void then gApp.worker.Stop() gApp.worker.Join() end if
        _closeWindow()
        return 1
      end if
    else if smokeMode != "--smoke-hub" and smokeMode != "--smoke-hub-preview" then
      if smokeMode == "--smoke-tool" then gui.Control.setChecked(gApp.demoCheck, true) _command(ID_DEMO) end if
      _loadModel()
      if gApp.conversation is void then fs.writeAllText(smokeOutput, "model load failed") _closeWindow() return 1 end if
      prompt = "Say only the word sunrise."
      if smokeMode == "--smoke-read" or smokeMode == "--smoke-live-read" then
        _toggleDrawer()
        _selectDrawerPage(5)
        gui.Control.setSelectedIndex(gVoice, 1)
        _command(ID_VOICE)
        gui.Control.setChecked(gReadReplies, true)
        _command(ID_READ_REPLIES)
        early = smokeMode == "--smoke-live-read"
        if early then
          gui.Control.setChecked(gReadDuring, true)
          _command(ID_READ_DURING)
        end if
        restored = try(projects.Workspace.load())
        if not _visible(gVoice) or not _visible(gReadReplies) or typeof(restored) == "error" or not restored.readReplies or restored.speechVoice != "2" or restored.readDuringReply != early or not _visible(gReadDuring) then
          fs.writeAllText(smokeOutput, "speech settings failed")
          _closeWindow()
          return 1
        end if
        _toggleDrawer()
        prompt = "Antworte nur mit dem Satz: Der Leuchtturm steht am Meer."
        if early then prompt = "Repeat exactly these two sentences: Hello world. Here comes the sun." end if
      end if
      if smokeMode == "--smoke-file-chat" then
        attached = try(_attachFile(smokeMediaPath))
        if typeof(attached) == "error" then fs.writeAllText(smokeOutput, attached.message) _closeWindow() return 1 end if
        prompt = "Which words are in the attached file? Answer briefly."
      end if
      if smokeMode == "--smoke-tool" then prompt = "Use the add_numbers tool to add 17.5 and 23.25. Then state only the result." end if
      if smokeMode == "--smoke-cancel" then prompt = "Write a long story about the history of the world in many chapters." end if
      if smokeMode == "--smoke-image" or smokeMode == "--smoke-audio" then
        kind = "image"
        prompt = "What color is the square? Answer with one word."
        if smokeMode == "--smoke-audio" then kind = "audio" prompt = "Transcribe this audio." end if
        attached = try(_attachMedia(kind, smokeMediaPath))
        if typeof(attached) == "error" then fs.writeAllText(smokeOutput, attached.message) _closeWindow() return 1 end if
      end if
      gui.Control.setText(gApp.inputEdit, prompt)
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
  return gui.Application.run(gGui)
end function
