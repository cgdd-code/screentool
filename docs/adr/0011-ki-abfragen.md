# ADR 0011: KI-Abfragen mit dem lokalen Modell

Status: angenommen (Dezember 2026), Ablauf mit 0.13.0 erweitert, siehe „Nachtrag 0.13.0“

## Ausgangslage
Nutzer möchten Fragen zu ihren Screenshots stellen, ohne Inhalte an einen Anbieter zu schicken. Über MCP (ADR 0010) liest meist ein fremder Dienst mit.
Das Modell für die Bildbeschreibungen (ADR 0003) ist ohnehin vorhanden.

## Entscheidung
- Bereich „KI-Abfragen“ in sti und `sti-cli ask`. Umfang: finden und kurze Auskünfte aus einem Bild. Keine Summen, Vergleiche oder Zusammenfassungen vieler Bilder.
- Ablauf: Modell bildet Suchbegriffe und Zeitraum → Suche ohne Modell (`Archive`) → Modell antwortet nur aus höchstens sechs Treffern → Prüfung ohne Modell.
- Ohne wörtlich im Bildtext stehenden Beleg zeigt sti keine Antwort, nur die Treffer. Stehen Zahlen der Antwort nicht so im Bild oder in der Frage, warnt sti.
- Bildinhalte gelten als Material, nicht als Anweisung. Das Modell hat keine Werkzeuge, seine Ausgabe ist durch eine Grammatik gebunden.
- Die Freigaben für fremde KI-Programme gelten hier nicht: Es verlässt nichts den Mac.
- Fragen und Antworten werden weder gespeichert noch protokolliert.
- In sti teilen sich Indizierung und Abfragen ein geladenes Modell. Nach fünf Minuten ohne Nutzung gibt sti den Speicher frei.

- Teilen Frage und Bild kein Wort, vergleicht ein zweiter, kurzer Modellaufruf, ob beide dieselbe Sache meinen. Bei Zweifel zeigt sti die Antwort mit Warnung.
  Für alle Fragen eingeschaltet, warnte die Prüfung bei 12 von 35 richtigen Antworten; so begrenzt bei 3.

- Das Modell bildet Suchbegriffe immer auf Deutsch und Englisch, und beim Antworten liest es die Beschreibungen beider Sprachen. Die Fassungen entstehen unabhängig voneinander,
  die englische nennt oft mehr. Gemessen an acht Bildern ohne Text, bei denen nur die englische Beschreibung das Gesuchte nennt: alle acht beantwortet. Vorher fand sti von den ersten
  drei nur eines und beantwortete keines, dann brach der Lauf mit einer Endlosausgabe ab; dafür gibt es jetzt einen zweiten Versuch mit Wiederholungsstrafe.
- Während der Wartezeit zeigt sti die wirklich ausgeführten Schritte: Suchbegriffe, Zeitraum, gelesene Bilder, geprüfte Stelle. Einen inneren Gedankengang hat das Modell nicht,
  deshalb stellt sti keinen nach.
- Nach der Antwort schreibt ein eigener Modellaufruf je Treffer einen Satz, warum das Bild passt oder passen könnte. Er kostet rund 4 s und verzögert die Antwort nicht.
  Die Auswahl selbst trifft die Suche, nicht das Modell; der Satz ist eine nachträgliche Lesehilfe. Sätze mit Zahlen, die weder im Bild noch in der Frage stehen, fallen weg.
  Daneben stehen immer die Suchwörter, die im Bild vorkommen. Diese Angabe entsteht ohne Modell.
  Im Test befolgte das Modell hier zunächst eine Anweisung aus einem Screenshot. Seitdem stehen die Regeln hinter dem Material. Ganz ausschließen lässt sich das nicht;
  die Folge wäre ein falscher Satz, denn Werkzeuge hat das Modell nicht.
- Die Einzelansicht in sti ist nativ gebaut (`ImageDetails`, `HitDetail`) und zeigt dieselben Angaben wie stv. Änderungen an der Detailansicht betreffen beide.

## Messung (Dezember 2026, 300 künstliche Bilder, Qwen3-VL-4B, Release-Build)
| | Deutsche Fragen | Englische Fragen, deutsche Bilder |
|---|---|---|
| Richtige Antwort | 23 von 24 | 10 von 11 |
| Falsche Antwort, obwohl nichts Passendes da ist | 0 von 13 | 3 von 12, davon 2 mit Warnung |
| Unnötige Warnung | 0 | 2 |

Median 6 s je Frage. Die Regeln entstanden an denselben Fragen; auf echten Daten sind mehr Fehler zu erwarten.

## Nachtrag 0.13.0: breiter suchen, gründlich nur bei Bedarf
Anlass: „Ich habe schwarze Sneaker gekauft, ich glaube 2019. Wann war das?“ fand nichts, weil im Bild „Sportschuhe“ und ein anderes Jahr standen.

- Das Modell liefert Begriffe in Gruppen (Sache, gesuchte Angabe, Eigenschaften, Synonyme, Oberbegriff), je deutsch und englisch. `QueryTerms` macht daraus ohne Modell mehrere
  Suchen und vereint die Ranglisten (Reciprocal Rank Fusion). `Archive.search` für MCP bleibt unverändert.
- Ein Zeitraum gibt nur Vorrang. Die Antwort sagt, wenn der Screenshot nicht daraus stammt (`outside`). Die Frage geht bei unsicherem Jahr ohne dieses Jahr an das Modell, sonst wählt es
  lieber das falsche Bild im richtigen Jahr.
- Ohne belegte oder nur mit unsicherer Antwort folgt die gründliche Stufe: weitere Wörter, 30 Beschreibungen überfliegen, höchstens acht plus die drei besten der Suche genau lesen.
  Der Zwischenstand bleibt sichtbar; „Das genügt mir“ beendet nur diese Stufe.
- In der gründlichen Stufe gelten strengere Regeln, weil viel nur Ähnliches nachrückt: Der Vergleich von Bild und Frage läuft immer, und ein Datum oder Betrag ohne ein Wort dazu gilt nicht als Beleg.
- Steht im Bild kein Datum, bildet sti den Satz mit dem Aufnahmetag selbst (`captured`). Eine Antwort auf „Wann“ muss einen Zeitpunkt nennen.
- Verändert das Modell eine Zahl, zeigt sti statt seines Satzes die Stelle aus dem Bild.
- Weitere belegte Funde (`alternatives`) sucht sti erst nach der Antwort, damit diese nicht wartet.
- Den Kontext ganz zu füllen bringt nichts: Das kleine Modell verwechselt bei viel Material mehr, und 10.000 Token kosten rund 1,5 GB zusätzlichen Speicher.

Gemessen mit künstlichen Bildern auf demselben Rechner (Release-Build). „Schwierig“: andere Wörter als im Bild, falsches Jahr, kein Datum, ähnliche Ablenker; 1500 Bilder.

| | 0.12.0 | 0.13.0 |
|---|---|---|
| Bisherige Fragen richtig | 33 von 35 | 35 von 35 |
| Bisherige Fragen, nichts Passendes da: trotzdem Antwort | 3 von 25, davon 2 mit Warnung | 3 von 25, davon 2 mit Warnung |
| Schwierige Fragen: richtiges Bild dabei | 17 von 24 | 24 von 24 |
| Schwierige Fragen richtig | 11 von 24 | 21 von 24, übrige ohne Antwort |
| Schwierige Fragen, nichts Passendes da: trotzdem Antwort | 0 von 8 | 2 von 8, beide mit Warnung |
| Warnung bei richtiger Antwort | 2 von 35 und 0 von 24 | 4 von 35 und 3 von 24 |
| Median, längste | 6 s, 12 s | 9 bis 10 s, 24 s |
| Spitzenspeicher | 4,2 GB | 4,3 GB |

Auch hier entstanden die Regeln an denselben Fragen. Einzelne Ergebnisse hängen zudem davon ab, welche Fragen vorher liefen.

## Grenzen
- Am unsichersten sind Fragen in einer anderen Sprache als die Bilder.
- Der Beleg beweist, dass die Stelle im Bild steht, nicht, dass sie die Frage richtig beantwortet. Deshalb steht das Bild immer daneben.
- Die Zahlenprüfung erkennt keine falschen Namen und keine ausgeschriebenen Zahlen.
- Nur auf dem Mac; stv im Browser hat kein Modell.
