# screentool

[English](#english) · [Deutsch](#deutsch)

<a id="english"></a>
<a href="#new"><img src="docs/bilder/stern.svg" width="28" alt=""> <b>New version 0.13.0</b></a>

## Find every screenshot again

screentool makes thousands of screenshots searchable. It reads the text in the images and describes what they show, using AI that runs on your own Mac. After that, a keyword is all you need.

![screentool-viewer (stv) with sample screenshots shown as cards](docs/bilder/stv-karten-en.png)

### Two components

- **screentool-indexer (sti)** is the indexing service on your Mac. It reads in your screenshot folders, recognizes text, describes the images and stores everything in a database. It never changes your screenshots.
- **screentool-viewer (stv)** is the search and research tool for all platforms. It runs as a single HTML file in any current browser and is also available as an app for Mac and Windows.

| Find a booking by typing “Hawaii” | screentool-indexer (sti) on the Mac |
|---|---|
| ![Detail view of a booking confirmation in screentool-viewer (stv)](docs/bilder/stv-reise-en.png) | ![Overview in screentool-indexer (sti)](docs/bilder/sti-en.png) |

All screenshots use made-up data.

### What it is good for

- **Find the booking confirmation for Hawaii.** Type “Hawaii”, “Honolulu” or the name of the hotel. You do not need to know the file name.
- **Show what an offer promised.** The web shop has changed its page, but your screenshot still shows the price and the 5-year warranty, along with the capture date.
- **Find images without any text.** Text recognition (OCR) only finds words. The AI also describes what can be seen, so “red bicycle” finds the photo. It can make mistakes; the image itself is what counts.

### Private by design

- Text recognition and AI run locally on your Mac. No image and no text is sent to any service for this.
- Copies for other devices are encrypted with AES-256, which is considered safe against quantum computers as far as is known today. On S3 encryption is mandatory, for WebDAV it is on by default, and for a folder you turn it on yourself.
- The working database and the backups on your Mac are not encrypted. Please use FileVault.

### Open

- The database is an ordinary SQLite file with a [documented format](docs/DATABASE.md) (in German).
- Free licence: [Apache 2.0](LICENSE). Third-party components: [THIRD_PARTY_LICENSES.md](THIRD_PARTY_LICENSES.md).

### Getting started

You need a Mac with an Apple chip and macOS 15 or newer. Download the `.dmg` file from the [releases](https://github.com/cgdd-code/screentool/releases/latest) and follow the [user guide](docs/guide.md). The apps are not notarized by Apple, so macOS asks for confirmation the first time. For searching on Windows, the same page has a `.zip` with screentool-viewer (stv).

How long indexing takes, how much storage you need and how to search on an iPhone: [frequently asked questions](https://cgdd-code.github.io/screentool/faq/).

Step by step with pictures: [four example setups](https://cgdd-code.github.io/screentool/setup/) – one Mac, Mac plus Windows, two Macs plus iPhone, and a shared cloud folder for several computers.

Command line, S3 setup, building and tests: [technical reference](docs/reference.md). Architecture decisions: [`docs/adr/`](docs/adr) (in German).

### Built with AI

screentool was vibe-coded: an AI wrote the program code following a human's instructions. This includes the encryption, which has not been reviewed by independent experts.

### Disclaimer

The software is provided free of charge and without any warranty. You use it at your own risk. To the extent permitted by law, all liability for damages is excluded, for example from data loss, wrong results or errors in the encryption. Please keep your own backups. The [Apache License 2.0](LICENSE), sections 7 and 8, is authoritative.

<a id="new"></a>
### New version 0.13.0

- **More thorough answers.** The AI queries in screentool-indexer (sti) now also search with similar words and broader terms, in German and English. Ask about sneakers and it finds running shoes too. If that is not enough, it searches more thoroughly by itself. You see what it has found so far and why it keeps going, and you can say at any time: that is enough. If there are several matching answers, they are listed below. [How AI queries work](docs/guide.md#ask)
- **The year can be wrong.** “I think it was 2019” no longer limits the search. That year comes first, the others stay in. If the image shows no date, sti gives you the day the screenshot was taken and tells you so. [How to ask without knowing the year](docs/guide.md#ask)

New since version 0.10:

- **Search several Macs together.** Do you take screenshots on more than one Mac? screentool-indexer (sti) can now publish from each of them to the same place, whether that is a folder, a WebDAV server or S3 storage. screentool-viewer (stv) searches them all at once and shows which Mac each image is on. No Mac overwrites another one's database without asking any more. [How to combine several Macs](docs/guide.md#macs)
- **Choose what to search.** Does your search word turn up in countless file names? Now you can leave out individual areas, for example file names, and search only the text in the image, descriptions or tags. By default, everything is searched. [How to narrow down the results](docs/guide.md#search)
- **Clear out deleted screenshots.** screentool-indexer (sti) now shows you every screenshot whose file no longer exists. You can take another look at each one and then remove it from the database for good, one by one or all together. sti always asks first. [How to clean up](docs/guide.md#sti)
- **Ask your screenshots.** Ask screentool-indexer (sti) a question in a whole sentence, such as “When is my dentist appointment?”. It uses the AI model that already describes your images. You get a short answer, along with the passage it comes from and the image. You can follow each step of the search, and every image comes with a note on why it might match. Everything stays on your Mac. The AI can make mistakes, so compare the answer with the image. [How AI queries work](docs/guide.md#ask)
- **Connect your own AI agents.** screentool-indexer (sti) includes an MCP server. Through this open interface, AI programs can search your screenshots, for example your own agent with a local model, or Claude. Access is read only and off by default, and you decide what is visible. With a local model, everything stays on your Mac. An online service such as Claude, however, receives the content it reads. [How to connect an AI program](docs/guide.md#agents)

---

<a id="deutsch"></a>
<a href="#neu"><img src="docs/bilder/stern.svg" width="28" alt=""> <b>Neue Version 0.13.0</b></a>

## Finde jeden Screenshot wieder

screentool macht Tausende Screenshots durchsuchbar. Es liest den Text in den Bildern und beschreibt, was darauf zu sehen ist, mit einer KI, die auf deinem eigenen Mac läuft. Danach genügt ein Stichwort.

![screentool-viewer (stv) mit Beispiel-Screenshots als Karten](docs/bilder/stv-karten-de.png)

### Zwei Komponenten

- **screentool-indexer (sti)** ist der Indexdienst auf deinem Mac. Er liest deine Screenshot-Ordner ein, erkennt Text, beschreibt die Bilder und speichert alles in einer Datenbank. Deine Screenshots verändert er nie.
- **screentool-viewer (stv)** ist das Werkzeug zum Suchen und Recherchieren auf allen Plattformen. Es läuft als einzelne HTML-Datei in jedem aktuellen Browser und ist auch als App für Mac und Windows erhältlich.

| Buchung finden mit dem Stichwort „Hawaii“ | screentool-indexer (sti) auf dem Mac |
|---|---|
| ![Detailansicht einer Buchungsbestätigung im screentool-viewer (stv)](docs/bilder/stv-reise-de.png) | ![Übersicht im screentool-indexer (sti)](docs/bilder/sti-de.png) |

Alle Screenshots zeigen erfundene Daten.

### Wofür das gut ist

- **Die Buchungsbestätigung für Hawaii finden.** Tippe „Hawaii“, „Honolulu“ oder den Namen des Hotels. Den Dateinamen musst du nicht kennen.
- **Vorzeigen, was im Angebot stand.** Der Webshop hat seine Seite geändert, aber dein Screenshot zeigt noch Preis und 5 Jahre Garantie, dazu das Aufnahmedatum.
- **Bilder ganz ohne Text finden.** Texterkennung (OCR) findet nur Wörter. Die KI beschreibt auch, was zu sehen ist, und so findet „rotes Fahrrad“ das Foto. Sie kann sich irren, maßgeblich ist immer das Bild selbst.

### Datenschutzfreundlich

- Texterkennung und KI laufen lokal auf deinem Mac. Kein Bild und kein Text wird dafür an einen Dienst geschickt.
- Kopien für andere Geräte werden mit AES-256 verschlüsselt, das nach heutigem Stand auch gegen Quantencomputer als sicher gilt. Auf S3 ist die Verschlüsselung Pflicht, bei WebDAV voreingestellt, für einen Ordner schaltest du sie selbst ein.
- Arbeits-Datenbank und Backups auf deinem Mac sind nicht verschlüsselt. Bitte nutze FileVault.

### Offen

- Die Datenbank ist eine gewöhnliche SQLite-Datei mit [dokumentiertem Format](docs/DATABASE.md).
- Freie Lizenz: [Apache 2.0](LICENSE). Komponenten anderer: [THIRD_PARTY_LICENSES.md](THIRD_PARTY_LICENSES.md).

### Loslegen

Du brauchst einen Mac mit Apple-Chip und macOS 15 oder neuer. Lade die `.dmg`-Datei aus den [Releases](https://github.com/cgdd-code/screentool/releases/latest) und folge der [Anleitung](docs/anleitung.md). Die Apps sind nicht von Apple beglaubigt, deshalb fragt macOS beim ersten Öffnen nach. Zum Suchen unter Windows liegt dort auch eine `.zip`-Datei mit dem screentool-viewer (stv).

Wie lange die Indizierung dauert, wie viel Speicher du brauchst und wie du auf dem iPhone suchst: [häufige Fragen](https://cgdd-code.github.io/screentool/de/faq/).

Schritt für Schritt mit Bildern: [vier Beispiele zum Einrichten](https://cgdd-code.github.io/screentool/de/setup/) – ein Mac, Mac und Windows, zwei Macs und iPhone sowie ein gemeinsamer Cloud-Ordner für mehrere Computer.

Kommandozeile, S3-Einrichtung, Bauen und Tests: [technische Referenz](docs/referenz.md). Architekturentscheidungen: [`docs/adr/`](docs/adr).

### Mit KI programmiert

screentool ist per Vibe-Coding entstanden: Eine KI hat den Programmcode nach Vorgaben eines Menschen geschrieben. Das gilt auch für die Verschlüsselung, und sie wurde nicht von unabhängigen Fachleuten geprüft.

### Haftungsausschluss

Die Software wird kostenlos und ohne jede Gewährleistung bereitgestellt. Die Nutzung erfolgt auf eigene Gefahr. Soweit gesetzlich zulässig, ist jede Haftung für Schäden ausgeschlossen, etwa durch Datenverlust, falsche Ergebnisse oder Fehler in der Verschlüsselung. Bitte sichere deine Daten selbst. Maßgeblich ist die [Apache-Lizenz 2.0](LICENSE), Abschnitte 7 und 8.

<a id="neu"></a>
### Neue Version 0.13.0

- **Fragen gründlicher beantworten.** Die KI-Abfragen im screentool-indexer (sti) suchen jetzt auch mit ähnlichen Wörtern und Oberbegriffen, auf Deutsch und Englisch. Fragst du nach Sneakern, findet er auch Sportschuhe. Reicht das nicht, sucht er von selbst gründlicher. Du siehst dabei, was schon gefunden ist und warum er weitersucht, und kannst jederzeit sagen: Das genügt mir. Gibt es mehrere passende Antworten, stehen sie darunter. [So funktionieren KI-Abfragen](docs/anleitung.md#ask)
- **Das Jahr darf falsch sein.** „Ich glaube, das war 2019“ engt die Suche nicht mehr ein. Dieses Jahr hat Vorrang, die anderen bleiben dabei. Steht im Bild kein Datum, nennt dir sti den Tag der Aufnahme und sagt das dazu. [So fragst du ohne genaues Jahr](docs/anleitung.md#ask)

Seit Version 0.10 neu:

- **Mehrere Macs gemeinsam durchsuchen.** Du machst Screenshots auf mehr als einem Mac? Der screentool-indexer (sti) kann jetzt von jedem aus an dasselbe Ziel veröffentlichen, ob Ordner, WebDAV-Server oder S3-Speicher. Der screentool-viewer (stv) durchsucht alle auf einmal und zeigt, auf welchem Mac ein Bild liegt. Kein Mac überschreibt mehr ungefragt die Datenbank eines anderen. [So legst du mehrere Macs zusammen](docs/anleitung.md#macs)
- **Suchbereiche abwählen.** Dein Suchwort steht in unzähligen Dateinamen? Jetzt kannst du einzelne Bereiche auslassen, etwa die Dateinamen, und nur im Text der Bilder, in Beschreibungen oder Tags suchen. Ab Werk wird alles durchsucht. [So grenzt du Treffer ein](docs/anleitung.md#search)
- **Gelöschte Screenshots aufräumen.** Der screentool-indexer (sti) zeigt dir jetzt alle Screenshots, deren Datei es nicht mehr gibt. Du kannst jeden noch einmal ansehen und dann endgültig aus der Datenbank entfernen, einzeln oder gesammelt. sti fragt vorher immer nach. [So räumst du auf](docs/anleitung.md#sti)
- **Frag deine Screenshots.** Stell screentool-indexer (sti) eine Frage in ganzen Sätzen, etwa „Wann ist mein Termin beim Zahnarzt?“. Dafür nutzt er das KI-Modell, das schon deine Bilder beschreibt. Du bekommst eine kurze Antwort mit der passenden Stelle und dem Bild dazu. Jeden Suchschritt kannst du mitlesen, und zu jedem Bild steht, warum es passen könnte. Alles bleibt auf deinem Mac. Die KI kann sich irren, vergleiche die Antwort deshalb mit dem Bild. [So funktionieren KI-Abfragen](docs/anleitung.md#ask)
- **Eigene KI-Agenten anbinden.** screentool-indexer (sti) bringt einen MCP-Server mit. Über diese offene Schnittstelle können KI-Programme in deinen Screenshots suchen, zum Beispiel ein eigener Agent mit lokalem Modell oder Claude. Der Zugang liest nur und ist ab Werk aus, und du legst fest, was sichtbar ist. Mit einem lokalen Modell bleibt alles auf deinem Mac. Ein Online-Dienst wie Claude erhält dagegen die Inhalte, die er liest. [So bindest du ein KI-Programm an](docs/anleitung.md#agents)
