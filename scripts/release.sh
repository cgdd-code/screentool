#!/bin/sh
# Baut die versionierten Pakete nach dist/release/ und veröffentlicht sie auf Wunsch als GitHub-Release.
#   scripts/release.sh            nur bauen und prüfen
#   scripts/release.sh --publish  zusätzlich Tag vX.Y.Z und GitHub-Release anlegen (Repo-Sichtbarkeit bleibt unverändert)
# Braucht für das Windows-Paket das .NET-SDK 10 (DOTNET=Pfad, falls nicht im Suchpfad), siehe scripts/make-win.sh.
# Version erhöhen: Sources/STIndexer/Indexer.swift (appVersion), windows/stv-win/stv-win.csproj, CHANGELOG.md
set -eu
cd "$(dirname "$0")/.."
V=$(sed -n 's/.*appVersion = "\(.*\)".*/\1/p' Sources/STIndexer/Indexer.swift)
fail() { echo "Abbruch: $1" >&2; exit 1; }
grep -q "<Version>$V</Version>" windows/stv-win/stv-win.csproj || fail "Version in stv-win.csproj weicht ab ($V)"
grep -q "^## $V " CHANGELOG.md || fail "CHANGELOG.md hat keinen Abschnitt zu $V"
if [ "${1:-}" = --publish ]; then
  [ -z "$(git status --porcelain)" ] || fail "nicht committete Änderungen"
  git fetch -q origin; [ "$(git rev-parse HEAD)" = "$(git rev-parse origin/main)" ] || fail "main ist nicht gepusht"
  if git ls-remote --exit-code --tags origin "v$V" >/dev/null; then fail "v$V gibt es schon – bitte Version erhöhen"; fi
fi

STAGE=$(mktemp -d); MNT="$STAGE/mnt"
trap 'hdiutil detach -quiet "$MNT" 2>/dev/null || true; rm -rf "$STAGE"' EXIT
OUT="$STAGE/bau" scripts/make-app.sh
R=dist/release; rm -rf "$R"; mkdir -p "$R"
DMG="$R/screentool-$V-macos-arm64.dmg"; CLI="sti-cli-$V-macos-arm64"

# Lizenztexte der eingebauten Bibliotheken müssen beiliegen (MIT, Apache-2.0)
LIC="$STAGE/Lizenzen.txt"
{ cat THIRD_PARTY_LICENSES.md; for f in LICENSE web/vendor/noble-hashes-*/LICENSE $(find .build/checkouts \( -name 'LICENSE*' -o -name 'NOTICE*' -o -name 'ACKNOWLEDGMENTS*' \) -type f | grep -iv '/tests\|/docs' | sort); do
    printf '\n\n===== %s =====\n\n' "${f#.build/checkouts/}"; cat "$f"; done; } > "$LIC"
sed "s/@VERSION@/$V/g" scripts/LIESMICH.txt > "$STAGE/LIESMICH.txt"
sed "s/@VERSION@/$V/g" scripts/README.txt > "$STAGE/README.txt"

D="$STAGE/dmg"; mkdir -p "$D/Extras" "$MNT"
ditto "$STAGE/bau/sti.app" "$D/sti.app"; ditto "$STAGE/bau/stv.app" "$D/stv.app"
ln -s /Applications "$D/Programme"
cp "$STAGE/LIESMICH.txt" "$STAGE/README.txt" "$D/"; cp "$LIC" "$D/Extras/"
cp dist/guide.de.html "$D/Anleitung.html"; cp dist/guide.en.html "$D/User Guide.html"
hdiutil create -quiet -volname "screentool $V" -srcfolder "$D" -fs HFS+ -format UDZO "$DMG"

mkdir "$STAGE/$CLI"; for f in sti-cli libswiftCompatibilitySpan.dylib; do [ ! -e "$STAGE/bau/$f" ] || cp "$STAGE/bau/$f" "$STAGE/$CLI/"; done
for b in "$STAGE"/bau/*.bundle; do ditto "$b" "$STAGE/$CLI/$(basename "$b")"; done
cp "$LIC" "$STAGE/LIESMICH.txt" "$STAGE/README.txt" "$STAGE/$CLI/"
ditto -c -k --norsrc --keepParent "$STAGE/$CLI" "$R/$CLI.zip"
cp dist/stv.html "$R/stv-$V.html"
( cd dist/webapp && zip -q -X -r - . ) > "$R/stv-$V-webapp.zip"
scripts/make-win.sh; cp "dist/windows/stv-$V-windows-x64.zip" "$R/"

# Fertige Pakete prüfen, nicht nur die Vorstufen
hdiutil attach -quiet -readonly -nobrowse -mountpoint "$MNT" "$DMG"
for a in sti stv; do
  codesign --verify --deep --strict "$MNT/$a.app"
  for l in de en; do [ -s "$MNT/$a.app/Contents/Resources/guide.$l.html" ] || fail "$a.app enthält die Anleitung ($l) nicht"; done
  [ "$(plutil -extract CFBundleShortVersionString raw "$MNT/$a.app/Contents/Info.plist")" = "$V" ] || fail "$a.app hat eine falsche Version"
done
mkdir "$STAGE/probe"; ditto -x -k "$R/$CLI.zip" "$STAGE/probe"
"$STAGE/probe/$CLI/sti-cli" | grep -q "sti-cli $V " || fail "sti-cli aus dem zip startet nicht"
for f in "$MNT/sti.app/Contents/MacOS/sti" "$MNT/stv.app/Contents/MacOS/stv" "$STAGE/probe/$CLI/sti-cli"; do
  if otool -l "$f" | grep -qE 'path /(Applications|var/run)/'; then fail "Xcode-Suchpfad in $(basename "$f")"; fi
done
# Alle Dateien vollständig durchsuchen; `strings` ließe die Symboltabelle der Programme aus
if FOUND=$(LC_ALL=C grep -rlaF "$HOME" "$MNT"/*.app "$MNT"/*.txt "$MNT"/*.html "$MNT/Extras" "$STAGE/probe" dist/webapp "$R"/*.html); then fail "Pfade dieses Rechners in: $FOUND"; fi
hdiutil detach -quiet "$MNT"
( cd "$R" && shasum -a 256 -- *.dmg *.zip *.html > "SHA256SUMS-$V.txt" ); ls -lh "$R"

if [ "${1:-}" = --publish ]; then
  awk -v v="## $V " 'index($0, v) == 1 { on = 1; next } /^## / { on = 0 } on' CHANGELOG.md > "$STAGE/notes.md"
  sed -n '/^ERSTER START/,$p' "$STAGE/LIESMICH.txt" | sed 's/^ERSTER START/### Erster Start/' >> "$STAGE/notes.md"
  sed -n '/^FIRST START/,$p' "$STAGE/README.txt" | sed 's/^FIRST START/### First start (English)/' >> "$STAGE/notes.md"
  cat >> "$STAGE/notes.md" <<'NOTES'

### Windows
`stv-…-windows-x64.zip` ganz entpacken und `stv.exe` starten. Nötig ist die .NET 10 Desktop Runtime (x64). Das Programm ist nicht signiert: „Weitere Informationen“ > „Trotzdem ausführen“.

Unpack all of `stv-…-windows-x64.zip` and start `stv.exe`. Requires the .NET 10 Desktop Runtime (x64). The program is not signed: “More info” > “Run anyway”.
NOTES
  # Entwurf zuerst; Dateien einzeln und mit Wiederholung, damit ein Netzfehler kein halbes Release sichtbar macht.
  gh release view "v$V" >/dev/null 2>&1 || gh release create "v$V" --draft --target "$(git rev-parse HEAD)" --title "screentool $V" --notes-file "$STAGE/notes.md"
  for f in "$R"/*; do
    n=1; until gh release upload "v$V" "$f" --clobber; do [ $n -lt 4 ] || fail "Upload von $(basename "$f") gescheitert; der Entwurf bleibt liegen, erneuter Aufruf setzt fort"; n=$((n + 1)); sleep 5; done
    echo "hochgeladen: $(basename "$f")"
  done
  gh release edit "v$V" --draft=false --target "$(git rev-parse HEAD)" --latest
fi
