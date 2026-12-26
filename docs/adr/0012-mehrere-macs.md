# ADR 0012 – Mehrere Macs am selben Ziel

Status: angenommen (2026-12-26)

## Kontext
Veröffentlichten zwei Macs in denselben Ordner, WebDAV-Server oder S3-Speicher, überschrieb der letzte den anderen ohne Warnung. In einem gemeinsamen Backup-Ordner löschte
jeder auch die Backups des anderen. Gewünscht sind Schutz und eine gemeinsame Suche, bei der man sieht, auf welchem Mac ein Bild liegt.

## Entscheidung
- **Getrennte Datenbanken, gemischt wird erst bei der Anzeige.** Ein Zusammenführen bräuchte Regeln für Konflikte und einen Mac, der alles schreibt. So bleibt jede Datenbank
  allein gültig, und das Format ändert sich nicht.
- **Eigener Bereich je Mac:** Der erste bleibt im Hauptbereich (ältere stv zeigen ihn weiter), weitere liegen unter `macs/<Kennung>/`. `macs.json` nennt die Kennungen; so
  braucht der Leseschlüssel auf S3 kein Recht zum Auflisten.
- **Zufällige Kennung statt `db_uuid`:** Eine kopierte Arbeits-DB hätte dieselbe `db_uuid`. Kopierte Einstellungen erkennt sti an einem Prüfwert der Hardware und vergibt neu.
- **Im Zweifel nichts schreiben.** Gehört das Ziel einem anderen Mac, entscheidet der Nutzer: gemeinsam oder ersetzen. Automatische Läufe entscheiden nie. Nach dem Schreiben liest
  sti `macs.json` erneut und trägt einen Eintrag nach, den ein gleichzeitig schreibender Mac verdrängt hat.
- **Der Name steht nur in der Datenbank**, nie in Datei- oder Ordnernamen, denn `macs.json` ist unverschlüsselt.
- **stv** hält je Mac eine Datenbank. Bildnummern weiterer Macs bekommen einen festen Versatz, mit einem Mac bleibt alles beim bisherigen Weg. Fehlt eine Datenbank oder ist sie
  unbrauchbar, bleiben die übrigen nutzbar, und stv nennt den Grund. Verschwindet ein bekannter Mac aus der Liste, warnt stv, statt ihn still wegzulassen.
- **Speicher:** gemessen wurden viermal 390 MB ohne Fehler (WebKit). Ab 1 GB insgesamt kommt von weiteren Macs die kompakte Fassung (stv.app, stv.exe).

## Folgen
+ Gemessen mit zweimal 10.000 Bildern: Suche über beide rund 100 ms.
− Die Rangfolge „Relevanz“ ist über mehrere Datenbanken nur ungefähr, weil jede ihre eigene Worthäufigkeit hat.
− S3 und WebDAV kennen hier kein sicheres „nur schreiben, wenn unverändert“. Schreiben zwei Macs im selben Augenblick zum ersten Mal, hilft nur das erneute Lesen.
− sti bis 0.11 kennt `macs.json` nicht und überschreibt den Hauptbereich weiterhin.
− Suche, KI-Abfragen und MCP in sti zeigen nur den eigenen Mac.
− Ein anderes Passwort je Mac merkt sich stv nicht.
