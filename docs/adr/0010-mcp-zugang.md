# ADR 0010 – Zugang für KI-Programme über MCP

Status: angenommen (2026-12-25)

## Kontext
Nutzer möchten ihre Screenshots mit eigenen KI-Programmen durchsuchen. Dafür gibt es das Model Context Protocol (MCP). sti verspricht bisher, dass Bilder und Texte
den Mac nicht verlassen. Ein angeschlossenes KI-Programm schickt Gelesenes aber meist an seinen Anbieter.

## Entscheidung
- **stdio statt Netzwerk:** Das KI-Programm startet `sti-cli mcp` als Unterprozess. Kein Port, kein Dienst, keine Anmeldung nötig.
- **Ab Werk aus.** Nach dem Einschalten ist alles freigegeben; Text, Bilder, Pfade, Ordner und Kategorien lassen sich einzeln sperren. Gelesen wird die
  Konfiguration bei jedem Aufruf, Ausschalten wirkt also sofort.
- **Nur lesend, vier Werkzeuge, kein freies SQL.** SQL würde die Freigaben umgehen und käme an die Paketschlüssel (`pack.key`).
- **Freigaben gelten auch für die Suche.** Sonst ließe sich gesperrter Text über Treffer erraten. Ein Bild ist ausgeschlossen, sobald irgendein bekannter Fundort
  im gesperrten Ordner liegt. Sind Kategorien gesperrt, fehlen auch Bilder ohne bekannte Kategorie.
- **Eigene Suche mit ODER und Rangfolge.** KI-Programme fragen mit mehreren Synonymen. Die Suche in stv (UND, nach Datum) bleibt unverändert.
- **Ältere Datenbanken** hebt der Server nie an (ADR 0007), er meldet nur, dass ein Upgrade nötig ist.
- **Protokoll selbst umgesetzt**, ohne neue Abhängigkeit: Fassung 2026-07-28 (ohne Handshake) und die vier älteren mit `initialize`.
- Texte für das Modell stehen nur auf Englisch, Meldungen für Menschen in beiden Sprachen (ADR 0008).

## Folgen
− Inhalte können an den Anbieter des KI-Programms gehen. Darauf weisen Oberfläche und Anleitung hin.
− Text in Screenshots kann Anweisungen an die KI enthalten. Der Server kennzeichnet Inhalte als nicht vertrauenswürdig; verhindern kann er Folgen in anderen
  Werkzeugen des KI-Programms nicht.
− Beschreibungen können Privates aus dem Bild wiedergeben, auch wenn der erkannte Text gesperrt ist.
− Kategorien vergibt die KI und irrt sich manchmal. Verlässlich ist nur der Ausschluss von Ordnern.
− Jedes Programm des Benutzers, das die Datenbankdatei lesen darf, kommt auch ohne MCP an die Daten. Die Freigaben binden nur KI-Programme, die diesen Zugang benutzen.

Geprüft mit MCP Inspector und Claude Code auf künstlichen Daten; mit 10.000 Bildern antwortet die Suche in höchstens 0,25 Sekunden (M4 Pro, VM).
