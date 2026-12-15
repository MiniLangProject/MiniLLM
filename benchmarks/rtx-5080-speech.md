# Fish Audio Drama 3 auf der RTX 5080

Windows 11 Pro · RTX 5080 mit 16 GB · Treiber 610.88 · Ryzen 9 9900X · 15. Dezember 2026

Die Windows-App spielt Drama 3 mit **Live vorlesen** während der Erzeugung ab. Über die CLI aktiviert `--play` die Wiedergabe.

## Zeit bis zum ersten Audioblock

| Aufnahme | Erste Anfrage mit Laden | Erster Block bei geladenem Modell | Fertige WAV bei geladenem Modell |
|---|---:|---:|---:|
| 1,07 s | 2,844 s | **0,422 s** | 0,891 s |
| 5,57 s | 3,313 s | **0,875 s** | 4,156 s |
| 10,96 s | 3,828 s | **1,016 s** | 7,265 s |

Die beiden rechten Spalten zeigen die Mediane aus je drei Folgeanfragen. Pro Text gab es eine erste Anfrage mit Modellaufbau. Gemessen wurde bis zur Übergabe des ersten PCM-Blocks an einen Testempfänger. Die zusätzliche Verzögerung vom Audiotreiber bis zum Lautsprecher hängt vom Ausgabegerät ab.

In [allen zwölf Durchläufen mit Live-Ausgabe](rtx-5080-speech-stream.csv) traf jeder weitere Block vor dem rechnerischen Wiedergabeende des bisherigen Tons ein. Die aneinandergefügten Samples stimmten bytegenau mit den gespeicherten WAV-Daten überein. Alle 15 Dateien einschließlich der drei separaten CLI-Aufrufe hatten dieselben SHA-256-Prüfsummen wie die Referenzaufnahmen.

Der Decoder gibt anfangs alle acht Frames rund 372 ms Ton aus. Bei langsamem Start wartet MiniLLM bis zu 24 Frames auf einen größeren Puffer. Ein stiller Anfang wird zurückgehalten, bis die Ausgabe die Lautstärkeprüfung besteht. Sehr kurze Texte können in einen Block passen. Nach dem letzten Block spielt das Gerät die verbleibenden Samples zu Ende.

Mit `.\scripts\windows\benchmark-speech.ps1 -Stream` lässt sich diese Messung ohne Lautsprecher wiederholen. Dabei bricht der Test nach jeder Serie eine weitere Anfrage direkt nach dem ersten Block ab. Er prüft, dass keine unvollständige Datei veröffentlicht und die Sitzung freigegeben wird. Der Gerätetest läuft separat mit `.\scripts\windows\test-generators.ps1 -Model drama3 -Play`.

## Dateiausgabe ohne Wiedergabe

**Alle neun Folgeaufträge waren schneller als die Wiedergabe.** MiniLLM hat jeweils die vollständige WAV-Datei mit 44,1 kHz erstellt. Der Echtzeitfaktor (RTF) ist die Rechenzeit einschließlich Speichern geteilt durch die Dauer der Aufnahme. Ein Wert unter 1 bedeutet, dass die Datei schneller fertig ist, als das Abspielen dauert. Die folgende Messreihe erfasst die Zeit bis zur vollständigen Datei.

| Aufnahme | Neuer Prozess früher | Neuer Prozess jetzt | Erste Anfrage einer Sitzung | Folgeanfrage, Median | RTF der Folgeanfrage |
|---|---:|---:|---:|---:|---:|
| 1,07 s | 5,53 s | 3,23 s | 3,16 s | **0,89 s** | 0,83 |
| 5,57 s | 10,53 s | 6,84 s | 6,36 s | **3,94 s** | 0,71 |
| 10,96 s | 16,42 s | 10,34 s | 8,97 s | **7,13 s** | 0,65 |

Die ersten beiden Texte brauchen beim Start länger als die Wiedergabe. Für die längste Aufnahme liegt auch der gemessene Einzelaufruf knapp unter der Audiodauer. Die Laufzeit hängt von Text, erzeugter Sprachdauer, Dateisystem- und Treibercaches sowie der Rechnerlast ab. Ein erstmaliger Kernelbau kann zusätzliche Zeit kosten.

## Messaufbau

- Die [frühere Messung](rtx-5080-optimized.md) enthält für die beiden kürzeren Texte den Median aus drei Einzelaufrufen und für den längsten Text einen Einzelwert. Die jetzigen Einzelaufrufe liefen je einmal vom Start der CLI bis zum Prozessende.
- Drei neue Sitzungen verarbeiteten jeweils vier Texte mit wechselnder Reihenfolge. In jeder Sitzung kam jeder Text einmal als Folgeauftrag vor. Die Zeit dafür reicht vom Aufruf von `Request.runIn` bis zur gespeicherten WAV-Datei. Prozessstart, Abbau der Sitzung und Wartezeit in einer Warteschlange sind hier ausgeschlossen. Jede erste Anfrage lädt das Modell.
- Die drei Folgezeiten lagen bei 0,797–0,969 s, 3,813–4,063 s und 6,906–7,218 s. **Alle 15 WAV-Dateien** haben denselben SHA-256-Wert wie die jeweilige [frühere Referenz](rtx-5080-optimized-runs.csv). Die [Einzelmessungen](rtx-5080-speech.csv) enthalten Dauer, Seed und Prüfsumme.
- Die Tests verwenden die installierten Q8-Gewichte und Q2_K-Experten, die Standardeinstellung `--cpu-expert-layers 20` und die deutschen Referenztexte mit den Seeds 42 und 23. Andere GPUs, Treiber und Texte können andere Ergebnisse liefern.

## Was die Sitzung wiederverwendet

MiniLang liest die benötigten Einträge aus dem eingebetteten Tokenizer bei Bedarf und zeichnet die GPU-Befehle der ersten Berechnung für weitere Audioschritte auf. Auf der RTX 5080 teilen sich alle 40 Schichten zwei Puffer für insgesamt bis zu 6.656 Experten. Spezialisierte OpenCL-Kernels verkürzen die Berechnung der Projektionen und der Normalisierung.

Auf GPUs mit mindestens 15 GiB gemeldetem Speicher hält die Desktop-App das Modell zwischen Aufträgen bis zu 60 Sekunden bereit. Vor jedem neuen Text stellt sie den festen Systempräfix wieder her. Dieser endet vor dem ersten Nutzertoken. Der Sampler beginnt mit dem Seed der jeweiligen Anfrage. Ein Wechsel zu einem Chatmodell oder einem anderen Generator gibt den Speicher frei.

## Nachmessen

Nach dem Windows-Build und der Installation von Drama 3 mit gesetztem `MINILANG_HOME` im Projektordner ausführen.

```powershell
.\scripts\windows\benchmark-speech.ps1
```

Das Skript schreibt die WAV-Dateien und `speech.csv` in ein neues Verzeichnis unter `build`. Es prüft die Sitzungen gegen die eigenen Einzelaufrufe und meldet Abweichungen zur RTX-5080-Referenz. Für eine Sprachserie in der normalen CLI lässt sich `--prompt` mehrfach angeben.

```powershell
.\build\windows-x64\MiniLLCli.exe --generate drama3 --prompt "Guten Morgen!" --prompt "Der Leuchtturm steht am Meer." --seed 23 --output voice.wav --play
```
