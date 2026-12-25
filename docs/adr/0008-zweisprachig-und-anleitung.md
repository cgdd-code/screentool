# ADR 0008 – Oberfläche auf Deutsch und Englisch, eingebaute Anleitung

Status: angenommen (2026-12-24)

## Entscheidung
- Ein Programm für beide Sprachen statt zweier Fassungen. Der deutsche Wortlaut ist der Schlüssel: Swift `tr("…")` (`Localization.swift`, `English.swift`),
  Viewer ``T`…` `` (`i18n.js`, `english.js`). Eigene Tabelle statt String Catalog, weil dieselbe Technik auch in `sti-cli` und `STCore` ohne Bundle läuft
  und der Wechsel sofort wirkt.
- Voreinstellung ist die Systemsprache (weder Deutsch noch Englisch: Englisch). Auswahl „Sprache / Language“ in sti, stv und `stv.html`; CLI: `STI_LANGUAGE=de|en`.
  In den Hüllen gibt die App die Sprache vor (`STV_NATIVE.lang`). Datums- und Zahlenformate folgen der Region.
- Davon unabhängig ist die Sprache der KI-Beschreibungen. Nur bei einer Neueinrichtung mit englischer Oberfläche ist Englisch voreingestellt.
- Anleitung für Laien als Markdown (`docs/anleitung.md`, `docs/guide.md`). `web/guide.py` macht daraus beim Bauen HTML: mit Bildern für das Hilfefenster der
  Apps und das dmg, ohne Bilder in `stv.html`. Keine Skripte, kein Nachladen.

## Aktuell halten
`scripts/check-texts.py` läuft bei jedem `web/build.sh`, also auch vor jedem Release, und bricht ab, wenn
- ein Text keine englische Fassung hat, ein Eintrag überflüssig ist oder Platzhalter abweichen,
- die Anleitungen eine andere Version nennen als das Programm (nach Durchsicht auf neue Funktionen anpassen),
- eine **fett** gesetzte Beschriftung im Programm nicht mehr vorkommt oder beide Fassungen verschieden aufgebaut sind.

Ob eine neue Funktion verständlich beschrieben ist, kann kein Skript prüfen; dafür gilt die Regel in `AGENTS.md`.

## Folgen
- Bereits gespeicherte Meldungen (z. B. `last_error`) behalten die Sprache, in der sie entstanden sind.
- Von macOS gestellte Menüs wechseln erst nach einem Neustart der App.
- Die Windows-Hülle hat eigene Texte, beide Fassungen stehen nebeneinander: `Lang.T("Deutsch", "English")`. `check-texts.py` prüft sie nicht.
