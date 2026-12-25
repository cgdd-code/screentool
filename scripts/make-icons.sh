#!/bin/sh
# Erzeugt assets/icons/{sti,stv}.icns und stv.ico (Windows) und webapp/*.png aus den SVG-Vorlagen. Nur nach Änderung der SVGs nötig;
# die fertigen .icns sind eingecheckt. Nutzt nur macOS-Bordmittel.
set -eu
cd "$(dirname "$0")/.."
TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
cat > "$TMP/render.swift" <<'SWIFT'
import AppKit
let a = CommandLine.arguments
guard let svg = NSImage(contentsOfFile: a[1]) else { fatalError("SVG nicht lesbar: \(a[1])") }
func png(_ px: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
        samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    NSGraphicsContext.current!.imageInterpolation = .high
    svg.draw(in: NSRect(x: 0, y: 0, width: px, height: px))
    NSGraphicsContext.current!.flushGraphics()
    return rep.representation(using: .png, properties: [:])!
}
if a[2].hasSuffix(".ico") {   // Kopf, Verzeichnis, danach die Bilder als PNG (ab Windows Vista)
    func le(_ v: Int, _ n: Int) -> Data { Data((0..<n).map { UInt8(v >> (8 * $0) & 255) }) }
    let sizes = [16, 20, 24, 32, 40, 48, 64, 128, 256], images = sizes.map(png)
    var out = le(0, 2) + le(1, 2) + le(sizes.count, 2), offset = 6 + 16 * sizes.count
    for (s, d) in zip(sizes, images) { out += le(s % 256, 1) + le(s % 256, 1) + le(0, 2) + le(1, 2) + le(32, 2) + le(d.count, 4) + le(offset, 4); offset += d.count }
    try images.reduce(out, +).write(to: URL(fileURLWithPath: a[2]))
    exit(0)
}
if a[2].hasSuffix(".png") { try png(Int(a[3])!).write(to: URL(fileURLWithPath: a[2])); exit(0) }
for pt in [16, 32, 128, 256, 512] {
    for scale in [1, 2] { try png(pt * scale).write(to: URL(fileURLWithPath: a[2] + "/icon_\(pt)x\(pt)\(scale == 2 ? "@2x" : "").png")) }
}
SWIFT
swiftc -o "$TMP/render" "$TMP/render.swift"
for n in sti stv; do
  mkdir "$TMP/$n.iconset"
  "$TMP/render" "assets/icons/$n.svg" "$TMP/$n.iconset"
  iconutil -c icns "$TMP/$n.iconset" -o "assets/icons/$n.icns"
  echo "assets/icons/$n.icns"
done
"$TMP/render" assets/icons/stv.svg assets/icons/stv.ico; echo assets/icons/stv.ico
# Web-App: iOS und Android schneiden die Form selbst zu, der Hintergrund füllt dort das ganze Quadrat. „maskable“ hält zusätzlich Abstand zum Rand.
W=assets/icons/webapp; mkdir -p "$W"
RECT='<rect x="100" y="100" width="824" height="824" rx="186" fill="url(#bg)"/>'
grep -qF "$RECT" assets/icons/stv.svg || { echo "Grundform in stv.svg geändert, bitte anpassen" >&2; exit 1; }
FULL='<rect width="1024" height="1024" fill="url(#bg)"/>'
sed "s|$RECT|$FULL|" assets/icons/stv.svg > "$TMP/voll.svg"
sed -e "s|$RECT|$FULL<g transform=\"translate(71.7 71.7) scale(0.86)\">|" -e 's|</svg>|</g></svg>|' assets/icons/stv.svg > "$TMP/maske.svg"
for s in 192 512; do "$TMP/render" assets/icons/stv.svg "$W/icon-$s.png" $s; done
"$TMP/render" "$TMP/maske.svg" "$W/icon-maskable-512.png" 512
"$TMP/render" "$TMP/voll.svg" "$W/apple-touch-icon.png" 180; echo "$W"
