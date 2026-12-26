# Anleitung zu screentool

Stand: Version 0.13.0 · [English version](guide.md)

Diese Anleitung ist für alle gedacht, die screentool einfach benutzen möchten. Technische Vorkenntnisse brauchst du nicht. Du findest sie jederzeit im Menü „Hilfe“ von sti und stv, über den Knopf „?“ in der Suche und dort auch mit der Taste F1. Fachwörter erklärt das [kleine Wörterbuch](#words) am Ende. Fett gedruckt sind immer Beschriftungen, die du genau so im Programm findest.

## Inhalt

- [Was macht screentool?](#what)
- [Installieren und zum ersten Mal öffnen](#install)
- [In fünf Schritten startklar](#start)
- [Screenshots suchen und finden](#search)
- [KI-Abfragen: Fragen stellen](#ask)
- [sti im Überblick](#sti)
- [Automatisch arbeiten lassen](#auto)
- [Auf anderen Geräten suchen](#publish)
- [Claude und andere KI-Programme anbinden](#agents)
- [Sicherungskopien (Backups)](#backup)
- [Updates](#update)
- [Datenschutz und Sicherheit](#privacy)
- [Wenn etwas nicht klappt](#trouble)
- [Kleines Wörterbuch](#words)

<a id="what"></a>
## Was macht screentool?

Viele Menschen sammeln über die Jahre Tausende Screenshots und finden später keinen mehr wieder. screentool macht sie durchsuchbar: Es liest den Text in den Bildern, beschreibt, was zu sehen ist, und merkt sich beides. Danach genügt ein Stichwort wie „Rechnung“ oder „Bahnhof“, um das passende Bild zu finden.

screentool besteht aus zwei Programmen:

| Programm | Aufgabe |
|---|---|
| sti | Der Sammler. Er liest deine Screenshots ein, erkennt Texte und schreibt Beschreibungen. sti läuft auf einem Mac. |
| stv | Der Sucher. Damit findest du Bilder wieder. stv gibt es als Programm für Mac und Windows und als Datei `stv.html` für jeden Browser. |

Zwei Dinge sind wichtig zu wissen:

- Deine Screenshots werden nie verändert. sti schaut sie nur an. Es verschiebt, löscht und benennt nichts um.
- Alles passiert auf deinem Mac. Auch die künstliche Intelligenz (KI) läuft dort. Ins Internet geht nur, was du selbst einrichtest.

Neue Versionen und alles Weitere findest du auf der [Projektseite bei GitHub](https://github.com/cgdd-code/screentool). In allen Programmen führt der Link **screentool auf GitHub** dorthin.

<a id="install"></a>
## Installieren und zum ersten Mal öffnen

Du brauchst einen Mac mit Apple-Chip (M1 oder neuer) und macOS 15 oder neuer.

1. Öffne die Datei, deren Name mit `screentool-` beginnt und mit `.dmg` endet.
2. Ziehe sti und stv auf den Ordner „Programme“.
3. Öffne sti. Beim ersten Mal meldet macOS, dass es das Programm nicht prüfen konnte. Schließe die Meldung.
4. Öffne die Systemeinstellungen, dann „Datenschutz & Sicherheit“. Weiter unten steht „Dennoch öffnen“. Klicke darauf und bestätige.
5. Wiederhole das für stv.

Die Meldung kommt, weil screentool nicht bei Apple angemeldet ist. Nach dem ersten Öffnen erscheint sie nicht mehr.

### stv unter Windows

Du brauchst Windows 10 oder 11 (64 Bit, x64).

1. Lade die Datei, deren Name mit `stv-` beginnt und mit `-windows-x64.zip` endet.
2. Entpacke sie ganz, zum Beispiel in einen eigenen Ordner. Alle Dateien müssen zusammenbleiben.
3. Öffne `stv.exe`. Fehlt „.NET Desktop Runtime“, bietet Windows den Download bei Microsoft an.
4. Warnt Windows vor dem unbekannten Programm, klicke auf „Weitere Informationen“ und dann auf „Trotzdem ausführen“.

Eine Datenbank öffnest du im Menü „Datei“. Dort steht auch „WebDAV-Verbindung …“.

### Sprache ändern

sti und stv folgen der Sprache deines Macs. Anders einstellen kannst du sie in sti unter **Quellen & Einstellungen** ganz oben, in stv im Menü „stv“, jeweils bei „Sprache / Language“. Unter Windows hat stv dafür ein eigenes Menü. Die Menüs ganz oben am Bildschirm wechseln erst nach einem Neustart des Programms. In der Datei `stv.html` steht die Auswahl links unten.

<a id="start"></a>
## In fünf Schritten startklar

![Das Fenster von sti mit der Übersicht](bilder/sti-de.png)

1. Öffne sti und klicke links auf **Quellen & Einstellungen**.
2. Klicke auf **Ordner hinzufügen …** und wähle den Ordner mit deinen Screenshots. Unterordner gehören automatisch dazu. Du kannst mehrere Ordner angeben.
3. Gehe weiter nach unten zu **KI-Modell** und klicke auf **Herunterladen**. Das Modell ist etwa 3,1 GB groß und wird nur einmal geladen. Du kannst diesen Schritt auslassen, dann gibt es aber keine Beschreibungen. Die Suche nach Text in den Bildern geht trotzdem.
4. Wähle bei **Backup-Ordner** einen Ordner für Sicherungskopien, am besten auf einem anderen Laufwerk.
5. Klicke links auf **Übersicht** und dann oben rechts auf **Indizieren**.

sti arbeitet nun los. Ein Balken zeigt den Fortschritt und die geschätzte Restzeit.

> Wie lange dauert das? Texterkennung geht schnell. Für eine Beschreibung braucht die KI auf einem schnellen Mac etwa 10 Sekunden pro Bild, auf älteren Macs länger. Bei 1.000 Bildern sind das rund drei Stunden, bei 10.000 gut ein Tag. Du kannst jederzeit auf **Abbrechen** klicken oder sti beenden: Alles Fertige bleibt gespeichert, und beim nächsten Mal geht es dort weiter.

Beim nächsten Mal bearbeitet sti nur neue Bilder. Das geht dann schnell.

<a id="search"></a>
## Screenshots suchen und finden

Zum Suchen gibt es zwei Wege: In sti links auf **Viewer** klicken, oder stv öffnen. Beide sehen gleich aus. In stv wählst du beim ersten Mal über **Öffnen** die Datei `screentool.sqlite` aus deinem [Publish-Ordner](#publish).

![Suche mit Trefferliste und Filtern](bilder/viewer-de.png)

### Suchen

Tippe ein oder mehrere Wörter in das Suchfeld oben. Die Treffer erscheinen sofort.

- Mehrere Wörter: Es erscheinen nur Bilder, zu denen alle Wörter passen.
- Wortanfänge genügen: „Rech“ findet auch „Rechnung“.
- Groß- und Kleinschreibung spielt keine Rolle.
- Gesucht wird im Text der Bilder, in den Beschreibungen, in den Tags und in den Dateinamen.

### Treffer eingrenzen

Links stehen die Filter. Fehlen sie, blendet sie der Trichter oben rechts ein.

| Filter | Wofür |
|---|---|
| **Suchen in** | Welche Bereiche das Suchfeld oben durchsucht. Anfangs sind es alle |
| **Dateiname** | Teil des Dateinamens, auch eines früheren |
| **Zeitraum** | Nur Bilder aus bestimmten Tagen, zum Beispiel **30 Tage** |
| **Mac** | Nur Bilder von einem bestimmten Mac. Erscheint, wenn du [mehrere Macs](#macs) zusammen durchsuchst |
| **Kategorie** | Zum Beispiel nur Rechnungen, Chats oder Karten |
| **Tags** | Stichwörter, die sti vergeben hat. Ein Klick wählt sie aus, ein zweiter wieder ab |
| **nur noch vorhandene Dateien** | Blendet Bilder aus, deren Datei es nicht mehr gibt |

Findest du zu viel, zum Beispiel weil dein Suchwort in vielen Dateinamen steht? Dann entferne unter **Suchen in** das Häkchen bei **Dateiname und Ordner**. Neben der Trefferzahl steht dann „nicht überall gesucht“. **Alles durchsuchen** schaltet wieder alle Bereiche ein, ebenso jeder Neustart.

Über der Trefferliste stellst du die **Sortierung** ein. **Liste** und **Karten** wechseln zwischen Tabelle und großen Vorschaubildern. In der Tabelle bestimmst du unter **Spalten ▾**, was angezeigt wird.

### Ein Bild genauer ansehen

Klicke auf einen Treffer. Du siehst das Bild groß, daneben Beschreibung, erkannten Text, Aufnahmezeit und Speicherort.

- Klick ins Bild oder der Regler darunter: größer und kleiner. Vergrößert lässt sich der Ausschnitt mit der Maus verschieben.
- Pfeiltasten links und rechts: voriges und nächstes Bild.
- **Original öffnen**: öffnet die echte Datei im gewohnten Programm.
- **Im Finder zeigen**: zeigt, in welchem Ordner sie liegt.

Die beiden letzten Knöpfe gibt es nur in stv für den Mac und in sti. Liegen die Bilder auf diesem Mac an einer anderen Stelle, klicke links unten auf **Originaldateien …** und wähle den Ordner einmal aus.

<a id="ask"></a>
## KI-Abfragen: Fragen stellen

Im Bereich **KI-Abfragen** von sti fragst du in einem ganzen Satz, zum Beispiel: „Wann ist mein Termin beim Zahnarzt?“ sti sucht die passenden Screenshots und antwortet kurz. Alles läuft auf deinem Mac, nichts wird verschickt.

1. Klicke links auf **KI-Abfragen**.
2. Tippe deine Frage ein und klicke auf **Fragen**. Das dauert meist einige Sekunden, beim ersten Mal etwas länger. Währenddessen siehst du, wonach sti sucht und welche Bilder es liest.
3. Vergleiche die Antwort mit dem Bild darunter. Unter **Beleg** steht die Stelle, aus der sie stammt.

Unter **Auch möglich** stehen weitere Antworten mit Beleg, zum Beispiel wenn du zweimal schwarze Sneaker gekauft hast. Unter **Weitere Treffer** stehen andere Bilder, die passen könnten. Findet sti keine eindeutige Antwort, sagt es das und zeigt nur die Bilder.

Wenn die erste Suche nicht reicht: Findet sti keine sichere Antwort, sucht es von selbst gründlicher, mit weiteren Wörtern und in mehr Bildern. Das kann eine halbe Minute dauern. Oben steht, was sti gerade tut und warum. Darunter siehst du bei **Bisher gefunden**, was schon da ist, und kannst jedes Bild öffnen. Ist das Richtige dabei, klicke auf **Das genügt mir**. sti hört dann auf und behält das Ergebnis. **Abbrechen** verwirft die Frage dagegen ganz.

Wenn du das Jahr nicht genau weißt: Frag ruhig „Ich habe schwarze Sneaker gekauft, ich glaube 2019. Wann war das?“ sti schaut zuerst in diesem Jahr, lässt die anderen aber nicht aus. Stammt der Screenshot aus einer anderen Zeit, steht das bei der Antwort. Zeigt das Bild gar kein Datum, nennt sti den Tag der Aufnahme und sagt das dazu.

Ein paar Sekunden nach der Antwort schreibt die KI zu jedem Bild einen Satz, warum es passt oder nur vielleicht passt. Darunter stehen die Suchwörter, die wirklich im Bild vorkommen. Bei **So hat sti gesucht** kannst du die Schritte noch einmal nachlesen.

Mit dem Augensymbol (**Details zeigen**) öffnest du ein Bild groß, mit Beschreibung, erkanntem Text und allen Angaben zur Datei. Mit den Pfeilen oben oder auf der Tastatur blätterst du durch die Treffer. Hast du das Bild vergrößert, verschiebst du den Ausschnitt mit gedrückter Maustaste. **Original öffnen** öffnet die Bilddatei, **Im Finder zeigen** zeigt ihren Speicherort.

- Das geht gut: etwas finden und kurze Auskünfte, die in einem Bild stehen, etwa ein Termin, ein Preis oder eine Nummer.
- Das geht nicht zuverlässig: Summen, Vergleiche und Zusammenfassungen vieler Bilder.

> Gut zu wissen: Die KI kann sich irren. Steht eine Zahl so nicht im Bild oder passt das Bild vielleicht nicht zur Frage, warnt dich sti. sti sucht immer mit deutschen und englischen Wörtern. Am besten fragst du trotzdem in der Sprache, die auf den Bildern steht. Verlass dich bei Wichtigem auf das Bild, nicht auf die Antwort.

Für die Abfragen brauchst du das KI-Modell aus den Einstellungen. sti merkt sich deine Fragen nicht.

<a id="sti"></a>
## sti im Überblick

Links im Fenster wählst du den Bereich:

| Bereich | Was du dort findest |
|---|---|
| **Übersicht** | Starten, Fortschritt, letzte Läufe und was noch fehlt |
| **Quellen & Einstellungen** | Alles, was du festlegen kannst |
| **Duplikate & Gelöschtes** | Dateien, die mehrfach vorhanden sind, und Einträge, zu denen es keine Datei mehr gibt |
| **Fehler** | Bilder, mit denen etwas nicht geklappt hat. **Erneut versuchen** startet einen neuen Anlauf. Dauerhafte Fehler kannst du akzeptieren |
| **Viewer** | Die Suche |
| **KI-Abfragen** | Fragen in ganzen Sätzen stellen |

### Vollständigkeit

In der Übersicht zeigt der Kasten **Vollständigkeit**, wie viele Bilder schon fertig sind. **Fehlendes nachholen** ergänzt, was fehlt, zum Beispiel nach einem Abbruch oder wenn du das KI-Modell erst später geladen hast. **Nur OCR und Labels** lässt die langsamen Beschreibungen aus.

Manche Fehler bleiben dauerhaft, zum Beispiel bei Bildern, die nur wenige Pixel groß sind. Im Bereich **Fehler** kannst du sie mit **Auswahl akzeptieren** oder **Alle akzeptieren** abhaken. sti versucht sie dann nicht mehr, und die Übersicht zeigt wieder grüne Haken. Mit **Anzeigen** dahinter kommst du zur Liste. Dort holst du sie mit **Auswahl wieder öffnen** zurück.

### Duplikate und Gelöschtes

Der Bereich **Duplikate & Gelöschtes** hat zwei Registerkarten.

- **Duplikate** zeigt Dateien, die mehrfach vorhanden sind. sti löscht davon nichts.
- **Gelöscht** zeigt Screenshots, die in keinem Quellordner mehr liegen, zum Beispiel weil du die Datei gelöscht hast. In der Datenbank sind sie noch, mit Text, Beschreibung und Vorschaubild. Deshalb findest du sie auch weiterhin in der Suche.

Mit dem Augensymbol (**Details zeigen**) oder einem Doppelklick siehst du dir einen Eintrag genau an. Willst du ihn auch aus der Datenbank entfernen, klicke dort auf **Eintrag löschen …**. In der Liste geht das für mehrere zugleich mit **Auswahl löschen …** oder **Alle löschen …**. sti fragt jedes Mal nach, bevor es etwas entfernt.

> Achtung: Das Löschen lässt sich nicht rückgängig machen. Es betrifft nur die Datenbank, nie deine Dateien. Vorhandene Backups behalten die Daten. Veröffentlichte Kopien ändern sich erst beim nächsten Veröffentlichen, und auf S3 verschwinden die alten Vorschaubilder ungefähr eine Woche danach.

Die Liste entspricht dem letzten Lauf. Hast du gerade erst etwas gelöscht, klicke zuerst in der Übersicht auf **Indizieren**.

### Wichtige Einstellungen

- **Sprache der Beschreibungen**: Deutsch, Englisch oder beides. Beides dauert etwa doppelt so lang. Diese Einstellung ist unabhängig von der Sprache des Programms.
- **KI-Beschreibungen pro Lauf**: teilt sehr viele Bilder auf mehrere Läufe auf.
- **Online-Platzhalter von Sync-Diensten herunterladen und lesen**: Cloud-Dienste zeigen manchmal Dateien an, die noch gar nicht auf dem Mac liegen. Ist dies aus, überspringt sti solche Dateien. Ist es an, lädt der Mac sie herunter, was Platz und Datenvolumen braucht.
- **Arbeits-Datenbank**: Hier merkt sich sti alles. Mit **Verschieben …** ziehst du sie auf ein anderes Laufwerk um. Verschiebe die Datei nicht selbst im Finder.

<a id="auto"></a>
## Automatisch arbeiten lassen

Unter **Quellen & Einstellungen** findest du den Abschnitt **Zeitplan & Hintergrund**:

1. Wähle bei **Automatisch indizieren und veröffentlichen**, wie oft sti nachsehen soll, zum Beispiel jede Stunde.
2. Schalte **Im Hintergrund weiterlaufen (Symbol in der Menüleiste)** ein. Dann darfst du das Fenster schließen, und oben rechts am Bildschirm bleibt ein kleines Symbol.
3. Mit **Bei der Anmeldung im Hintergrund starten** startet sti nach dem Einschalten des Macs von selbst.

### Ruhezustand und Stromausfall

- Solange sti arbeitet, hält es den Mac wach. Der Bildschirm darf ausgehen. Klappst du einen Laptop zu, macht sti nach dem Aufklappen weiter.
- Fällt der Strom aus, bleiben fertige Ergebnisse gespeichert. Nur die letzten Bilder werden eventuell noch einmal bearbeitet.
- Ist der Zeitplan eingeschaltet, macht sti etwa eine Minute nach dem nächsten Start von selbst weiter. Ohne Zeitplan klickst du in der Übersicht auf **Fehlendes nachholen**. Kamen gerade neue Bilder dazu, klicke stattdessen auf **Indizieren**.

Über das Symbol in der Menüleiste siehst du den Stand, öffnest das Fenster oder beendest sti.

<a id="publish"></a>
## Auf anderen Geräten suchen

Damit du deine Screenshots auch auf anderen Geräten findest, gibt sti eine Kopie der Datenbank heraus. Das heißt hier „veröffentlichen“. Es bedeutet nicht, dass sie im Internet für alle sichtbar wird. Du bestimmst, wohin sie geht.

| Weg | Gut geeignet, wenn |
|---|---|
| Ordner | du schon einen Cloud-Ordner nutzt, der auf allen Geräten gleich ist |
| WebDAV | du einen eigenen Server oder eine Cloud mit WebDAV hast und stv auf einem Mac oder unter Windows nutzt |
| S3 | du mit dem Browser oder mit stv suchen möchtest, auch auf Handy und Tablet |

### Zuerst: Passwort festlegen

1. Gehe zu **Quellen & Einstellungen**, Abschnitt **Verschlüsselung**.
2. Klicke auf **Erzeugen**, um ein sicheres Passwort vorzuschlagen, und dann auf **Speichern**.
3. Schreibe das Passwort auf oder lege es in deinem Passwort-Programm ab. Das erzeugte Passwort steht vollständig unter dem Eingabefeld, **Kopieren** legt es in die Zwischenablage.

Das erzeugte Passwort ist sehr lang. Musst du es auf anderen Geräten abtippen, klicke auf den kleinen Pfeil an **Erzeugen** und wähle **Kürzer zum Abtippen (130 Bit)**. Auch dieses lässt sich praktisch nicht erraten.

Du kannst auch ein eigenes Passwort eintippen, mit mindestens 12 Zeichen. sti zeigt darunter, wie stark es ungefähr ist. Das ist eine Schätzung: Ob es zum Beispiel den Namen deines Hundes enthält, weiß sti nicht. Gut sind fünf oder mehr zufällig gewählte Wörter. Ein schon gespeichertes Passwort bewertet sti nicht von selbst. Zum Prüfen tippst du es einfach noch einmal ein, speichern musst du dafür nicht.

> Achtung: Ohne dieses Passwort lassen sich die verschlüsselten Dateien nicht mehr öffnen. Niemand kann es wiederherstellen.

### Weg 1: Ordner

1. Wähle bei **Publish-Ordner (darf im Sync-Ordner liegen)** einen Ordner, zum Beispiel in deinem Cloud-Ordner. Er darf nicht im Ordner mit den Screenshots liegen.
2. Schalte **Datenbanken im Publish-Ordner verschlüsseln** ein, wenn der Ordner in einer Cloud liegt.
3. Klicke in der Übersicht auf **Jetzt veröffentlichen**. Danach geschieht das nach jedem Lauf von selbst, solange **Nach jedem Lauf veröffentlichen** eingeschaltet ist.

Im Ordner liegen dann zwei Dateien: `screentool.sqlite` mit großen Vorschaubildern und `screentool-lite.sqlite`, die kleiner ist und nur Mini-Bilder enthält. Verschlüsselt endet der Name zusätzlich auf `.enc`. Öffne eine davon auf dem anderen Gerät mit stv.

### Weg 2: WebDAV

1. Trage in sti unter **WebDAV-Server** die Adresse, den Benutzer und das Passwort ein. Die Angaben bekommst du von deinem Anbieter.
2. Lass **Auf dem Server verschlüsseln (empfohlen)** eingeschaltet.
3. Klicke auf **Speichern und testen**. Erscheint **Verbindung in Ordnung**, stimmt alles.
4. Öffne auf dem anderen Gerät stv und trage dieselben Angaben ein. Auf dem Mac klickst du dafür oben auf „WebDAV“, unter Windows im Menü „Datei“ auf „WebDAV-Verbindung …“.

### Weg 3: S3-Speicher für den Browser

S3 ist eine Art Online-Speicher, den viele Firmen anbieten. Das Einrichten ist etwas aufwendiger, danach genügt auf jedem Gerät ein Browser. Am einfachsten lässt du dir einmal helfen.

1. Lege beim Anbieter einen privaten Speicherplatz an. Er heißt dort „Bucket“.
2. Lege zwei Schlüssel an: einen, der schreiben darf, für sti, und einen, der nur lesen darf, für die Suche.
3. Erlaube im Bucket den Zugriff aus dem Browser. Die Einstellung heißt „CORS“. Trage ein: Origins `*`, Methoden `GET` und `HEAD`, Headers `*`, Expose Headers `ETag`.
4. Trage in sti unter **S3-Speicher** Adresse, Bucket und den Schreib-Schlüssel ein und klicke auf **Speichern und testen**.
5. Öffne auf dem anderen Gerät stv oder die Datei `stv.html`, klicke auf **Mit S3-Speicher verbinden …** und trage den Lese-Schlüssel ein. Danach fragt die Seite nach dem Passwort der Datenbank.

Mit **auf diesem Gerät merken** genügt beim nächsten Mal das Passwort, und die Suche geht auch ohne Internet. Auf fremden oder gemeinsam genutzten Geräten schalte das nicht ein.

<a id="macs"></a>
### Mehrere Macs gemeinsam

Du sammelst Screenshots auf zwei oder mehr Macs? Dann kann sti auf jedem davon laufen und alles an dasselbe Ziel veröffentlichen. stv durchsucht sie zusammen.

1. Richte sti auf dem ersten Mac ein und veröffentliche wie oben beschrieben.
2. Trage auf dem zweiten Mac dasselbe Ziel ein und bei **Verschlüsselung** dasselbe Passwort.
3. Gib jedem Mac bei **Name dieses Macs** einen Namen, den du wiedererkennst, zum Beispiel „Büro“.
4. Klicke auf dem zweiten Mac in der Übersicht auf **Jetzt veröffentlichen**. sti meldet, dass dort schon ein anderer Mac veröffentlicht, und überschreibt nichts.
5. Klicke auf **Gemeinsam veröffentlichen**. Der zweite Mac bekommt am Ziel einen eigenen Bereich. Das fragt sti nur einmal.

In stv steht bei jedem Bild, auf welchem Mac es liegt. Durchgestrichen heißt: Es wurde dort gefunden, die Datei gibt es aber nicht mehr. Haben mehrere Macs dasselbe Bild, erscheint es nur einmal, mit allen Namen. Links unter **Mac** schränkst du die Suche auf einzelne Macs ein.

- **Ersetzen …** ist nur richtig, wenn der andere Mac nicht mehr benutzt wird. Seine veröffentlichte Datenbank wird dann durch die neue ersetzt.
- Mit einem Ordner findet stv für Mac und Windows die anderen Macs von selbst. Im Browser wählst du bei **Öffnen…** alle Datenbanken auf einmal aus. Die weiteren liegen im Unterordner `macs`.
- Hat ein Mac ein anderes Passwort, fragt stv jedes Mal eigens danach.
- Die Suche und die **KI-Abfragen** in sti zeigen weiterhin nur die Bilder dieses Macs.
- Auch der Backup-Ordner darf derselbe sein. Jeder Mac räumt nur seine eigenen Kopien auf.

> Wichtig: Aktualisiere sti auf allen Macs auf Version 0.12 oder neuer, bevor du sie zusammenlegst. Ältere Versionen kennen den Schutz nicht und überschreiben sich gegenseitig.

### stv als App auf Handy und Tablet

Aus der Webseite von stv wird mit wenigen Schritten eine App. Sie hat ein eigenes Symbol und startet auch ohne Internet. Du brauchst dafür Weg 3, also den S3-Speicher, und die Adresse, unter der stv als Web-App liegt.

1. Öffne die Adresse auf dem iPhone oder iPad in Safari, auf Android in Chrome.
2. Auf iPhone und iPad: Tippe auf „Teilen“ und dann auf „Zum Home-Bildschirm“. Auf Android: Tippe auf **Installieren** oder im Menü des Browsers auf „App installieren“.
3. Öffne stv über das neue Symbol. Tippe erst jetzt auf **Mit S3-Speicher verbinden …**, denn auf dem iPhone merkt sich die App alles getrennt von Safari.
4. Schalte **auf diesem Gerät merken** ein und klicke auf **Verbinden**.

Danach fragt stv, ob du beim nächsten Mal Face ID oder Fingerabdruck nutzen möchtest. Tippe auf **Einrichten** und bestätige. Dein Gerät legt dafür einen Passkey an, das ist ein Schlüssel, den nur dein Gerät freigibt. Später öffnest du die Datenbank mit **Mit Face ID oder Fingerabdruck öffnen**.

- Das Passwort gilt weiterhin. Bewahre es gut auf, zum Beispiel für ein neues Handy.
- Wer den Gerätecode deines Handys kennt, kann damit auch stv öffnen.
- Einrichten oder **Ausschalten** kannst du es jederzeit im Fenster **S3-Speicher …**. Einen übrig gebliebenen Passkey löschst du in den Einstellungen des Geräts bei den Passwörtern.
- Nicht jedes Gerät kann das. Nötig sind etwa iOS 18 oder ein aktuelles Android mit Google-Passwortmanager. Sonst bleibt es beim Passwort.
- In der Einzelansicht blätterst du durch Wischen und vergrößerst mit zwei Fingern.
- Gibt es eine neue Fassung, meldet stv: **Eine neue Version von stv ist da.** Tippe auf **Neu starten**.

<a id="agents"></a>
## Claude und andere KI-Programme anbinden

Für kurze Fragen genügen die [KI-Abfragen](#ask) in sti, dabei bleibt alles auf dem Mac. Für schwierigere Fragen kannst du ein KI-Programm auf deinem Mac in deinen Screenshots suchen lassen. Dann fragst du zum Beispiel: „Wann ist laut meinen Screenshots der Zahnarzttermin?“ Das KI-Programm darf nur lesen und kann nichts ändern. sti muss dafür nicht geöffnet sein.

> Wichtig: Was das KI-Programm liest, schickt es meist über das Internet an seinen Anbieter, auch private Texte und Bilder. Nur mit einem KI-Modell, das auf deinem Mac läuft, bleibt alles bei dir. Deshalb ist der Zugang zuerst aus.

1. Öffne **Quellen & Einstellungen** und suche den Abschnitt **KI-Programme (MCP)**.
2. Schalte **KI-Programme dürfen in den Screenshots suchen** ein und bestätige mit **Einschalten**.
3. Sperre, was das KI-Programm nicht sehen soll. Mit **Ordner sperren …** schließt du einen ganzen Ordner aus.
4. Klicke auf **Einrichtung kopieren** und wähle dein KI-Programm:
   - **Befehl für Claude Code**: im Terminal einfügen und die Eingabetaste drücken.
   - **Eintrag für Claude Desktop und andere**: in die Konfigurationsdatei des Programms einfügen. Claude Desktop zeigt sie in seinen Einstellungen unter „Entwickler“. Steht dort schon etwas, ergänze nur den Teil zu „screentool“ oder lass dir helfen.
5. Beende das KI-Programm und öffne es neu.

### Was du sperren kannst

- **Erkannten Text freigeben**: Ist dies aus, sieht das KI-Programm nur Beschreibung, Dateiname, Datum und Tags. Auch in der Beschreibung kann Privates stehen.
- **Bilder freigeben**: erlaubt es, einzelne Screenshots verkleinert anzusehen.
- **Dateipfade freigeben**: zeigt, in welchem Ordner ein Bild liegt.
- **Kategorien sperren**: blendet zum Beispiel alle Chats aus. Die KI ordnet Bilder aber manchmal falsch ein. Lege Vertrauliches deshalb in einen eigenen Ordner und sperre den Ordner.

Jede Änderung gilt sofort. Was ein KI-Programm schon gelesen hat, lässt sich nicht zurückholen.

<a id="backup"></a>
## Sicherungskopien (Backups)

Ein Backup schützt die Arbeit von sti, also Texte, Beschreibungen und Vorschaubilder. Deine Screenshots selbst sind darin nicht enthalten. Sichere sie bitte getrennt, zum Beispiel mit Time Machine.

- **Backup-Ordner**: Hier landen die Kopien. Ist ein Ordner gewählt, legt sti nach jedem Lauf eine an.
- **Backups behalten**: So viele Kopien bewahrt sti höchstens auf. Ältere löscht es.
- **Smart: über Tage und Wochen verteilen**: Statt der letzten Kopien behält sti höchstens eine pro Tag. Bei mehr als 10 Backups bleibt für die letzten 7 Tage je eine, davor eine pro Woche. So kannst du weiter zurückgehen.

Eine Kopie für immer behalten: Benenne die Datei im Finder um. Umbenannte Dateien löscht sti nie.

### Ein Backup wiederherstellen

1. Doppelklicke im Finder auf die Backup-Datei. Sie endet auf `.sqlite.gz` und wird dabei entpackt.
2. Lege die entpackte Datei an einen festen Platz auf deinem Mac, nicht in einen Cloud-Ordner.
3. Klicke in sti unter **Quellen & Einstellungen** bei **Arbeits-Datenbank** auf **Andere öffnen …** und wähle die Datei aus.

<a id="update"></a>
## Updates

1. Beende sti und stv. Läuft sti im Hintergrund, beende es über das Symbol in der Menüleiste mit **sti beenden**.
2. Ziehe die neuen Fassungen auf „Programme“ und ersetze die alten. Einstellungen und Datenbank bleiben erhalten.
3. Öffne beide wie beim [ersten Mal](#install). Es kann sein, dass macOS noch einmal nach dem Schlüsselbund fragt.
4. Ersetze auf anderen Geräten auch die Datei `stv.html` und unter Windows den ganzen Ordner mit `stv.exe`.

Manchmal braucht eine neue Version ein neues Datenbankformat. Dann fragt sti: **Datenbank aktualisieren?** Klicke auf **Sichern und aktualisieren**. sti legt vorher eine Sicherungskopie an, und falls etwas schiefgeht, bleibt alles beim Alten. Mit **Später** ändert sich nichts, sti kann dann aber noch nicht weiterarbeiten.

<a id="privacy"></a>
## Datenschutz und Sicherheit

- Texterkennung und KI laufen auf deinem Mac. Kein Bild und kein Text wird dafür verschickt.
- Ins Internet geht screentool nur in diesen Fällen: einmal zum Laden des KI-Modells und zu dem Server, den du selbst einträgst.
- Andere KI-Programme bekommen nur Zugang, wenn du ihn [einschaltest](#agents). Sie schicken Gelesenes meist an ihren Anbieter.
- Passwörter liegen im Schlüsselbund deines Macs, unter Windows in den Windows-Anmeldeinformationen, nicht in einer Datei. Die Web-App speichert das Passwort nur, wenn du Face ID oder Fingerabdruck einrichtest, und dann verschlüsselt.
- Auf S3 kommt nur Verschlüsseltes. Bei WebDAV ist die Verschlüsselung voreingestellt, beim Ordner schaltest du sie selbst ein.

> Gut zu wissen: Die Arbeits-Datenbank und die Backups auf deinem Mac sind nicht verschlüsselt. Schalte deshalb in den Systemeinstellungen unter „Datenschutz & Sicherheit“ FileVault ein. Dann kann niemand die Daten lesen, wenn der Mac verloren geht.

<a id="trouble"></a>
## Wenn etwas nicht klappt

| Problem | Das hilft |
|---|---|
| macOS öffnet das Programm nicht | „Dennoch öffnen“ wählen, siehe [Installieren](#install) |
| Es gibt keine Beschreibungen | Prüfen, ob unter **KI-Modell** steht: **Modell ist vorhanden**. Danach **Fehlendes nachholen** |
| Ein Bild fehlt in der Suche | Liegt es in einem der Quellordner? Dann **Indizieren** klicken. Bei Cloud-Ordnern prüfen, ob die Datei wirklich auf dem Mac liegt |
| Auf dem anderen Gerät fehlen neue Bilder | In sti **Jetzt veröffentlichen** klicken und warten, bis die Cloud fertig ist. In stv dann **Neu laden** |
| Ein Upload ist gescheitert | In der Übersicht steht unter **Veröffentlichen & Zeitplan** der Grund. Oft hilft **Speichern und testen** |
| Das Passwort wird nicht angenommen | Auf Groß- und Kleinschreibung achten. Nach einem Wechsel gilt das neue erst, wenn sti neu veröffentlicht hat |
| sti meldet einen anderen Mac am Ziel | Das ist ein Schutz, nichts wurde überschrieben. Meist ist **Gemeinsam veröffentlichen** richtig, siehe [Mehrere Macs](#macs) |
| In stv fehlt ein Mac | Über den Treffern steht der Grund. Oft hat dieser Mac ein anderes Passwort, oder die Cloud ist noch nicht fertig |
| Face ID oder Fingerabdruck geht nicht | Das Passwort eingeben. Danach im Fenster **S3-Speicher …** ausschalten und neu einrichten |
| Der Mac ist während der KI langsam | Unter **KI-Beschreibungen pro Lauf** eine kleinere Zahl wählen oder nachts laufen lassen |
| Das KI-Programm findet nichts | Prüfen, ob **KI-Programme dürfen in den Screenshots suchen** an ist. Hast du sti verschoben, die **Einrichtung kopieren** und neu eintragen |
| **KI-Abfragen** finden nichts | Die Sache genauer oder mit anderen Wörtern nennen, am besten mit solchen, die auf dem Bild stehen. Prüfen, ob das Bild schon indiziert ist |
| Es bleiben Fehler übrig | Im Bereich **Fehler** steht bei jedem Bild der Grund. Lässt er sich nicht beheben, akzeptiere ihn dort |

<a id="words"></a>
## Kleines Wörterbuch

| Wort | Bedeutung |
|---|---|
| Arbeits-Datenbank | Die Datei, in der sti alles speichert, was es über deine Bilder weiß |
| Backup | Eine Sicherungskopie |
| Indizieren | Bilder einlesen und durchsuchbar machen |
| KI-Modell | Das Programmteil, das Bilder beschreibt. Es läuft auf deinem Mac |
| MCP | Eine verbreitete Art, KI-Programme mit anderen Programmen zu verbinden |
| OCR | Texterkennung: Aus dem Bild eines Textes wird echter Text |
| Publish-Ordner | Der Ordner, in den sti die Kopie für andere Geräte legt |
| Quellordner | Ein Ordner mit deinen Screenshots |
| Schlüsselbund | Der Passwort-Speicher deines Macs |
| Tags | Stichwörter zu einem Bild |
| Verschlüsselt | Ohne Passwort nicht lesbar |
| WebDAV, S3 | Zwei verbreitete Arten, Dateien auf einem Server abzulegen |
