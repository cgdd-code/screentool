# ADR 0001 – SQLite mit lokaler Arbeits-DB und atomaren Snapshots

Status: angenommen (2026-12-22)

## Kontext
Die Datenbank soll in Sync-Ordnern (OneDrive, Dropbox, Proton Drive, WebDAV) liegen können. SQLite im WAL-Modus
besteht aus mehreren Dateien (`-wal`, `-shm`), die Sync-Dienste unabhängig hochladen – das führt zu Korruption
oder Konfliktkopien. Mehrere Schreiber über einen Sync-Dienst sind grundsätzlich nicht sicher.

## Entscheidung
- Genau ein Schreiber (sti) mit exklusiver `flock`-Sperre auf eine **lokale** Arbeits-DB (WAL, schnell).
  Ihr Ort ist konfigurierbar; `WorkDatabase` lehnt Sync-, Netz-, Quell- und Publish-Orte ab.
- „Publish“: `VACUUM INTO` → Temp-Datei im Zielordner → `journal_mode=DELETE` → atomares `rename(2)`.
  Der Sync-Dienst sieht nur vollständige Einzeldateien.
- Zusätzlich eine „lite“-Variante ohne lesbare Vorschauen für den Browser (Speichergrenze WASM).
- Backups: gzip (zlib, RFC 1952) mit Zeitstempel und Rotation.
- Ein Format: SQLite + FTS5, dokumentiert in `docs/DATABASE.md`, lesbar mit jedem SQLite-Werkzeug.

## Konsequenzen
+ Robuste Synchronisierung, Viewer auf jedem Gerät, keine Serverkomponente.
− Viewer sehen Änderungen erst nach Publish (standardmäßig nach jedem Indexlauf).
