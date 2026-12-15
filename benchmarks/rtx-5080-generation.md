# MiniLLM auf der RTX 5080 – lokale Bild- und Sprachgenerierung

Diese Messung dokumentiert den Ausgangsstand. Zum [Vergleich nach der Optimierung](rtx-5080-optimized.md).

**Für ein Standardbild bei 1024 × 1024 sind rund 65 Sekunden mit FLUX.3 und 82 Sekunden mit Stable Diffusion einzuplanen.** Bei den beiden längeren Sprachproben wartest du etwa 2,4 Sekunden je Sekunde Audio. Die größte Abweichung von veröffentlichten RTX-5080-Zeiten zeigt FLUX.3.

## Bilder

| Modell | Pixel | Schritte | Wartezeiten in s | Median in s | VRAM-Spitze in GiB |
|---|---:|---:|---:|---:|---:|
| FLUX.3 | 512 × 512 | 4 | 5,99 / 5,85 / 5,79 | **5,85** | 7,2 |
| FLUX.3 | 1024 × 1024 | 4 | 18,86 / 18,73 / 18,58 | **18,73** | 9,1 |
| FLUX.3 | 1024 × 1024 | 16 | 64,53 / 65,01 / 64,83 | **64,83** | 9,1 |
| SD 3.5 | 512 × 512 | 4 | 6,66 / 6,70 / 6,57 | **6,66** | 10,3 |
| SD 3.5 | 1024 × 1024 | 4 | 17,06 / 17,24 / 16,69 | **17,06** | 12,0 |
| SD 3.5 | 1024 × 1024 | 28 | 81,90 / 81,83 / 82,42 | **81,90** | 12,1 |
| SD 3.5 | 1024 × 1024 | 30 | 88,33 | – | 12,3 |

Bei den Standardläufen betrug die GPU-Auslastung im Median 100 % für FLUX.3 und 99 % für SD 3.5. Die Leistungsaufnahme lag im Median bei 319 bzw. 270 W. Die Wiederholungen der Standardbilder lagen jeweils weniger als eine Sekunde auseinander. Bei allen acht dreimal gemessenen Testfällen stimmten die Dateiprüfsummen innerhalb des jeweiligen Testfalls überein.

### Was eine RTX 5080 in anderen Laufzeiten erreicht

Die Referenzen stammen von anderen Rechnern mit derselben GPU. „Erstes Bild“ umfasst dort den ersten Auftrag in ComfyUI mit Laden der Gewichte. „Warm“ beschreibt weitere Aufträge in derselben Sitzung. Die MiniLLM-CLI startet für jeden Auftrag neu. Die Faktoren geben den Quotienten der Wartezeiten an. Sie sind keine zugesicherte Beschleunigung.

| Bildmodell bei 1024 × 1024 | MiniLLM | ComfyUI erstes Bild | Zeitfaktor | ComfyUI warm | Zeitfaktor |
|---|---:|---:|---:|---:|---:|
| FLUX.3 Image Klein, 16 Schritte | 64,83 s | 7,1 s | 9,1× | 4,04 s | 16,0× |
| SD 3.5 Medium, 30 Schritte | 88,33 s | 11,9 s | 7,4× | 8,9 s | 9,9× |

**FLUX.3** · [AI Hardware Zukan](https://ai-hardware-zukan.com/flux3-image-klein-vram-16gb/) verwendete Windows 11, denselben Treiber, ComfyUI 0.41.0, PyTorch 2.14 mit CUDA 13.0, Euler, CFG 1 und keine Prompt-Erweiterung. Die 4,04 s gelten für INT8 mit INT8-Textencoder. BF16 mit BF16-Textencoder erreichte 9,20 s. Selbst gegenüber dieser langsameren Variante braucht MiniLLM etwa das Siebenfache. GGUF Q4_0 und INT8 nutzen unterschiedliche Rechenverfahren. Die veröffentlichte Zeit allein für den INT8-Sampler betrug 2,91 s für alle 16 Schritte.

**SD 3.5** · [AI Hardware Zukan](https://ai-hardware-zukan.com/local-image-generation/) verwendete ComfyUI 0.37.1, PyTorch 2.14 mit CUDA 13.0, FP16, T5 FP8, Euler, CFG 4,5 und den Zeitplan `sgm_uniform`. Die 8,9 s sind der Median von fünf Folgeaufträgen. Der Vergleich passt bei Modell, Präzision, Auflösung und Schrittzahl gut. Die Zeitpläne und die Ausführung der positiven und negativen Konditionierung können sich unterscheiden. Für MiniLLM liegt bei 30 Schritten nur ein Zusatzlauf vor.

## Fish Audio Drama 3

| Eingabe | Audiolänge | Wartezeiten in s | Median in s | RTF | VRAM-Spitze in GiB |
|---|---:|---:|---:|---:|---:|
| „Hallo Welt.“ | 1,07 s | 12,15 / 6,17 / 6,16 | 6,17 | 5,78 | 13,5 |
| Deutscher Satz mit Leuchtturm | 5,57 s | 15,50 / 13,31 / 12,61 | 13,31 | 2,39 | 13,8 |
| Erweiterter Text | 10,96 s | 26,17 | – | 2,39 | 13,8 |

Für die beiden längeren Texte fällt pro Sekunde Ton ungefähr dieselbe Wartezeit an. Bei einer sehr kurzen Äußerung wie „Hallo Welt“ hat das Laden einen höheren Anteil. Alle drei Texte waren in den gespeicherten WAV-Dateien hörbar.

Die [RTX-5080-Messung des ComfyUI-Projekts für Drama 3](https://github.com/akashzeno/ComfyUI-FishAudioDrama3/blob/main/README.md) nennt für acht Sekunden Sprache rund zwölf Sekunden mit geladenem Modell. Das entspricht einem RTF von 1,5. Für Codec und Modell fallen einmalig rund 45 s je Sitzung an. Die Referenz nutzt FP8, CUDA Graphs und einen schnelleren Ausführungsmodus. Text, Stimme und Quantisierung unterscheiden sich. Bei einem RTF von 2,39 entsprächen acht Sekunden Audio in MiniLLM rund **19 s** einschließlich Laden. Das ist eine Schätzung zwischen den gemessenen Längen. Gegenüber der warmen Referenz dauert die Ausgabe damit ungefähr 1,6-mal so lange.

## Wo die Zeit bleibt

Um den Aufwand pro Bildschritt zu messen, habe ich je Modell den Median bei vier Schritten vom Median bei der Standardeinstellung abgezogen und durch die zusätzlichen Schritte geteilt. Bei 1024 × 1024 kostet ein weiterer Schritt **3,84 s bei FLUX.3** und **2,70 s bei SD 3.5**. Bei gleicher Schrittzahl ist SD schneller. Der Standardlauf von SD dauert länger, weil er zwölf zusätzliche Schritte ausführt.

Ein separater MiniLang-Diagnosebuild maß zusätzlich die Phasen für je ein Bild bei 1024 × 1024 mit vier Schritten. Die Zeitwerte laufen vom Eintritt in die Generierungsfunktion bis zum Speichern. Die Phasen schließen sich in der folgenden Tabelle gegenseitig aus.

| Phase in Sekunden | FLUX.3 | SD 3.5 |
|---|---:|---:|
| OpenCL initialisieren | 0,14 | 0,17 |
| Modelle öffnen, Prompt verarbeiten, Bildschritte vorbereiten | 1,69 | 3,42 |
| Erster Bildschritt mit Gewichtstransfer | 5,17 | 4,66 |
| Weitere drei Bildschritte zusammen | 11,49 | 8,06 |
| Bild dekodieren, PNG erzeugen, freigeben und speichern | 1,88 | 1,84 |
| **Gesamt im Diagnosebuild** | **20,36** | **18,16** |

**Ladezeit innerhalb dieser Phasen** · Für das Öffnen und Indizieren sowie das Lesen, Anlegen und Übertragen der im GPU-Cache gehaltenen Gewichte erfasste der Diagnosebuild insgesamt 2,56 s für FLUX.3 und 4,51 s für SD. Das umfasst auch Gewichte für Textencoder und Decoder. Die Schritte zwei bis vier benötigten keine weiteren dieser Transfers. Sie dauerten im Schnitt 3,83 s bzw. 2,69 s. Allein diese drei Schritte dauern bei FLUX.3 länger als das gesamte erste Referenzbild mit 16 Schritten.

**Sprachprofil** · Beim Satz mit 5,57 s Audio entstanden 120 Frames im ersten Versuch. Bis zum letzten Prompt-Token vergingen 6,44 s, danach 8,58 s für das letzte Token und die Frame-Erzeugung einschließlich der Vorschau. Die abschließende Dekodierung und das Speichern beanspruchten 0,38 s. In den insgesamt 15,39 s steckten 4,18 s für Index und zwischengespeicherte Gewichte sowie 5,88 s für die wiederholte Übertragung ausgewählter Experten einschließlich ihrer Lesezeit. Bei „Hallo Welt“ brauchte der Diagnosebuild 8,30 s, ebenfalls ohne Wiederholung. Warum der erste reguläre Kurzlauf besonders lange dauerte, lässt sich aus den verfügbaren Daten nicht eindeutig bestimmen.

**Messgrenze** · Der Diagnosebuild synchronisierte die GPU an Phasengrenzen und vor dem Messen einzelner Ladevorgänge. Damit zählt die vorherige GPU-Arbeit nicht zur Ladezeit. Gleichzeitig verringert die Synchronisation die Überlappung zwischen Lesen und Rechnen. Die Diagnosezeiten können daher über den normalen Laufzeiten liegen. Aus ihnen lässt sich keine exakte Einsparung durch einen Cache ableiten. Alle vier Diagnoseausgaben stimmten per SHA-256 mit den regulären Dateien überein.

## Was sich zuerst zu optimieren lohnt

1. Bei den **Bildschritten** entpacken [MiniLLMs lineare Projektionen](../std/llm_generation_compute.ml) Gewichte vor dem Matrixprodukt. Der [OpenCL-Kernel](../kernels/generation.cl) rechnet mit FP32 und `float4`. Hier würde ich zuerst Matrixprodukte und Attention separat messen und dann gemischte Präzision sowie direktes Rechnen mit gepackten Gewichten prüfen. Bei [SD](../std/llm_sd35.ml) kommen zwei nacheinander ausgeführte Vorhersagen für die positive und negative Konditionierung hinzu.
2. Für die **Sprachausgabe** überträgt [Drama 3](../std/llm_drama3.ml) in 20 Schichten wiederholt acht ausgewählte Experten je Projektion. Ein Cache für häufige Experten sowie überlappende Transfers sind angesichts der gemessenen Transferzeiten sinnvolle Tests.
3. Bei **wiederholten Anfragen** könnten ein wiederverwendeter GPU-Kontext und ausgewählte geladene Gewichte besonders kurzen Aufträgen helfen. Bei den langen Bildläufen bleibt selbst mit schon übertragenen Gewichten viel Rechenzeit pro Schritt.

## Vorgehen und Reproduktion

Gemessen am 15. Dezember 2026 unter Windows 11 Pro mit Ryzen 9 9900X, 61,6 GiB verfügbarem Systemspeicher und einer GeForce RTX 5080 mit 16 GB. Der Treiber 610.88 meldete 16.303 MiB Grafikspeicher und ein Leistungslimit von 360 W. MiniLLM nutzte für die Generierung den MiniLang-Code mit den OpenCL-Kernels aus [generation.cl](../kernels/generation.cl).

- Acht Testfälle liefen je dreimal in derselben abwechselnden Reihenfolge. Zwei Zusatzfälle für den Referenzvergleich liefen separat. Jede Messung umfasst einen frischen CLI-Prozess bis zu seinem Ende, einschließlich Initialisierung, Gewichten, Generierung und Speichern. Download und Kompilieren liegen außerhalb der Messung. Die Dateicaches von Windows und der Kernelcache des Treibers blieben aktiv.
- Alle Bilder entstanden einzeln mit Seed 42 und demselben Prompt „A red and white lighthouse on a rocky coast at sunset, sky reflected in the water, oil painting“. Die Vier-Schritt-Läufe messen die Geschwindigkeit bei reduzierter Arbeit. Sie liefern keine Aussage über gleichwertige Bildqualität.
- FLUX.3 Image Klein nutzte GGUF Q4_0, Qwen3-VL 4B Q4_K_M und die FLUX.2-VAE. SD 3.5 Medium nutzte FP16 mit den mitgelieferten CLIP-Encodern und T5 in FP8. Drama 3 nutzte das GGUF mit 8-Bit-Backbone, Q2_K-Experten und 20 Schichten mit Expertentransfer aus dem Hauptspeicher.
- Bei der Sprachausgabe zählt die volle WAV-Länge einschließlich Pausen. Der Echtzeitfaktor (RTF) ist die Wartezeit geteilt durch die Audiolänge. Ein Wert von 2 bedeutet zwei Sekunden Rechenzeit für eine Sekunde Audio. Abweichende Texte, Stimmen und Seeds können die Länge und die Zahl der Generierungsversuche ändern.
- `nvidia-smi` erfasste etwa alle 500 ms die gesamte GPU einschließlich Desktop und anderer Programme. Schon vor dem ersten Lauf waren rund 2,7 GiB belegt. Speicherwerte sind beobachtete Höchststände, kurze Spitzen können fehlen. Die GPU-Auslastung gibt an, wie oft die Karte beschäftigt war. Sie sagt wenig über die Effizienz einzelner Rechenoperationen aus.

Mit dem vorhandenen GPU-Build und den lokal installierten Gewichten lassen sich die Läufe aus dem Projektordner wiederholen.

```powershell
./scripts/windows/benchmark-generators.ps1
./scripts/windows/benchmark-generators.ps1 -ReferenceCases -Model drama3 -Repeats 1
./scripts/windows/benchmark-generators.ps1 -ReferenceCases -Model sd35 -Repeats 1
```

Das [Messskript](../scripts/windows/benchmark-generators.ps1) legt pro Aufruf einen neuen Ordner unter `build/benchmark-*` mit den Ausgaben, `system.json`, `runs.csv`, `summary.csv` und bei verfügbarem NVIDIA-Werkzeug `gpu.csv` an. Die [Einzelmessungen](rtx-5080-runs.csv) enthalten Prompts, Seeds, Laufzeiten und SHA-256-Prüfsummen. Der SHA-256-Wert des gemessenen Programms lautet `EB840F810FCDB5E0EAD1E3483003EADC67649701C84BFABC991C685349F02589`.
