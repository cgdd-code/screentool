# Technische Referenz

[English version](reference.md) · [Zurück zur README](../README.md#deutsch) · Für Anwender: [Anleitung](anleitung.md)

sti steht für screentool-indexer (Mac), stv für screentool-viewer.

## Schnellstart (sti-cli)

Voraussetzung: Apple Silicon, Xcode 27 und einmalig `xcodebuild -downloadComponent MetalToolchain`.

```sh
swift build -c release
.build/release/sti-cli model download   # KI-Modell einmalig laden, ca. 3,1 GB (--dir ORDNER für einen anderen Ort; auch in sti möglich)
.build/release/sti-cli init --source ~/Screenshots --publish ~/Sync/screentool --backup ~/Backups/screentool --keep 10
.build/release/sti-cli index        # scannen, OCR, KI-Beschreibung, Publish, Backup (mit Fortschritt und Restzeit)
.build/release/sti-cli resume       # fehlende/fehlgeschlagene OCR- und KI-Ergebnisse nachholen, ohne neu zu scannen
.build/release/sti-cli duplicates   # byte-identische Dateien auflisten (ändert nichts; in sti unter „Duplikate & Gelöschtes“)
.build/release/sti-cli status
.build/release/sti-cli search rechnung 2024
.build/release/sti-cli search --without name macbook   # Dateinamen und Ordner nicht durchsuchen (auch: text, description, tags, category)
.build/release/sti-cli describe bild.png   # ein Bild testweise beschreiben (ohne Datenbank)
```

Aus dem erkannten Text speichert sti sichtbare Domains (`fqdns`) und E-Mail-Adressen (`emails`), aus dem Bild das
Betriebssystem (`os`, über das KI-Modell). Wird später eine zweite Beschreibungssprache eingestellt, ergänzt `resume`
nur diese; vorhandene Texte bleiben unverändert.

KI-Beschreibungen brauchen ca. 10 s pro Bild und Sprache (M4 Pro, VM) und rund 5 GB RAM; `index --no-vlm` lässt sie aus.
Bei 10.000 Screenshots sind das gut 27 Stunden: `index --vlm-limit 2500` teilt die Arbeit auf mehrere Läufe auf und
veröffentlicht nach jedem den Zwischenstand. Abbrechen (Strg-C, „Abbrechen“ in sti oder App
beenden) ist jederzeit möglich: Fertiges bleibt gespeichert, der nächste Lauf oder `resume` macht weiter; während
sti arbeitet, verhindert es den Ruhezustand. Nach Absturz oder Stromausfall setzt sti den Lauf bei eingeschaltetem Zeitplan selbst fort.

### Verschlüsselt veröffentlichen und WebDAV
In sti unter „Quellen & Einstellungen“ oder per CLI. Der Viewer fragt beim Öffnen einer `*.sqlite.enc` nach dem Passwort.

```sh
.build/release/sti-cli password publish --generate            # Passwort erzeugen und im Schlüsselbund ablegen (kürzer: --short; oder ohne --generate eingeben)
.build/release/sti-cli init --publish-encrypt on              # Publish-Ordner verschlüsseln
.build/release/sti-cli init --webdav https://server/ordner --webdav-user NAME   # dort ist Verschlüsselung voreingestellt
.build/release/sti-cli password webdav && .build/release/sti-cli webdav-test
.build/release/sti-cli decrypt screentool.sqlite.enc klar.sqlite
```

AES-256-GCM mit scrypt, Details und Grenzen in `adr/0004-verschluesselte-snapshots-und-webdav.md`. Verschlüsselt werden
nur veröffentlichte Dateien, nicht Arbeits-Datenbank und Backups. Alte unverschlüsselte Fassungen können in der
Versionshistorie eines Sync-Dienstes weiterbestehen.

### Suche im Browser über S3-Speicher
sti lädt verschlüsselt in einen S3-kompatiblen Speicher hoch, `stv.html` liest von dort, als lokal geöffnete Datei und ohne App.
Einrichtung am Beispiel Tigris (<https://www.tigrisdata.com>):

1. Privaten Bucket anlegen, Standort in Europa.
2. Schlüssel 1 für sti: Recht „ReadWrite“ nur für diesen Bucket.
3. Schlüssel 2 für die Webseite: „ReadOnly“ nur für diesen Bucket. Danach in den Schlüsseldetails „Default allowed operations“
   ausschalten, sonst darf auch dieser Schlüssel Buckets und Schlüssel anlegen.
4. CORS des Buckets: Origins `*`, Methoden `GET` und `HEAD`, Headers `*`, Expose Headers `ETag`. `*` ist nötig, weil eine lokale Datei keine
   eigene Herkunft hat; den Zugriff schützt der Schlüssel. Wer nur die Projektseite nutzt, kann stattdessen `https://cgdd-code.github.io` eintragen.
5. In sti unter „Quellen & Einstellungen → S3-Speicher“ Adresse `https://t3.storage.dev`, Bucket und Schlüssel 1 eintragen, dazu ein Passwort unter „Verschlüsselung“.
6. `stv.html` auf dem anderen Gerät öffnen, „Mit S3-Speicher verbinden …“, Schlüssel 2 eintragen, danach das Datenbank-Passwort.

Andere Anbieter: Region laut Anbieter statt `auto`. Steht der Bucket nicht im Hostnamen, sondern im Pfad, die Adresse als `https://server/bucket` angeben.

```sh
.build/release/sti-cli init --s3 https://t3.storage.dev --s3-bucket NAME --s3-key SCHLÜSSEL-ID
.build/release/sti-cli password s3 && .build/release/sti-cli s3-test
```

### Mehrere Macs am selben Ziel
Der erste Mac veröffentlicht wie immer. Jeder weitere bekommt `macs/<Kennung>/` mit demselben Aufbau; `macs.json` im Hauptordner nennt alle Kennungen. Solange ein Mac nicht
eingetragen ist und das Ziel einem anderen gehört, schreibt sti dort nichts, und `sti-cli publish` endet mit Code 4.

```sh
.build/release/sti-cli init --mac-name "Büro"     # Name, der in stv erscheint (Vorgabe: Computername)
.build/release/sti-cli publish --join             # eigener Bereich neben dem anderen Mac
.build/release/sti-cli publish --replace          # Hauptbereich übernehmen, die Datenbank des anderen Macs wird ersetzt
```

Einen ausgemusterten Mac entfernen: seinen Ordner unter `macs/` löschen und die Kennung aus `macs.json` streichen, danach in stv die Verbindung trennen bzw. „Gemerktes löschen“ und neu verbinden.
Die Kennung eines Macs zeigt dort `sti-cli config` (`macID`). Alle Datenbanken liegen in stv im Arbeitsspeicher. Über 1 GB insgesamt laden stv.app und stv.exe von weiteren Macs die kompakte Fassung.
Details: `adr/0012-mehrere-macs.md`.

### Speicherort der Arbeits-Datenbank
Standard ist `~/Library/Application Support/screentool/work.sqlite`. In sti unter „Quellen & Einstellungen → Arbeits-Datenbank“
lässt sie sich verschieben, wechseln oder neu anlegen, alternativ per CLI (sti dabei beenden):

```sh
.build/release/sti-cli db                          # aktuellen Ort anzeigen
.build/release/sti-cli db move /Volumes/SSD/sti    # verschieben (Ordner oder Datei)
.build/release/sti-cli db use andere.sqlite        # vorhandene Datenbank verwenden, z. B. ein entpacktes Backup
```

Beim Verschieben wird die Kopie erst geprüft und die Konfiguration gespeichert, danach das Original gelöscht. Vorhandene
Dateien werden nie überschrieben. Nicht erlaubt sind Netzlaufwerke sowie Sync-, Quell- und Publish-Ordner.

### Datenbank nach einem Update
Bringt ein Update ein neues Datenbankformat mit, fragt sti beim Start, ob es die vorhandene Datenbank aktualisieren soll. Vorher legt es
eine Sicherungskopie daneben (`…-vor-upgrade-vN-….sqlite`), bei einem Fehler bleibt die Datenbank unverändert. Per CLI: `sti-cli db upgrade`.
Der Viewer öffnet ältere Datenbanken direkt und ändert sie dabei nicht. Ablauf für Entwickler: `adr/0007-datenbank-upgrade.md`.

### Backups
sti legt nach jedem Lauf ein komprimiertes Backup der Arbeits-Datenbank an und behält höchstens so viele, wie eingestellt sind.
Mit „Smart“ (`init --backup-smart on`) verteilt es sie über die Zeit:

| Eingestellte Anzahl | Mit „Smart“ bleibt erhalten |
|---|---|
| 1 oder 2 | wie ohne: die neuesten |
| 3 bis 10 | das neueste je Tag |
| ab 11 | letzte 7 Tage je eines, davor das neueste je Woche |

Überzählige löscht sti nach dem nächsten Backup. Um einen Stand dauerhaft zu behalten, die Datei umbenennen: Andere Namen rührt sti nicht an.
Teilen sich mehrere Macs den Backup-Ordner, räumt jeder nur seine eigenen auf (Kennung im Dateinamen).

### Zeitplan und Hintergrund
In sti unter „Quellen & Einstellungen → Zeitplan & Hintergrund“: automatisch indizieren und veröffentlichen, in der Menüleiste
weiterlaufen, bei der Anmeldung starten. Automatische Läufe laden nur hoch, wenn sich etwas geändert hat.

### KI-Abfragen
`sti-cli ask Wann ist mein Termin beim Zahnarzt?` beantwortet kurze Fragen mit dem lokalen Modell ([ADR 0011](adr/0011-ki-abfragen.md)); `--json` nimmt mehrere Fragen
in Anführungszeichen und gibt je Zeile ein Ergebnis aus, `--reasons` ergänzt eine Begründung je Treffer, `--quick` lässt die gründliche Suche weg, die sonst ohne sichere Antwort folgt.
Im JSON stehen auch `alternatives` (weitere belegte Funde), `captured` (Datum der Aufnahme statt aus dem Bild) und `outside` (Bild außerhalb des genannten Zeitraums). In sti steht das im Bereich „KI-Abfragen“. Braucht das KI-Modell und rund 4 GB Arbeitsspeicher.

### Zugang für KI-Programme (MCP)
`sti-cli mcp` ist ein nur lesender [MCP](https://modelcontextprotocol.io)-Server über stdio ([ADR 0010](adr/0010-mcp-zugang.md)). Das KI-Programm startet ihn selbst;
sti muss nicht laufen, es gibt keinen offenen Port.

```sh
sti-cli init --mcp on                          # Zugang einschalten (ab Werk aus)
sti-cli mcp --setup                            # Angaben für Claude Code, Claude Desktop und andere ausgeben
sti-cli init --mcp-images off --mcp-paths off  # einzelne Freigaben sperren; ebenso --mcp-text
sti-cli init --mcp-exclude ~/Screenshots/Privat --mcp-exclude-category chat   # „none“ hebt den Ausschluss auf
```

Die App bringt denselben Server mit: `sti.app/Contents/MacOS/sti mcp`. Schalter und Einrichtung stehen dort unter „Quellen & Einstellungen → KI-Programme (MCP)“.

| Werkzeug | Liefert |
|---|---|
| `search_screenshots` | Treffer zu Stichwörtern (mit ODER verknüpft, passendste zuerst), Zeitraum, Kategorie, Tag |
| `get_screenshot` | erkannter Text, Beschreibung und Fundorte eines Bildes |
| `get_screenshot_image` | gespeicherte Vorschau, nie die Originaldatei |
| `list_categories_and_tags` | Anzahl, Zeitraum, Kategorien, häufigste Tags |

Freigaben gelten ab dem nächsten Aufruf. Was das KI-Programm liest, schickt es in der Regel an seinen Anbieter; nur mit einem lokalen Modell bleibt alles auf dem Mac.
Kategorien vergibt die KI, ihr Ausschluss ist deshalb kein sicherer Schutz. Verlässlich ist der Ausschluss von Ordnern.

## Viewer für macOS (stv.app)
Öffnet eine Datei oder verbindet sich über „WebDAV“ in der Symbolleiste mit dem Ordner, in den sti veröffentlicht. Zugangsdaten
liegen im Schlüsselbund, die Kopie der Datenbank unter `~/Library/Application Support/screentool-viewer`. „Original öffnen“ und
„Im Finder zeigen“ suchen die Bilddatei auf diesem Gerät; liegt sie woanders, ordnet „Originaldateien …“ den Ordner einmalig zu.
Details: `adr/0005-stv-webdav-und-originaldateien.md`. Im Browser (`stv.html`) gibt es beides nicht; dafür ist S3 da, siehe oben.

## Viewer für Windows
Kann dasselbe wie stv.app: Datei, WebDAV, S3, Originaldateien. Passwörter liegen in den Windows-Anmeldeinformationen, alles andere unter
`%LOCALAPPDATA%\screentool-viewer`. Zur Laufzeit nötig: .NET 10 Desktop Runtime (x64) und WebView2-Runtime (in Windows 11 enthalten).

```sh
scripts/make-win.sh                     # baut dist/windows/stv-X.Y.Z-windows-x64.zip, auch auf dem Mac (.NET-SDK 10)
dotnet run --project windows/stv-test   # Selbsttest für WebDAV und Originaldateien, auch auf dem Mac
```
Der Workflow „Windows“ (`.github/workflows/windows.yml`, Start von Hand) bedient das fertige Programm auf einem Windows-Rechner von GitHub.

## Web-App für Handy und Tablet
`web/build.sh` erzeugt neben `dist/stv.html` den Ordner `dist/webapp` (Seite, Manifest, Service Worker, Icons). Er läuft auf jedem Webspace mit `https://`,
auch in einem Unterordner; alle Dateien zusammen hochladen. `sw.js` prüft beim Installieren die Prüfsummen, Dateien also nicht einzeln ändern und den
Server nichts umschreiben lassen. Wer den Webspace kontrolliert, kann das Programm verändern: nur einen vertrauenswürdigen nehmen. Ein Umzug auf eine andere
Adresse heißt neu verbinden und Face ID neu einrichten. CORS des Buckets: `*` oder die Adresse des Webspace. Entsperren per Passkey (WebAuthn „prf“): ADR 0009.

## Versionen und Pakete
Die Version steht in `Sources/STIndexer/Indexer.swift` (`appVersion`) und `windows/stv-win/stv-win.csproj`, die Änderungen in
`CHANGELOG.md`. `scripts/release.sh` baut und prüft die Pakete unter `dist/release/`, `scripts/release.sh --publish` legt
zusätzlich Tag und GitHub-Release an. Fertige Pakete: `screentool-X.Y.Z-macos-arm64.dmg` (sti, stv),
`sti-cli-X.Y.Z-macos-arm64.zip`, `stv-X.Y.Z-windows-x64.zip` (stv für Windows), `stv-X.Y.Z.html` (Viewer für jeden Browser), `stv-X.Y.Z-webapp.zip` (Web-App für den eigenen Webspace).

## Projektseite (GitHub Pages)
`web/build.sh && python3 -I site/build.py` baut die Seite nach `dist/site`: Englisch unter `/`, Deutsch unter `/de/`, dazu `stv.html` und die Web-App unter `/app/`. Beide Sprachen stehen
in `site/template.html`, die häufigen Fragen (`/faq/` und `/de/faq/`) in `site/faq.html`. Veröffentlicht wird nur von Hand mit dem Workflow „Projektseite“ (`.github/workflows/pages.yml`) und Häkchen bei „publish“.

## Tests

```sh
swift run st-selftest      # End-to-End-Selbsttest mit synthetischen Screenshots
swift run st-selftest --mcp   # nur der Zugang für KI-Programme
web/test/run.sh            # Selbsttest plus Viewer in Chromium, Firefox und WebKit
```
