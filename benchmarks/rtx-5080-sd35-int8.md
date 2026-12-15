# Stable Diffusion 3.5 Medium mit INT8 auf der RTX 5080

Messung vom 15. Dezember 2026 unter Windows 11 mit einer GeForce RTX 5080 (16 GB, Treiber 610.88) und einem Ryzen 9 9900X. Alle Bilder haben 1024 × 1024 Pixel. Beide MiniLLM-Varianten verwenden denselben Checkpoint, Euler und CFG 4,5.

| Variante | Schritte | Erstes Bild der Serie | Folgebild, Median | Anzahl Folgebilder |
| --- | ---: | ---: | ---: | ---: |
| MiniLLM `sd35` | 28 | 13,84 s | 10,44 s | 3 |
| MiniLLM `sd35-int8` | 28 | **10,08 s** | **6,58 s** | 3 |
| MiniLLM `sd35` | 30 | 14,55 s | 11,16 s | 3 |
| MiniLLM `sd35-int8` | 30 | **10,63 s** | **7,03 s** | 9 |
| [ComfyUI laut AI Hardware Zukan](https://ai-hardware-zukan.com/local-image-generation/) | 30 | 11,90 s | 8,90 s | externe Messung |

Mit 30 Schritten sinkt die Wartezeit für ein Folgebild in MiniLLM um **37,0 %**. Die neun INT8-Folgebilder lagen zwischen 7,016 s und 7,047 s. Die externe Messung verwendet FP16 für das Bildmodell und FP8 für T5. Unterschiede bei Präzision, Zeitmessung und Ausführungsumgebung begrenzen die Vergleichbarkeit.

### Vier Sekunden mit weniger Schritten

Eine zusätzliche Serie mit 16 Schritten bei gleicher Auflösung und gleichem Prompt brauchte **7,34 s** für das erste Bild und **3,94 s** im Median für die drei Folgebilder. Die kürzere Rechnung kann Motiv und Details verändern. Der Standard bleibt bei 28 Schritten. Die Zeitersparnis von 37 % oben beruht ausschließlich auf dem Vergleich mit gleicher Schrittzahl.

## Messung

- Der [Benchmark](../scripts/windows/benchmark-image-int8.ps1) startet je Serie einen Prozess. Der erste Wert umfasst die Modellinitialisierung, die Textkodierung und die Berechnung bis zum gespeicherten PNG. Bei Folgebildern bleiben Modell, Prompt und Format gleich. Die Seeds steigen von 42 bis 45. Treiber- und Dateisystemcaches blieben aktiv.
- Mit 30 Schritten liefen drei INT8-Serien, mit 28 Schritten eine. Die Standardvariante lief bei beiden Schrittzahlen jeweils eine Serie. Vor den Änderungen erzeugte eine Kontrollversion dieselben acht Standardbilder mit identischen SHA-256-Prüfsummen.
- Ein separater Einzelaufruf mit Prozessstart und -ende brauchte mit INT8 bei 28 Schritten 10,28 s und bei 30 Schritten im Median 10,82 s (10,82 / 10,74 / 11,20 s). Die [32 Einzelmessungen](rtx-5080-sd35-int8.csv) enthalten Modus, Seed, Zeit und Prüfsumme. Die CLI hatte SHA-256 `54367350CD5769B24A73DF6EB3CE4D9E0DC376604A81A248972B08AAA665CB62`.
- Bei Stichproben mit `nvidia-smi` alle 0,5 Sekunden erreichten beide Varianten einschließlich Desktop kurzzeitig 12.571 MiB. Während der Folgebilder lagen die Werte typischerweise bei 9.831 MiB für INT8 und 11.071 MiB für Standard. Der niedrigere laufende Bedarf garantiert keine entsprechend niedrigere Startanforderung.
- Der Prompt lautete „A red and white lighthouse on a rocky coast at sunset, sky reflected in the water, oil painting“.

## Implementierung und Bildvergleich

[MiniLang](../std/llm_image_int8.ml) quantisiert beim ersten Zugriff die FP16-Projektionsmatrizen der [SD-Transformerblöcke](../std/llm_sd35.ml). Die Gewichte erhalten einen Skalierungsfaktor pro Ausgabekanal, die Aktivierungen einen pro Token. Die [OpenCL-Kernels](../kernels/generation.cl) führen auf NVIDIA Tensor Cores vorzeichenbehaftete INT8-Matrixprodukte mit INT32-Akkumulation aus. Bias und Skalierung bleiben FP32. Eine Projektion berechnet direkt die GELU-Aktivierung. Ein weiterer Kernel normalisiert und ordnet die Attention-Eingaben für Text und Bild gemeinsam an. Die Textencoder, die Modulation und die Ausgabeprojektion behalten ihre bisherige Präzision.

Die [GPU-Tests](../tests/llm_flux_int8.ml) ergaben für exakt darstellbare Testwerte bei Matrixprodukt, Bias und GELU keine Abweichung zur FP32-Rechnung. Die zusammengefasste Aufbereitung der Attention-Daten stimmte auch bei einer unvollständigen Kachel und beim Wechsel von Text zu Bild bytegenau mit den Einzeloperationen überein. Bei 336 × 272 Pixeln lieferte das zweite Bild der Serie dasselbe PNG wie der Einzelaufruf mit gleichem Seed.

Bei wiederholten INT8-Läufen mit 30 Schritten und gleichem Seed stimmten die PNG-Dateien bytegenau überein. Zwischen Standard und INT8 änderten sich Bilddetails, bei Seed 45 etwa die Form des Leuchtturms und die Nebengebäude. Die mittlere absolute Abweichung pro RGB-Kanal bei 30 Schritten betrug für die Seeds 42 bis 45 jeweils 10,25 / 6,10 / 12,22 / 18,25 auf einer Skala von 0 bis 255. Diese Werte zeigen Pixelunterschiede. Für eine allgemeine Aussage über die Bildqualität reicht ein einzelnes Motiv nicht aus.

## Reproduzieren

Eine kompatible NVIDIA-GPU ab Compute Capability 8.0 mit OpenCL-Treiber und ausreichend freiem Speicher ist erforderlich. Das Setup prüft die vorhandenen SD-Dateien.

```powershell
.\scripts\windows\setup-generators.ps1 -Model sd35-int8
.\scripts\windows\benchmark-image-int8.ps1 -Model sd35 -Steps 30 -Rounds 3 -OutputDirectory build/final30
.\scripts\windows\benchmark-image-int8.ps1 -Model sd35 -Steps 28 -Rounds 1 -OutputDirectory build/final28
.\build\windows-x64\MiniLLCli.exe --generate sd35-int8 --steps 16 --prompt "A red and white lighthouse on a rocky coast at sunset, sky reflected in the water, oil painting" --width 1024 --height 1024 --seed 42 --count 4 --output build/sd35-int8-r1-c4.png
.\scripts\windows\test-image-series.ps1 -Model sd35-int8
.\scripts\windows\test-generators.ps1 -Model sd35-int8
```

Für die Messungen müssen die beiden Ausgabeverzeichnisse neu sein.
