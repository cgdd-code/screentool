#!/bin/sh
# Baut sti.app, stv.app und sti-cli (Release) nach dist/ bzw. $OUT. Ad-hoc-signiert (kein Apple-Entwicklerzertifikat).
# Versionierte Pakete (dmg/zip) und GitHub-Release: scripts/release.sh
set -eu
cd "$(dirname "$0")/.."
VERSION=$(sed -n 's/.*appVersion = "\(.*\)".*/\1/p' Sources/STIndexer/Indexer.swift)
OUT=${OUT:-dist}; mkdir -p "$OUT"
web/build.sh
# Pfade dieses Rechners nicht in die Programme einbetten
MAP="$PWD=."
build() { swift build -c release -Xcc "-ffile-prefix-map=$MAP" -Xcxx "-ffile-prefix-map=$MAP" -Xswiftc -file-prefix-map -Xswiftc "$MAP" "$@"; }
build --product sti
build --product stv-mac
build --product sti-cli
BIN=$(build --show-bin-path)
SPAN="$(xcode-select -p)/Toolchains/XcodeDefault.xctoolchain/usr/lib/swift-6.2/macosx/libswiftCompatibilitySpan.dylib"

# Swift-Bibliothek beilegen, die ältere macOS-Versionen nicht mitbringen, und Suchpfade auf Xcode entfernen.
portable() { # programm bibliotheksordner suchpfad
  strip -S "$1" 2>/dev/null   # Debug-Symbole nennen die Quellpfade dieses Rechners; die Signatur folgt danach
  otool -l "$1" | sed -nE 's/^ *path (\/(Applications|var\/run)\/.*) \(offset.*/\1/p' | sort -u | while IFS= read -r r; do install_name_tool -delete_rpath "$r" "$1" 2>/dev/null; done
  if otool -L "$1" | grep -q @rpath/libswiftCompatibilitySpan; then
    mkdir -p "$2"; cp "$SPAN" "$2/"; codesign --force --sign - "$2/libswiftCompatibilitySpan.dylib" 2>/dev/null
    otool -l "$1" | grep -q "path $3 " || install_name_tool -add_rpath "$3" "$1" 2>/dev/null
  fi
}

make_app() { # name exe bundle-id display
  APP="$OUT/$1.app"
  rm -rf "$APP"; mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
  cp "$BIN/$2" "$APP/Contents/MacOS/$1"
  portable "$APP/Contents/MacOS/$1" "$APP/Contents/Frameworks" @executable_path/../Frameworks
  cp dist/stv.html dist/guide.de.html dist/guide.en.html "$APP/Contents/Resources/"
  cp "assets/icons/$1.icns" "$APP/Contents/Resources/$1.icns"
  # Metal-Shader (MLX) und Tokenizer-Ressourcen für die KI-Beschreibungen
  if [ "$1" = sti ]; then for b in "$BIN"/*.bundle; do cp -R "$b" "$APP/Contents/Resources/"; done; fi
  cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleDevelopmentRegion</key><string>en</string>
  <key>CFBundleLocalizations</key><array><string>de</string><string>en</string></array>
  <key>CFBundleName</key><string>$1</string>
  <key>CFBundleDisplayName</key><string>$4</string>
  <key>CFBundleIdentifier</key><string>$3</string>
  <key>CFBundleExecutable</key><string>$1</string>
  <key>CFBundleIconFile</key><string>$1</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$VERSION</string>
  <key>LSMinimumSystemVersion</key><string>15.0</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSSupportsAutomaticGraphicsSwitching</key><true/>
  <key>LSApplicationCategoryType</key><string>public.app-category.productivity</string>
</dict></plist>
PLIST
  codesign --force --sign - "$APP" >/dev/null
  echo "$APP"
}
make_app sti sti org.screentool.sti "screentool indexer"
make_app stv stv-mac org.screentool.stv "screentool viewer"
cp "$BIN/sti-cli" "$OUT/sti-cli"
portable "$OUT/sti-cli" "$OUT" @loader_path
codesign --force --sign - "$OUT/sti-cli" 2>/dev/null
for b in "$BIN"/*.bundle; do rm -rf "$OUT/$(basename "$b")"; cp -R "$b" "$OUT/"; done   # muss neben sti-cli liegen
echo "$OUT/sti-cli"
