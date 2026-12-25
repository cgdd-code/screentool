import Foundation
import Vision
import ImageIO
import CoreGraphics
import STCore

/// Lädt ein Bild für die Analyse (Original bevorzugt, sonst lesbare Vorschau).
public enum ImageLoader {
    public static func cgImage(data: Data, maxPixel: Int? = nil) -> CGImage? {
        guard let src = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        if let maxPixel {
            let opts: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                         kCGImageSourceCreateThumbnailWithTransform: true,
                                         kCGImageSourceThumbnailMaxPixelSize: maxPixel]
            return CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary)
        }
        return CGImageSourceCreateImageAtIndex(src, 0, nil)
    }

    /// Transparenz (z. B. Fensterschatten in macOS-Screenshots) auf Weiß flachrechnen – sonst wird
    /// dunkler Text auf transparentem Grund für OCR/KI unsichtbar.
    public static func opaque(_ img: CGImage) -> CGImage {
        switch img.alphaInfo {
        case .none, .noneSkipFirst, .noneSkipLast: return img
        default: return ImageAnalyzer.flattenOnWhite(img) ?? img
        }
    }
}

private var osVersion: String {
    let v = ProcessInfo.processInfo.operatingSystemVersion
    return "macOS\(v.majorVersion).\(v.minorVersion)"
}

/// OCR mit Apple Vision (VNRecognizeTextRequest, „accurate“). Läuft vollständig lokal.
public struct VisionOCR: Sendable {
    public var languages: [String]
    public init(languages: [String] = ["de-DE", "en-US"]) { self.languages = languages }

    public func recognize(_ image: CGImage) throws -> OCRResult {
        let t0 = Date()
        let req = VNRecognizeTextRequest()
        req.recognitionLevel = .accurate
        req.usesLanguageCorrection = true
        req.recognitionLanguages = languages
        req.automaticallyDetectsLanguage = false
        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        try handler.perform([req])
        let obs = req.results ?? []
        var lines: [String] = []
        var blocks: [[String: Any]] = []
        var confSum = 0.0
        for o in obs {
            guard let c = o.topCandidates(1).first else { continue }
            lines.append(c.string)
            confSum += Double(c.confidence)
            let b = o.boundingBox
            func r(_ v: CGFloat) -> Double { (Double(v) * 10000).rounded() / 10000 }
            blocks.append(["t": c.string, "c": (Double(c.confidence) * 1000).rounded() / 1000,
                           "x": r(b.minX), "y": r(1 - b.maxY), "w": r(b.width), "h": r(b.height)])
        }
        let json = (try? JSONSerialization.data(withJSONObject: blocks, options: [.withoutEscapingSlashes]))
            .map { String(decoding: $0, as: UTF8.self) }
        return OCRResult(engine: "apple-vision", engineVersion: "rev\(req.revision)-\(osVersion)", languages: languages,
                         text: lines.joined(separator: "\n"), meanConfidence: lines.isEmpty ? nil : confSum / Double(lines.count),
                         blocksJSON: json, durationMs: Int(Date().timeIntervalSince(t0) * 1000))
    }
}

/// Schnelle Bildklassifikation mit Apple Vision (VNClassifyImageRequest) → Schlagwörter (englisch).
public struct VisionLabeler: Sendable {
    public var minConfidence: Float = 0.25
    public var maxLabels = 8
    public init() {}

    public func classify(_ image: CGImage) throws -> LabelResult {
        let t0 = Date()
        let req = VNClassifyImageRequest()
        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        try handler.perform([req])
        let labels = (req.results ?? [])
            .filter { $0.confidence >= minConfidence }
            .sorted { $0.confidence > $1.confidence }
            .prefix(maxLabels)
            .map { (name: $0.identifier.replacingOccurrences(of: "_", with: " "), confidence: Double($0.confidence)) }
        return LabelResult(model: "apple-vision-classify", modelVersion: "rev\(req.revision)-\(osVersion)",
                           labels: Array(labels), durationMs: Int(Date().timeIntervalSince(t0) * 1000))
    }
}
