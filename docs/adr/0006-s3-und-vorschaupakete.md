# ADR 0006 – S3-Speicher, Vorschaupakete und Suche mit lokaler stv.html

Status: angenommen (2026-12-23)

## Kontext
Bei 10.000 Bildern ist der volle Snapshot etwa 1,2–1,4 GB groß. Ihn bei jeder Änderung hochzuladen und ganz in den Browser zu laden, ist nicht
praktikabel. Gewünscht ist die Suche mit einer lokal geöffneten HTML-Datei ohne App. WebDAV-Server erlauben das meist nicht (CORS), S3-Speicher schon.

## Entscheidung
- **Aufteilung nur beim Veröffentlichen auf S3:** komprimierte Text-Datenbank plus unveränderliche Vorschaupakete. Die Arbeits-DB bleibt eine Datei.
- **Zufallsschlüssel je Paket**, abgelegt in der verschlüsselten Text-Datenbank. STVENC01 je Paket wäre wegen scrypt viel zu langsam.
- **Text-Datenbank als Verzeichnis:** zuletzt hochgeladen; ein PUT ersetzt sie als Ganzes. sti gleicht vorher mit der Objektliste ab und ersetzt Fehlendes.
- **Verschlüsselung ist Pflicht.** Nach einem Passwortwechsel werden alle Pakete neu verschlüsselt.
- **Lesen mit signierten URLs** statt `Authorization`: Die CORS-Freigabe `*` umfasst diesen Header nicht, und eine lokale Datei hat die Herkunft `null`.
- **Merken nur auf Wunsch**, in IndexedDB. Der Zugang ist mit dem Datenbank-Passwort verschlüsselt, da lokale Dateien sich den Speicher je nach Browser teilen.
- **CSP `connect-src https:`**, weil die Adresse frei wählbar ist. Die Seite selbst spricht nur mit der eingetragenen Adresse.
- SigV4 selbst umgesetzt (CryptoKit, WebCrypto), geprüft mit den Beispielwerten von AWS; keine neue Abhängigkeit.

## Nachtrag 2026-12-24: Der Server gilt als nicht vertrauenswürdig
- stv nimmt von S3 nur STVENC01 an, nie Klartext. stv.app lehnt Klartext auf WebDAV ab, sobald dort einmal verschlüsselt veröffentlicht wurde.
- Eine ältere Fassung als die bekannte (`meta.db_uuid`, `meta.published_at`) wird abgelehnt oder mit Warnung gezeigt. Beim allerersten Verbinden ist das nicht erkennbar.
- Datenbankinhalte erscheinen nur als Text; Skripte laufen nur mit der beim Bauen berechneten Prüfsumme (CSP).
- Ein Passwortwechsel macht das Veröffentlichen fällig (Änderungszeitpunkt des Schlüsselbund-Eintrags).

## Folgen
− Wer den Leseschlüssel hat, sieht Anzahl, Größe und Zeitpunkt der Dateien, nicht den Inhalt.
− Ein altes Passwort öffnet ältere Kopien und ihre Pakete weiter, bis diese nach 7 Tagen gelöscht sind.
− Eine zwischengespeicherte Fassung, die älter als 7 Tage ist, kann auf gelöschte Pakete verweisen; dann hilft die neue Fassung.
− Das Löschen von Browserdaten entfernt auch das Gemerkte.
