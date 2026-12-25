#!/bin/sh
# Baut screentool-viewer (stv) für Windows nach dist/windows/stv-X.Y.Z-windows-x64.zip. Läuft auch auf dem Mac; braucht das .NET-SDK 10 (DOTNET=Pfad, falls nicht im Suchpfad).
set -eu
cd "$(dirname "$0")/.."
DOTNET=${DOTNET:-dotnet}
V=$(sed -n 's/.*appVersion = "\(.*\)".*/\1/p' Sources/STIndexer/Indexer.swift)
grep -q "<Version>$V</Version>" windows/stv-win/stv-win.csproj || { echo "Abbruch: Version in stv-win.csproj weicht ab ($V)" >&2; exit 1; }
web/build.sh
"$DOTNET" run --project windows/stv-test
STAGE=$(mktemp -d); trap 'rm -rf "$STAGE"' EXIT
N="stv-$V-windows-x64"; D="$STAGE/$N"; OUT=dist/windows
# Pfade dieses Rechners nicht in das Programm einbetten
"$DOTNET" publish windows/stv-win -c Release -r win-x64 --self-contained false -p:DebugType=none -p:ContinuousIntegrationBuild=true "-p:PathMap=$PWD=/src" -o "$D"
rm -f "$D"/*.xml
# Lizenztexte der beigelegten Bibliotheken
PKG=$(ls -d "${NUGET_PACKAGES:-$HOME/.nuget/packages}/microsoft.web.webview2/$(sed -n 's/.*WebView2" Version="\([^"]*\)".*/\1/p' windows/stv-win/stv-win.csproj)")
for f in THIRD_PARTY_LICENSES.md LICENSE web/vendor/noble-hashes-*/LICENSE "$PKG/LICENSE.txt" "$PKG/NOTICE.txt"; do printf '\n===== %s =====\n\n' "${f##*/}"; cat "$f"; done > "$D/Lizenzen.txt"
sed "s/@VERSION@/$V/g; s/\$/$(printf '\r')/" scripts/LIESMICH-Windows.txt > "$D/LIESMICH.txt"
if LC_ALL=C grep -rqaF "$HOME" "$D"; then echo "Abbruch: Pfade dieses Rechners im Programm" >&2; exit 1; fi
rm -rf "$OUT"; mkdir -p "$OUT"
( cd "$STAGE" && zip -qrX "$N.zip" "$N" ) && mv "$STAGE/$N.zip" "$OUT/"
( cd "$OUT" && unzip -tq "$N.zip" && shasum -a 256 "$N.zip" > "SHA256SUMS-$N.txt" ); ls -lh "$OUT"
