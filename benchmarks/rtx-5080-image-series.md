# Bildgenerierung auf der RTX 5080 mit und ohne geladenes Modell

15. Dezember 2026 · Windows 11 Pro · RTX 5080 mit 16 GB · Treiber 610.88 · Ryzen 9 9900X · 61,6 GiB nutzbarer Arbeitsspeicher

## Messwerte für 1024 × 1024 Pixel

| Modell | Schritte | [Bisher einzeln](rtx-5080-optimized.md) | Jetzt einzeln | Erstes Bild der Serie | Weitere Bilder, Median | Referenz erstes / weiteres Bild |
|---|---:|---:|---:|---:|---:|---:|
| [FLUX.3 Image Klein](https://ai-hardware-zukan.com/flux3-image-klein-vram-16gb/) | 16 | 12,05 s | 11,49 s | 11,42 s | **9,31 s** | 7,10 / 4,04 s |
| SD 3.5 Medium | 28 | 15,74 s | 15,14 s | – | – | – |
| [SD 3.5 Medium](https://ai-hardware-zukan.com/local-image-generation/) | 30 | 16,99 s | 15,91 s | 16,11 s | **11,22 s** | 11,90 / 8,90 s |

Einzeln startete jedes Bild in einem eigenen Prozess. Die Stoppuhr erfasste den gesamten Aufruf bis zum Prozessende einschließlich Modellladen und Speichern. Die Mediane aus drei abwechselnden Durchläufen sanken bei FLUX um 4,7 % und bei SD mit 28 Schritten um 3,8 %. Für SD mit 30 Schritten liegt pro Version nur eine Einzelmessung vor. Dateisystem- und Treibercaches blieben aktiv. Hintergrundlast kann die Zeiten beeinflussen.

Bei den Serien lief je ein Prozess mit vier Bildern und den Seeds 42 bis 45. Der interne Timer umfasst den jeweiligen Auftrag bis zur fertig gespeicherten PNG-Datei. Prozessstart und Aufräumen am Ende entfallen. Die letzte lokale Spalte enthält den Median der Bilder zwei bis vier. Jedes Bild durchlief alle Schritte. Modell, Auflösung und Prompt blieben gleich. [Alle 15 Messungen mit SHA-256](rtx-5080-image-series.csv)

Die verlinkten Referenzen von AI Hardware Zukan stammen aus ComfyUI auf einem anderen System. Für FLUX wurde dort INT8 mit INT8-Textencoder ohne Prompterweiterung verwendet. Mit BF16 für beide Komponenten berichtet dieselbe Quelle 9,20 s für ein weiteres Bild. MiniLLM lädt GGUF Q4_0 und Qwen3-VL Q4_K_M und rechnet auf dieser Karte mit FP16-Eingaben und FP32-Akkumulation. SD nutzt das Medium-Modell mit FP16 und skaliertem FP8 für T5. Messgrenzen, Modellformate und Ladeverfahren unterscheiden sich. Die schnelleren Referenzzeiten bleiben unerreicht.

## Änderungen und Genauigkeit

- Die Bild-Attention verarbeitet 128 Schlüssel pro Block. Die GPU verarbeitet aufeinanderfolgende Zeilen mit denselben Gewichten. Bei SD teilt ein Kernel die QKV-Projektion auf und normalisiert Query und Key.
- Der VAE-Decoder packt Faltungsdaten direkt für die Tensor Cores und verteilt die Gruppennormalisierung auf mehrere Arbeitsgruppen.
- Eine MiniLang-Sitzung kann auf Geräten mit mindestens 12 GiB gemeldetem Speicher die Gewichte und die Textkodierung für weitere Varianten behalten. In der GUI endet die Wiederverwendung nach 60 Sekunden Leerlauf, beim Wechsel von Prompt, Auflösung oder Modell sowie vor dem Chat. Die CLI unterstützt dafür `--count`.
- Die erste PNG-Datei beider Serien stimmt bytegenau mit der jeweiligen Einzelmessung für Seed 42 überein. Alle vier Seeds ergaben pro Modell unterschiedliche Bilder. [Der Serientest](../scripts/windows/test-image-series.ps1) prüft zusätzlich Seed 42 als zweites Bild nach Seed 41 mit einem rechteckigen Format.

Die folgende Tabelle vergleicht die RGB-Kanalwerte von Seed 42 mit der vorigen optimierten Version. Rundung kann bei der Diffusion einzelne Details verändern. Das Ergebnis gilt für den getesteten Prompt.

| Fall | Mittlere absolute Abweichung auf 0–255 | Maximum | Anteil über 3 |
|---|---:|---:|---:|
| FLUX 16 | 0,019 | 2 | 0 % |
| SD 28 | 0,147 | 132 | 0,185 % |
| SD 30 | 0,133 | 33 | 0,293 % |

## Zweite Grafikkarte

Die integrierte AMD Radeon des Ryzen 9 9900X lief über OpenCL mit FP32. Ihr Treiber meldete das Gerät als `gfx1036` und 37.078 MiB gemeinsamen Speicher einschließlich System-RAM. Ein Problem bei der Kompilierung der Positionskodierung auf diesem Treiber wurde behoben.

Die folgenden Einzelaufrufe nutzten auf beiden Karten denselben Prompt, Seed 42, 256 × 256 Pixel und vier Schritte. Die AMD-Tests liefen teils parallel zu anderen Prüfungen auf dem Rechner. Für AMD FLUX wurde der Zwischenbuild vor der letzten Änderung der NVIDIA-Matrixberechnung genutzt.

| Modell | RTX 5080 | Integrierte AMD Radeon |
|---|---:|---:|
| FLUX.3 Klein | 2,48 s | 97,87 s |
| SD 3.5 Medium | 5,62 s | 83,99 s |

FLUX zeigte auf beiden Karten einen erkennbaren Leuchtturm. SD zeigte bei diesen kleinen Testeinstellungen auf beiden Karten horizontale Streifen, auch im erzwungenen FP32-Modus auf der 5080. Der SD-Test belegt damit nur, dass die Ausführung bis zur fertigen PNG-Datei funktioniert. Für die Radeon wurden weder 1024² noch Audio getestet. Die kleinen Fälle erlauben keine Hochrechnung auf eine separate Radeon-Grafikkarte.

## Nachmessen

Die Messungen verwendeten MiniLLCli mit SHA-256 `E2F153C0A84DBB5DD10459B79AB2F763792257823468277639FA5F99A3224A14`. Die folgenden Befehle erzeugen jeweils eine Serie im aktuellen Ordner. Für einen Einzelaufruf `--count 4` weglassen, einen freien Ausgabepfad wählen und den Aufruf mit `Measure-Command` messen. Die Standardeinstellung für SD liegt bei 28 Schritten.

```powershell
$cli = '.\build\windows-x64\MiniLLCli.exe'
$text = 'A red and white lighthouse on a rocky coast at sunset, sky reflected in the water, oil painting'
& $cli --check-generators
& $cli --generate flux3 --prompt $text --seed 42 --width 1024 --height 1024 --steps 16 --count 4 --output flux.png
& $cli --generate sd35 --prompt $text --seed 42 --width 1024 --height 1024 --steps 30 --count 4 --output sd.png
```
