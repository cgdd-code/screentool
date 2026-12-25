# ADR 0007 – Upgrade vorhandener Datenbanken

Status: angenommen (2026-12-24)

## Kontext
Nach einem Programm-Update kann sti auf eine Arbeits-Datenbank einer älteren Version treffen. Bisher liefen die Migrationen dann ungefragt
und ohne Sicherung beim Öffnen. Der Viewer öffnete ältere Dateien ohne Anpassung, neue Abfragen hätten daran scheitern können.

## Entscheidung
- **sti fragt.** `IndexStore` ändert eine ältere Datenbank nie, sondern wirft `UpgradeRequired`. sti zeigt, was neu ist, und bietet
  „Sichern und aktualisieren“ oder „Später“ an. Bis dahin ruht alles, was die Datenbank braucht, auch automatische Läufe.
  Kommandozeile: `sti-cli db upgrade`.
- **`DatabaseUpgrade.run`**, immer in dieser Reihenfolge: Schreibsperre, `quick_check`, Platzprüfung, geprüfte Sicherungskopie neben der
  Datenbank (`…-vor-upgrade-vN-….sqlite`), alle fehlenden Migrationen in **einer** Transaktion. Vor dem Abschluss: Keine Kerntabelle hat Zeilen
  verloren, alle Fremdschlüssel stimmen. Sonst wird alles zurückgerollt.
- **Sicherungskopien löscht sti nie.** Wie die Arbeits-DB sind sie unverschlüsselt.
- **stv passt ältere Datenbanken im Arbeitsspeicher an**, ohne Rückfrage, denn die Datei bleibt unverändert. Es nutzt dieselben Migrationen:
  `web/build.sh` bettet `docs/schema.sql` ein.
- **Neuere Datenbanken** lehnen alle Programme mit Hinweis auf ein Programm-Update ab. Ein Herabstufen gibt es nicht.

## Ablauf bei jeder Schemaänderung
1. Neue Migration ans Ende von `Schema.migrations`, dazu ein Satz in `Schema.changes` (erscheint in der Rückfrage). Veröffentlichte Migrationen nie ändern.
2. `swift run sti-cli schema > docs/schema.sql`, `docs/DATABASE.md` anpassen, `web/build.sh`.
3. In `upgradeTests` (st-selftest) die Prüfsumme der neuen Migration an `frozen` anhängen.
4. Braucht die Migration neue Kerntabellen: in `DatabaseUpgrade.protected` eintragen. Daten, die SQL nicht berechnen kann, über `pipeline_state` neu einplanen.
5. `st-selftest` und `web/test/run.sh`. Beide prüfen **jede** frühere Version automatisch, auch die neue.

Eine Migration darf Tabellen neu aufbauen: Fremdschlüssel sind währenddessen aus und werden am Ende geprüft. Sie muss reines SQL sein, das auch
SQLite-WASM ausführt, sonst kann stv ältere Dateien nicht öffnen.

## Folgen
− Für Kopie und Transaktion braucht das Upgrade kurz etwa das Doppelte der Datenbankgröße an freiem Platz.
− Nach dem Upgrade kann eine ältere sti-Version die Datenbank nicht mehr öffnen, nur noch die Sicherungskopie.
