import Foundation
import CoreGraphics
import STCore

/// Fortschrittsmeldung für GUI und CLI.
public struct ProgressEvent: Sendable {
    public enum Phase: String, Sendable { case enumerate, ingest, ocr, vlm, publish, backup, done }
    public var phase: Phase
    public var done: Int
    public var total: Int
    /// Geschätzte Restzeit in Sekunden (nil = noch unbekannt).
    public var etaSeconds: Double?
    public var message: String?
}

public typealias ProgressHandler = @Sendable (ProgressEvent) -> Void

/// Lokales Beschreibungsmodell (VLM). Implementierung z. B. über MLX-Swift (siehe ADR 0003).
public protocol DescriptionEngine: Sendable {
    var modelID: String { get }
    var modelVersion: String { get }
    /// Lädt das Modell. Fehler hier brechen die Stufe ab, statt jedes Bild als fehlerhaft zu markieren.
    func prepare() async throws
    func describe(image: CGImage, ocrText: String?, ocrBlocksJSON: String?, language: String,
                  categories: [(key: String, de: String, en: String)]) async throws -> VLMResult
    /// Betriebssystem, dessen Oberfläche zu sehen ist (z. B. „Windows 11“), oder nil, wenn es nicht erkennbar ist.
    func detectOS(image: CGImage) async throws -> String?
}

extension DescriptionEngine {
    public func prepare() async throws {}
}

/// Rest-Zeit-Schätzung über die bisherige Durchsatzrate.
struct ETA {
    let start = Date()
    func estimate(done: Int, total: Int) -> Double? {
        guard done >= 3 else { return nil }
        let rate = Date().timeIntervalSince(start) / Double(done)
        return rate * Double(total - done)
    }
}

public final class Indexer: Sendable {
    public let config: Config
    public let store: IndexStore
    let analyzer: ImageAnalyzer
    let progress: ProgressHandler
    let describer: DescriptionEngine?
    public static let appVersion = "0.10.0"

    public init(config: Config, store: IndexStore, describer: DescriptionEngine? = nil, progress: @escaping ProgressHandler = { _ in }) {
        self.config = config
        self.store = store
        self.analyzer = ImageAnalyzer(config: config)
        self.describer = describer
        self.progress = progress
    }

    // MARK: - Scan & Ingest

    /// Durchsucht alle Quellordner: neue Dateien analysieren, verschobene/umbenannte erkennen, verschwundene markieren.
    public func scan() async throws -> RunCounters {
        let awake = KeepAwake(tr("screentool indiziert Screenshots"))
        defer { withExtendedLifetime(awake) {} }
        var total = RunCounters()
        for root in config.sources {
            let c = try await scan(root: root)
            total.seen += c.seen; total.new += c.new; total.moved += c.moved; total.unchanged += c.unchanged
            total.gone += c.gone; total.errors += c.errors; total.skippedPlaceholders += c.skippedPlaceholders
        }
        return total
    }

    public func scan(root: String) async throws -> RunCounters {
        try Task.checkCancellation()
        let runID = try await store.beginRun(sourceRoot: root, appVersion: Self.appVersion)
        var counters = RunCounters()
        do {
            let notes = try await scan(root: root, counters: &counters)
            try await store.finishRun(runID, counters: counters, status: "ok", notes: notes)
            return counters
        } catch {
            let cancelled = error is CancellationError
            try await store.finishRun(runID, counters: counters, status: cancelled ? "cancelled" : "error", notes: cancelled ? nil : "\(error)")
            throw error
        }
    }

    /// Gibt Fehlerbeispiele zurück. Bei Abbruch bleiben alle bereits eingelesenen Bilder gespeichert.
    private func scan(root: String, counters: inout RunCounters) async throws -> String? {
        progress(ProgressEvent(phase: .enumerate, done: 0, total: 0, message: tr("Durchsuche \(root) …")))
        let urls = try FileScanner.enumerate(root: root, extensions: Set(config.fileExtensions))
        progress(ProgressEvent(phase: .enumerate, done: urls.count, total: urls.count, message: tr("\(urls.count) Bilddateien gefunden")))

        counters.seen = urls.count
        var errorSamples: [String] = []
        let eta = ETA()
        var done = 0
        try await withThrowingTaskGroup(of: Outcome.self) { group in
            var iterator = urls.makeIterator()
            func addNext() -> Bool {
                guard !Task.isCancelled, let url = iterator.next() else { return false }
                group.addTask { [self] in await self.ingest(url: url, root: root) }
                return true
            }
            for _ in 0..<config.effectiveWorkers { if !addNext() { break } }
            while let outcome = try await group.next() {
                switch outcome {
                case .new: counters.new += 1
                case .moved: counters.moved += 1
                case .unchanged: counters.unchanged += 1
                case .placeholder: counters.skippedPlaceholders += 1
                case .error(let msg):
                    counters.errors += 1
                    if errorSamples.count < 20 { errorSamples.append(msg) }
                }
                done += 1
                if done % 10 == 0 || done == urls.count {
                    progress(ProgressEvent(phase: .ingest, done: done, total: urls.count, etaSeconds: eta.estimate(done: done, total: urls.count),
                                           message: tr("neu \(counters.new) · verschoben \(counters.moved) · unverändert \(counters.unchanged) · Fehler \(counters.errors)")))
                }
                _ = addNext()
            }
        }
        try Task.checkCancellation()   // unvollständig gelesen: nichts als verschwunden markieren
        // Verschwundene Dateien nur markieren, wenn der Ordner plausibel vollständig gelesen wurde
        // (Schutz gegen nicht eingehängte Sync-Ordner, die sonst alles als „gelöscht“ markieren würden).
        let current = try await store.currentLocationCount(sourceRoot: URL(fileURLWithPath: root).standardizedFileURL.path)
        if !urls.isEmpty || current == 0 {
            // Gesehen = jede gefundene Datei, auch Fehlerfälle und Platzhalter (die existieren ja weiterhin).
            counters.gone = try await store.markGone(sourceRoot: URL(fileURLWithPath: root).standardizedFileURL.path,
                                                     seenPaths: urls.map(\.path), at: ISOTime.now())
        }
        return errorSamples.isEmpty ? nil : errorSamples.joined(separator: "\n")
    }

    enum Outcome: Sendable { case new, moved, unchanged, placeholder, error(String) }

    func ingest(url: URL, root: String) async -> Outcome {
        do {
            let file = try FileScanner.stat(url: url, root: root)
            let now = ISOTime.now()
            if let known = try await store.knownLocation(absPath: file.location.absPath),
               known.size == file.location.size, known.modifiedAt == file.location.modifiedAt {
                try await store.touch(locationID: known.locationID, at: now)
                return .unchanged
            }
            if file.isPlaceholder && !config.readPlaceholders { return .placeholder }
            let data = try ImageAnalyzer.read(url)
            let sha = ImageAnalyzer.sha256(data)
            if let id = try await store.imageID(sha256: sha) {
                return try await store.attach(location: file.location, to: id, at: now) ? .moved : .unchanged
            }
            let img = try analyzer.analyze(data: data, sha256: sha, location: file.location,
                                           xattrs: FileScanner.xattrs(path: url.path))
            let r = try await store.insert(image: img, location: file.location, at: now)
            return r.created ? .new : .moved
        } catch {
            return .error("\(url.path): \(error)")
        }
    }

    // MARK: - Analyse-Stufen

    /// Holt fehlende und fehlgeschlagene Ergebnisse nach, ohne die Quellordner neu zu durchsuchen. Die Texterkennung läuft
    /// immer zuerst, weil die KI-Beschreibung den erkannten Text verwendet. Danach folgen die Stufen wie bei einem normalen Lauf.
    public func requeueIncomplete() async throws -> Int {
        let languages = config.languageMode.descriptionLanguages
        var n = 0
        for stage in Stage.allCases where ![.vlm, .os].contains(stage) || describer != nil {
            n += try await store.requeueIncomplete(stage, languages: languages)
        }
        return n
    }

    /// Offene Bilder je Stufe als Text für Protokoll und CLI.
    public func openWork() async throws -> String {
        let c = try await store.completeness(languages: config.languageMode.descriptionLanguages)
        return tr("OCR \(c[.ocr]?.missing ?? 0), Labels \(c[.labels]?.missing ?? 0), Betriebssystem \(c[.os]?.missing ?? 0), KI-Beschreibungen \(c[.vlm]?.missing ?? 0)")
    }

    /// OCR + Vision-Labels für alle offenen Bilder (parallel).
    public func runVisionStages(retryErrors: Bool = false) async throws -> (done: Int, errors: Int) {
        let awake = KeepAwake(tr("screentool indiziert Screenshots"))
        defer { withExtendedLifetime(awake) {} }
        let ocr = VisionOCR()
        let labeler = VisionLabeler()
        var ocrItems = try await store.pending(stage: .ocr, limit: Int.max, includeErrors: retryErrors)
        let labelItems = try await store.pending(stage: .labels, limit: Int.max, includeErrors: retryErrors)
        let needLabels = Set(labelItems.map(\.imageID))
        let ocrIDs = Set(ocrItems.map(\.imageID))
        ocrItems += labelItems.filter { !ocrIDs.contains($0.imageID) }
        let total = ocrItems.count
        guard total > 0 else { return (0, 0) }
        let needOCR = ocrIDs
        let eta = ETA()
        var done = 0, errors = 0
        progress(ProgressEvent(phase: .ocr, done: 0, total: total, message: "OCR/Labels"))
        try await withThrowingTaskGroup(of: Bool.self) { group in
            var it = ocrItems.makeIterator()
            func addNext() -> Bool {
                guard !Task.isCancelled, let item = it.next() else { return false }
                group.addTask { [self] in
                    try await self.visionStage(item, doOCR: needOCR.contains(item.imageID), doLabels: needLabels.contains(item.imageID),
                                           ocr: ocr, labeler: labeler)
                }
                return true
            }
            for _ in 0..<config.effectiveWorkers { if !addNext() { break } }
            while let ok = try await group.next() {
                done += 1
                if !ok { errors += 1 }
                if done % 5 == 0 || done == total {
                    progress(ProgressEvent(phase: .ocr, done: done, total: total, etaSeconds: eta.estimate(done: done, total: total),
                                           message: tr("OCR/Labels · Fehler \(errors)")))
                }
                _ = addNext()
            }
        }
        try Task.checkCancellation()
        return (done, errors)
    }

    /// Lädt das Analysebild: Originaldatei (falls vorhanden und lokal), sonst die lesbare Vorschau aus der DB.
    func loadAnalysisImage(_ item: PendingItem, maxPixel: Int? = nil) async throws -> CGImage {
        if let path = item.absPath {
            let url = URL(fileURLWithPath: path)
            if let f = try? FileScanner.stat(url: url, root: "/"), !f.isPlaceholder || config.readPlaceholders,
               let data = try? ImageAnalyzer.read(url), let img = ImageLoader.cgImage(data: data, maxPixel: maxPixel) {
                return ImageLoader.opaque(img)
            }
        }
        guard let data = try await store.readablePreview(imageID: item.imageID), let img = ImageLoader.cgImage(data: data, maxPixel: maxPixel) else {
            throw AnalyzerError(tr("Weder Originaldatei noch Vorschau lesbar"))
        }
        return img
    }

    func visionStage(_ item: PendingItem, doOCR: Bool, doLabels: Bool, ocr: VisionOCR, labeler: VisionLabeler) async throws -> Bool {
        let stages: [Stage] = (doOCR ? [.ocr] : []) + (doLabels ? [.labels] : [])
        for s in stages { try await store.beginAttempt(s, imageID: item.imageID) }
        // Bildfehler werden je Bild gespeichert; lässt sich auch das nicht speichern (z. B. Laufwerk voll), bricht der Lauf ab.
        let image: CGImage
        do { image = try await loadAnalysisImage(item) } catch {
            for s in stages { try await store.setStage(s, imageID: item.imageID, status: "error", error: "\(error)") }
            return false
        }
        var ok = true
        if doOCR {
            do { try await store.saveOCR(try ocr.recognize(image), imageID: item.imageID) } catch {
                ok = false; try await store.setStage(.ocr, imageID: item.imageID, status: "error", error: "\(error)")
            }
        }
        if doLabels {
            do { try await store.saveLabels(try labeler.classify(image), imageID: item.imageID) } catch {
                ok = false; try await store.setStage(.labels, imageID: item.imageID, status: "error", error: "\(error)")
            }
        }
        return ok
    }

    /// Führt eine KI-Stufe für ein Bild aus; Fehler werden am Bild gespeichert, ein Abbruch weitergereicht.
    private func attempt(_ stage: Stage, _ item: PendingItem, _ body: () async throws -> Void) async throws -> Bool {
        try await store.beginAttempt(stage, imageID: item.imageID)
        do { try await body(); return true } catch is CancellationError {
            try await store.releaseAttempt(stage, imageID: item.imageID)
            throw CancellationError()
        } catch {
            try await store.setStage(stage, imageID: item.imageID, status: "error", error: "\(error)")
            return false
        }
    }

    /// Betriebssystem und KI-Beschreibungen (seriell, da das Modell den Arbeitsspeicher dominiert).
    public func runDescriptionStage(limit: Int = Int.max, retryErrors: Bool = false) async throws -> (done: Int, errors: Int) {
        guard let describer else {
            progress(ProgressEvent(phase: .vlm, done: 0, total: 0, message: tr("Kein Beschreibungsmodell konfiguriert – Stufe übersprungen")))
            return (0, 0)
        }
        let vlm = try await store.pending(stage: .vlm, limit: limit, includeErrors: retryErrors)
        let os = try await store.pending(stage: .os, limit: limit, includeErrors: retryErrors)
        let needVLM = Set(vlm.map(\.imageID)), needOS = Set(os.map(\.imageID))
        let items = (vlm + os.filter { !needVLM.contains($0.imageID) }).sorted { $0.imageID < $1.imageID }.prefix(limit)
        guard !items.isEmpty else { return (0, 0) }
        let awake = KeepAwake(tr("screentool indiziert Screenshots"))
        defer { withExtendedLifetime(awake) {} }
        progress(ProgressEvent(phase: .vlm, done: 0, total: items.count, message: tr("Lade KI-Modell (\(describer.modelID)) …")))
        try await describer.prepare()
        let categories = try await store.categories()
        let eta = ETA()
        var done = 0, errors = 0
        for item in items {
            try Task.checkCancellation()
            var ok = true
            if needOS.contains(item.imageID) {
                ok = try await attempt(.os, item) {
                    let seen = try await describer.detectOS(image: try await self.loadAnalysisImage(item, maxPixel: 1280))
                    let r = OSHint.resolve(seen: seen, hint: try await self.store.osHint(imageID: item.imageID))
                    try await self.store.saveOS(r.os, source: r.source,
                                                engineVersion: "\(describer.modelID)@\(describer.modelVersion)", imageID: item.imageID)
                }
            }
            if needVLM.contains(item.imageID) {
                let described = try await attempt(.vlm, item) {
                    let image = try await self.loadAnalysisImage(item, maxPixel: 1280)
                    let ocr = try await self.store.ocr(imageID: item.imageID)
                    let keep = try await self.store.reusableVLMLanguages(imageID: item.imageID)
                    var results: [VLMResult] = []
                    for lang in self.config.languageMode.descriptionLanguages where !keep.contains(lang) {
                        results.append(try await describer.describe(image: image, ocrText: ocr.text, ocrBlocksJSON: ocr.blocksJSON, language: lang, categories: categories))
                    }
                    try await self.store.saveVLM(results, imageID: item.imageID, adding: !keep.isEmpty)
                }
                ok = ok && described
            }
            if !ok { errors += 1 }
            done += 1
            progress(ProgressEvent(phase: .vlm, done: done, total: items.count, etaSeconds: eta.estimate(done: done, total: items.count),
                                   message: tr("KI-Beschreibung (\(describer.modelID)) · Fehler \(errors)")))
        }
        return (done, errors)
    }
}
