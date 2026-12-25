# ADR 0002 – stv als ein Web-UI-Kern mit nativen Hüllen

Status: angenommen (2026-12-22)

## Kontext
stv wird für macOS, Windows und als Single-Page-Webapp benötigt. Drei native Oberflächen verdreifachen Pflege
und Testaufwand.

## Entscheidung
Eine Oberfläche in HTML/CSS/Vanilla-JS (keine Frameworks, keine Build-Kette außer einem Inline-Skript) mit dem
offiziellen SQLite-WASM-Build (Public Domain, inkl. FTS5). `build.sh` erzeugt **eine** HTML-Datei, die per
`file://` ohne Netzwerk funktioniert (WASM per `instantiateWasm`-Hook aus base64 geladen).
Native Hüllen: WKWebView (macOS, auch als Viewer-Tab in sti) und WebView2 (Windows). Die Hüllen öffnen nur
Dateien und reichen die Bytes an die Web-UI weiter.

## Konsequenzen
+ Eine Such-/Filter-/Ansichtslogik für alle Plattformen; identische Ergebnisse.
− Weniger „echt natives“ Verhalten (z. B. Kontextmenüs); wird über OS-Systemschriften, Dark Mode, Tastaturkürzel
  und responsives Layout angenähert.
− DB wird im Speicher gehalten → für den Browser die lite-Variante (Thumbnails) verwenden.
