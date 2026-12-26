# Hinweise für KI-Agenten

- Projekt: screentool (sti = Indexer macOS/Swift, stv = Viewer Web-UI + Hüllen). Sprache der Doku/UI: Deutsch.
- **Quellordner mit Screenshots niemals verändern** – sti öffnet Dateien nur lesend. Tests prüfen das.
- Datenbankformat: `docs/DATABASE.md` (maßgeblich), SQL: `docs/schema.sql`. Schemaänderungen nur als neue
  Migration in `Sources/STCore/Schema.swift`, danach Doku aktualisieren.
- **Vorhandene Datenbanken müssen jedes Update überstehen.** Verbindlicher Ablauf mit Checkliste: `docs/adr/0007-datenbank-upgrade.md`.
  Kurz: Migration plus Satz in `Schema.changes`, veröffentlichte Migrationen nie ändern, `docs/schema.sql` neu erzeugen, Prüfsumme in
  `upgradeTests` anhängen. sti hebt nur nach Zustimmung und mit Sicherungskopie an (`DatabaseUpgrade`), nie still beim Öffnen.
- Suchlogik existiert zweimal (Swift `Sources/STCore/Search.swift`, JS `web/stv/src/search.js`) – synchron halten,
  auch die abwählbaren Bereiche (`Area`/`AREAS`): Eine neue Spalte in `search_fts` gehört in genau einen davon.
- Keine Netzwerkzugriffe zur Laufzeit (Ausnahmen: einmaliger Modell-Download auf Knopfdruck, `Sources/STCore/ModelInstaller.swift`; WebDAV-Upload in sti, nur wenn der
  Nutzer ihn einrichtet, ADR 0004; lesender WebDAV-Zugriff in stv.app und stv.exe, ADR 0005; S3-Upload in sti und S3-Lesen in der Oberfläche von stv, nur zur eingetragenen Adresse, ADR 0006). Keine neuen
  Abhängigkeiten ohne Lizenzprüfung (nur MIT/BSD/Apache-2.0/Public Domain) und Eintrag in `THIRD_PARTY_LICENSES.md`.
- Verschlüsselung existiert zweimal (Swift `Sources/STCore/SealedFile.swift`, JS `web/stv/src/crypt.js`) – synchron halten.
  Ebenso Vorschaupakete (`PreviewPacks.swift`, `packs.js`) und S3-Adressen (`S3Client.swift`, `s3.js`).
  WebDAV-Lesen und Originaldateien gibt es in Swift (`WebDAV.swift`, `RemoteDatabase.swift`, `Originals.swift`) und C# (`windows/stv-win/Core`).
  Ein Paketschlüssel gilt nie für zweierlei Inhalt; auf S3 gelangt nie Klartext.
  Viewer: Vom S3-Speicher nie Klartext annehmen. Datenbankinhalte sind nicht vertrauenswürdig: im HTML immer `esc()`, auch Zahlen und Zeitstempel;
  Skripte laufen nur mit Prüfsumme (CSP in `web/build.sh`), keine Inline-Handler.
  Passwörter nur im Schlüsselbund (Windows: Anmeldeinformationen), nie in Konfiguration, Protokoll oder Fehlermeldung; nie auf Klartext ausweichen.
- **Web-App (ADR 0009):** `dist/webapp` ist dieselbe Seite wie `stv.html` plus Manifest und Service Worker. Der Service Worker speichert nur Programmdateien, nie Daten
  oder S3-Antworten. Face ID/Fingerabdruck nur über WebAuthn „prf“, nie als bloße Abfrage ohne Schlüssel. Prüfung: `web/test/test_webapp.py`.
- **Mehrere Macs (ADR 0012):** Jeder Mac schreibt nur in seinen Bereich, `macs.json` vorher lesen, bei Konflikt nichts schreiben und fragen. Dreifach vorhanden, synchron halten: Liste lesen
  (`MacRegistry.swift`, `macs.js`, `ViewerMacs.cs`) und weitere Datenbanken finden (`ViewerMacs.swift`, `ViewerMacs.cs`). Der Name eines Macs steht nur in der Datenbank. Bildnummern in
  `app.js` gelten über alle Datenbanken: vor SQL mit `STVMacs.split` zerlegen. Prüfung: `st-selftest --macs`, `web/test/test_macs.py`.
- **Zugang für KI-Programme (ADR 0010):** `Sources/STCore/MCPServer.swift` (Protokoll) und `Archive.swift` (Daten). Nur lesend, ohne Port, ab Werk aus. Jede Freigabe gilt in
  `Archive` und auch für die Suche, sonst lässt sich Gesperrtes erraten; jede neue Abfrage braucht `visible`. Kein freies SQL. Auf stdout nur Protokoll. Prüfung: `swift run st-selftest --mcp`.
- **KI-Abfragen (ADR 0011):** `Sources/STVLM/ArchiveQuestion.swift`, Prüfungen ohne Modell in `Sources/STCore/AnswerCheck.swift`, Oberfläche `Sources/sti/QueryView.swift`. Ohne wörtlichen
  Beleg keine Antwort. Das Modell gibt es je Prozess nur einmal (`AIQueries.engine`). Änderungen an den Anfragetexten mit Fragen ohne passende Antwort nachmessen, deutsch und englisch. Fragen und Antworten nie speichern oder protokollieren.
- **Zweisprachig (ADR 0008):** Sichtbare Texte nie direkt schreiben, sondern Swift `tr("Deutscher Text \(x)")`, Viewer ``T`Deutscher Text ${x}` ``; die englische
  Fassung kommt nach `Sources/STCore/English.swift` bzw. `web/stv/src/english.js`. Nie auf übersetzte Meldungen prüfen (`hasPrefix` o. Ä.).
- **Anleitungen aktuell halten:** `docs/anleitung.md` und `docs/guide.md` (für Laien, in den Apps und in `stv.html` eingebaut) gehören zu jeder Änderung,
  die Nutzer bemerken. Beide gleich aufgebaut; **fett** nur Beschriftungen, die es im Programm wirklich gibt. Bilder: `docs/bilder`, nur künstliche Daten.
  `scripts/check-texts.py` prüft das und die Version im Kopf bei jedem `web/build.sh`; ohne Durchsicht kein neues Release.
- **README und Projektseite** (`README.md`, `site/template.html`) sind zweisprachig und inhaltlich gleich; dort immer „screentool-indexer (sti)“ und „screentool-viewer (stv)“
  schreiben. Technisches steht in `docs/referenz.md` und `docs/reference.md`. Die Seite wird nur von Hand veröffentlicht.
  Der Meta-Eintrag `msvalidate.01` (Bing) im Kopf von `site/template.html` bleibt immer stehen; ohne ihn bricht `site/build.py` ab.
  Bei jeder größeren Version den Bereich „Neue Version“ (roter Stern oben, Abschnitt vor dem Footer bzw. am Ende jeder README-Sprache) mit den neuen Funktionen neu schreiben;
  `scripts/check-texts.py` vergleicht ihn mit der Programmversion.
- **Häufige Fragen** (`site/faq.html`, zweisprachig): Bei jeder neuen oder geänderten Funktion prüfen, ob sie eine neue Frage rechtfertigt oder eine Antwort überholt
  (auch die Messwerte zu Dauer und S3-Speicher). Vorhandene ids nicht ändern. Startseite, strukturierte Daten und Sitemap erzeugt `site/build.py` daraus.
- **Beispiele zum Einrichten** (`site/setup/`): je Fall eine Vorlage für beide Sprachen, Bau und Kürzel in `site/build.py`. Dateinamen sind Adressen und bleiben fest. Ändert sich ein Ablauf
  oder eine Beschriftung, Text und Bilder (`docs/bilder/setup-*-de.png` und `-en.png`, nur künstliche Daten) mitpflegen.
- Fehler nie verschlucken: pro Bild in `pipeline_state.last_error` bzw. `index_run.notes` speichern.
- Build/Test: `swift build`, `swift run st-selftest`, Web: `web/build.sh` und `web/test`, Windows: `dotnet run --project windows/stv-test` und Workflow „Windows“.
- Jedes Programm führt sichtbar zur Anleitung und zur Projektseite auf GitHub.
- KI-Beschreibungen: `Sources/STVLM` (MLX, ADR 0003). STIndexer und st-selftest bleiben frei von MLX; Prüfung mit echtem
  Modell: `sti-cli describe BILD`. Bei Promptänderung `promptVersion` erhöhen.
