# FLUX.3 Image Klein mit INT8 auf der RTX 5080

15. Dezember 2026 · Windows 11 Pro · RTX 5080 mit 16 GB · Treiber 610.88 · Ryzen 9 9900X · 61,6 GiB nutzbarer Arbeitsspeicher

## Zeiten für 1024 × 1024 Pixel und 16 Schritte

| Konfiguration | Erstes Bild der Serie | Weitere Bilder, Median | Anzahl der Folgebilder |
|---|---:|---:|---:|
| MiniLLM `flux3` mit Q4_0 und FP16 | 11,66 s | 9,42 s | 3 |
| MiniLLM `flux3-int8` mit Q8_0 und INT8 | **7,98 s** | **4,42 s** | 9 |
| [ComfyUI mit INT8-ConvRot laut AI Hardware Zukan](https://ai-hardware-zukan.com/flux3-image-klein-vram-16gb/) | 7,10 s | 4,04 s | externe Messung |

Mit geladenem Modell sank die Wartezeit von 9,422 auf 4,421 Sekunden. Das spart **53,1 %** und entspricht dem **2,13-Fachen** des bisherigen Durchsatzes. Zum externen Wert fehlen 0,381 Sekunden bzw. 9,4 %. Die neun Folgebilder lagen zwischen 4,390 und 4,438 Sekunden. Die 4,04 Sekunden wurden in keinem Durchlauf erreicht.

Ein einzelner Aufruf von `flux3-int8` einschließlich Prozessstart, Laden, Bildberechnung, PNG-Ausgabe und Prozessende brauchte 7,34 / 8,04 / 8,30 Sekunden. Der Median betrug **8,04 Sekunden**. Der erste Aufruf auf einem neuen Rechner kann durch Treiberkompilierung und Dateizugriffe länger dauern.

## Vergleichsbedingungen

- Der [Benchmark](../scripts/windows/benchmark-flux-int8.ps1) startet je Serie einen neuen Prozess. MiniLLM berechnet vier Bilder nacheinander mit demselben Prompt und den Seeds 42 bis 45. Der CLI-Timer misst vom Start jeder Anfrage bis zur fertig gespeicherten Datei. Die folgenden drei Bilder verwenden Gewichte und Textkodierung erneut. In der GUI gilt das bei unverändertem Modell, Prompt und Format für bis zu 60 Sekunden Leerlauf.
- Drei INT8-Serien, eine Serie mit dem bisherigen Modell und drei INT8-Einzelaufrufe ergeben [19 Messwerte mit SHA-256](rtx-5080-flux-int8.csv). Treiber- und Dateisystemcaches blieben aktiv. Die CLI hatte SHA-256 `7E23FA5A5546E9352CF178E5B00F983F3B446887E54E5FE2A095C8F2C719FF6A`.
- Die externe Messung verwendet die [INT8-ConvRot-Modelle von Black Forest Labs](https://huggingface.co/black-forest-labs/flux-3-image-klein-comfy) für Bildmodell und Textencoder ohne automatische Prompterweiterung. Der Zugriff auf diese Gewichte erfordert eine Freigabe. MiniLLM lädt stattdessen den [öffentlichen Q8_0-Checkpoint](https://huggingface.co/leejet/flux-3-image-klein-GGUF) und denselben Qwen3-VL-Textencoder in Q4_K_M sowie denselben VAE wie `flux3`. Rechenwege, Gewichte und Messgrenzen unterscheiden sich.
- Die GPU-Speicherbelegung einschließlich Desktop erreichte bei Stichproben mit `nvidia-smi` im Abstand von etwa 0,5 Sekunden 11.440 MiB bei INT8 und etwa 9.456 MiB bei Q4_0. Das sind beobachtete Werte für diese Auflösung, keine Mindestanforderungen.

## Was MiniLLM berechnet

[MiniLang](../std/llm_image_int8.ml) konvertiert die Q8_0-Blöcke beim ersten Einsatz jeder Projektionsmatrix in vorzeichenbehaftete Bytes mit einem FP32-Skalierungsfaktor je Ausgabekanal. Pro Token wird ein eigener Skalierungsfaktor bestimmt. Die [GPU-Kernels](../kernels/generation.cl) führen für die sechs Projektionen pro Transformerblock INT8-Matrixprodukte mit INT32-Akkumulation aus. Query, Key, Value und die erste Feedforward-Projektion teilen sich eine Quantisierung. Die Implementierung kombiniert zudem SwiGLU mit der Projektion sowie Normalisierung, Rotation und Anordnung der Attention-Eingaben. Attention und Decoder verwenden weiterhin gemischte Präzision.

Ein zusätzlicher Kontrolllauf mit denselben Q8_0-Gewichten und dem bisherigen FP16-Rechenweg in einem separaten Testbuild benötigte 14,11 Sekunden für das erste und 10,17 Sekunden für das zweite Bild. Dieser Einzelversuch dient der Einordnung. Die gemessene Gesamtbeschleunigung umfasst die weiteren Kernel-Optimierungen.

## Prüfung und Grenzen

Die [Rechentests](../tests/llm_flux_int8.ml) ergaben für die exakt darstellbaren Testdaten bei Matrixprodukt und SwiGLU keine Abweichung zur FP32-Rechnung. Die größte absolute Differenz gegenüber den separaten Rechenoperationen betrug 0,000259 bei der FLUX-Attention und 0,000189 bei der Decoder-Attention.

Bei identischen Seeds lieferten die Wiederholungen derselben Variante dieselben PNG-Dateien. Die vier Seeds erzeugten vier verschiedene Bilder. Der [Serientest](../scripts/windows/test-image-series.ps1) verglich zusätzlich das zweite Bild einer rechteckigen Serie mit einer separaten Anfrage desselben Seeds. Alle vier PNG-Dateien der Standardvariante stimmten mit der [vorherigen Messung](rtx-5080-image-series.csv) überein. Zwischen den Modellvarianten können sich Motive und Details auch bei gleichem Seed unterscheiden. Die Zeitmessung belegt keine allgemeine Gleichwertigkeit der Bildqualität.

## Nachmessen

```powershell
.\scripts\windows\setup-generators.ps1 -Model flux3
.\scripts\windows\setup-generators.ps1 -Model flux3-int8
.\scripts\windows\benchmark-flux-int8.ps1
.\scripts\windows\test-image-series.ps1 -Model flux3-int8
.\scripts\windows\test-generators.ps1 -Model flux3-int8
```
