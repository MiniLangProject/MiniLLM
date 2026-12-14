# MiniLLM

MiniLLM ist eine eigenständige native LLM-Library und Chat-Anwendung für
MiniLang. Der MiniLang-Compiler gehört **nicht** zu diesem Repository. Für den
Build wird ein separates [MiniLangCompilerML](https://github.com/MiniLangProject/MiniLangCompilerML)-Checkout
benötigt; unter Windows kann dessen Pfad mit `MINILANG_HOME` oder
`-CompilerRoot` angegeben werden. Das Build-Skript stellt die MiniLang-
Standardbibliothek und die MiniLLM-Module in `build/imports/` zusammen.
Dieser Ordner ist ignoriert und wird nicht veröffentlicht.

| Verzeichnis | Inhalt |
| --- | --- |
| `std/` | MiniLang-Module für Modelle, Chat/Agent, Rechte, Erweiterungen, Projekte, Settings und Downloads |
| `apps/` | Windows-GUI und Terminal-Chat in MiniLang |
| `scripts/` | Build-, Start- und Testskripte für Windows und Linux |
| `examples/` | Beispielkonfigurationen |
| `modules/` | Beispiel für ein natives MiniLang-Agentenmodul |
| `tests/` | LLM-spezifische Integrationstests |

`std.llm` liest GGUF und führt Modelle direkt im MiniLang-Prozess aus.
Tokenizer, CPU-Inferenz und Sampling sind in MiniLang implementiert. Die
Vulkan-Kernels werden aus MiniLang als SPIR-V erzeugt. CUDA und OpenCL nutzen
gemeinsame GPU-Kernels. MiniLang lädt und steuert sie über die Treiber. Windows und
Linux lesen Bilder und Audio über Systembibliotheken ein. Build und Laufzeit arbeiten
ohne `llama.cpp`, GGML und `libmtmd`.
`std.llm_chat` bietet Chat, Agenten und Tool Calls. Tool Handler und optionale
Freigaben sind MiniLang-Funktionen. Es gibt keinen Python-Prozess und keinen
Modellserver.

## Backends

Windows x64 baut CLI und GUI, Linux x64 baut die CLI. Jeder Build enthält
die CPU-Inferenz. Ein GPU-Build bindet zusätzlich den Treiber des gewählten
Backends an. Das CPU-Paket lässt sich auf Rechnern ohne GPU-Treiber einsetzen.

| Backend | Ausgabe Windows | Ausgabe Linux | Voraussetzung für GPU-Inferenz |
| --- | --- | --- | --- |
| CPU | `build/windows-x64-cpu` | `build/linux-x64` | Keine |
| Vulkan | `build/windows-x64` | `build/linux-x64-vulkan` | Vulkan-Loader und GPU-Treiber |
| CUDA | `build/windows-x64-cuda` | `build/linux-x64-cuda` | NVIDIA-Treiber mit Unterstützung für das eingebettete PTX |
| OpenCL | `build/windows-x64-opencl` | `build/linux-x64-opencl` | OpenCL-ICD und OpenCL-C-1.2-Compiler des GPU-Treibers |

```powershell
.\scripts\windows\build.ps1 -Backend CPU
.\scripts\windows\build.ps1 -Backend Vulkan
.\scripts\windows\build.ps1 -Backend OpenCL
.\scripts\windows\build.ps1 -Backend CUDA -NvrtcBin 'C:\Pfad\zum\CUDA-12\bin'
```

```bash
MLLM_BACKEND=cpu bash scripts/linux/build.sh
MLLM_BACKEND=vulkan bash scripts/linux/build.sh
MLLM_BACKEND=opencl bash scripts/linux/build.sh
MLLM_BACKEND=cuda MINILLM_NVRTC_LIB=/pfad/zu/cuda-12/lib64 bash scripts/linux/build.sh
```

CUDA 12 NVRTC wird beim CUDA-Build verwendet. MiniLLM bettet das PTX
in die Programme ein. Das Ziel lässt sich mit `-CudaArchitecture`
(Windows) oder `MLLM_CUDA_ARCH` (Linux) setzen. Standard ist `compute_52`.
Unter Windows sucht der Build NVRTC auch im `bin`-Ordner von `CUDA_PATH`.
OpenCL kompiliert die GPU-Kernels über den installierten Treiber beim Laden
eines Modells.

`--backend auto|cpu|vulkan|cuda|opencl` wählt in der CLI die Ausführung.
`backend` ist derselbe Schlüssel in JSON oder XML und der vierte Parameter
von `Model.open`. `auto` verwendet `requireGpu` und `gpuLayers` wie bisher.
Die GUI zeigt in ihren Einstellungen das GPU-Backend des Builds an und
bietet den Wechsel auf CPU. `MINILLM_GPU_DEVICE` wählt optional den
nullbasierten Index unter den verfügbaren Geräten des jeweiligen Backends.
Ohne Index bevorzugen Vulkan und OpenCL eine diskrete GPU. CUDA wählt die
sichtbare GPU mit dem größten Speicher. Der Startdialog der CLI meldet
das verwendete Gerät und den tatsächlichen Ausführungspfad.

Alle GPU-Backends nutzen denselben Decoder-Plan mit residenten
GGUF-Gewichten, KV-Cache, gebündeltem Prefill und Token-Auswahl auf der GPU.
Vulkan nutzt je nach Gerät gepackte Ganzzahl-Dot-Produkte. CUDA verwendet
Warp-Reduktion und speichert die Aufrufsequenz für Greedy-Decode im Treiber.
OpenCL bindet die Argumente der Decoder-Kernels beim Aufbau des Plans.
`threads=0` wählt für CPU-Projektionen bis zu acht Worker anhand der
verfügbaren logischen Prozessoren. `threads=1` verwendet den aufrufenden
Thread, höhere Werte wählen die Worker-Zahl explizit.

## Desktop-Chat: MiniLLMGui

Unter Windows x64 startet eine native MiniLang-Oberfläche mit GGUF-Dateidialog,
GPU/CPU-Wahl, Kontext-/Token-/Temperaturwerten, optionalem Projektor,
Bild-/Audio-/Dateianhang, Chatverlauf, Speichern/Laden und Stop-Knopf. Die
Generierung läuft in einem MiniLang-Worker und liefert Text und Tool-Ereignisse
laufend ins Fenster. `Settings` können als JSON oder XML geladen werden.
Die Oberfläche nutzt die Fensterbreite für den Chat. Links stehen Projekte und
gespeicherte Chats; unten rechts öffnet sich „Einstellungen“ mit Modell,
Tuning, Prompt, Rechte, Module, Tag-/Nachtmodus und Downloads. Der Hellmodus
hat eine eigene kontrastreiche Farbpalette und wird beim nächsten Start
wiederhergestellt. Im Reiter „Prompt“ lassen sich
der System-Prompt und für Qwen3.5 das Reasoning (Auto, Aus, An) einstellen.
„Prompt anwenden“ speichert beide Werte für die nächste Antwort. Rechts oben
im Chat bleibt die Tokenrate der letzten Antwort sichtbar; sie wird je Chat
gespeichert. In den Einstellungen stehen außerdem vorkonfigurierte
GGUF-Modelle von Hugging Face bereit; Repository und GGUF-Dateiname können
auch selbst eingetragen werden.
Der Dateiname muss direkt im Repository liegen (kein Unterordner).
**Modell prüfen** liest zuerst den GGUF-Index von Hugging Face. Die Vorschau
zeigt Architektur, Tensorformate, Hinweise zur Kompatibilität, bekannte
Referenztests und eine VRAM-Schätzung für die gewählte Kontextgröße bei
Vollauslagerung. Der vollständige Download startet mit einem separaten Klick.
Ein optionaler Projektor wird aus demselben Repository geprüft und geladen. Der Download
läuft per WinHTTP direkt in der MiniLang-Anwendung, zeigt den Fortschritt an
und kann abgebrochen werden. Fertige Dateien werden erst nach Prüfung des
GGUF-Headers aus der temporären `.part`-Datei übernommen.
Unter Windows liegen die Dateien in `%APPDATA%\MiniLLM\Models\<Autor>--<Repository>`.
Bereits installierte Modelle erscheinen in der Downloads-Ansicht und können
für den Chat ausgewählt werden. Die GUI speichert die Modell- und Tuningwerte
in `%APPDATA%\MiniLLM\settings.json` und lädt sie beim nächsten Start.
Der Projekt- und Chatindex liegt in `%APPDATA%\MiniLLM\workspace.json`,
Chatdateien in `Chats/` und das Projektgedächtnis in `Projects/<ID>/memory.md`.
Ein Projekt verknüpft ein ausgewähltes Verzeichnis. Im Reiter „Rechte“ werden
Werkzeuge pro Chat freigegeben. Ohne aktiven Chat ändert der Reiter die
Vorgaben für neue Chats. Standardmäßig darf der Agent Projektdateien
auflisten und lesen, andere gespeicherte Projektchats durchsuchen und das
Projektgedächtnis lesen. Schreiben ist zunächst gesperrt. Freigebbar sind
`list_project_files`, `read_project_file`, `write_project_file`,
`search_project_chats`, `read_project_memory` und `write_project_memory`.
Zusätzliche Verzeichnisse außerhalb des Projekts werden einzeln mit Lese-
oder Lese-/Schreibrecht aufgenommen; dazu gehören die Werkzeuge
`list_allowed_files`, `read_allowed_file` und `write_allowed_file`. Das Modell
erhält ausschließlich die im jeweiligen Chat freigegebenen Werkzeuge.
Dateipfade werden kanonisiert und auf das ausgewählte Verzeichnis begrenzt;
Dateien sind auf 64 KB, Verzeichnislisten auf 100 Einträge und das Gedächtnis
auf 16 KB begrenzt.

Im Reiter „Module“ lassen sich zusätzliche native MiniLang-Programme über
eine `module.json` installieren. Das Manifest nennt eine EXE und ihre
Werkzeuge. Ein installiertes Werkzeug bleibt bis zur Freigabe für den Chat
deaktiviert. Das Host-Protokoll übergibt zwei Dateipfade an die EXE: ein
JSON-Objekt `{"tool":"…","arguments":{…}}` als Anfrage und ein
JSON-Objekt `{"result":"…"}` oder `{"error":"…"}` als Antwort. Der Host
begrenzt Laufzeit und Antwortgröße. Das Beispiel
[Textanalyse](modules/text_stats/) zeigt Manifest und MiniLang-Quelltext.
Die EXE läuft mit den Windows-Rechten des Benutzers; die Chat-Rechte begrenzen
die Freigabe an das Modell, sind aber keine Windows-Sandbox für Module.
Installiere deshalb nur Module aus vertrauenswürdigen Quellen.
Öffentliche, frei zugängliche Hugging-Face-Repositorys funktionieren direkt;
geschützte Repositorys benötigen weiterhin eine Freigabe und werden ohne
Anmeldung nicht heruntergeladen.
Wenn ein Modellpfad beim Start übergeben wird, lädt die GUI das Modell direkt.
Enter sendet eine Nachricht; Umschalt+Enter fügt einen Zeilenumbruch ein.
Weitere Felder im Fenster steuern GPU-Layer, Batchgröße, Threads, Top-K,
Top-P, Seed, Repeat-Penalty, Timeout, Stop-Sequenzen (`|` als Trenner),
Kontextüberlauf, Tool-Limit und Zusammenfassungslänge. Sie werden beim
Laden des Modells angewendet. Bild und Audio benötigen einen passenden
Projektor; die GUI prüft die Modellfähigkeit vor der Dateiauswahl.
Mit „+ Bild“, „+ Audio“ und „+ Datei“ werden Anhänge für die nächste Nachricht
ausgewählt. Eine Vorschau und der Dateiname erscheinen bereits vor dem Senden
über dem Eingabefeld.
Gesendete Bilder erscheinen als eingebettete Vorschau im Chatverlauf; Audio
und andere Dateien als Dateikarte. Ein Bild, das über „+ Datei“ ausgewählt
wird, erhält ebenfalls eine Vorschau. Die GUI rekonstruiert diese Ansicht
beim Öffnen gespeicherter Chats aus den Dateipfaden. Die Quelldateien müssen
dazu weiterhin vorhanden sein. Für normale Dateien erhält das Modell die
ersten 10 KB lesbaren UTF-8-Texts; bei Binärdateien nur den Dateinamen und
einen Hinweis, dass der Inhalt nicht lesbar ist. Neue Nachrichten und
Antwortstücke scrollen den Verlauf automatisch bis ans Ende.

```powershell
.\scripts\windows\MiniLLMGui.ps1
.\scripts\windows\MiniLLMGui.ps1 -DownloadTestModel
.\scripts\windows\MiniLLMGui.ps1 -ModelPath C:\Modelle\mein-modell.gguf
```

Das Fenster wird aus [MiniLLMGui.ml](apps/MiniLLMGui.ml) für das
Windows-Subsystem gebaut. Ein passendes Modell wird über „Modell laden“ in den
Prozess geladen. „Demo-Tool“ registriert das MiniLang-Beispiel `add_numbers`
beim Laden des Modells. Die GUI ist derzeit Windows-spezifisch.
Der Standardbuild nutzt den installierten Vulkan-Treiber. `-CpuOnly` baut
die Anwendung für Systeme ohne Vulkan und unterstützt dort Textmodelle. Die
CPU-GUI speichert ihre Modell- und Tuningwerte in `settings-cpu.json` im
selben AppData-Ordner.
Für die optionalen GPU- und Medientests: `scripts/windows/test.ps1 -WithMedia`.
Der zusätzliche Live-Downloadtest mit einer kleinen öffentlichen GGUF-Datei
wird über `scripts/windows/test.ps1 -WithHubDownload` aktiviert.

## Terminal-Chat: MiniLLCli

Unter Windows x64 mit Vulkan-GPU:

```powershell
.\scripts\windows\MiniLLCli.ps1
.\scripts\windows\MiniLLCli.ps1 -DemoTools
.\scripts\windows\MiniLLCli.ps1 -SettingsPath .\examples\chat.json
.\scripts\windows\setup.ps1 -DownloadProjector
.\scripts\windows\MiniLLCli.ps1 -ProjectorPath .\build\mmproj-Qwen_Qwen3.5-2B-bf16.gguf
```

Das Startskript lädt das Qwen3.5-2B-Q4_K_M-Testmodell bei Bedarf und baut
`MiniLLCli.exe`. `-ModelPath` und `-ProjectorPath` erlauben eigene
GGUF-Dateien. Die CLI streamt Text standardmäßig. Im Chat: `/reset`, `/exit`,
`/image DATEI | FRAGE`, `/audio DATEI | FRAGE`, `/save DATEI`, `/load DATEI`
und `/stats`. Mit `/system TEXT` ändert man den System-Prompt für die nächste
Antwort, mit `/reasoning auto|off|on` den Qwen3.5-Modus. Nach jeder Antwort
erscheint die zuletzt gemessene Tokenrate. `-DemoTools` aktiviert das
MiniLang-Beispieltool `add_numbers`;
der Agent streamt dann auch Tool-Aufrufe und Tool-Ergebnisse.

Unter Linux x64 (CPU-Backend):

```bash
MINILANG_HOME=/pfad/zu/MiniLangCompilerML bash scripts/linux/build.sh
build/linux-x64/MiniLLCli \
  --model build/Qwen_Qwen3.5-2B-Q4_K_M.gguf --cpu
```

Bei Linux-GPU-Builds stehen Vulkan, CUDA und OpenCL zur Wahl. Für Medien laden
diese Builds GdkPixbuf und libsndfile (`libgdk-pixbuf-2.0-0` und `libsndfile1`
auf Debian/Ubuntu). Mit `--projector` und `/image` oder `/audio` verwendet die
CLI dieselben GGUF-Projektoren wie unter Windows.

CLI-Optionen: `--settings`, `--model`, `--projector`, `--chat-profile`,
`--context-overflow`, `--context`, `--batch`, `--threads`, `--backend`, `--gpu-layers`,
`--cpu`, `--max-tokens`, `--timeout-ms`, `--stop` (mehrfach möglich),
`--max-summary-chars`, `--temperature`, `--top-k`, `--top-p`, `--seed`,
`--repeat-penalty`, `--max-tool-calls`, `--system`, `--reasoning`. CLI-Werte überschreiben
die Datei. Modellpfade aus einer Datei sind relativ zum aktuellen
Arbeitsverzeichnis.

## MiniLang-API

```minilang
import std.llm_chat as chat
import std.llm_settings as cfg

function addNumbers(call)
  return str(call.getNumber("a") + call.getNumber("b"))
end function

function allowCall(call)
  return true
end function

function main(args)
  settings = cfg.Settings.defaults(args[0])
  settings.maxTokens = 160
  conversation = chat.Chat.open(settings)
  tool = chat.Tool.createWithApproval("add_numbers", "Add two numbers.", [
    chat.TypedParameter("a", "First number", true, "number"),
    chat.TypedParameter("b", "Second number", true, "number")
  ], addNumbers, allowCall)
  conversation.addTool(tool)
  agent = chat.Agent.create(conversation)
  answer = agent.run("Use add_numbers to add 17.5 and 23.25.")
  print answer.text
  conversation.close()
end function
```

`Chat.send(text)` liefert `Response(text, toolCalls, raw, stats)` und führt selbst
keine Tools aus. Manuelle Tool Calls werden mit `Chat.addToolResult(call,
result)` und `Chat.continueChat()` abgewickelt. `Agent.run(text)` führt nur
registrierte MiniLang-Handler aus; `Agent.runMedia(text, paths)` verarbeitet
zusätzlich Bild- oder Audiodateien. `paths` ist ein Pfad oder ein Array von
Pfaden. Ein zum Modell passender Projektor muss vor der Session über
`settings.projectorPath` geladen sein.

Für Streaming: `Chat.beginStream(text)` bzw. `beginMediaStream(text, paths)`,
dann `nextPiece()` bis `void` aufrufen. `streamResponse()` enthält danach die
vollständige Antwort einschließlich Tool Calls. `cancelStream()` verwirft
die unvollständige Chat-Nachricht. `Agent.beginStream(text)` bzw.
`beginMediaStream(text, paths)` und `nextEvent()` liefern `text`, `tool_call`,
`tool_result` und `done`. Der Handler wird erst beim nächsten `nextEvent()`
nach `tool_call` ausgeführt; bis dahin kann `Agent.cancelStream()` abbrechen.
`Chat.save(path)` schreibt einen abgeschlossenen Verlauf atomar als JSON;
`Chat.load(settings, path)` stellt ihn wieder her. `Chat.restore(path)` lädt
einen Verlauf in ein bereits geladenes Modell. Entwickler registrieren
Tools nach dem Laden erneut. `Chat.reset()` leert Verlauf und Zusammenfassung;
`Chat.close()` gibt Session und Modell frei.
Beim Laden müssen Modellpfad und Chat-Profil übereinstimmen; gespeicherte
Bild- und Audiodateien müssen unter ihren ursprünglichen Pfaden erreichbar sein.

Die Low-Level-API `std.llm` bietet `Model.open`, `attachProjector`,
`supportsVision`, `supportsAudio`, `newSessionWithOptions`,
`Session.generateWithOptions`, `beginWithOptions`, `nextPiece`, `cancel`,
`lastReusedTokens`, `configure(timeoutMs, stopSequences)`, `stats()` und
`close`. `stats()` liefert Prompt-, Ausgabe- und wiederverwendete Tokens,
Gesamtzeit, Zeit bis zum ersten Token und Abschlussgrund. Ein Modell kann
erst nach seinen Sessions geschlossen werden.

## Einstellungen und Tuning

`Settings.defaults(modelPath)`, `Settings.fromJson(text)`,
`Settings.fromXml(text)` und `Settings.load(path)` liefern dieselben
Einstellungen. Beispiele stehen in [chat.json](examples/chat.json) und
[chat.xml](examples/chat.xml). XML ist ein flaches `<llm>`-Dokument. JSON erlaubt
UTF-8-Text, Zahlen und Booleans; `\uXXXX`-Escapes werden abgewiesen. Unbekannte
Schlüssel und Werte außerhalb der Grenzen führen zu einem Fehler.
In XML werden mehrere `stopSequences` mit `|` getrennt; in JSON ist der Wert
ein String-Array.

| Einstellung | Standard | Wirkung |
| --- | ---: | --- |
| ackend | uto | Ausführung auf cpu, ulkan, cuda oder opencl wählen. |
| equireGpu | 	rue bei GPU-Builds | GPU verlangen, wenn ackend=auto gesetzt ist. |
| `gpuLayers` | `-1` | Alle unterstützten Layer auslagern; `0` = CPU |
| `contextTokens` | `4096` | Maximaler Kontext |
| `batchTokens` | `512` | Obergrenze für gebündelte Tokens bei CPU-Textprompts |
| `threads` | `0` | Worker für CPU-Matrixprojektionen. `0` wählt automatisch, `1` nutzt den aufrufenden Thread |
| `maxTokens` | `256` | Maximale Antwortlänge |
| `timeoutMs` | `0` | Zeitgrenze pro Generierung; `0` = aus |
| `stopSequences` | `[]` | Bis zu 16 Stop-Sequenzen, die nicht ausgegeben werden |
| `temperature` | `0` | 0 = greedy |
| `topK` / `topP` | `40` / `0.95` | Sampling-Grenzen |
| `seed` | `0` | Sampling-Seed |
| `repeatPenalty` | `1.0` | Wiederholungsstrafe |
| `maxToolCalls` | `4` | Tool Calls pro Agentenlauf |
| `maxToolArgumentChars` | `4096` | Limit je Tool-Argument |
| `maxToolResultChars` | `8192` | Limit je Tool-Ergebnis |
| `contextOverflow` | `drop_oldest` | Älteste vollständige Turns entfernen; alternativ `summarize` oder `error` |
| `maxSummaryChars` | `2000` | Maximale Länge der automatischen Zusammenfassung |
| `chatProfile` | `auto` | `qwen35`, `qwen25`, `chatml`, `llama3`, `qwen3asr` explizit wählbar |
| `systemPrompt` | `You are a helpful assistant.` | Anweisung für den nächsten Prompt; höchstens 16.000 Zeichen |
| `reasoningMode` | `auto` | `off`/`on` bei Qwen3.5; andere Profile akzeptieren nur `auto` |
| `projectorPath` | `""` | Passenden `mmproj` für Bild/Audio laden |

Qwen3.5-2B kennt laut [Modellkarte](https://huggingface.co/Qwen/Qwen3.5-2B)
einen Thinking-Schalter. Eigene Stufen wie „niedrig“, „mittel“ und „hoch“
sind für dieses Modell nicht ausgewiesen und werden deshalb nicht angeboten.
Die Tokenrate misst die Dekodierung nach dem ersten Token; sie zieht dessen
Vorlaufzeit von der Gesamtzeit ab. Bei nur einem Ausgabetoken wird die gesamte
Antwortzeit verwendet.

Bei reinen Textturns verwendet MiniLLM passende Präfixe im KV-Zustand erneut.
Bei Qwen3.5 auf der GPU speichert die Engine zusätzlich bis zu vier
Wiederaufsetzpunkte für den rekurrenten Zustand. Bild- und Audioverläufe werden vollständig erneut
evaluiert. Die Kontextstrategie entfernt alte Turns erst, wenn der neue
Prompt nicht mehr passt. Beim CPU-Prefill werden quantisierte Zeilen für
mehrere Tokens gemeinsam dekodiert. Die Batchgröße ist zusätzlich auf
`131072 / embedding_length` begrenzt, um den Aktivierungsspeicher zu begrenzen.
`threads` wirkt auch auf CPU-Projektionen bei teilweiser GPU-Auslagerung.
Der Windows-Build nutzt den nebenläufigen MiniLang-Garbage-Collector
(`--gc-concurrent --gc-limit 256m`). Die CLI- und GUI-Builds reservieren
24 GiB virtuellen Heap für große GGUF-Dateien.
Tool-Parameter können `string`, `number`, `integer`,
`boolean`, `object` oder `array` sein. Namen, Typen, Pflichtparameter,
Duplikate und Größen werden vor dem Handler geprüft. Tool-Ergebnisse dürfen
keine Strukturmarker enthalten. Die Tool-Call-Parser unterstützen `qwen35`,
`qwen25`, `llama3` und `chatml`. Ob ein geladenes Modell einen Tool Call
erzeugt, hängt vom Modell und Prompt ab.

## Modelle und Tests

Der Windows-GPU-Test lädt Qwen3.5-2B-Q4_K_M, SHA-256
`57a1085840f497d764a7fc5d346922dbde961efb54cc792ea81d694fd846a1d8`,
aus [bartowskis Repository](https://huggingface.co/bartowski/Qwen_Qwen3.5-2B-GGUF/blob/main/Qwen_Qwen3.5-2B-Q4_K_M.gguf)
(Revision `7d26695454df6de5fbcce2e58681e62dae06ce43`).

```powershell
.\scripts\windows\test.ps1
.\scripts\windows\test.ps1 -WithMedia
.\scripts\windows\test.ps1 -WithQwen3
.\scripts\windows\test.ps1 -Backend OpenCL -WithMedia
.\scripts\windows\test.ps1 -Backend CUDA -NvrtcBin 'C:\Pfad\zum\CUDA-12\bin'
```

Der Basistest prüft GPU-Platzierung, Agent-Streaming, Tool Calls,
Speichern/Laden, Zusammenfassung, Stop-Sequenzen, Timeout, Messwerte,
System-Prompt, Qwen3.5-Reasoning, JSON/XML, KV-Wiederverwendung und
Kontextkürzung. `-WithMedia` lädt zusätzlich den
[Qwen3.5-Bildprojektor](https://huggingface.co/bartowski/Qwen_Qwen3.5-2B-GGUF/blob/main/mmproj-Qwen_Qwen3.5-2B-bf16.gguf)
und [Qwen3-ASR-0.6B mit Audioprojektor](https://huggingface.co/ggml-org/Qwen3-ASR-0.6B-GGUF).
Das Testskript erzeugt das Bild eines roten Quadrats und eine kurze
Sprachdatei. Heruntergeladene Modelle und erzeugte Testdateien liegen im
ignorierten `build/`-Verzeichnis.
`-WithQwen3` testet zusätzlich [Qwen3-0.6B in Q5_0](https://huggingface.co/second-state/Qwen3-0.6B-GGUF/blob/main/Qwen3-0.6B-Q5_0.gguf).

```bash
bash scripts/linux/test.sh
MLLM_BACKEND=vulkan bash scripts/linux/test.sh
MLLM_BACKEND=vulkan MLLM_VULKAN_ALLOW_SOFTWARE=1 bash scripts/linux/test.sh
```

Die Linux-GPU-Tests akzeptieren optional sechs Pfade für Bildmodell,
Bildprojektor, Bild, ASR-Modell, Audioprojektor und Audiodatei. Mit MLLM_TEST_MODEL`nläuft zusätzlich der Decoder-Test für ein Qwen3.5-GGUF. Die Option
`MLLM_VULKAN_ALLOW_SOFTWARE=1` erlaubt einen Software-Vulkan-Treiber für Tests.
`build/linux-x64/llm_cpu_batch_smoke build/Qwen3-0.6B-Q5_0.gguf` prüft nach
dem CPU-Test zusätzlich einen echten GGUF-Lauf mit vier Workern.

Die Engine unterstützt Llama 3 mit GPT-2-BPE, Qwen3, Qwen3.5 und Qwen3-ASR.
Der GGUF-Loader liest Float32, Float16, BFloat16, Q4_0, Q4_1, Q5_0, Q5_1,
Q8_0, Q4_K, Q5_K und Q6_K. Der Bildpfad erwartet den Qwen3.5-Projektor,
die Transkription den Qwen3-ASR-Projektor. Beide Medienpfade sind in den
GPU-Builds für Windows und Linux verfügbar. Der Bildencoder skaliert auf
maximal 192 Pixel Kantenlänge. Der Audiodecoder verarbeitet bis zu 30 Sekunden
pro Datei mit den verfügbaren Systemcodecs.

Vulkan kopiert die quantisierten Matrizen über Staging-Puffer in lokalen
Gerätespeicher. Voll ausgelagerte Qwen3.5-, Qwen3-, Qwen3-ASR- und Llama-Decoder
verwenden einen GPU-Graphen, wenn die Kontextpuffer in den unterstützten
Gerätespeicher passen. Prompt-Batches, Attention und die Zwischenwerte des
Decoders bleiben dabei auf der GPU. Die CLI zeigt den gewählten Pfad beim
Start, die Library stellt ihn über `Session.executionBackend()` bereit.
KV-Cache, Temporärpuffer und Projektor brauchen zusätzlichen Speicher.
Ein Session-Handle braucht genau einen aktiven Aufrufer.

### Weitere Modell-Loader

Die Registry in `std/llm_loaders.ml` wird von der GGUF-Vorschau und der
Engine verwendet. Eine neue Modellfamilie erhält einen Eintrag in
`registered()` mit GGUF-Architektur, optionaler Variantenerkennung und
einer Funktion zum Laden des Decoders. Der Decoder stellt dieselben
Schnittstellen für Sessions und Gewichtstransfer bereit wie die vorhandenen
Modelle. Einträge können zusätzlich den GPU-Graphen und einen Bild- oder
Audioprojektor zuordnen. Referenztests für konkrete Hugging-Face-Dateien sind
in `std/llm_hub.ml` an die jeweilige Revision gebunden.

## Pakete

Nach dem Bau der CLI:

```powershell
.\scripts\windows\package.ps1
```

```bash
bash scripts/linux/package.sh                 # CPU-Build
MLLM_BACKEND=vulkan bash scripts/linux/package.sh  # Vulkan-Build
```

Die Archive unter `build/packages/` enthalten die jeweiligen Programme und
die MiniLLM-Lizenz. GGUF-Modelle und Projektoren werden separat bezogen.

Aktuelle Grenzen: Bild und Audio werden nur aus Dateien eingelesen;
Video, Audioausgabe und Bildgenerierung fehlen. Text-KV-Wiederverwendung
gilt nicht für multimodale Turns. Automatische Modell-Template-Erkennung
unterstützt die oben genannten Profile; andere Modelle benötigen ein
explizit passendes Profil und eine von der Engine unterstützte Architektur.
