# ADR 0005 – stv: Datenbank von WebDAV und Originaldateien auf anderen Geräten

Status: angenommen (2026-12-23)

## Kontext
stv läuft auf anderen Geräten als sti. Die Datenbank liegt auf einem WebDAV-Server und ändert sich dort jederzeit. Die Screenshots
liegen auf jedem Gerät unter einem anderen absoluten Pfad, meist aber in derselben Struktur.

## Entscheidung
- **WebDAV in der Hülle, nicht in der Web-UI** (`Sources/STCore/RemoteDatabase.swift`). Die Seite behält ihre CSP ohne Netz; ein Browser
  scheitert ohnehin an CORS. stv liest nur (HEAD, GET), nur https, ohne Umleitungen.
- **Lokale Kopie:** Laden in eine `.part`-Datei (fortsetzbar mit `If-Range`), danach Kennung (ETag, sonst Datum und Größe) erneut
  prüfen. Weicht sie ab, beginnt das Laden von vorn: nie eine Mischung zweier Fassungen. Erst nach der Prüfung ersetzt die neue
  Kopie die alte. Gleicher Inhalt mit neuer Kennung zählt nicht als neue Fassung.
- **Neue Fassung nur auf Klick anzeigen**, damit sich die Ansicht nicht beim Lesen ändert. Suche und Filter bleiben.
- Prüfung alle 5 Minuten, beim Aktivieren und nach dem Ruhezustand. Nach abgelehnter Anmeldung keine automatischen Versuche (Kontosperre).
- **Originale:** Zuordnung Quellordner → lokaler Ordner je Gerät, außerhalb der Datenbank. Der Abgleich schließt aus Name, Größe und
  Pfadende auf den Ordner; Verschobenes bestätigt SHA-256. Reine Cloud-Dateien werden dabei nicht geladen.
- **Sicherheit:** Pfade aus der Datenbank gelten als nicht vertrauenswürdig: kein `..`, nur Bilddateien. Geöffnet wird nur bei passender SHA-256.
- Das Datenbank-Passwort kommt nur auf ausdrücklichen Wunsch in den Schlüsselbund.

## Folgen
− Jede neue Fassung wird ganz geladen; die kompakte Fassung spart Daten.
− Unverschlüsselt veröffentlichte Datenbanken liegen auch in der lokalen Kopie unverschlüsselt (FileVault nutzen).

## Nachtrag 2026-12-25: Windows-Hülle
- Dieselben Regeln in C# (`windows/stv-win/Core`), mit Swift synchron zu halten. Die Hülle bildet die Brücke der Web-UI (`webkit.messageHandlers.stv`) nach.
- Passwörter in den Windows-Anmeldeinformationen. Netz nur für den WebDAV-Server und für Datenabrufe der Seite über https (S3, ADR 0006); Navigation bleibt gesperrt.
- Pfade aus der Datenbank dürfen unter Windows keine Laufwerke, Netzwerkpfade, Datenströme oder Gerätenamen enthalten: Schon der Zugriff auf `\\server\…` würde Anmeldedaten senden.
- Unverschlüsselte Datenbanken prüft die Hülle nur auf Kopf und Größe (kein eigenes SQLite); den Inhalt prüft die Web-UI beim Öffnen.
