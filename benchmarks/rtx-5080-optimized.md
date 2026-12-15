# MiniLLM auf der RTX 5080 nach der Optimierung

Windows 11 Pro · RTX 5080 mit 16 GB · Treiber 610.88 · Ryzen 9 9900X · 15. Dezember 2026

## Wartezeit bis zur fertigen Datei

Jeder Auftrag startet in einem neuen Prozess. Gemessen wurde vom CLI-Aufruf bis zum Prozessende einschließlich Laden, Rechnen und Speichern. Die beiden Spalten mit den Laufzeiten zeigen den Median von drei Durchläufen je Testfall. Der Faktor ist die alte Zeit geteilt durch die neue. Die Prozentangabe beschreibt die eingesparte Wartezeit.

| Aufgabe | Vorher in s | Jetzt in s | Faktor | Zeit gespart | Neue Einzelzeiten in s |
|---|---:|---:|---:|---:|---|
| FLUX.3 Klein · 1024² · 16 Schritte | 64,83 | **12,05** | 5,38× | 81,4 % | 12,91 / 12,02 / 12,05 |
| SD 3.5 Medium · 1024² · 28 Schritte | 81,90 | **15,74** | 5,20× | 80,8 % | 16,97 / 15,67 / 15,74 |
| Drama 3 · 5,57 s Sprache | 13,31 | **10,53** | 1,26× | 20,9 % | 13,48 / 10,19 / 10,53 |
| FLUX.3 · 512² · 4 Schritte | 5,85 | **2,81** | 2,08× | 52,0 % | 2,78 / 3,66 / 2,81 |
| SD 3.5 · 512² · 4 Schritte | 6,66 | **4,59** | 1,45× | 31,1 % | 4,59 / 6,00 / 4,39 |
| FLUX.3 · 1024² · 4 Schritte | 18,73 | **5,11** | 3,67× | 72,7 % | 5,44 / 4,98 / 5,11 |
| SD 3.5 · 1024² · 4 Schritte | 17,06 | **7,92** | 2,15× | 53,6 % | 8,09 / 6,39 / 7,92 |
| Drama 3 · 1,07 s Sprache | 6,17 | **5,53** | 1,12× | 10,4 % | 5,53 / 6,06 / 4,99 |
| SD 3.5 · 1024² · 30 Schritte ¹ | 88,33 | **16,99** | 5,20× | 80,8 % | 16,99 |
| Drama 3 · 10,96 s Sprache ¹ | 26,17 | **16,42** | 1,59× | 37,3 % | 16,42 |

¹ Für die beiden zusätzlichen Vergleichsfälle liegt je eine Messung pro Version vor. Alle übrigen Fälle liefen abwechselnd in drei Runden. Die Vergleiche nutzen dieselben lokalen Gewichte, Seeds, Prompts und Auflösungen. Bei der Sprache blieben 20 ausgelagerte Schichten eingestellt. Dateisystem- und Treibercaches waren aktiv. Die Reihen liefen nacheinander, daher können Hintergrundlast und Caches insbesondere bei kurzen Aufträgen das Ergebnis beeinflussen.

## Was schneller wurde

- Die Bildmodelle nutzen auf der 5080 Tensor Cores für große Matrixprodukte und die unmaskierte Bild-Attention. MiniLang wählt die Rechenoperationen und verwaltet Speicher, Modell und Ablauf. Der OpenCL-Treiber kompiliert die GPU-Kernels mit NVIDIA-PTX. Die Gewichte bleiben im ursprünglichen Dateiformat. Die Rechenblöcke nutzen FP16-Eingaben und FP32-Akkumulatoren. Die Attention verarbeitet die Schlüssel in Blöcken von 32 und aktualisiert das Softmax-Ergebnis fortlaufend.
- Aus der Differenz zwischen vier Schritten und der Standardeinstellung ergeben sich bei 1024 × 1024 rund **0,58 s pro zusätzlichem FLUX-Schritt** und **0,33 s pro zusätzlichem SD-Schritt**. Vorher waren es 3,84 bzw. 2,70 s. Die Differenzmethode ist eine Näherung.
- Drama 3 lädt für den Sprachausgang nur die verwendeten Zeilen der großen Vokabulartabellen, überträgt die drei Projektionen gemeinsam und behält auf dieser GPU bis zu 1.536 Experten innerhalb des Auftrags. Für den Satz mit 5,57 s Audio beträgt der neue Echtzeitfaktor 1,89. Für 10,96 s Audio beträgt er 1,50. Werte über 1 bedeuten, dass die Erzeugung länger als die Wiedergabe dauert.
- Für alle drei Modelle dient ein wiederverwendeter 32-MiB-Puffer zur Übertragung der Gewichte.

## GPU-Speicher und Auslastung

| Fall | Spitze vorher in GiB | Spitze jetzt in GiB | Auslastung jetzt, Median |
|---|---:|---:|---:|
| FLUX.3 Klein · 1024² · 16 Schritte | 9,1 | 9,1 | 99 % |
| SD 3.5 Medium · 1024² · 28 Schritte | 12,1 | 12,3 | 98 % |
| Drama 3 · 5,57 s Sprache | 13,8 | 14,3 | 46 % |

Die Stichproben von `nvidia-smi` erfolgten etwa zweimal pro Sekunde und umfassen die gesamte GPU inklusive Desktop. Spitzen zwischen den Messzeitpunkten können fehlen. Der Expertencache beansprucht im Standardlauf bis zu 1.512 MiB. Die kleineren Vokabulartabellen gleichen einen Teil davon aus.

## Vergleich der Ausgaben

Für die Bilder sind die absoluten Differenzen der dekodierten RGB-Kanalwerte zum ursprünglichen FP32-Lauf angegeben. MAE ist die mittlere absolute Abweichung, RMSE der quadratische Mittelwert der Fehler. Die Skala reicht pro Kanal von 0 bis 255. Lokale Abweichungen können deutlich größer ausfallen als der Mittelwert.

| Aufgabe | MAE | RMSE | Anteil mit Differenz über 3 | Maximum |
|---|---:|---:|---:|---:|
| FLUX.3 Klein · 1024² · 16 Schritte | 0,034 | 0,197 | 0,0124 % | 11 |
| SD 3.5 Medium · 1024² · 28 Schritte | 0,234 | 1,206 | 0,3961 % | 179 |
| FLUX.3 · 512² · 4 Schritte | 0,138 | 0,436 | 0,1334 % | 15 |
| SD 3.5 · 512² · 4 Schritte | 0,680 | 2,337 | 3,0821 % | 130 |
| FLUX.3 · 1024² · 4 Schritte | 0,076 | 0,279 | 0,0035 % | 9 |
| SD 3.5 · 1024² · 4 Schritte | 0,065 | 0,256 | 0,0003 % | 4 |
| SD 3.5 · 1024² · 30 Schritte ¹ | 0,505 | 2,318 | 1,8321 % | 154 |

7 von 7 WAV-Dateien stimmten bytegleich mit der Ausgangsversion überein. Die gemessenen Bilddifferenzen gelten für den verwendeten Prompt mit Seed 42. Das ist kein allgemeiner Qualitätstest. Mit `MINILLM_GENERATION_FP32=1` vor dem Programmstart lässt sich die bisherige Bildarithmetik erzwingen.

## Einordnung der Referenzwerte

[AI Hardware Zukan für FLUX.3](https://ai-hardware-zukan.com/flux3-image-klein-vram-16gb/) berichtet für 16 Schritte mit INT8 von 7,1 s beim ersten Bild und 4,04 s bei geladenen Gewichten. Für [SD 3.5 Medium](https://ai-hardware-zukan.com/local-image-generation/) mit 30 Schritten waren es 11,9 s bzw. 8,9 s. [ComfyUI-FishAudioDrama3](https://github.com/akashzeno/ComfyUI-FishAudioDrama3/blob/main/README.md) nennt rund 12 s für 8 s Sprache bei geladenem Modell. Die Bildmessungen liegen weiter über diesen Zeiten. Zahlen aus anderen Programmen mit abweichenden Gewichtsformaten und Ladeverfahren dienen als Orientierung.

## Nachvollziehen

Das [Messskript](../scripts/windows/benchmark-generators.ps1) und die [Befehle der Ausgangsmessung](rtx-5080-generation.md#vorgehen-und-reproduktion) erzeugen die Messreihe. Für die Vergleichswerte siehe die [alten](rtx-5080-runs.csv) und [neuen Einzelmessungen](rtx-5080-optimized-runs.csv). Der SHA-256-Wert der neuen CLI ist `BA375AEFFD5DDB333115A0CD839363DE275F643292EC3E9E24A9070117AC0091`.
