# screentool-Datenbankformat (Schema v3)

Diese Spezifikation richtet sich an Menschen **und KI-Agenten**, die eine screentool-Datenbank lesen,
auswerten oder erweitern. Das maßgebliche SQL steht in [`schema.sql`](schema.sql) (generiert mit
`sti-cli schema`), die Quelle ist `Sources/STCore/Schema.swift`.

## Überblick

| Eigenschaft | Wert |
|---|---|
| Container | Eine SQLite-3-Datei (≥ 3.38, FTS5 nötig) |
| Erkennung | `meta.format = 'screentool-db'` |
| Version | `meta.schema_version` (Ganzzahl als Text). Leser lehnen höhere Versionen als bekannt ab; sti hebt ältere nach Rückfrage an, stv nur im Arbeitsspeicher (ADR 0007) |
| Zeitstempel | Text, ISO-8601 in UTC, Sekundenauflösung: `2026-12-22T14:17:05Z` (lexikografisch sortierbar) |
| Bild-Identität | SHA-256 des Dateiinhalts (`image.sha256`, 64 Hex-Zeichen, klein) |
| Text | UTF-8 |

## Dateien und Rollen

| Datei | Ort | Wer schreibt | Zweck |
|---|---|---|---|
| `work.sqlite` (+ `-wal`, `-shm`, `.lock`) | lokal, Standard `~/Library/Application Support/screentool/`, konfigurierbar (`workDatabase`) | nur sti (exklusive Sperre) | Arbeits-DB, WAL-Modus |
| `work-vor-upgrade-vN-….sqlite` | neben der Arbeits-DB | sti | Sicherungskopie vor einem Schema-Upgrade, unverschlüsselt; sti löscht sie nie |
| `screentool.sqlite` | Publish-Ordner (darf im Sync-Ordner liegen) | sti per atomarem Ersetzen | Vollständiger Snapshot, Rollback-Journal |
| `screentool-lite.sqlite` | Publish-Ordner | sti | wie oben, **ohne** `preview.kind='readable'` (`meta.variant='lite'`) – für die Browser-SPA |
| `screentool.sqlite.enc`, `screentool-lite.sqlite.enc` | Publish-Ordner und/oder WebDAV-Server | sti | dieselben Snapshots, verschlüsselt (siehe unten); ersetzen dann die unverschlüsselten |
| `screentool-text.sqlite.gz.enc` | S3-Speicher | sti | Snapshot **ohne** `preview`, mit gefüllten Tabellen `pack`/`pack_item` (`meta.variant='text'`); erst gzip, dann STVENC01 |
| `packs/<32 Hex-Zeichen>` | S3-Speicher | sti | verschlüsselte Vorschaupakete (siehe unten) |
| `macs.json` | Hauptbereich jedes Ziels | sti | Verzeichnis der Macs an diesem Ziel (siehe unten) |
| `macs/<Kennung>/…` | jedes Ziel | sti auf diesem Mac | Bereich eines weiteren Macs, darin dieselben Dateien wie im Hauptbereich |
| `screentool-YYYYMMDD-HHMMSS-<Kennung>.sqlite.gz` (bis 0.11 ohne Kennung) | Backup-Ordner | sti | gzip-komprimierter Snapshot, höchstens N; wahlweise „Smart“ (je Tag, ab 11 zusätzlich je Woche). Zeitstempel in UTC |

**Regeln für Sync-Ordner (OneDrive, Dropbox, Proton Drive, WebDAV):**
- Veröffentlichte Snapshots werden nie „in place“ verändert: sti schreibt `.<name>.tmp-xxxx` und benennt atomar um.
- Leser öffnen Snapshots ausschließlich lesend, idealerweise `file:screentool.sqlite?mode=ro&immutable=1`
  (erzeugt keine `-journal`/`-wal`-Dateien).
- Nie eine Arbeits-DB im WAL-Modus in einen Sync-Ordner legen.

## Mehrere Macs am selben Ziel (ab 0.12)
Jeder Mac schreibt nur in seinen Bereich; keine Datenbank wird je in eine andere geschrieben. Gemischt wird erst bei der Anzeige in stv, gleiche Bilder anhand von `image.sha256`.

`macs.json`: `{"v":1,"root":"<Kennung>","macs":["<Kennung>",…]}`. `root` ist der Mac im Hauptbereich (kann fehlen), `macs` sind die weiteren, höchstens 32. Eine Kennung sind 16 zufällige
Hex-Zeichen (klein). Leser weisen alles andere ab, auch Dateien über 16 KB. Die Datei ist unverschlüsselt und enthält deshalb keine Namen.
Vor jedem Schreiben prüft sti, ob der eigene Bereich eingetragen ist, und schreibt sonst nichts. In `macs/<Kennung>/` muss `meta.mac_id` zur Kennung passen, sonst öffnet stv die Datenbank nicht.

## Verschlüsselte Snapshots (`*.enc`, Format STVENC01)

| Teil | Inhalt |
|---|---|
| 8 Bytes | ASCII `STVENC01` |
| 4 Bytes | Länge des Kopfes, big-endian |
| Kopf | JSON: `v`=1, `kdf`=`scrypt`, `N`, `r`, `p`, `salt` (Base64), `cipher`=`AES-256-GCM`, `chunk` (Klartextbytes je Block), `prefix` (Base64, 7 Bytes) |
| Blöcke | je Geheimtext (höchstens `chunk` Bytes) + 16 Bytes Tag |

Schlüssel = scrypt(Passwort als UTF-8 in NFC, `salt`, `N`, `r`, `p`, 32 Bytes). Nonce = `prefix` + Blocknummer (4 Bytes,
big-endian, ab 0) + `1` beim letzten Block, sonst `0`. Zusatzdaten (AAD) jedes Blocks = alle Bytes vor dem ersten Block.
**Ein Nonce darf sich unter einem Schlüssel nie wiederholen:** Jede Datei bekommt deshalb ein neues zufälliges `salt` und `prefix`; Blöcke werden nie einzeln ersetzt.
Leser prüfen die Kopfwerte auf sinnvolle Grenzen, bevor sie rechnen. Entschlüsseln: `sti-cli decrypt DATEI ZIEL`.

## Vorschaupakete auf S3 (ab v3)
Ein Paket enthält Vorschauen einer Art (`thumb` oder `readable`), zusammen etwa 5 MB, ohne Kopf direkt hintereinander: je Geheimtext + 16 Bytes Tag.
`pack_item` nennt `offset` und `length` (einschließlich Tag), ein Bild lässt sich also einzeln laden. AES-256-GCM mit `pack.key` (32 Zufallsbytes),
Nonce = 8 Nullbytes + `position` (4 Bytes, big-endian), AAD = `STVPACK1|<image.sha256>|<kind>`.

- Der Inhalt eines Pakets ändert sich nie. Neue oder geänderte Vorschauen ergeben ein neues Paket mit neuem Namen und Schlüssel.
- Pakete werden vor der Text-Datenbank hochgeladen. Ersetzte bleiben 7 Tage liegen.
- Nach einem Passwortwechsel entstehen alle Pakete neu.

## Tabellen

### `meta` – Schlüssel/Wert
Schlüssel: `format`, `schema_version`, `created_at`, `updated_at`, `db_uuid`, `published_at` (nur Snapshots),
`mac_id` und `mac_name` (nur Snapshots und Backups ab 0.12: Kennung und Name des Macs; der Name ist frei wählbar, also nicht vertrauenswürdig),
`variant` (`lite`, `text` oder fehlt), `entities_version` (Regelstand für `fqdns`/`emails`; sti wertet bei Änderung vorhandenen OCR-Text neu aus). Von sti geführt: `content_revision` (Zähler inhaltlicher
Änderungen), `published_state` und `backup_revision` (Stand des letzten Veröffentlichens/Backups), `webdav_last_attempt`, `webdav_last_success` (UTC), `webdav_last_error`
und `webdav_last_warning` (Ergebnis des letzten WebDAV-Uploads; Versuch, Fehler und Warnung fehlen in Snapshots, `webdav_last_success` nennt dort den Upload davor), ebenso `s3_last_*` für S3, `pack_password_check` (Prüfwert zum Erkennen eines Passwortwechsels, nie in Snapshots). Weitere Schlüssel dürfen ergänzt werden; Leser ignorieren Unbekanntes.

### `image` – ein Eintrag pro eindeutigem Bildinhalt
| Spalte | Typ | Bedeutung |
|---|---|---|
| `id` | INTEGER PK | interne ID (stabil innerhalb einer DB, nicht über DBs hinweg – dafür `sha256`) |
| `sha256` | TEXT UNIQUE | Inhalts-Hash; Wiedererkennung nach Verschieben/Umbenennen |
| `byte_size` | INTEGER | Dateigröße in Bytes |
| `uti` | TEXT | Uniform Type Identifier, z. B. `public.png`, `public.heic` |
| `width`, `height` | INTEGER | Pixelmaße des Originals |
| `dhash` | TEXT | 64-Bit-Differenz-Hash (16 Hex) für Ähnlichkeitssuche (Hamming-Distanz) |
| `captured_at` | TEXT | bester Schätzwert der Aufnahmezeit |
| `captured_at_source` | TEXT | `exif` · `filename` (Muster wie „Bildschirmfoto 2024-05-01 um 12.34.56“, lokale Zeit des Indexers) · `fs_created` |
| `fqdns` | TEXT | ab v2: Domains sichtbarer URLs ohne Pfad und ohne führendes `www.`, klein, getrennt mit `, ` (Lesereihenfolge). NULL = noch keine OCR, leer = keine gefunden |
| `emails` | TEXT | ab v2: sichtbare E-Mail-Adressen, Format wie `fqdns` |
| `os` | TEXT | ab v2: Betriebssystem der gezeigten Oberfläche: `Windows 11`, `Windows 10`, `Windows 7/8`, `Windows` (Version unklar), `macOS`, `iOS`, `iPadOS`, `Android`, `Linux`, `ChromeOS`. NULL = noch nicht geprüft, leer = nicht erkennbar |
| `os_source` | TEXT | ab v2: `ai` (am Bild erkannt) · `metadata` (aus Dateiname/Metadaten abgeleitet) |
| `first_indexed_at`, `updated_at` | TEXT | Indizierungszeitpunkte |
| `extra_json` | TEXT | Erweiterungen (JSON-Objekt) |

### `file_location` – Dateihistorie (Orte, an denen der Inhalt gesehen wurde)
Ein Bild kann mehrere Orte haben (Kopien) und eine Historie (Umbenennungen, Verschiebungen, Löschungen).
| Spalte | Bedeutung |
|---|---|
| `image_id` | → `image.id` |
| `source_root` | konfigurierter Quellordner zum Zeitpunkt der Indizierung |
| `rel_path`, `abs_path`, `filename`, `extension` | Pfad relativ zum Quellordner, absolut, Name, Endung (klein). Mit `rel_path`, Größe und `image.sha256` findet stv Originale auf anderen Geräten wieder. Vor sti 0.3.0 war `rel_path` hinter Symlinks absolut |
| `fs_created_at`, `fs_modified_at`, `fs_size`, `fs_file_id` | Dateisystemdaten (Erstellung, Änderung, Größe, Inode) |
| `first_seen_at`, `last_seen_at` | erster/letzter Scan, bei dem die Datei an diesem Ort lag |
| `is_current` | 1 = liegt (Stand letzter Scan) noch dort; 0 = verschoben/umbenannt/gelöscht/ersetzt. Bilder ganz ohne aktuellen Ort kann der Nutzer in sti endgültig löschen (ab 0.11): `image` samt allem, was daran hängt, Suchindex und unbenutzte Tags; ihre Vorschaupakete werden ersetzt. Die `id` kann danach neu vergeben werden, dauerhaft eindeutig ist `sha256` |
| `gone_at` | Zeitpunkt, an dem sie dort nicht mehr gefunden wurde |

Interpretation: Aktueller Name = Zeile mit `is_current=1` (bei mehreren: Kopien). Historie = alle Zeilen nach
`first_seen_at`. Ein Bild ohne aktuelle Zeile ist im Quellordner nicht mehr vorhanden, bleibt aber durchsuchbar.

### `image_meta` – Rohmetadaten
`(image_id, namespace, key, value)`. Namespaces: `image` (Top-Level-ImageIO), `exif`, `tiff`, `png`, `gps`, `iptc`,
`exifaux`, … (ImageIO-Wörterbuch ohne Klammern, klein) sowie `xattr` (erweiterte Dateiattribute, z. B.
`com.apple.metadata:kMDItemWhereFroms` = Herkunfts-URL). Verschachtelte Schlüssel als `a.b`. Werte sind Text.

### `preview` – komprimierte Vorschauen
`(image_id, kind)` mit `kind` ∈ `thumb` (≤ 320 px, für Karten/Listen) und `readable` (≤ 1280 px, „gerade noch lesbar“).
`mime` derzeit `image/jpeg`, Transparenz auf Weiß. `data` = Bildbytes.

### `pack`, `pack_item`, `pack_upload` – Vorschaupakete (ab v3)
`pack`: `name`, `kind`, `byte_size`, `sha256` (des verschlüsselten Pakets), `key`, `is_full`, `retired_at` (ersetzt seit). `pack_item`: Lage jeder Vorschau
(`image_id`, `kind`, `pack_id`, `position`, `offset`, `length`, `mime`, `width`, `height`, `preview_created_at`). `pack_upload`: was auf welchem Ziel liegt
(`uploaded_at` NULL = begonnen). Gefüllt nur in Arbeits-DB, Backups und der Text-Datenbank für S3 (dort ohne `pack_upload`), sonst leer.

### `ocr_result` – Texterkennung
Je Engine/Version eine Zeile, `is_primary=1` markiert die für Suche/Anzeige verwendete. `text` = Zeilen mit `\n`.
`blocks_json` = `[{"t": Text, "c": Konfidenz 0–1, "x","y","w","h": normiert 0–1, Ursprung oben links}]`.
Engines: `apple-vision` (VNRecognizeTextRequest, accurate, de-DE + en-US).

### `ai_result` – KI-Ergebnisse
| `kind` | Inhalt |
|---|---|
| `labels` | Apple-Vision-Klassifikation; `raw_json` = `[{"label","confidence"}]`; Labels zusätzlich als Tags (`source='vision'`) |
| `vlm` | lokales Vision-Language-Model: `short_desc` (~20 Wörter), `long_desc` (3–6 Sätze, meist 45–85 Wörter), `category_key`, `language` (`de`/`en`), `raw_json` = Modellantwort |

Versionierung über `model`, `model_version`, `prompt_version`; `is_primary=1` je (Bild, kind, language) ist maßgeblich.

### `category` – Taxonomie
`key` (stabil, englisch, snake_case), `label_de`, `label_en`, `description`, `sort_order`. Editierbar; unbekannte
Kategorien aus der KI werden auf `other` abgebildet.

### `tag`, `image_tag`
Freie Schlagwörter (klein geschrieben, eindeutig ohne Groß/Klein). `image_tag.source` ∈ `ai`, `vision`, `user`.

### `pipeline_state` – Verarbeitungsstand
`(image_id, stage)` mit `stage` ∈ `ocr`, `labels`, `os` (ab v2), `vlm`; `status` ∈ `pending`, `done`, `error`, `skipped`;
`attempts`, `last_error`, `engine_version`. `skipped` (ab sti 0.10): Der Nutzer hat den Fehler geprüft und akzeptiert; `last_error` behält den Grund,
`updated_at` ist der Zeitpunkt. Solche Bilder zählen nicht als fehlend und werden nicht nachgeholt, `reset-stage` plant sie wieder ein. Neuberechnung: Status auf `pending` setzen (`sti-cli reset-stage`).
Fehlendes nachholen: `sti-cli resume` plant Bilder mit `error`, ohne Eintrag oder ohne gespeichertes Ergebnis neu ein.
Wird sti dreimal während desselben Bildes beendet, wechselt dessen Status von `pending` auf `error`.

### `index_run` – Laufprotokoll
Start/Ende, Quellordner, Host, App-Version, Zähler (gesehen/neu/verschoben/verschwunden/Fehler), `notes` (Fehlerbeispiele).
`status` ∈ `running`, `ok`, `error`, `cancelled` (abgebrochen), `interrupted` (sti wurde währenddessen beendet).
Solange ein Auftrag läuft, steht in `meta` der Schlüssel `active_job` (Beginn); so erkennt sti einen Absturz.
`auto_resumes` zählt, wie oft der Zeitplan ihn schon ohne Erfolg fortgesetzt hat (nach 3 Malen gilt wieder der normale Takt); beide entfallen am Ende des Auftrags.

### Suche: `search_fts`, `search_trigram` (FTS5, `rowid = image.id`)
- `search_fts(filename, paths, ocr, short_desc, long_desc, tags, category)`, Tokenizer `unicode61 remove_diacritics 2`
  (Groß/Klein- und Akzent-unabhängig). Wortpräfix-Suche: `search_fts MATCH '"rechn"* AND "2024"*'`.
- `search_trigram(filename, paths)`, Tokenizer `trigram`: Teilstrings ≥ 3 Zeichen in Datei-/Pfadnamen.
- Beide werden von sti gepflegt (abgeleitete Daten – jederzeit aus den Quelltabellen rekonstruierbar).

### Sicht `v_image` – eine Zeile pro Bild (empfohlener Einstieg)
`id, sha256, byte_size, uti, width, height, captured_at, first_indexed_at, fqdns, emails, os, os_source, filename, abs_path, fs_modified_at,
is_present, location_count, ocr_text, short_desc, long_desc, category_key, tags`.
Bei mehreren Sprachen liefert die Sicht die deutsche Beschreibung; alle Fassungen stehen in `ai_result`.

## Beispielabfragen

```sql
-- Screenshots mit einer bestimmten Domain
SELECT id, filename, os FROM v_image WHERE ', ' || fqdns || ', ' LIKE '%, tomaten.org, %';

-- Volltextsuche, neueste zuerst
SELECT v.id, v.captured_at, v.filename, v.short_desc FROM v_image v
WHERE v.id IN (SELECT rowid FROM search_fts WHERE search_fts MATCH '"rechnung"*')
ORDER BY v.captured_at DESC;

-- Dateihistorie eines Bildes
SELECT abs_path, first_seen_at, last_seen_at, is_current, gone_at FROM file_location
WHERE image_id = ? ORDER BY first_seen_at;

-- Screenshots eines Zeitraums nach Kategorie
SELECT category_key, count(*) FROM v_image
WHERE captured_at BETWEEN '2024-01-01T00:00:00Z' AND '2024-12-31T23:59:59Z' GROUP BY 1;

-- Thumbnail als Datei
SELECT writefile('thumb.jpg', data) FROM preview WHERE image_id = ? AND kind = 'thumb';  -- sqlite3-CLI
```

## Erweitern (für Agenten)
1. Nie bestehende Migrationen ändern; neue Migration in `Schema.migrations` anhängen (→ `schema_version` +1), mit Satz in `Schema.changes`.
   Vollständige Checkliste und Upgrade vorhandener Datenbanken: `adr/0007-datenbank-upgrade.md`.
2. Nur additive Änderungen bevorzugen (neue Tabellen/Spalten, `extra_json`). Bestehende Spalten nicht umdeuten.
3. Neue Analyse-Engines: eigene Zeilen in `ocr_result`/`ai_result` mit eindeutigem `engine`/`model`; `is_primary` bewusst setzen.
4. Nach Änderungen `sti-cli schema > docs/schema.sql` und diese Datei aktualisieren.
5. Viewer greifen nur lesend zu und dürfen keine Schreib-Statements absetzen.
