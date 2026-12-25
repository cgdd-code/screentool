# ADR 0009 – Installierbare Web-App und Entsperren mit Face ID oder Fingerabdruck

Status: angenommen (2026-12-25)

## Kontext
stv soll auf iPhone, iPad und Android wie eine App nutzbar sein, ohne App Store und ohne zweiten Quelltext. Das Passwort bei jedem Start einzutippen,
ist auf dem Handy mühsam.

## Entscheidung
- **Dieselbe Seite, zwei Ausgaben:** `web/build.sh` erzeugt `stv.html` (eine Datei, unverändert streng) und `dist/webapp` (mit Manifest, Service Worker, Icons).
  Nur die Web-App erlaubt in der CSP zusätzlich `manifest-src`, `worker-src` und `img-src 'self'`. Die Oberfläche erkennt sie am Verweis auf das Manifest.
- **Service Worker nur für das Programm:** Er beantwortet allein Anfragen nach den eigenen, beim Bauen festgelegten Dateien. S3-Anfragen fasst er nicht an.
  Beim Installieren vergleicht er SHA-256-Summen, damit während einer Veröffentlichung keine Mischung aus alt und neu entsteht. Das schützt nicht vor einem
  böswilligen Webserver, denn der liefert auch `sw.js`.
- **Neue Version auf Knopfdruck**, weil ein Neuladen die geöffnete Datenbank schließt. Wird die App ganz beendet, gilt sie beim nächsten Start von selbst.
- **Entsperren über WebAuthn „prf“:** Ein Passkey (Gerät, `userVerification: required`) liefert zu einem zufälligen Salz einen geheimen Wert. Daraus entsteht per
  HKDF-SHA256 ein AES-256-GCM-Schlüssel, der das Datenbank-Passwort verschlüsselt. In IndexedDB liegen nur Passkey-Kennung, Salz, Nonce und Verschlüsseltes.
  Die Signatur wird nicht geprüft, denn das Geheimnis selbst ist der Nachweis. Ohne „prf“ gibt es kein Entsperren, keine schwächere Ersatzlösung.
- **Hinterlegt wird das Passwort**, nicht der abgeleitete Schlüssel, weil jede Veröffentlichung ein neues Salz hat.
- **Nur auf Wunsch**, nur für die gemerkte Datenbank. Wechsel des Datenbank-Passworts, „Gemerktes löschen“ und „Ausschalten“ entfernen es.
- Start der Abfrage per Knopf, nicht von selbst: Browser verlangen dafür eine Berührung.

## Folgen
− Wer den Gerätecode kennt, kann entsperren. Passkeys können über iCloud oder Google auf andere Geräte gelangen, das verschlüsselte Passwort nicht.
− Eine im Hintergrund offene App bleibt entsperrt, bis das System sie beendet.
− Der Browser räumt Passkeys nur teilweise auf (`signalUnknownCredential`); übrige löscht der Nutzer in den Geräteeinstellungen.
− Speicher und Passkey hängen an der Adresse. Unter `NAME.github.io` teilen sich alle Projektseiten desselben Kontos beides.
− Auf iOS ist der Speicher der installierten App getrennt von Safari: erst installieren, dann verbinden.
− WebDAV und Originaldateien gibt es im Browser weiterhin nicht.
− Geprüft in Chromium (virtueller Passkey mit „prf“) und WebKit (nachgestellte Passkeys), nicht auf echten Geräten.
