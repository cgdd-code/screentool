# Änderungen

Versionen nach dem Muster Haupt.Neben.Fehlerbehebung. Pakete baut `scripts/release.sh`.

## 0.13.0 (2026-12-26)

### Neu
- KI-Abfragen suchen mit Synonymen und Oberbegriffen auf Deutsch und Englisch und führen mehrere Suchen zusammen.
- Ohne sichere Antwort folgt von selbst eine gründliche Suche. sti zeigt dabei das schon Gefundene und den Grund für jeden Schritt; „Das genügt mir“ beendet sie und behält das Ergebnis.
- Weitere belegte Antworten stehen unter „Auch möglich“.
- Ein genannter Zeitraum gibt nur noch Vorrang. Liegt der Screenshot außerhalb, sagt sti das.
- Steht im Bild kein Datum, nennt sti den Tag der Aufnahme und kennzeichnet ihn so.
- Kommandozeile: `ask --quick` ohne gründliche Suche; `ask --json` mit `alternatives`, `captured`, `outside`.

### Geändert
- Misslingt der KI ein Zwischenschritt, bricht die Abfrage nicht mehr ab.

### English
- AI queries now search with synonyms and broader terms in German and English and combine several searches.
- Without a certain answer, a thorough search follows by itself. sti shows what it has found so far and the reason for each step; “That Is Enough” ends it and keeps the result.
- Further proven answers are listed under “Also possible”.
- A period you name now only gives priority. If the screenshot is from another time, sti says so.
- If the image shows no date, sti gives the day the screenshot was taken and marks it as such.
- Command line: `ask --quick` without the thorough search; `ask --json` with `alternatives`, `captured`, `outside`.
- Changed: a failed intermediate step of the AI no longer ends the query.

## 0.12.0 (2026-12-26)

### Neu
- Mehrere Macs können an dasselbe Ziel veröffentlichen, egal ob Ordner, WebDAV oder S3. Jeder bekommt einen eigenen Bereich, und stv durchsucht alle zusammen.
  Bei jedem Bild steht, auf welchem Mac es liegt oder gefunden wurde. Dazu gibt es den Filter „Mac“. Gleiche Bilder erscheinen nur einmal.
- sti überschreibt am Ziel nie mehr still die Datenbank eines anderen Macs, sondern fragt: gemeinsam veröffentlichen oder ersetzen. Kommandozeile: `publish --join`, `publish --replace`.
- Im Browser lassen sich mehrere Datenbanken auf einmal öffnen.
- Suchbereiche abwählen: Unter „Suchen in“ legst du fest, was das Suchfeld durchsucht, zum Beispiel alles außer Dateinamen und Ordnern. Kommandozeile: `search --without name`.

### Behoben
- Teilten sich zwei Macs einen Backup-Ordner, löschte jeder auch die Backups des anderen. Jetzt räumt sti nur die eigenen auf.
- Die Sortierung nach Relevanz brauchte bei vielen Treffern mehrere Sekunden, jetzt Millisekunden.

### Hinweis
- Bitte sti auf allen Macs aktualisieren, bevor sie dasselbe Ziel nutzen. Ältere Versionen kennen den Schutz nicht.

### English
- Several Macs can publish to the same destination, whether folder, WebDAV or S3. Each gets its own area, and stv searches them all together.
  Every image shows which Mac it is on or was found on, and there is a “Mac” filter. Identical images appear only once.
- sti no longer silently overwrites another Mac's database at the destination. It asks whether to publish together or replace. Command line: `publish --join`, `publish --replace`.
- In the browser you can open several databases at once.
- Choose what to search: under “Search in” you decide which areas the search field covers, for example everything except file names and folders. Command line: `search --without name`.
- Fixed: two Macs sharing a backup folder deleted each other's backups. sti now only tidies up its own.
- Fixed: sorting by relevance took several seconds with many results, now milliseconds.
- Please update sti on all Macs before they use the same destination. Older versions do not have this protection.

## 0.11.0 (2026-12-26)

### Neu
- Der Bereich „Duplikate“ in sti heißt jetzt „Duplikate & Gelöschtes“ und hat zwei Registerkarten. Neu ist die Liste der Screenshots, deren Datei es nicht mehr gibt.
  Sie lassen sich in der Einzelansicht ansehen und nach einer Sicherheitsabfrage einzeln oder gesammelt aus der Datenbank löschen, samt Text, Beschreibung und Vorschau.

### English
- The “Duplicates” area in sti is now called “Duplicates & Deleted” and has two tabs. The new one lists screenshots whose file no longer exists.
  You can open them in the detail view and, after a confirmation prompt, delete them from the database one by one or all together, including text, description and preview.

## 0.10.0 (2026-12-26)

### Neu
- Neuer Bereich „KI-Abfragen“ in sti: Fragen in ganzen Sätzen stellen, etwa „Wann ist mein Termin beim Zahnarzt?“. Die Antwort kommt mit Beleg und Bild.
  sti zeigt beim Warten jeden Suchschritt und schreibt danach zu jedem Bild, warum es passen könnte. Das Augensymbol öffnet die Einzelansicht mit Beschreibung und Metadaten,
  die Pfeile blättern durch die Treffer. Gesucht wird immer mit deutschen und englischen Wörtern.
  Alles läuft mit dem vorhandenen KI-Modell auf dem Mac. Auf der Kommandozeile: `sti-cli ask`.
- KI-Programme wie Claude können auf Wunsch in den Screenshots suchen (Model Context Protocol, MCP). Der Zugang liest nur und ist ab Werk aus.
  Einschalten in sti unter „Quellen & Einstellungen“ oder mit `sti-cli init --mcp on`.
  Text, Bilder, Dateipfade, einzelne Ordner und Kategorien lassen sich sperren.
- Dauerhafte Fehler, etwa bei winzigen Bildern, lassen sich im Bereich „Fehler“ einzeln oder alle akzeptieren. Die Übersicht gilt dann als vollständig und verlinkt die Liste.

### Behoben
- Die Zahl „Fehler“ in der Übersicht ließ Fehler bei der Betriebssystem-Erkennung aus.

### English
- New “AI Queries” area in sti: ask questions in whole sentences, such as “When is my dentist appointment?”. The answer comes with its source and the image.
  While you wait, sti shows each step of the search, and afterwards it adds a note to each image on why it might match. The eye symbol opens the detail view with description and
  metadata, and the arrows move through the results. The search always uses German and English words.
  Everything runs on the Mac with the existing AI model. On the command line: `sti-cli ask`.
- AI programs such as Claude can search the screenshots if you allow it (Model Context Protocol, MCP). Access is read only and off by default.
  Turn it on in sti under “Sources & Settings” or with `sti-cli init --mcp on`.
  Text, images, file paths, individual folders and categories can be withheld.
- Permanent errors, for example with tiny images, can be accepted in the “Errors” area, one by one or all at once. The overview then counts as complete and links to the list.
- Fixed: the “Errors” number in the overview left out errors in detecting the operating system.

## 0.9.0 (2026-12-25)

### Neu
- stv gibt es als Web-App für iPhone, iPad und Android: mit eigenem Symbol, ohne Adressleiste, und sie startet auch ohne Internet.
- In der Web-App öffnet auf Wunsch Face ID, Fingerabdruck oder der Gerätecode die gemerkte Datenbank. Das Passwort liegt dafür verschlüsselt auf dem Gerät.
- Der Viewer ist auf kleinen Bildschirmen besser zu bedienen: größere Tippflächen, kompaktere Leiste, Wischen blättert in der Einzelansicht.

### Behoben
- Blaue Knöpfe waren beim Überfahren mit der Maus kaum lesbar.

### English
- stv is available as a web app for iPhone, iPad and Android: with its own icon, without an address bar, and it also starts without internet.
- In the web app, Face ID, fingerprint or the device passcode can open the remembered database. For this, the password is stored encrypted on the device.
- The viewer is easier to use on small screens: larger touch targets, a more compact bar, and swiping moves between images in the detail view.
- Blue buttons were hard to read when hovering with the mouse.

## 0.8.0 (2026-12-25)

### Neu
- stv gibt es als Programm für Windows, mit S3, WebDAV, „Original öffnen“, gemerkten Passwörtern, Anleitung und beiden Sprachen.
- Alle Programme enthalten einen Link zur Projektseite auf GitHub.
- Die Anleitung ist leichter zu finden: in sti und im Viewer links unten, im S3-Fenster und mit F1.
- sti zeigt beim Eintippen eines eigenen Passworts, wie stark es ungefähr ist, und warnt bei schwachen.
- „Erzeugen“ schlägt Passwörter mit 256 Bit vor. Eine kürzere Fassung mit 130 Bit zum Abtippen ist wählbar (`sti-cli password publish --generate --short`).

### Behoben
- „ohne Kategorie“ erscheint in der englischen Oberfläche jetzt auf Englisch.
- S3: Änderte sich eine Vorschau unbemerkt, blieb ihr Paket dauerhaft hängen. sti packt es jetzt beim nächsten Mal neu.
- Die Mac-Programme enthalten keine Ordnerpfade des Rechners mehr, auf dem sie gebaut wurden.

### Geprüft
- Verschlüsselung: Zusätzliche Tests belegen, dass sich kein Nonce wiederholt und dass vertauschte, verdoppelte, fehlende oder fremde Blöcke auffallen. Am Dateiformat ändert sich nichts.

### English
- stv is available as a Windows program, with S3, WebDAV, “Open original”, remembered passwords, user guide and both languages.
- All programs contain a link to the project page on GitHub.
- The user guide is easier to find: at the bottom left in sti and in the viewer, in the S3 window and with F1.
- sti shows roughly how strong your own password is while you type it, and warns about weak ones.
- “Generate” now suggests passwords with 256 bits. A shorter version with 130 bits is available for typing.
- S3: If a preview changed unnoticed, its pack got stuck. sti now packs it again the next time.
- The Mac programs no longer contain folder paths of the computer they were built on.
- More tests for the encryption; the file format is unchanged.

## 0.7.1 (2026-12-24)

### Verbessert
- Stromausfall: Backups und veröffentlichte Dateien werden erst sicher auf die Platte geschrieben, dann eingesetzt. Ältere Backups löscht sti erst, wenn das neue geprüft ist.
- Der Mac bleibt auch beim Einlesen, Veröffentlichen und Sichern wach (bisher nur bei Texterkennung und KI).
- Endet ein Lauf unerwartet, setzt sti ihn bei eingeschaltetem Zeitplan etwa eine Minute nach dem nächsten Start fort, höchstens dreimal hintereinander.

### English
- Power failure: backups and published files are written safely to disk before they replace anything. Older backups are deleted only after the new one has been checked.
- The Mac now also stays awake while reading in, publishing and backing up.
- If a run ends unexpectedly and the schedule is on, sti resumes it about a minute after the next start, at most three times in a row.

## 0.7.0 (2026-12-24)

### Neu
- sti, stv, `stv.html` und `sti-cli` gibt es auf Deutsch und Englisch. Voreingestellt ist die Sprache des Systems, umstellen lässt sie sich unter „Sprache / Language“.
- Ausführliche Anleitung ohne Fachsprache auf Deutsch und Englisch: im Menü „Hilfe“ von sti und stv, über „?“ im Viewer und als Datei im dmg.
- sti zeigt die letzten Läufe mit lesbarem Datum.

### English
- sti, stv, `stv.html` and `sti-cli` are now available in German and English. They follow the system language; change it under “Sprache / Language”.
- Detailed user guide in plain language: in the Help menu of sti and stv, via “?” in the viewer and as a file in the dmg.

## 0.6.0 (2026-12-24)

Bitte stv überall mit ersetzen (App und `stv.html`): Die Fassungen bis 0.5.0 haben eine Sicherheitslücke.

### Sicherheit
- Viewer: Wer in den S3- oder WebDAV-Speicher schreiben konnte, konnte dem Viewer eine unverschlüsselte, präparierte Datenbank unterschieben und so das Passwort abgreifen. Vom S3-Speicher nimmt der Viewer jetzt nur noch Verschlüsseltes an, von WebDAV keinen Klartext mehr, sobald dort einmal verschlüsselt veröffentlicht wurde.
- Viewer: Alle Inhalte der Datenbank erscheinen nur noch als Text, und der Browser führt ausschließlich die mitgelieferten Skripte aus.
- Viewer: Liefert der Server eine ältere Fassung als die bekannte, wird sie abgelehnt oder es erscheint eine Warnung.
- sti: Nach einem Wechsel des Verschlüsselungs-Passworts wird beim nächsten automatischen Lauf neu veröffentlicht. sti weist nach dem Wechsel darauf hin.

### Neu
- Trifft sti nach einem Update auf eine ältere Datenbank, fragt es nach und bietet die Aktualisierung an. Vorher entsteht eine Sicherungskopie, bei einem Fehler bleibt alles wie zuvor. Auf der Kommandozeile: `sti-cli db upgrade`.
- Der Viewer öffnet auch Datenbanken älterer Versionen und passt sie nur im Arbeitsspeicher an.

## 0.5.0 (2026-12-24)

### Neu in sti
- Backups „Smart“ aufbewahren, wählbar ab 3 Backups: höchstens eines pro Tag. Bei mehr als 10 Backups bleibt für die letzten 7 Tage je eines, davor eines pro Woche. Aufgeräumt wird nach dem nächsten Backup. Auf der Kommandozeile: `sti-cli init --backup-smart on`.

### Geändert
- Beim Aufräumen löscht sti nur noch Dateien mit genau dem eigenen Namensmuster. Umbenannte Kopien im Backup-Ordner bleiben liegen und zählen nicht mit.

## 0.4.1 (2026-12-23)

### Behoben
- Viewer in kleinen Fenstern (auch in sti): Das Bild lag in der Detailansicht über dem Text. Schmale Fenster zeigen das Bild jetzt über dem Text, breitere und niedrige beides nebeneinander.
- Der Filter verdeckte in schmalen Fenstern die Kopfzeile. Ein Klick daneben schließt ihn jetzt.
- Das Spaltenmenü ragte in kleinen Fenstern über den Rand; es bleibt nun im Fenster und lässt sich scrollen.
- Der S3-Dialog passt auch auf sehr schmale Bildschirme.
- sti: Die vier Kacheln der Übersicht stehen immer in einer Reihe.

## 0.4.0 (2026-12-23)

Achtung: neues Datenbankformat (Schema v3). Ältere Viewer öffnen damit veröffentlichte Datenbanken nicht mehr, bitte stv überall mit ersetzen.

### Neu
- sti veröffentlicht auf S3-kompatiblen Speicher (z. B. Tigris), immer verschlüsselt. Nach dem ersten Mal gehen nur die komprimierte Text-Datenbank und neue Vorschaubilder hoch.
- `stv.html` öffnet diese Daten als lokale Datei in jedem aktuellen Browser: verbinden, Datenbank-Passwort eingeben, suchen. Vorschaubilder kommen nach Bedarf.
- „Auf diesem Gerät merken“: Zugang, Datenbank und angesehene Bilder bleiben verschlüsselt im Browser; die Suche geht dann auch ohne Internet. Neue Fassungen werden gemeldet, Suche und Filter bleiben stehen.
- `sti-cli`: `init --s3 …`, `password s3`, `s3-test`.

### Bekannte Grenzen
- Mit Tigris im Alltag getestet; andere S3-Anbieter sind noch nicht geprüft.
- Bei 10.000 Bildern braucht die Seite rund 1 GB Arbeitsspeicher.

## 0.3.0 (2026-12-23)

### Neu in sti
- Das KI-Modell lässt sich unter „Quellen & Einstellungen“ an einen wählbaren Ort laden: mit Fortschritt, anhaltbar, fortsetzbar und per Prüfsumme geprüft. Auf der Kommandozeile: `sti-cli model download`. Das bisherige Download-Skript entfällt.
- Zeitplan: automatisch indizieren und danach in Publish-Ordner und auf WebDAV veröffentlichen, von alle 15 Minuten bis täglich. Hochgeladen wird nur, wenn es Neues gibt; gescheiterte Uploads werden nachgeholt.
- Hintergrundbetrieb mit Symbol in der Menüleiste, auf Wunsch ab der Anmeldung.
- Die Übersicht zeigt den letzten WebDAV-Upload mit Ergebnis; dasselbe steht als Notiz in der Arbeits-Datenbank und in `sti-cli status`.

### Neu in stv (Mac)
- Datenbank direkt von einem WebDAV-Server öffnen. stv hält eine lokale Kopie, prüft alle 5 Minuten auf eine neue Fassung und tauscht sie auf Knopfdruck aus; Suche und Filter bleiben stehen. Ohne Netz geht die letzte Fassung weiter.
- „Original öffnen“ und „Im Finder zeigen“, auch wenn die Screenshots hier unter einem anderen Pfad liegen. „Originaldateien …“ vergleicht einen Ordner mit der Datenbank.
- Passwort verschlüsselter Datenbanken auf Wunsch im Schlüsselbund merken.

### Behoben
- Relative Pfade waren falsch, wenn der Quellordner hinter einem symbolischen Link lag.
- Systemmeldungen erscheinen auf Deutsch.

### Bekannte Grenzen
- WebDAV (Hoch- und Herunterladen) ist bisher nur gegen einen lokalen Testserver geprüft.
- Die Windows-Hülle von stv ist nicht enthalten; unter Windows geht `stv-0.3.0.html` im Browser, ohne WebDAV und ohne Öffnen der Originale.

## 0.2.0 (2026-12-23)

Achtung: neues Datenbankformat (Schema v2). Ältere Viewer öffnen damit veröffentlichte Datenbanken nicht mehr, bitte stv überall mit ersetzen.

### Neu in sti
- Sichtbare Domains, E-Mail-Adressen und das Betriebssystem werden in eigenen Feldern gespeichert.
- Abbrechen ohne Verlust, Fehlendes nachholen, zweite Beschreibungssprache nachträglich ergänzen.
- Doppelte Dateien werden angezeigt.
- Veröffentlichte Datenbanken lassen sich verschlüsseln (AES-256-GCM mit scrypt).
- Veröffentlichen auf einen WebDAV-Server, dort standardmäßig verschlüsselt.

### Neu in stv
- Zoomregler und verschiebbarer Bildausschnitt.
- Kurzbeschreibung vor den einklappbaren Langbeschreibungen, Sprache wählbar.
- Tags einklappbar; Passwortabfrage für verschlüsselte Datenbanken; Einstellungen bleiben nach Neustart erhalten.

### Bekannte Grenzen
- Windows 10 und 11 sowie Android werden nicht immer richtig erkannt.
- Der WebDAV-Upload ist bisher nur gegen einen lokalen Testserver geprüft.
- Die Windows-Hülle von stv ist nicht enthalten; unter Windows geht `stv-0.2.0.html` im Browser.

## 0.1.0 (2026-12-22)

Erste interne Fassung: Einlesen, Texterkennung, KI-Beschreibungen, Suche und Viewer. Ohne Pakete.
