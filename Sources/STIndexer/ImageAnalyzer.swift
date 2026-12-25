import Foundation
import CryptoKit
import ImageIO
import CoreGraphics
import UniformTypeIdentifiers
import STCore

public struct AnalyzerError: Error, CustomStringConvertible {
    public let description: String
    public init(_ d: String) { description = d }
}

/// Liest Bilddateien ausschließlich lesend und erzeugt Hash, Metadaten und Vorschauen.
public struct ImageAnalyzer: Sendable {
    public var readableMaxPixel: Int
    public var readableQuality: Double
    public var thumbMaxPixel: Int
    public var thumbQuality: Double

    public init(config: Config) {
        readableMaxPixel = config.readablePreviewMaxPixel
        readableQuality = config.readablePreviewQuality
        thumbMaxPixel = config.thumbMaxPixel
        thumbQuality = config.thumbQuality
    }

    /// Liest die Datei (read-only, memory-mapped wenn möglich).
    public static func read(_ url: URL) throws -> Data {
        try Data(contentsOf: url, options: [.mappedIfSafe])
    }

    public static func sha256(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    /// Vollständige Analyse einer neuen Datei.
    public func analyze(data: Data, sha256: String, location: FileLocationInfo, xattrs: [MetaEntry]) throws -> NewImage {
        guard let src = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
              CGImageSourceGetCount(src) > 0 else {
            throw AnalyzerError(tr("Kein lesbares Bildformat"))
        }
        let uti = CGImageSourceGetType(src) as String?
        let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [String: Any] ?? [:]
        let width = props[kCGImagePropertyPixelWidth as String] as? Int
        let height = props[kCGImagePropertyPixelHeight as String] as? Int

        var meta = Self.flatten(props)
        meta.append(contentsOf: xattrs)
        let (captured, capturedSource) = Self.captureTime(props: props, filename: location.filename, fsCreated: location.createdAt)

        guard let readable = try Self.preview(src, maxPixel: readableMaxPixel, quality: readableQuality, kind: "readable"),
              let thumb = try Self.preview(src, maxPixel: thumbMaxPixel, quality: thumbQuality, kind: "thumb") else {
            throw AnalyzerError(tr("Vorschau konnte nicht erzeugt werden"))
        }
        let dhash = Self.dHash(src)
        return NewImage(sha256: sha256, byteSize: Int64(data.count), uti: uti, width: width, height: height, dhash: dhash,
                        capturedAt: captured, capturedAtSource: capturedSource, meta: meta, previews: [thumb, readable])
    }

    // MARK: Vorschauen

    /// JPEG-Vorschau auf weißem Hintergrund (Transparenz würde sonst schwarz).
    static func preview(_ src: CGImageSource, maxPixel: Int, quality: Double, kind: String) throws -> PreviewImage? {
        let opts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel,
            kCGImageSourceShouldCacheImmediately: true,
        ]
        guard let img = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) else { return nil }
        guard let flat = flattenOnWhite(img) else { return nil }
        let out = NSMutableData()
        guard let dst = CGImageDestinationCreateWithData(out, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(dst, flat, [kCGImageDestinationLossyCompressionQuality: quality,
                                               kCGImageDestinationOptimizeColorForSharing: true] as CFDictionary)
        guard CGImageDestinationFinalize(dst) else { return nil }
        return PreviewImage(kind: kind, mime: "image/jpeg", width: flat.width, height: flat.height, data: out as Data)
    }

    static func flattenOnWhite(_ img: CGImage) -> CGImage? {
        let cs = CGColorSpace(name: CGColorSpace.sRGB)!
        guard let ctx = CGContext(data: nil, width: img.width, height: img.height, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: cs, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: img.width, height: img.height))
        ctx.draw(img, in: CGRect(x: 0, y: 0, width: img.width, height: img.height))
        return ctx.makeImage()
    }

    /// Differenz-Hash (64 Bit) für das spätere Erkennen fast gleicher Screenshots.
    static func dHash(_ src: CGImageSource) -> String? {
        let opts: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                     kCGImageSourceThumbnailMaxPixelSize: 64,
                                     kCGImageSourceCreateThumbnailWithTransform: true]
        guard let small = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) else { return nil }
        let w = 9, h = 8
        var px = [UInt8](repeating: 0, count: w * h)
        let ok = px.withUnsafeMutableBytes { buf -> Bool in
            guard let ctx = CGContext(data: buf.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w,
                                      space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            ctx.interpolationQuality = .medium
            ctx.draw(small, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard ok else { return nil }
        var bits: UInt64 = 0
        for y in 0..<h { for x in 0..<(w - 1) { bits = (bits << 1) | (px[y * w + x] > px[y * w + x + 1] ? 1 : 0) } }
        return String(format: "%016llx", bits)
    }

    // MARK: Metadaten

    /// Wandelt die verschachtelten ImageIO-Eigenschaften in (Namespace, Schlüssel, Wert) um.
    static func flatten(_ props: [String: Any]) -> [MetaEntry] {
        var out: [MetaEntry] = []
        func value(_ v: Any) -> String? {
            switch v {
            case let s as String: return s
            case let n as NSNumber: return n.stringValue
            case let a as [Any]:
                let parts = a.compactMap { value($0) }
                return parts.isEmpty ? nil : parts.joined(separator: ", ")
            case is Data: return nil
            default: return nil
            }
        }
        for (k, v) in props {
            if let dict = v as? [String: Any] {
                let ns = k.trimmingCharacters(in: CharacterSet(charactersIn: "{}")).lowercased()
                for (k2, v2) in dict {
                    if let nested = v2 as? [String: Any] {
                        for (k3, v3) in nested { if let s = value(v3) { out.append(MetaEntry(ns, "\(k2).\(k3)", String(s.prefix(4000)))) } }
                    } else if let s = value(v2) {
                        out.append(MetaEntry(ns, k2, String(s.prefix(4000))))
                    }
                }
            } else if let s = value(v) {
                out.append(MetaEntry("image", k, String(s.prefix(4000))))
            }
        }
        return out
    }

    /// Bester Schätzwert für den Aufnahmezeitpunkt: EXIF > Dateiname > Dateisystem-Erstellung.
    static func captureTime(props: [String: Any], filename: String, fsCreated: String?) -> (String?, String?) {
        let exif = props[kCGImagePropertyExifDictionary as String] as? [String: Any]
        if let s = exif?[kCGImagePropertyExifDateTimeOriginal as String] as? String {
            let offset = exif?[kCGImagePropertyExifOffsetTimeOriginal as String] as? String
            if let d = parseExifDate(s, offset: offset) { return (ISOTime.string(d), "exif") }
        }
        if let d = dateFromFilename(filename) { return (ISOTime.string(d), "filename") }
        if let c = fsCreated { return (c, "fs_created") }
        return (nil, nil)
    }

    static func parseExifDate(_ s: String, offset: String?) -> Date? {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        if let offset, !offset.isEmpty {
            f.dateFormat = "yyyy:MM:dd HH:mm:ssxxx"
            return f.date(from: s + offset)
        }
        f.timeZone = .current
        f.dateFormat = "yyyy:MM:dd HH:mm:ss"
        return f.date(from: s)
    }

    /// Erkennt gängige Screenshot-Dateinamen (macOS DE/EN, Android, Windows, iOS-Exporte).
    /// Uhrzeit wird als lokale Zeit des indizierenden Rechners interpretiert.
    static func dateFromFilename(_ name: String) -> Date? {
        let patterns = [
            #"(\d{4})-(\d{2})-(\d{2})[ _]+(?:um|at)[ _]+(\d{1,2})[.:](\d{2})[.:](\d{2})"#,      // macOS
            #"(\d{4})(\d{2})(\d{2})[-_ ]?(\d{2})(\d{2})(\d{2})"#,                                  // Screenshot_20240501-123456
            #"(\d{4})-(\d{2})-(\d{2})[ _T-](\d{2})[-_.:](\d{2})[-_.:](\d{2})"#,                    // 2024-05-01 12-34-56
        ]
        for p in patterns {
            guard let re = try? NSRegularExpression(pattern: p),
                  let m = re.firstMatch(in: name, range: NSRange(name.startIndex..., in: name)), m.numberOfRanges == 7 else { continue }
            let parts = (1...6).compactMap { Range(m.range(at: $0), in: name).flatMap { Int(name[$0]) } }
            guard parts.count == 6, (1990...2100).contains(parts[0]), (1...12).contains(parts[1]), (1...31).contains(parts[2]),
                  parts[3] < 24, parts[4] < 60, parts[5] < 61 else { continue }
            var c = DateComponents()
            c.year = parts[0]; c.month = parts[1]; c.day = parts[2]; c.hour = parts[3]; c.minute = parts[4]; c.second = parts[5]
            c.timeZone = .current
            if let d = Calendar(identifier: .gregorian).date(from: c) { return d }
        }
        return nil
    }
}
