@AGENTS.md

## Arbeitsweise
- Untersuchen → Abstimmen (bei Mehrdeutigkeit) → Umsetzen → Verifizieren (mit ausgeführten Befehlen belegen).
- Stopp-Regel: Scheitert derselbe Ansatz zweimal, keinen dritten identischen Versuch – Annahmen prüfen oder nachfragen.
- Bestehende Tests nicht anpassen, um Fehler zu umgehen. Bugfix: zuerst reproduzierende Prüfung.
- Irreversible/externe Aktionen (Löschen, Push auf neue Remotes, Veröffentlichung) nur nach Freigabe.
- Vor einer Veröffentlichung: Skill `veroeffentlichungs-check` ausführen.
