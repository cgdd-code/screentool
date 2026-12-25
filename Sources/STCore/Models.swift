import Foundation

/// Pipeline-Stufen, die pro Bild nachverfolgt werden (Tabelle `pipeline_state`).
public enum Stage: String, Sendable, CaseIterable {
    case ocr       // Texterkennung
    case labels    // schnelle Bildklassifikation (Apple Vision)
    case os        // Betriebssystem im Bild (KI, ersatzweise Metadaten)
    case vlm       // Beschreibung + Kategorie + Tags (lokales Vision-Language-Model)
}

public struct FileLocationInfo: Sendable {
    public var sourceRoot: String
    public var relPath: String
    public var absPath: String
    public var filename: String
    public var fileExtension: String
    public var createdAt: String?
    public var modifiedAt: String?
    public var size: Int64
    public var fileID: Int64?
    public var extraJSON: String?

    public init(sourceRoot: String, relPath: String, absPath: String, filename: String, fileExtension: String,
                createdAt: String?, modifiedAt: String?, size: Int64, fileID: Int64?, extraJSON: String? = nil) {
        self.sourceRoot = sourceRoot; self.relPath = relPath; self.absPath = absPath; self.filename = filename
        self.fileExtension = fileExtension; self.createdAt = createdAt; self.modifiedAt = modifiedAt
        self.size = size; self.fileID = fileID; self.extraJSON = extraJSON
    }
}

public struct MetaEntry: Sendable {
    public var namespace: String
    public var key: String
    public var value: String
    public init(_ namespace: String, _ key: String, _ value: String) { self.namespace = namespace; self.key = key; self.value = value }
}

public struct PreviewImage: Sendable {
    public var kind: String   // "thumb" | "readable"
    public var mime: String
    public var width: Int
    public var height: Int
    public var data: Data
    public init(kind: String, mime: String, width: Int, height: Int, data: Data) {
        self.kind = kind; self.mime = mime; self.width = width; self.height = height; self.data = data
    }
}

public struct NewImage: Sendable {
    public var sha256: String
    public var byteSize: Int64
    public var uti: String?
    public var width: Int?
    public var height: Int?
    public var dhash: String?
    public var capturedAt: String?
    public var capturedAtSource: String?
    public var meta: [MetaEntry]
    public var previews: [PreviewImage]
    public init(sha256: String, byteSize: Int64, uti: String?, width: Int?, height: Int?, dhash: String?,
                capturedAt: String?, capturedAtSource: String?, meta: [MetaEntry], previews: [PreviewImage]) {
        self.sha256 = sha256; self.byteSize = byteSize; self.uti = uti; self.width = width; self.height = height
        self.dhash = dhash; self.capturedAt = capturedAt; self.capturedAtSource = capturedAtSource
        self.meta = meta; self.previews = previews
    }
}

public struct OCRResult: Sendable {
    public var engine: String
    public var engineVersion: String
    public var languages: [String]
    public var text: String
    public var meanConfidence: Double?
    public var blocksJSON: String?
    public var durationMs: Int
    public init(engine: String, engineVersion: String, languages: [String], text: String,
                meanConfidence: Double?, blocksJSON: String?, durationMs: Int) {
        self.engine = engine; self.engineVersion = engineVersion; self.languages = languages; self.text = text
        self.meanConfidence = meanConfidence; self.blocksJSON = blocksJSON; self.durationMs = durationMs
    }
}

public struct LabelResult: Sendable {
    public var model: String
    public var modelVersion: String
    public var labels: [(name: String, confidence: Double)]
    public var durationMs: Int
    public init(model: String, modelVersion: String, labels: [(name: String, confidence: Double)], durationMs: Int) {
        self.model = model; self.modelVersion = modelVersion; self.labels = labels; self.durationMs = durationMs
    }
}

public struct VLMResult: Sendable {
    public var model: String
    public var modelVersion: String
    public var promptVersion: String
    public var language: String
    public var shortDesc: String
    public var longDesc: String
    public var categoryKey: String?
    public var tags: [String]
    public var rawJSON: String
    public var durationMs: Int
    public init(model: String, modelVersion: String, promptVersion: String, language: String, shortDesc: String,
                longDesc: String, categoryKey: String?, tags: [String], rawJSON: String, durationMs: Int) {
        self.model = model; self.modelVersion = modelVersion; self.promptVersion = promptVersion; self.language = language
        self.shortDesc = shortDesc; self.longDesc = longDesc; self.categoryKey = categoryKey; self.tags = tags
        self.rawJSON = rawJSON; self.durationMs = durationMs
    }
}

/// Bekannter Dateiort (für schnellen „unverändert?“-Check ohne Hashing).
public struct KnownLocation: Sendable {
    public var locationID: Int64
    public var imageID: Int64
    public var size: Int64?
    public var modifiedAt: String?
    public var isCurrent: Bool
}

public struct PendingItem: Sendable {
    public var imageID: Int64
    public var absPath: String?
}

public struct RunCounters: Sendable {
    public var seen = 0, new = 0, moved = 0, unchanged = 0, gone = 0, errors = 0, skippedPlaceholders = 0
    public init() {}
}
