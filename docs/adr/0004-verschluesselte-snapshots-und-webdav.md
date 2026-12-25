# ADR 0004 – Verschlüsselte Snapshots und WebDAV-Upload

Status: angenommen (2026-12-23)

## Kontext
Veröffentlichte Datenbanken enthalten erkannten Text und Vorschaubilder aller Screenshots und können an unsicheren Orten
liegen (Sync-Dienst, WebDAV-Server). Gewünscht: optionale, möglichst quantensichere Verschlüsselung, Passworteingabe im
Viewer, Upload per WebDAV mit Verschlüsselung als Voreinstellung.

## Entscheidung
- **Dateiformat STVENC01** (`Sources/STCore/SealedFile.swift`, `web/stv/src/crypt.js`; Aufbau in `docs/DATABASE.md`):
  scrypt (N=2^17, r=8, p=1, 128 MB) leitet den Schlüssel ab, AES-256-GCM verschlüsselt in 4-MiB-Blöcken. Der Kopf ist
  mitauthentifiziert; Blocknummer und Schlusskennung im Nonce machen Vertauschen und Abschneiden erkennbar.
- **Quantensicherheit:** nur symmetrische Verfahren, kein RSA/ECC. Bekannte Quantenangriffe (Grover) senken die Sicherheit
  von AES-256 höchstens auf etwa 128 Bit. Post-Quanten-Verfahren wie ML-KEM lösen den Schlüsselaustausch, den es hier nicht
  gibt. Die Grenze ist das Passwort: mindestens 12 Zeichen, sti kann eines mit 256 Bit erzeugen (siehe Nachtrag).
- **scrypt statt PBKDF2**, weil speicherhart: Raten auf Grafikkarten wird teuer. Geprüfte Umsetzungen: `CryptoExtras` aus
  swift-crypto (war transitiv vorhanden) und @noble/hashes (eingebettet). AES-GCM kommt aus CryptoKit bzw. WebCrypto.
- **Kein Klartext am Ziel:** Snapshots entstehen im privaten Temp-Ordner. Ohne Passwort wird nicht veröffentlicht, nie
  unverschlüsselt ausgewichen. Die eigene Fassung der anderen Art wird im Publish-Ordner nach dem Umschalten entfernt.
- **WebDAV:** nur https mit gültigem Zertifikat (http nur auf 127.0.0.1 für Tests), keine Umleitungen, Upload unter
  Zwischennamen, Größenprüfung, dann `MOVE`. Auf dem Server löscht sti nur eigene Zwischendateien und warnt vor altem Klartext.
- **Passwörter** liegen im macOS-Schlüsselbund, das WebDAV-Passwort je Server und Benutzer. Der Viewer behält das Passwort
  nur im Speicher der geöffneten Seite.
- Damit gibt es eine zweite Ausnahme von „kein Netzwerk zur Laufzeit“: der vom Nutzer eingerichtete WebDAV-Upload in sti.
  stv blieb zunächst ohne Netzwerkzugriff; seit ADR 0005 liest stv.app auf Wunsch von WebDAV.

## Folgen
− Dateiname, Größe und Änderungszeit bleiben sichtbar. Arbeits-DB und Backups sind nicht verschlüsselt (FileVault nutzen).
− Frühere unverschlüsselte Fassungen können in der Versionshistorie eines Sync-Dienstes weiterbestehen.
− Vergessenes Passwort: Datei verloren; sti kann mit neuem Passwort neu veröffentlichen.
− Jeder Upload überträgt die ganze Datei. Server mit selbst signiertem Zertifikat brauchen ein im System vertrautes Zertifikat.
− WebCrypto verlangt einen sicheren Kontext: stv.app, lokal geöffnete `stv.html` oder https – nicht http im LAN.

## Nachtrag 2026-12-24 (Version 0.8.0)
Drei Empfehlungen wurden geprüft:
- **Nonce-Eindeutigkeit:** war erfüllt. Jede Datei und jedes Paket hat einen eigenen Schlüssel, darin zählt die Blocknummer bzw. Position. Jetzt durch Tests
  belegt. Dabei gefunden: Änderte sich eine Vorschau unbemerkt, lehnte sti den Upload zu Recht ab, packte aber nie neu. Behoben.
- **Blockprüfung:** war erfüllt (Kopf als AAD, Blocknummer und Schlusskennung im Nonce). Vertauschen, Verdoppeln, Entfernen, Anhängen und Austauschen
  zwischen Dateien prüfen jetzt Tests in Swift und in drei Browsern.
- **Passwörter:** Erzeugt werden 52 Zeichen (Schlüsselstärke 256 Bit), wahlweise 26 Zeichen (130 Bit). Praktisch sind beide nicht zu erraten. Für eigene
  Passwörter schätzt `PasswordStrength` die Stärke anhand typischer Muster. „Länge mal Zeichenvorrat“ wäre irreführend, wirkliche Entropie ist einem
  Passwort nicht anzusehen. Schwache Passwörter lösen eine Warnung aus, kein Verbot.

**Bekannte Grenze:** Eine ältere, aber echte Fassung ist richtig verschlüsselt und deshalb nur im Vergleich mit einer schon gesehenen erkennbar. stv merkt
sich dafür die zuletzt gesehene; ein Gerät, das die Datenbank zum ersten Mal öffnet, kann es nicht bemerken.
