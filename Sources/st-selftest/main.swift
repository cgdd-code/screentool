import Foundation
import CoreGraphics
import CoreText
import ImageIO
import UniformTypeIdentifiers
import CryptoKit
@testable import STCore
import STIndexer

// End-to-End-Selbsttest ohne XCTest (CLT liefert kein Test-Framework). Aufruf: swift run st-selftest [--keep]
// Erzeugt synthetische Screenshots, indiziert sie, manipuliert Dateien (umbenennen, verschieben, kopieren, löschen)
// und prüft Ergebnisse. Quelldateien dürfen durch sti nie verändert werden.

UILanguage.use(.de)   // die Tests vergleichen deutsche Meldungen, unabhängig von der Systemsprache
nonisolated(unsafe) var failures = 0
nonisolated(unsafe) var passes = 0
func check(_ cond: Bool, _ msg: String) {
    if cond { passes += 1; print("  ✓ \(msg)") } else { failures += 1; print("  ✗ \(msg)") }
}

struct Fixture { let name: String; let uti: UTType; let lines: [String]; let alpha: Bool }

let fixtures: [Fixture] = [
    Fixture(name: "Bildschirmfoto 2024-05-01 um 12.34.56.png", uti: .png,
            lines: ["Rechnung Nr. 4711", "Gesamtbetrag: 129,95 EUR", "Zahlbar bis 15. Juni 2024"], alpha: false),
    Fixture(name: "Screenshot 2023-11-20 at 09.15.02.png", uti: .png,
            lines: ["func parseInvoice() throws", "let total = items.reduce(0, +)", "return Receipt(total: total)"], alpha: true),
    Fixture(name: "chat_export.jpg", uti: .jpeg,
            lines: ["Anna: Treffen wir uns morgen?", "Ben: Ja, um 18 Uhr am Bahnhof", "Anna: Perfekt, bis dann!"], alpha: false),
    Fixture(name: "Screenshot_20220314-081500.heic", uti: .heic,
            lines: ["Flight LH 1234 Munich to Berlin", "Boarding 07:45 Gate B12", "Seat 14C"], alpha: false),
    Fixture(name: "error-dialog.tiff", uti: .tiff,
            lines: ["Fehler beim Speichern", "Die Datei konnte nicht geschrieben werden.", "Code 0x8007"], alpha: false),
    Fixture(name: "kalender.gif", uti: .gif,
            lines: ["Dienstag Zahnarzt 10 Uhr", "Mittwoch Projektmeeting", "Freitag Geburtstag Oma"], alpha: false),
]

func render(_ f: Fixture, width: Int = 1440, height: Int = 900) -> CGImage {
    let cs = CGColorSpace(name: CGColorSpace.sRGB)!
    let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: cs,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    if !f.alpha {
        ctx.setFillColor(CGColor(red: 0.97, green: 0.97, blue: 0.98, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
    }
    ctx.setFillColor(CGColor(red: 0.2, green: 0.4, blue: 0.8, alpha: 1))
    ctx.fill(CGRect(x: 0, y: height - 60, width: width, height: 60))
    let font = CTFontCreateWithName("Helvetica" as CFString, 40, nil)
    for (i, line) in f.lines.enumerated() {
        let attr = NSAttributedString(string: line, attributes: [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(red: 0.1, green: 0.1, blue: 0.1, alpha: 1)])
        let ctLine = CTLineCreateWithAttributedString(attr)
        ctx.textPosition = CGPoint(x: 80, y: CGFloat(height - 160 - i * 80))
        CTLineDraw(ctLine, ctx)
    }
    return ctx.makeImage()!
}

func write(_ img: CGImage, to url: URL, uti: UTType) throws {
    guard let dst = CGImageDestinationCreateWithURL(url as CFURL, uti.identifier as CFString, 1, nil) else {
        throw AnalyzerError("Kann \(uti) nicht schreiben")
    }
    CGImageDestinationAddImage(dst, img, [kCGImageDestinationLossyCompressionQuality: 0.9] as CFDictionary)
    guard CGImageDestinationFinalize(dst) else { throw AnalyzerError("Schreiben fehlgeschlagen: \(url.lastPathComponent)") }
}

/// Fingerabdruck aller Dateien: Pfad → (SHA-256, mtime, size)
func fingerprint(_ dir: URL) throws -> [String: String] {
    var out: [String: String] = [:]
    let en = FileManager.default.enumerator(at: dir, includingPropertiesForKeys: nil)!
    for case let u as URL in en where !u.hasDirectoryPath {
        let data = try Data(contentsOf: u)
        var st = stat(); lstat(u.path, &st)
        out[u.path] = "\(SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined())|\(st.st_mtimespec.tv_sec).\(st.st_mtimespec.tv_nsec)|\(st.st_size)"
    }
    return out
}

/// Beschreibungsmodell-Attrappe: prüft die Stufe ohne echtes Modell. `failing` = Sprachen, die scheitern.
struct FakeDescriber: DescriptionEngine {
    var failing: Set<String> = []
    var cancels = false
    var calls: Calls?
    var system: String? = "Windows 11"
    actor Calls { var languages: [String] = []; func add(_ l: String) { languages.append(l) } }
    func detectOS(image: CGImage) async throws -> String? { if cancels { throw CancellationError() }; return system }
    let modelID = "fake"
    let modelVersion = "1"
    func describe(image: CGImage, ocrText: String?, ocrBlocksJSON: String?, language: String,
                  categories: [(key: String, de: String, en: String)]) async throws -> VLMResult {
        await calls?.add(language)
        if cancels { throw CancellationError() }
        if failing.contains(language) { throw AnalyzerError("Attrappe scheitert (\(language))") }
        return VLMResult(model: modelID, modelVersion: modelVersion, promptVersion: "t", language: language,
                         shortDesc: "kurz-\(language)", longDesc: "lang-\(language) quittenbaum", categoryKey: "chat",
                         tags: ["tag-\(language)", "gemeinsam"], rawJSON: "{}", durationMs: 1)
    }
}

/// Bricht einen Lauf ab, sobald die angegebene Phase das erste Mal gemeldet wird.
final class CancelAt: @unchecked Sendable {
    private let lock = NSLock()
    private var task: Task<Void, Error>?
    private var hit = false
    let phase: ProgressEvent.Phase
    init(_ phase: ProgressEvent.Phase) { self.phase = phase }
    func event(_ e: ProgressEvent) { lock.withLock { if e.phase == phase { hit = true; task?.cancel() } } }
    /// Führt `body` aus; true = mit CancellationError beendet.
    func run(_ body: @escaping @Sendable () async throws -> Void) async throws -> Bool {
        let t = Task { try await body() }
        lock.withLock { task = t; if hit { t.cancel() } }
        do { try await t.value; return false } catch is CancellationError { return true }
    }
}

extension Indexer {
    func runDescriptionStageCancelled() async throws -> Bool {
        do { _ = try await runDescriptionStage(); return false } catch is CancellationError { return true }
    }
}

func main() async throws {
    let keep = CommandLine.arguments.contains("--keep")
    let base = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("st-selftest-\(UUID().uuidString.prefix(6))")
    let src = base.appendingPathComponent("screens")
    let sync = base.appendingPathComponent("sync")
    let backups = base.appendingPathComponent("backups")
    try FileManager.default.createDirectory(at: src.appendingPathComponent("2024"), withIntermediateDirectories: true)
    defer { if !keep { try? FileManager.default.removeItem(at: base) } else { print("Testdaten behalten: \(base.path)") } }

    print("1) Fixtures erzeugen in \(src.path)")
    for f in fixtures { try write(render(f), to: src.appendingPathComponent(f.name), uti: f.uti) }
    try "keine Bilddatei".write(to: src.appendingPathComponent("notiz.txt"), atomically: true, encoding: .utf8)
    try Data("kaputt".utf8).write(to: src.appendingPathComponent("defekt.png"))   // Fehlerfall

    var config = Config()
    config.sources = [src.path]
    config.workDatabase = base.appendingPathComponent("work/work.sqlite").path
    config.publishDirectory = sync.path
    config.backupDirectory = backups.path
    config.keepBackups = 2

    let store = try IndexStore(path: config.workDatabase)
    let indexer = Indexer(config: config, store: store)

    print("1b) Ingest-Profil je Format")
    let analyzer = ImageAnalyzer(config: Config())
    for f in fixtures {
        let url = src.appendingPathComponent(f.name)
        let t = Date()
        let data = try ImageAnalyzer.read(url)
        let sha = ImageAnalyzer.sha256(data)
        let t1 = Date()
        let loc = try FileScanner.stat(url: url, root: src.path).location
        _ = try analyzer.analyze(data: data, sha256: sha, location: loc, xattrs: FileScanner.xattrs(path: url.path))
        print(String(format: "    %-45@ lesen+hash %4.0f ms, analyse %5.0f ms", f.name as NSString,
                     t1.timeIntervalSince(t) * 1000, Date().timeIntervalSince(t1) * 1000))
    }

    print("2) Erster Scan")
    var before = try fingerprint(src)
    var t0 = Date()
    var c = try await indexer.scan()
    let ingestTime = Date().timeIntervalSince(t0)
    check(try fingerprint(src) == before, "Quelldateien nach Scan unverändert (Inhalt, mtime, Größe)")
    check(c.new == fixtures.count, "neu = \(c.new) (erwartet \(fixtures.count))")
    check(c.errors == 1, "defekte Datei als Fehler gezählt (\(c.errors))")
    let doubleLock = (try? IndexStore(path: config.workDatabase)) == nil
    check(doubleLock, "zweite schreibende Instanz wird durch Lock abgewiesen")

    print("3) Zweiter Scan ohne Änderungen")
    c = try await indexer.scan()
    check(c.new == 0 && c.moved == 0 && c.unchanged == fixtures.count, "unverändert = \(c.unchanged), neu = \(c.new), verschoben = \(c.moved)")

    print("4) Umbenennen, Verschieben, Kopieren, Löschen")
    let fm = FileManager.default
    try fm.moveItem(at: src.appendingPathComponent("chat_export.jpg"), to: src.appendingPathComponent("chat_umbenannt.jpg"))
    try fm.moveItem(at: src.appendingPathComponent("error-dialog.tiff"), to: src.appendingPathComponent("2024/error-dialog.tiff"))
    try fm.copyItem(at: src.appendingPathComponent("kalender.gif"), to: src.appendingPathComponent("2024/kalender-kopie.gif"))
    try fm.removeItem(at: src.appendingPathComponent("Screenshot_20220314-081500.heic"))
    before = try fingerprint(src)
    c = try await indexer.scan()
    check(try fingerprint(src) == before, "Quelldateien nach zweitem Scan unverändert")
    check(c.new == 0, "keine Neuindizierung nach Umbenennen/Verschieben (neu = \(c.new))")
    check(c.moved == 3, "3 neue Orte erkannt (umbenannt, verschoben, Kopie) = \(c.moved)")
    check(c.gone == 3, "3 alte Orte als verschwunden markiert = \(c.gone)")
    let hist = try await store.rows("""
        SELECT fl.filename, fl.is_current FROM file_location fl
        WHERE fl.image_id = (SELECT image_id FROM file_location WHERE filename = 'chat_umbenannt.jpg')
        ORDER BY 1
        """)
    check(hist.count == 2 && hist.contains { $0["filename"].text == "chat_export.jpg" && $0["is_current"].int == 0 },
          "Dateihistorie enthält alten Namen als nicht-aktuell")
    let images = try await store.rows("SELECT count(*) AS n FROM image").first?["n"].int
    check(images == Int64(fixtures.count), "Bildanzahl stabil = \(images ?? -1)")
    let deleted = try await store.rows("SELECT is_present FROM v_image WHERE filename LIKE 'Screenshot_2022%'").first?["is_present"].int
    check(deleted == 0, "gelöschte Datei bleibt im Index, als nicht vorhanden markiert")

    print("4b) Doppelte Dateien")
    let dupA = base.appendingPathComponent("dup/a"), dupB = base.appendingPathComponent("dup/b")
    for d in [dupA, dupB] { try fm.createDirectory(at: d, withIntermediateDirectories: true) }
    let orig = dupA.appendingPathComponent("original.png")
    try fm.copyItem(at: src.appendingPathComponent(fixtures[0].name), to: orig)
    try fm.copyItem(at: orig, to: dupA.appendingPathComponent("kopie.png"))
    try fm.copyItem(at: orig, to: dupB.appendingPathComponent("anderer name.png"))
    try fm.linkItem(at: orig, to: dupA.appendingPathComponent("hardlink.png"))
    try fm.createSymbolicLink(at: dupA.appendingPathComponent("symlink.png"), withDestinationURL: orig)
    try fm.copyItem(at: src.appendingPathComponent("chat_umbenannt.jpg"), to: dupA.appendingPathComponent("einzeln.jpg"))
    var dupConfig = config
    dupConfig.sources = [dupA.path, dupB.path]
    dupConfig.workDatabase = base.appendingPathComponent("work/dup.sqlite").path
    let dupStore = try IndexStore(path: dupConfig.workDatabase)
    _ = try await Indexer(config: dupConfig, store: dupStore).scan()
    let dupBefore = try fingerprint(base.appendingPathComponent("dup"))
    var dup = try await Duplicates.find(store: dupStore, sources: dupConfig.sources)
    check(dup.groups.count == 1 && dup.groups.first?.files.count == 3 && dup.redundantFiles == 2,
          "3 identische Dateien trotz verschiedener Namen/Ordner = 1 Gruppe; Einzelbild, Hardlink und Symlink zählen nicht (\(dup.groups.map(\.files.count)))")
    check(dup.redundantBytes == 2 * (dup.groups.first?.byteSize ?? -1) && dup.outdated.isEmpty, "überzähliger Speicherplatz berechnet (\(dup.redundantBytes) B)")
    dup = try await Duplicates.find(store: dupStore, sources: [dupA.path + "/"])
    check(dup.groups.first?.files.count == 2, "nur konfigurierte Quellordner werden gewertet")
    check(try fingerprint(base.appendingPathComponent("dup")) == dupBefore, "Duplikatsuche verändert keine Datei")
    try fm.removeItem(at: dupB.appendingPathComponent("anderer name.png"))
    try Data("anderer Inhalt".utf8).write(to: dupA.appendingPathComponent("kopie.png"))
    dup = try await Duplicates.find(store: dupStore, sources: dupConfig.sources)
    check(dup.groups.isEmpty && dup.outdated.count == 2, "nach dem Lauf gelöschte/geänderte Dateien gelten nicht mehr als identisch (\(dup.outdated.count) veraltet)")
    await dupStore.close()

    print("4c) Gelöschte Screenshots")
    let delDir = base.appendingPathComponent("del/quelle"); try fm.createDirectory(at: delDir, withIntermediateDirectories: true)
    for (i, n) in ["a", "b", "c", "d"].enumerated() { try fm.copyItem(at: src.appendingPathComponent(["Bildschirmfoto 2024-05-01 um 12.34.56.png", "chat_umbenannt.jpg", "kalender.gif", "2024/error-dialog.tiff"][i]), to: delDir.appendingPathComponent(n + ".png")) }
    var delConfig = config; delConfig.sources = [delDir.path]; delConfig.workDatabase = base.appendingPathComponent("work/del.sqlite").path
    let delStore = try IndexStore(path: delConfig.workDatabase), delIndexer = Indexer(config: delConfig, store: delStore)
    _ = try await delIndexer.scan()
    func delID(_ n: String) async throws -> Int64 { try await delStore.rows("SELECT image_id FROM file_location WHERE filename = ? ORDER BY is_current LIMIT 1", [n])[0]["image_id"].int! }
    let ids = try await [delID("a.png"), delID("b.png"), delID("c.png"), delID("d.png")]
    try await delStore.saveOCR(OCRResult(engine: "test", engineVersion: "1", languages: ["de"], text: "Quastenflosser gestreift", meanConfidence: 1, blocksJSON: "[]", durationMs: 1), imageID: ids[0])
    check(try await Deleted.find(store: delStore).images.isEmpty, "solange alle Dateien da sind, ist nichts gelöscht")
    try fm.removeItem(at: delDir.appendingPathComponent("a.png"))
    try fm.moveItem(at: delDir.appendingPathComponent("b.png"), to: delDir.appendingPathComponent("umbenannt.png"))
    try fm.removeItem(at: delDir.appendingPathComponent("c.png"))
    let cBytes = try Data(contentsOf: src.appendingPathComponent("kalender.gif"))
    try await check(Deleted.find(store: delStore).images.isEmpty, "vor dem nächsten Lauf gilt noch nichts als gelöscht")
    _ = try await delIndexer.scan()
    var del = try await Deleted.find(store: delStore)
    check(Set(del.images.map(\.id)) == [ids[0], ids[2]] && del.images.allSatisfy { $0.goneAt != nil } && del.returned == 0, "gelöschte Bilder gefunden, umbenannte und vorhandene nicht")
    try cBytes.write(to: delDir.appendingPathComponent("c.png"))
    del = try await Deleted.find(store: delStore)
    check(del.images.map(\.id) == [ids[0]] && del.returned == 1, "liegt dort wieder eine Datei, wird der Eintrag nicht angeboten")
    let delBefore = try fingerprint(delDir), rev = try await delStore.revision()
    let none = try await Deleted.remove(store: delStore, ids: [ids[1], ids[2], ids[3]])
    let still = try await delStore.rows("SELECT id FROM image").count
    check(none == 0 && still == 4, "Einträge mit Datei lassen sich nicht löschen")
    let one = try await Deleted.remove(store: delStore, ids: Set(ids)), kept4 = try await delStore.rows("SELECT id FROM image").count
    var remains = 0
    for t in ["file_location", "image_meta", "preview", "ocr_result", "ai_result", "image_tag", "pipeline_state"] { remains += try await delStore.rows("SELECT 1 FROM \(t) WHERE image_id = ?", [ids[0]]).count }
    for t in ["search_fts", "search_trigram"] { remains += try await delStore.rows("SELECT 1 FROM \(t) WHERE rowid = ?", [ids[0]]).count }
    let revised = try await delStore.revision()
    check(one == 1 && kept4 == 3 && remains == 0 && revised != rev, "nur der Eintrag ohne Datei ist weg, vollständig und als Änderung vermerkt")
    let delCopy = base.appendingPathComponent("work/del-kopie.sqlite")
    try await delStore.snapshot(to: delCopy.path)
    var traces = 0
    for f in [delCopy.path, delConfig.workDatabase, delConfig.workDatabase + "-wal"] { let d = (try? Data(contentsOf: URL(fileURLWithPath: f))) ?? Data(); for w in ["uastenflosser", "gestreift"] where d.range(of: Data(w.utf8)) != nil { traces += 1 } }
    check(traces == 0, "gelöschter Text steht weder in der Datenbankdatei noch in einer Kopie")
    check(try fingerprint(delDir) == delBefore, "Löschen verändert keine Datei im Quellordner")
    try fm.copyItem(at: src.appendingPathComponent("Bildschirmfoto 2024-05-01 um 12.34.56.png"), to: delDir.appendingPathComponent("a.png"))
    let returned = try await delIndexer.scan()
    check(returned.new == 1, "kommt die Datei zurück, wird sie neu eingelesen (\(returned.new))")
    await delStore.close()

    print("5) OCR + Labels (Apple Vision)")
    t0 = Date()
    let v = try await indexer.runVisionStages()
    let visionTime = Date().timeIntervalSince(t0)
    check(v.done == fixtures.count && v.errors == 0, "OCR/Labels: \(v.done) verarbeitet, \(v.errors) Fehler")
    let expect: [(String, String)] = [("Rechnung", "Bildschirmfoto"), ("Receipt", "Screenshot 2023"), ("Bahnhof", "chat_umbenannt"),
                                      ("Boarding", "Screenshot_2022"), ("Speichern", "error-dialog"), ("Zahnarzt", "kalender")]
    for (word, file) in expect {
        let r = try await store.rows("SELECT ocr_text FROM v_image WHERE filename LIKE ?", ["\(file)%"])
        check(r.first?["ocr_text"].text?.localizedCaseInsensitiveContains(word) == true, "OCR findet „\(word)“ in \(file)")
    }

    print("5b) KI-Beschreibungsstufe (Attrappe, Sprachmodus DE+EN)")
    var both = config
    both.languageMode = .both
    // Eigene DB: die Attrappen-Daten dürfen nicht in den Snapshot gelangen, den der Web-Test weiterverwendet.
    both.workDatabase = base.appendingPathComponent("work/vlm.sqlite").path
    let vlmStore = try IndexStore(path: both.workDatabase)
    let vlmCount = try await Indexer(config: both, store: vlmStore).scan().new
    let cancelled = Indexer(config: both, store: vlmStore, describer: FakeDescriber(cancels: true))
    var sawCancel = false
    do { _ = try await cancelled.runDescriptionStage() } catch is CancellationError { sawCancel = true }
    let afterCancel = try await vlmStore.stats()
    check(sawCancel && afterCancel["vlm_error"] ?? 0 == 0, "Abbruch wird weitergereicht und nicht als Bildfehler gespeichert")
    let d1 = try await Indexer(config: both, store: vlmStore, describer: FakeDescriber(failing: ["en"])).runDescriptionStage(retryErrors: true)
    let half = try await vlmStore.rows("SELECT count(*) AS n FROM ai_result WHERE kind = 'vlm'").first?["n"].int
    check(d1.errors == vlmCount && half == 0, "scheitert eine Sprache, bleibt keine halbe Beschreibung (\(half ?? -1))")
    let vlmErr = try await vlmStore.rows("SELECT count(*) AS n FROM pipeline_state WHERE stage = 'vlm' AND status = 'error' AND last_error LIKE '%Attrappe%'").first?["n"].int
    check(vlmErr == Int64(vlmCount), "Modellfehler je Bild in pipeline_state gespeichert (\(vlmErr ?? -1))")
    let d2 = try await Indexer(config: both, store: vlmStore, describer: FakeDescriber()).runDescriptionStage(retryErrors: true)
    let langs = try await vlmStore.rows("SELECT count(*) AS n FROM ai_result WHERE kind = 'vlm' AND is_primary = 1").first?["n"].int
    check(d2.done == vlmCount && d2.errors == 0 && langs == Int64(2 * vlmCount), "je Bild eine Beschreibung in DE und EN (\(langs ?? -1))")
    let aiTags = try await vlmStore.rows("SELECT DISTINCT t.name FROM image_tag it JOIN tag t ON t.id = it.tag_id WHERE it.source = 'ai' ORDER BY 1").compactMap { $0["name"].text }
    check(aiTags == ["gemeinsam", "tag-de", "tag-en"], "Tags beider Sprachen bleiben erhalten: \(aiTags)")
    let (dsql, dparams) = SearchQuery.build("quittenbaum")
    let dhits = try await vlmStore.rows(dsql, dparams).count
    check(dhits == vlmCount, "Beschreibung ist durchsuchbar (\(dhits) Treffer)")
    await vlmStore.close()

    print("5d) Abbruch, Absturz und Fortsetzen")
    var ac = config
    ac.workers = 1
    ac.workDatabase = base.appendingPathComponent("work/abbruch.sqlite").path
    var acStore = try IndexStore(path: ac.workDatabase)
    func n(_ sql: String) async throws -> Int { Int(try await acStore.rows(sql).first?.values.first?.int ?? -1) }
    let total5 = vlmCount
    do {
        let c = CancelAt(.enumerate), ix = Indexer(config: ac, store: acStore, progress: { c.event($0) })
        let stopped = try await c.run { _ = try await ix.scan() }
        let got = try await n("SELECT count(*) FROM image")
        check(stopped && got < total5, "Abbruch beim Einlesen wirkt sofort (\(got) von \(total5) Bildern)")
        let st = try await acStore.rows("SELECT status FROM index_run ORDER BY id DESC LIMIT 1").first?["status"].text
        check(st == "cancelled", "abgebrochener Lauf als solcher protokolliert (\(st ?? "nil"))")
    }
    let rest = try await Indexer(config: ac, store: acStore).scan()
    let afterRest = try await n("SELECT count(*) FROM image")
    check(afterRest == total5, "nächster Lauf liest den Rest ein (\(rest.new) neu, \(afterRest) gesamt)")
    do {
        let c = CancelAt(.ocr), ix = Indexer(config: ac, store: acStore, progress: { c.event($0) })
        let stopped = try await c.run { _ = try await ix.runVisionStages() }
        let got = try await n("SELECT count(*) FROM pipeline_state WHERE stage = 'ocr' AND status = 'done'")
        check(stopped && got < total5, "Abbruch bei der Texterkennung wirkt sofort (\(got) von \(total5))")
    }
    _ = try await acStore.beginRun(sourceRoot: "/absturz", appVersion: "t")
    await acStore.close()
    acStore = try IndexStore(path: ac.workDatabase)
    let zombie = try await n("SELECT count(*) FROM index_run WHERE status = 'running'")
    check(zombie == 0, "abgestürzter Lauf bleibt nicht auf „running“ (\(zombie))")
    for _ in 0..<4 { try await acStore.setStage(.ocr, imageID: 1, status: "error", error: "Test") }
    let again = try await acStore.pending(stage: .ocr, limit: Int.max, includeErrors: true).contains { $0.imageID == 1 }
    check(again, "auch nach vielen Fehlversuchen ausdrücklich wiederholbar")
    // Nachholen: je ein Bild fehlgeschlagen, „fertig“ ohne Ergebnis und ganz ohne Statuseintrag
    _ = try await Indexer(config: ac, store: acStore).runVisionStages(retryErrors: true)
    _ = try await Indexer(config: ac, store: acStore, describer: FakeDescriber()).runDescriptionStage()
    await acStore.close()
    let raw = try Database(path: ac.workDatabase)
    try raw.execute("""
        UPDATE pipeline_state SET status = 'error', last_error = 'x' WHERE stage = 'ocr' AND image_id = 1;
        DELETE FROM ocr_result WHERE image_id = 2;
        DELETE FROM pipeline_state WHERE stage = 'labels' AND image_id = 3;
        DELETE FROM ai_result WHERE kind = 'vlm' AND image_id = 4;
        """)
    raw.close()
    acStore = try IndexStore(path: ac.workDatabase)
    let o1 = try await acStore.completeness(.ocr, languages: ["de"]), l1 = try await acStore.completeness(.labels, languages: ["de"])
    let v1 = try await acStore.completeness(.vlm, languages: ["de"]), v2 = try await acStore.completeness(.vlm, languages: ["de", "en"])
    check(o1.failed == 1 && o1.open == 1 && l1.open == 1 && v1.open == 1 && v1.complete == total5 - 1, "fehlende Ergebnisse je Stufe erkannt (OCR \(o1.missing), Labels \(l1.missing), KI \(v1.missing))")
    check(v2.missing == total5 && v2.languageMissing == total5 - 1, "fehlende zweite Sprache erkannt (\(v2.languageMissing))")
    let markedDone = try await Verifier.verify(store: acStore)
    check(markedDone.count == 2, "verify meldet „fertig“ ohne Ergebnis (\(markedDone.count))")
    let noModel = try await Indexer(config: ac, store: acStore).requeueIncomplete()
    check(noModel == 3, "ohne KI-Modell werden nur OCR/Labels eingeplant (\(noModel))")
    let fix = Indexer(config: ac, store: acStore, describer: FakeDescriber())
    let planned = try await fix.requeueIncomplete()
    let fv = try await fix.runVisionStages(), fd = try await fix.runDescriptionStage()
    var left = 0
    for s in Stage.allCases { left += try await acStore.completeness(s, languages: ["de"]).missing }
    check(planned == 1 && fv.done == 3 && fd.done == 1 && left == 0, "Nachholen bearbeitet nur das Fehlende, danach alles vollständig (OCR/Labels \(fv.done), KI \(fd.done), offen \(left))")
    let idle = try await fix.requeueIncomplete()
    check(idle == 0, "vollständige Bilder werden nicht erneut eingeplant")

    // Fehler akzeptieren: gilt als erledigt, wird nicht nachgeholt, überlebt das Schließen und lässt sich zurücknehmen
    for id in 1...2 { try await acStore.setStage(.vlm, imageID: Int64(id), status: "error", error: "zu klein") }
    let open2 = try await acStore.problems(accepted: false)
    let took = try await acStore.setAccepted(true, [open2.first { $0.imageID == 1 }!])
    let partly = try await acStore.completeness(.vlm, languages: ["de"])
    check(open2.count == 2 && took == 1 && partly.accepted == 1 && partly.failed == 1 && partly.missing == 1, "einzelner Fehler akzeptiert, der andere bleibt offen")
    let again2 = try await fix.requeueIncomplete(), redo = try await fix.runDescriptionStage(retryErrors: true)
    await acStore.close(); acStore = try IndexStore(path: ac.workDatabase)
    let kept = try await acStore.problems(accepted: true), whole = try await acStore.completeness(.vlm, languages: ["de", "en"])
    check(again2 == 1 && redo.done == 1 && kept.count == 1 && kept.first?.error == "zu klein" && whole.accepted == 1, "Nachholen lässt Akzeptiertes in Ruhe, Grund und Entscheidung bleiben gespeichert (\(again2), \(redo.done))")
    let single = try await acStore.completeness(.vlm, languages: ["de"])
    check(single.missing == 0 && single.open == 0 && single.complete == total5 - 1, "mit akzeptierten Fehlern gilt die Stufe als vollständig, die Zahl der fertigen Bilder bleibt ehrlich")
    let wrong = try await acStore.setAccepted(true, kept), back = try await acStore.setAccepted(false, kept), reopened = try await acStore.completeness(.vlm, languages: ["de"])
    check(wrong == 0 && back == 1 && reopened.failed == 1 && reopened.accepted == 0, "Akzeptieren lässt sich zurücknehmen")
    _ = try await Indexer(config: ac, store: acStore, describer: FakeDescriber()).runDescriptionStage(retryErrors: true)

    // Absturzschutz: ein Bild, bei dem sti dreimal beendet wird, blockiert die übrigen nicht
    _ = try await acStore.resetStage(.vlm)
    _ = try await Indexer(config: ac, store: acStore, describer: FakeDescriber(cancels: true)).runDescriptionStageCancelled()
    let att = try await n("SELECT sum(attempts) FROM pipeline_state WHERE stage = 'vlm'")
    check(att == 0, "gewollter Abbruch zählt nicht als Fehlversuch (\(att))")
    try await acStore.beginJob()
    for _ in 0..<3 {
        try await acStore.beginAttempt(.vlm, imageID: 1)
        await acStore.close()
        acStore = try IndexStore(path: ac.workDatabase)
    }
    let crashed = try await n("SELECT count(*) FROM pipeline_state WHERE stage = 'vlm' AND status = 'error' AND image_id = 1")
    let waiting = try await acStore.pendingCount(stage: .vlm)
    check(crashed == 1 && waiting == total5 - 1, "nach 3 Abstürzen am selben Bild wird es als Fehler geführt, der Rest läuft weiter")
    try await acStore.beginJob()
    await acStore.close()
    acStore = try IndexStore(path: ac.workDatabase)
    check(acStore.interruptedJob != nil, "unerwartetes Ende wird beim nächsten Öffnen erkannt")
    await acStore.close()
    acStore = try IndexStore(path: ac.workDatabase)
    check(acStore.interruptedJob == nil, "Hinweis erscheint nur einmal")
    for _ in 0..<2 {
        try await acStore.noteAutoResume(); try await acStore.beginJob(); await acStore.close()
        acStore = try IndexStore(path: ac.workDatabase)
    }
    check(acStore.autoResumes == 2 && acStore.interruptedJob != nil, "erfolglose Fortsetzungen werden gezählt (\(acStore.autoResumes))")
    try await acStore.beginJob(); try await acStore.endJob(); await acStore.close()
    acStore = try IndexStore(path: ac.workDatabase)
    check(acStore.autoResumes == 0 && acStore.interruptedJob == nil, "ein beendeter Auftrag setzt die Zählung zurück")
    let opened0 = Date(timeIntervalSince1970: 1_800_000_000), hour = 3600.0
    func due(_ last: Date?, _ interrupted: Bool, _ resumes: Int) -> Double {
        AutoSchedule.next(last: last, interval: hour, interrupted: interrupted, resumes: resumes, opened: opened0).timeIntervalSince(opened0)
    }
    check(due(opened0 - 600, false, 0) == 3000 && due(opened0 - 600, true, 0) == 60 && due(opened0 - 600, true, 2) == 60, "nach unerwartetem Ende geht es nach einer Minute weiter statt erst zum nächsten Termin")
    check(due(opened0 - 600, true, 3) == 3000, "nach 3 erfolglosen Fortsetzungen gilt wieder der normale Takt")
    check(due(opened0 - 2 * hour, true, 0) < 0 && due(nil, false, 0) < 0, "überfälliger Lauf startet sofort")
    await acStore.close()

    print("5e) Domains, E-Mail-Adressen, Betriebssystem, weitere Sprache")
    let urlCases: [(String, [String])] = [
        ("https:// irgendwas.com/pfd/hier/unsoweiter/test.html und http://www.tomaten.org/pups/maregrger/init.php", ["irgendwas.com", "tomaten.org"]),
        ("HTTPS://Shop.Example.CO.UK:8443/a?b=c", ["shop.example.co.uk"]),
        ("tagesschau.de/inland  docs.python.org", ["tagesschau.de", "docs.python.org"]),
        ("www.münchen.de, www.münchen.de", ["münchen.de"]),
        ("main.py README.md test.html build.sh Foto.png 10.12.2024 v1.2.3 192.168.1.1", []),
        ("console.info(x); Ende.De nächster com.apple.finder", []),
        ("https://example.co… und www.abgeschn...", []),
        ("Mail an max.mustermann@firma-beispiel.de", []),
        ("https://user:pw@intern.firma.net/x.", ["intern.firma.net"]),
    ]
    for (text, want) in urlCases {
        let got = TextEntities.fqdns(in: text)
        check(got == want, "Domains aus „\(text.prefix(40))…“ → \(got)")
    }
    let mails = TextEntities.emails(in: "Von: Max.Mustermann@Firma-Beispiel.de, <info+news@mail.example.org>; mailto:a_b@x.com. @name foo@bar kaputt@exam…  info+news@mail.example.org")
    check(mails == ["max.mustermann@firma-beispiel.de", "info+news@mail.example.org", "a_b@x.com"], "E-Mail-Adressen → \(mails)")
    check(OSHint.guess(filenames: ["Screenshot_20240102-101112.png"], meta: []) == "Android" && OSHint.guess(filenames: ["Bildschirmfoto 2024-05-01 um 12.34.56.png"], meta: []) == "macOS"
          && OSHint.guess(filenames: ["IMG_1.png"], meta: [("exif", "UserComment", "Screenshot")]) == "iOS" && OSHint.guess(filenames: ["foto.png"], meta: []) == nil, "Rückfallebene über Dateiname/Metadaten")

    let res = [OSHint.resolve(seen: "iOS", hint: "Android"), OSHint.resolve(seen: "Windows 11", hint: "macOS"), OSHint.resolve(seen: "iPadOS", hint: "iOS"), OSHint.resolve(seen: nil, hint: nil)]
    check(res.map(\.os) == ["Android", "Windows 11", "iPadOS", ""], "Bild vor Metadaten, außer bei Verwechslung Android/iOS \(res.map(\.os))")

    var ec = config
    ec.workDatabase = base.appendingPathComponent("work/felder.sqlite").path
    var eStore = try IndexStore(path: ec.workDatabase)
    _ = try await Indexer(config: ec, store: eStore).scan()
    try await eStore.saveOCR(OCRResult(engine: "t", engineVersion: "1", languages: ["de"], text: "https://www.tomaten.org/a.php\nb@c.de", meanConfidence: 1, blocksJSON: nil, durationMs: 1), imageID: 1)
    let calls = FakeDescriber.Calls()
    _ = try await Indexer(config: ec, store: eStore, describer: FakeDescriber(calls: calls)).runDescriptionStage()
    let f1 = try await eStore.rows("SELECT fqdns, emails, os, os_source FROM v_image WHERE id = 1").first
    check(f1?["fqdns"].text == "tomaten.org" && f1?["emails"].text == "b@c.de" && f1?["os"].text == "Windows 11" && f1?["os_source"].text == "ai", "Felder fqdns, emails, os gespeichert")
    let (osql, oparams) = SearchQuery.build("windows 11")
    let osHits = try await eStore.rows(osql, oparams).count
    check(osHits == vlmCount, "Betriebssystem ist durchsuchbar (\(osHits))")
    let deText = try await eStore.rows("SELECT id, created_at, long_desc FROM ai_result WHERE kind = 'vlm' ORDER BY id").map { "\($0["id"].int ?? 0)|\($0["long_desc"].text ?? "")" }
    ec.languageMode = .both
    let addEN = Indexer(config: ec, store: eStore, describer: FakeDescriber(calls: calls))
    _ = try await addEN.requeueIncomplete()
    _ = try await Indexer(config: ec, store: eStore, describer: FakeDescriber(failing: ["en"], calls: calls)).runDescriptionStage()
    _ = try await addEN.requeueIncomplete()
    _ = try await addEN.runDescriptionStage()
    let langCalls = await calls.languages
    let deAfter = try await eStore.rows("SELECT id, long_desc FROM ai_result WHERE kind = 'vlm' AND language = 'de' ORDER BY id").map { "\($0["id"].int ?? 0)|\($0["long_desc"].text ?? "")" }
    let bothLangs = try await eStore.completeness(.vlm, languages: ["de", "en"])
    check(langCalls.filter { $0 == "de" }.count == vlmCount && deAfter == deText && bothLangs.missing == 0, "zweite Sprache ergänzt (auch nach Fehlversuch), vorhandene nicht neu berechnet")
    let shown = try await eStore.rows("SELECT count(*) AS n FROM v_image v JOIN ai_result a ON a.image_id = v.id AND a.kind = 'vlm' AND a.language = 'de' WHERE v.long_desc = a.long_desc").first?["n"].int
    check(shown == Int64(vlmCount), "Übersicht zeigt weiterhin die deutsche Fassung (\(shown ?? -1))")
    let tagN = try await eStore.rows("SELECT DISTINCT t.name FROM image_tag it JOIN tag t ON t.id = it.tag_id WHERE it.source = 'ai' ORDER BY 1").compactMap { $0["name"].text }
    check(tagN == ["gemeinsam", "tag-de", "tag-en"], "Schlagwörter der ersten Sprache bleiben erhalten \(tagN)")
    _ = try await eStore.resetStage(.vlm)
    _ = try await addEN.runDescriptionStage()
    let deCalls = await calls.languages.filter { $0 == "de" }.count
    check(deCalls == 2 * vlmCount, "reset-stage vlm erzeugt weiterhin alle Sprachen neu")
    _ = try await eStore.resetStage(.os)
    _ = try await Indexer(config: ec, store: eStore, describer: FakeDescriber(system: nil)).runDescriptionStage()
    let osRows = Set(try await eStore.rows("SELECT f.filename AS f, i.os AS os, i.os_source AS s FROM image i JOIN file_location f ON f.image_id = i.id").map { "\($0["f"].text ?? "")|\($0["os"].text ?? "NULL")|\($0["s"].text ?? "")" })
    check(osRows.contains("Bildschirmfoto 2024-05-01 um 12.34.56.png|macOS|metadata") && osRows.contains("chat_umbenannt.jpg||"), "nicht erkennbar: Metadaten als Ersatz, sonst leer")
    await eStore.close()

    // Migration einer Datenbank im Schema v1
    let v1Path = base.appendingPathComponent("work/v1.sqlite").path
    let old = try Database(path: v1Path)
    try old.execute(Schema.migrations[0])
    try old.execute("""
        INSERT INTO meta VALUES('format','screentool-db'),('schema_version','1');
        INSERT INTO image(id, sha256, byte_size, first_indexed_at, updated_at) VALUES(1, 'x', 1, 't', 't');
        INSERT INTO ocr_result(image_id, engine, engine_version, text, is_primary, created_at) VALUES(1, 'a', '1', 'siehe https://alt.example.net/x', 1, 't');
        """)
    old.close()
    try DatabaseUpgrade.run(path: v1Path)
    eStore = try IndexStore(path: v1Path)
    let mig = try await eStore.rows("SELECT fqdns, emails, os FROM v_image").first
    let osOpen = try await eStore.pendingCount(stage: .os)
    check(mig?["fqdns"].text == "alt.example.net" && mig?["emails"].text == "" && mig?["os"].text == nil && osOpen == 1, "vorhandene Datenbank: Domains sofort nachgetragen, Betriebssystem eingeplant")
    await eStore.close()

    print("5c) Chat-Zuordnung aus Textpositionen")
    let chatBlocks = """
        [{"t":"Tante Gerda","x":0.03,"y":0.02,"w":0.3},{"t":"Kommst du?","x":0.05,"y":0.1,"w":0.4},
         {"t":"Ja, mit Salat","x":0.5,"y":0.2,"w":0.45},{"t":"12:01","x":0.05,"y":0.25,"w":0.1},{"t":"Prima","x":0.05,"y":0.3,"w":0.2}]
        """
    check(ChatTranscript.make(blocksJSON: chatBlocks, width: 400, height: 900) == "Titelzeile: Tante Gerda\nTante Gerda: Kommst du?\nGerätebesitzer: Ja, mit Salat\nTante Gerda: Prima",
          "Hochformat: links = Name aus der Titelzeile, rechts = Gerätebesitzer")
    let groupBlocks = """
        [{"t":"WG","x":0.03,"y":0.02,"w":0.1},{"t":"Jonas","x":0.05,"y":0.1,"w":0.1},{"t":"Es ist kaputt.","x":0.05,"y":0.13,"w":0.4},
         {"t":"Ich rufe an.","x":0.5,"y":0.2,"w":0.45},{"t":"Mira","x":0.05,"y":0.3,"w":0.1},{"t":"Danke!","x":0.05,"y":0.33,"w":0.2},
         {"t":"Jonas","x":0.05,"y":0.4,"w":0.1},{"t":"Bin in Köln.","x":0.05,"y":0.43,"w":0.3}]
        """
    check(ChatTranscript.make(blocksJSON: groupBlocks, width: 400, height: 900) == "Titelzeile: WG\nJonas: Es ist kaputt.\nGerätebesitzer: Ich rufe an.\nMira: Danke!\nJonas: Bin in Köln.",
          "Gruppenchat: Absendernamen links werden zugeordnet")
    check(ChatTranscript.make(blocksJSON: chatBlocks, width: 900, height: 400) == nil, "Querformat: keine unsichere Zuordnung")
    check(ChatTranscript.make(blocksJSON: nil, width: 400, height: 900) == nil, "ohne Positionen: keine Zuordnung")

    check(try await store.rows("SELECT 1 FROM file_location WHERE rel_path LIKE '/%'").isEmpty, "rel_path ist immer relativ, auch hinter Symlinks")

    print("6) Suche")
    for (q, minHits) in [("rechnung", 1), ("BAHNHOF", 1), ("umbenannt", 1), ("dialo", 1), ("Bildschirm", 1), ("rechnung - 129,95 €", 1), ("– zahnarzt", 1), ("xyzunbekannt", 0)] {
        let (sql, params) = SearchQuery.build(q)
        let n = try await store.rows(sql, params).count
        check(minHits == 0 ? n == 0 : n >= minHits, "Suche „\(q)“ → \(n) Treffer")
    }
    let areaHits = { (q: String, w: Set<SearchQuery.Area>) in let (sql, params) = SearchQuery.build(q, without: w); return try await store.rows(sql, params).count }
    let renamed = try await (areaHits("umbenannt", []), areaHits("umbenannt", [.name]), areaHits("mbenann", [.name])), station = try await (areaHits("bahnhof", [.name]), areaHits("bahnhof", [.name, .text, .description, .tags]))
    check(renamed.0 >= 1 && renamed.1 == 0 && renamed.2 == 0 && station.0 >= 1 && station.1 == 0, "Suchbereiche lassen sich abwählen, auch Wortteile in Dateinamen")
    let captured = try await store.rows("SELECT captured_at, captured_at_source FROM image i JOIN file_location f ON f.image_id = i.id WHERE f.filename LIKE 'Bildschirmfoto%'").first
    check(captured?["captured_at_source"].text == "filename", "Aufnahmezeit aus Dateiname erkannt (\(captured?["captured_at"].text ?? "nil"))")
    let previewMax = try await store.rows("SELECT max(byte_size) AS m, avg(byte_size) AS a FROM preview WHERE kind = 'readable'").first
    print("    lesbare Vorschau: max \((previewMax?["m"].int ?? 0) / 1024) KB, Ø \(Int((previewMax?["a"].double ?? 0) / 1024)) KB")

    print("7) Verify, Publish, Backup")
    let problems = try await Verifier.verify(store: store)
    check(problems.isEmpty, "verify ohne Probleme \(problems)")
    let p = try await Publisher.publish(store: store, to: sync.path)
    let syncFiles = try fm.contentsOfDirectory(atPath: sync.path)
    check(Set(syncFiles) == [Publisher.fullName, Publisher.liteName], "Sync-Ordner enthält nur die 2 Snapshots: \(syncFiles)")
    check((p.liteBytes ?? .max) < p.fullBytes, "lite (\(p.liteBytes ?? 0) B) kleiner als voll (\(p.fullBytes) B)")
    let ro = try Database(path: p.fullPath, mode: .readOnly)
    check(try ro.scalar("PRAGMA journal_mode").text == "delete", "Snapshot im Rollback-Journal-Modus (kein WAL)")
    check(try ro.scalar("SELECT value FROM meta WHERE key='schema_version'").text == String(Schema.currentVersion), "Schema-Version im Snapshot")
    check((try ro.scalar("SELECT count(*) FROM v_image").int ?? 0) == Int64(fixtures.count), "Snapshot enthält alle Bilder")
    ro.close()
    for _ in 0..<3 { _ = try await Publisher.backup(store: store, to: backups.path, keep: 2); try await Task.sleep(nanoseconds: 1_100_000_000) }
    try await powerTests(base: base, store: store, config: ac)
    try await sealAndWebDAVTests(base: base, store: store)
    if CommandLine.arguments.contains("--keep") { try await s3Fixture(base: base, store: store); try await macFixture(base: base, store: store) }
    try await modelTests(base: base)
    try await remoteTests(base: base)
    try await originalsTests(base: base)
    try await s3Tests(base: base)
    try await upgradeTests(base: base)
    try await mcpTests(base: base)
    try await macTests(base: base)
    try await askTests(base: base)
    try await viewerMacTests(base: base)
    let bks = try fm.contentsOfDirectory(atPath: backups.path).filter { $0.hasSuffix(".sqlite.gz") }
    check(bks.count == 2, "Backup-Rotation behält 2 (\(bks.count))")
    try smartBackupTests(base.appendingPathComponent("smart").path)
    let gunzip = Process()
    gunzip.executableURL = URL(fileURLWithPath: "/usr/bin/gzip")
    gunzip.arguments = ["-t", backups.appendingPathComponent(bks[0]).path]
    try gunzip.run(); gunzip.waitUntilExit()
    check(gunzip.terminationStatus == 0, "Backup ist gültiges gzip")

    print("8) Arbeits-DB verschieben und wechseln")
    var moved = config
    let confPath = base.appendingPathComponent("conf/config.json").path
    func savedPath() -> String? { fm.fileExists(atPath: confPath) ? (try? Config.load(path: confPath))?.workDatabase : nil }
    func refused(_ target: String, _ why: String) async {
        do { _ = try await WorkDatabase.move(store: store, config: moved, to: target, configPath: confPath); check(false, why) }
        catch { check(moved.workDatabase == config.workDatabase && savedPath() == nil && fm.fileExists(atPath: config.workDatabase), "abgelehnt: \(why)") }
    }
    let occupied = base.appendingPathComponent("belegt.sqlite")
    try "wichtig".write(to: occupied, atomically: true, encoding: .utf8)
    let srcBefore = try fingerprint(src)
    await refused(occupied.path, "vorhandene Zieldatei")
    check(try String(contentsOf: occupied, encoding: .utf8) == "wichtig", "vorhandene Zieldatei unverändert")
    await refused(src.appendingPathComponent("db.sqlite").path, "Ziel im Quellordner")
    try fm.createSymbolicLink(at: base.appendingPathComponent("link"), withDestinationURL: src)
    await refused(base.appendingPathComponent("link/neu/db.sqlite").path, "Ziel im Quellordner über Symlink")
    await refused(sync.path, "Ziel im Publish-Ordner")
    await refused(NSHomeDirectory() + "/Library/CloudStorage/Test/db.sqlite", "Ziel im Sync-Ordner")
    await refused("/Volumes/gibt-es-nicht-\(UUID().uuidString)/db.sqlite", "Laufwerk nicht verbunden")
    await refused(config.workDatabase, "gleicher Ort")
    do { _ = try await WorkDatabase.move(store: store, config: moved, to: base.appendingPathComponent("x/w.sqlite").path, configPath: occupied.path + "/c.json"); check(false, "Speicherfehler") }
    catch { check(!fm.fileExists(atPath: base.appendingPathComponent("x/w.sqlite").path) && moved.workDatabase == config.workDatabase, "Konfiguration nicht speicherbar: alte DB bleibt aktiv") }
    check(try fingerprint(src) == srcBefore, "Quellordner nach abgelehnten Zielen unverändert")

    let countsBefore = try await store.stats()
    let newDir = base.appendingPathComponent("Neuer Ort ä")
    try fm.createDirectory(at: newDir, withIntermediateDirectories: true)
    let mv = try await WorkDatabase.move(store: store, config: moved, to: newDir.path, configPath: confPath)
    moved = mv.config
    check(moved.workDatabase == newDir.path + "/work.sqlite" && savedPath() == moved.workDatabase, "verschoben, Ordnerziel → work.sqlite, Konfiguration gespeichert")
    check(mv.leftovers.isEmpty && ["", "-wal", "-shm", ".lock"].allSatisfy { !fm.fileExists(atPath: config.workDatabase + $0) }, "alte Dateien entfernt")
    let store2 = try WorkDatabase.open(moved)
    let countsAfter = try await store2.stats(), problems2 = try await Verifier.verify(store: store2)
    check(countsAfter == countsBefore && problems2.isEmpty, "Inhalt am neuen Ort vollständig und konsistent")
    let c2 = try await Indexer(config: moved, store: store2).scan()
    check(c2.new == 0 && c2.unchanged > 0, "Indizierung läuft am neuen Ort ohne Neuaufnahme weiter")
    await store2.close()

    func useFails(_ p: String, _ why: String) async {
        do { _ = try await WorkDatabase.use(p, config: moved, configPath: confPath); check(false, why) } catch { check(savedPath() == mv.config.workDatabase, "abgelehnt: \(why)") }
    }
    await useFails(occupied.path, "fremde Datei als Arbeits-DB")
    let lite = base.appendingPathComponent("lite-kopie.sqlite"), full = base.appendingPathComponent("voll-kopie.sqlite")
    try fm.copyItem(atPath: sync.appendingPathComponent(Publisher.liteName).path, toPath: lite.path)
    try fm.copyItem(atPath: sync.appendingPathComponent(Publisher.fullName).path, toPath: full.path)
    await useFails(lite.path, "Lite-Fassung als Arbeits-DB")
    moved = try await WorkDatabase.use(full.path, config: moved, configPath: confPath)
    let store3 = try WorkDatabase.open(moved)
    check(try await store3.stats()["images"] == fixtures.count && fm.fileExists(atPath: mv.config.workDatabase), "Snapshot als Arbeits-DB nutzbar, bisherige bleibt liegen")
    await store3.close()
    moved = try await WorkDatabase.use(base.appendingPathComponent("leer/neu.sqlite").path, config: moved, create: true, configPath: confPath)
    let store4 = try WorkDatabase.open(moved)
    check(try await store4.stats()["images"] == 0, "neue leere Arbeits-DB angelegt")
    await store4.close()
    moved.workDatabase = base.appendingPathComponent("weg/work.sqlite").path
    check((try? WorkDatabase.open(moved)) == nil && !fm.fileExists(atPath: base.appendingPathComponent("weg").path), "fehlender Ordner: keine leere DB angelegt")

    print(String(format: "\nLaufzeit: Ingest %.2fs (%d Bilder), Vision %.2fs → %.2fs/Bild", ingestTime, fixtures.count, visionTime,
                 visionTime / Double(fixtures.count)))
    print("\(passes) bestanden, \(failures) fehlgeschlagen")
    if failures > 0 { exit(1) }
}

/// Verschlüsselte Snapshots (Format STVENC01) und WebDAV-Upload gegen einen lokalen Testserver.
func sealAndWebDAVTests(base: URL, store: IndexStore) async throws {
    let fm = FileManager.default, dir = base.appendingPathComponent("krypto")
    try fm.createDirectory(at: dir, withIntermediateDirectories: true)
    func path(_ n: String) -> String { dir.appendingPathComponent(n).path }
    func fails(_ why: String, _ expected: String? = nil, _ body: () async throws -> Void) async {
        do { try await body(); check(false, why) } catch { check(expected.map { "\(error)".contains($0) } ?? true, "\(why) → \(error)") }
    }
    let pw = "Grün-Käse-42-tüv", chunk = 4 << 20

    print("8) Verschlüsselte Snapshots")
    var rfc = SealedFile.Header(salt: Data("SodiumChloride".utf8), prefix: Data())
    rfc.N = 16384
    let hex = try SealedFile.deriveKey("pleaseletmein", rfc).withUnsafeBytes { $0.map { String(format: "%02x", $0) }.joined() }
    check(hex == "7023bdcb3afd7348461c06cd81fd38ebfda8fbba904f8e3ea9b543f6545da1f2", "scrypt-Prüfwert aus RFC 7914")
    for n in [0, 1, chunk, chunk + 1] {
        let plain = Data((0..<n).map { UInt8(truncatingIfNeeded: $0 &* 31 &+ $0 >> 9) })
        try plain.write(to: URL(fileURLWithPath: path("k")))
        try SealedFile.seal(path("k"), to: path("g"), password: pw)
        try SealedFile.open(path("g"), to: path("a"), password: pw.decomposedStringWithCanonicalMapping)
        check(try Data(contentsOf: URL(fileURLWithPath: path("a"))) == plain, "verschlüsselt und zurück: \(n) Bytes")
    }
    let sealed = try Data(contentsOf: URL(fileURLWithPath: path("g")))   // zwei Blöcke
    let start = 12 + Int(sealed[8]) << 24 + Int(sealed[9]) << 16 + Int(sealed[10]) << 8 + Int(sealed[11])
    try fm.removeItem(atPath: path("a"))
    func broken(_ why: String, _ change: (inout Data) -> Void) async throws {
        var d = sealed; change(&d)
        try d.write(to: URL(fileURLWithPath: path("b")))
        await fails(why) { try SealedFile.open(path("b"), to: path("a"), password: pw) }
        check(!fm.fileExists(atPath: path("a")), "  und es bleibt keine Teildatei liegen")
    }
    try await broken("verändertes Byte erkannt") { $0[start + 100] ^= 1 }
    try await broken("abgeschnittener letzter Block erkannt") { $0 = $0.prefix(start + chunk + 16) }
    try await broken("veränderte Kopfdaten erkannt") { d in let r = d.range(of: Data("\"r\":8".utf8))!; d.replaceSubrange(r, with: Data("\"r\":4".utf8)) }
    // Reihenfolge und Vollständigkeit der Blöcke
    let small = 1024, long = Data((0..<(3 * small + 100)).map { UInt8(truncatingIfNeeded: $0 &* 7 &+ $0 >> 8) })
    try long.write(to: URL(fileURLWithPath: path("lang")))
    for n in ["v1", "v2"] { try SealedFile.seal(path("lang"), to: path(n), password: pw, chunk: small) }
    func parts(_ n: String) throws -> (head: Data, header: SealedFile.Header, blocks: [Data]) {
        let d = try Data(contentsOf: URL(fileURLWithPath: path(n))), s = 12 + Int(d[10]) << 8 + Int(d[11])
        return (d[0..<s], try JSONDecoder().decode(SealedFile.Header.self, from: d[12..<s]),
                stride(from: s, to: d.count, by: small + 16).map { d[$0..<min($0 + small + 16, d.count)] })
    }
    let one = try parts("v1"), two = try parts("v2"), b = one.blocks
    try SealedFile.open(path("v1"), to: path("a"), password: pw)
    check(try b.count == 4 && Data(contentsOf: URL(fileURLWithPath: path("a"))) == long, "Datei aus 4 Blöcken unverändert lesbar")
    try fm.removeItem(atPath: path("a"))
    check(one.header.salt != two.header.salt && one.header.prefix != two.header.prefix && zip(b, two.blocks).allSatisfy { $0 != $1 },
          "gleicher Inhalt zweimal verschlüsselt: neues Salt, neuer Nonce-Präfix, anderer Geheimtext")
    for (why, blocks) in [("Blöcke vertauscht", [b[1], b[0], b[2], b[3]]), ("Block verdoppelt", [b[0], b[1], b[1], b[2], b[3]]), ("mittlerer Block fehlt", [b[0], b[2], b[3]]),
                          ("letzter Block fehlt", [b[0], b[1], b[2]]), ("letzter Block doppelt", b + [b[3]]), ("fremde Bytes angehängt", b + [Data(repeating: 0, count: 40)]),
                          ("Block aus anderer Datei mit gleichem Passwort", [b[0], two.blocks[1], b[2], b[3]]), ("nur der letzte Block", [b[3]]), ("alle Blöcke fehlen", [])] {
        try await broken(why + ": erkannt") { $0 = blocks.reduce(one.head, +) }
    }
    await fails("falsches Passwort", "Passwort falsch") { try SealedFile.open(path("g"), to: path("a"), password: pw + "x") }
    await fails("zu kurzes Passwort abgelehnt", "mindestens 12") { try SealedFile.seal(path("k"), to: path("x"), password: "kurz") }
    let gen = Set((0..<20).map { _ in SealedFile.generatePassword(short: true) }), gen256 = Set((0..<20).map { _ in SealedFile.generatePassword() })
    check(gen256.count == 20 && gen256.allSatisfy { $0.count == 62 && $0.filter { $0 != "-" }.count * 5 >= 256 }, "erzeugte Passwörter haben 256 Bit (52 Zeichen in Gruppen)")
    check((gen.union(gen256)).allSatisfy { PasswordStrength.estimate($0).level == .strong }, "  und gelten auch in der Schätzung als stark")
    strengthTests()
    check(gen.count == 20 && gen.allSatisfy { $0.count == 31 }, "kurze erzeugte Passwörter (130 Bit), z. B. Form \(gen.first!.replacingOccurrences(of: "[a-z0-9]", with: "x", options: .regularExpression))")

    let out = dir.appendingPathComponent("ziel")
    func names() throws -> Set<String> { Set(try fm.contentsOfDirectory(atPath: out.path)) }
    var c = Config()
    c.publishDirectory = out.path
    var r = try await Publisher.publishAll(store: store, config: c, secrets: .init())
    check(try r.errors.isEmpty && names() == [Publisher.fullName, Publisher.liteName], "ohne Verschlüsselung wie bisher")
    c.publishEncrypt = true
    let before = try Data(contentsOf: out.appendingPathComponent(Publisher.fullName))
    r = try await Publisher.publishAll(store: store, config: c, secrets: .init())
    check(try r.errors.count == 1 && r.messages.isEmpty && Data(contentsOf: out.appendingPathComponent(Publisher.fullName)) == before, "ohne Passwort wird nichts veröffentlicht: \(r.errors)")
    r = try await Publisher.publishAll(store: store, config: c, secrets: .init(publishPassword: pw))
    let enc: Set<String> = [Publisher.fullName + ".enc", Publisher.liteName + ".enc"]
    check(try r.errors.isEmpty && names() == enc, "verschlüsselt: nur *.enc, alter Klartext entfernt \(try names().sorted())")
    try SealedFile.open(out.appendingPathComponent(Publisher.liteName + ".enc").path, to: path("lite.sqlite"), password: pw)
    let db = try Database(path: path("lite.sqlite"), mode: .readOnly)
    check(try db.scalar("SELECT value FROM meta WHERE key='variant'").text == "lite" && (db.scalar("SELECT count(*) FROM v_image").int ?? 0) > 0, "entschlüsselter Snapshot ist lesbar")
    db.close()
    try Data("fremd".utf8).write(to: out.appendingPathComponent(Publisher.fullName))
    _ = try await Publisher.publishAll(store: store, config: c, secrets: .init(publishPassword: pw))
    check(try String(contentsOf: out.appendingPathComponent(Publisher.fullName), encoding: .utf8) == "fremd", "fremde Datei gleichen Namens bleibt liegen")
    let rest = try fm.contentsOfDirectory(atPath: NSTemporaryDirectory()).filter { $0.hasPrefix("sti-publish-\(ProcessInfo.processInfo.processIdentifier)-") }
    check(rest.isEmpty, "keine Klartext-Zwischenkopien übrig")
    // für den Browser-Test (web/test)
    if CommandLine.arguments.contains("--keep") {
        try SealedFile.seal(base.appendingPathComponent("sync/" + Publisher.liteName).path, to: base.appendingPathComponent("test.sqlite.enc").path, password: "Grün-Käse-42-tüv")
        for n in [1, 2] { try SealedFile.seal(base.appendingPathComponent("sync/" + Publisher.liteName).path, to: base.appendingPathComponent("test-bloecke-\(n).enc").path, password: "Grün-Käse-42-tüv", chunk: 32 << 10) }
    }

    print("9) WebDAV")
    for bad in ["http://nas.local/x", "ftp://a/b", "https://u:p@host/x", "https://host/x?y=1", "unsinn"] {
        check((try? WebDAVClient.validate(bad)) == nil, "Adresse abgelehnt: \(bad)")
    }
    var other = Config(); other.webdavURL = "https://a.example/dav"; other.webdavUser = "u"
    let first = other.webdavAccount; other.webdavURL = "https://b.example/dav"
    check(Config().webdavEncrypt && first != other.webdavAccount, "Verschlüsselung für WebDAV standardmäßig an; Passwort gilt je Server")
    let script = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../scripts/test/webdav_server.py").standardizedFileURL.path
    let root = path("dav")
    for d in ["", "/nomove", "/short", "/full"] { try fm.createDirectory(atPath: root + d, withIntermediateDirectories: true) }
    func serve(_ extra: [String] = []) throws -> (Process, Int) {
        let p = Process(), pipe = Pipe()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/env"); p.arguments = ["python3", "-I", script, root] + extra; p.standardOutput = pipe
        try p.run()
        guard let port = Int(String(decoding: pipe.fileHandleForReading.availableData, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)) else { throw SealError("Testserver startet nicht") }
        return (p, port)
    }
    let (server, port) = try serve()
    defer { server.terminate() }
    func list(_ d: String) throws -> Set<String> { Set(try fm.contentsOfDirectory(atPath: root + "/" + d)) }
    let secrets = PublishSecrets(publishPassword: pw, webdavPassword: "geheim-für-test")
    c = Config(); c.webdavUser = "tester"
    func publish(_ d: String, _ s: PublishSecrets = secrets) async throws -> Publisher.Report {
        c.webdavURL = "http://127.0.0.1:\(port)/\(d)"; return try await Publisher.publishAll(store: store, config: c, secrets: s)
    }
    r = try await publish("neuer Ordner".addingPercentEncoding(withAllowedCharacters: .urlPathAllowed)!)
    check(try r.errors.isEmpty && list("neuer Ordner") == enc, "Ordner angelegt, nur verschlüsselte Dateien hochgeladen \(r.errors)")
    try SealedFile.open(root + "/neuer Ordner/" + Publisher.fullName + ".enc", to: path("voll.sqlite"), password: pw)
    check(SealedFile.head(path("voll.sqlite"), 15) == Data("SQLite format 3".utf8), "hochgeladene Datei lässt sich entschlüsseln")
    r = try await publish("neuer%20Ordner")
    check(try r.errors.isEmpty && list("neuer Ordner") == enc, "erneutes Veröffentlichen ersetzt die Dateien")
    r = try await publish("neuer%20Ordner", .init(webdavPassword: "geheim-für-test"))
    check(r.messages.isEmpty && r.errors.first?.contains("Verschlüsselungs-Passwort") == true, "ohne Verschlüsselungs-Passwort kein Upload")
    r = try await publish("neuer%20Ordner", .init(publishPassword: pw, webdavPassword: "falsch"))
    check(r.errors.first?.contains("401") == true, "falsche Anmeldung: \(r.errors)")
    for (d, code) in [("nomove", "403"), ("short", "unvollständig"), ("full", "507"), ("redirect", "302"), ("fehlt/tief", "409")] {
        r = try await publish(d)
        check(try r.messages.isEmpty && r.errors.first?.contains(code) == true && (try? list(d))?.isEmpty != false, "Fehlerfall /\(d) gemeldet, nichts Halbes übrig: \(r.errors.first ?? "-")")
    }
    var note = try await Publisher.UploadNote.load(store)
    check(note.error?.contains("409") == true && note.success != nil && note.attempt != nil, "Fehlschlag in der Arbeits-DB notiert, letzter Erfolg bleibt: \(note)")
    r = try await publish("neuer%20Ordner"); note = try await Publisher.UploadNote.load(store)
    check(note.error == nil && note.warning == nil, "Erfolg notiert")
    let secret = try Database(path: { try SealedFile.open(root + "/neuer Ordner/" + Publisher.fullName + ".enc", to: path("notiz.sqlite"), password: pw); return path("notiz.sqlite") }(), mode: .readOnly)
    check(try secret.scalar("SELECT count(*) FROM meta WHERE key IN ('webdav_last_error','webdav_last_attempt')").int == 0, "Fehlertexte gehen nicht mit hinaus")
    secret.close()
    check(try await !Publisher.isPublishDue(store: store, config: c), "nach vollständigem Upload nichts fällig")
    check(try await Publisher.isPublishDue(store: store, config: c, passwordStamp: "neu"), "neues Verschlüsselungs-Passwort: Veröffentlichen fällig")
    let same = try await store.rows("SELECT id, abs_path FROM file_location WHERE is_current = 1 LIMIT 1").first!
    try await store.touch(locationID: same["id"].int!, at: ISOTime.now())
    check(try await !Publisher.isPublishDue(store: store, config: c), "erneut gesehene Datei ist keine Änderung")
    try await store.refreshSearch(imageID: 1)
    check(try await Publisher.isPublishDue(store: store, config: c), "neuer Inhalt: Veröffentlichen fällig")
    r = try await publish("full")
    check(try await Publisher.isPublishDue(store: store, config: c), "nach Fehlschlag weiter fällig")
    c.webdavEncrypt = false
    r = try await publish("klar")
    check(try r.errors.isEmpty && list("klar") == [Publisher.fullName, Publisher.liteName] && r.messages.first?.contains("UNVERSCHLÜSSELT") == true, "unverschlüsselt nur auf ausdrücklichen Wunsch")
    c.webdavEncrypt = true
    r = try await publish("klar")
    check(r.messages.count == 1 && r.errors.first?.contains("unverschlüsselte Fassung") == true, "Warnung vor liegengebliebenem Klartext auf dem Server")
    c.publishDirectory = out.path
    r = try await publish("full")
    check(r.messages.count == 1 && r.errors.count == 1, "WebDAV-Fehler verhindert den Publish-Ordner nicht")

    let ssl = Process()
    ssl.executableURL = URL(fileURLWithPath: "/usr/bin/openssl"); ssl.standardError = FileHandle.nullDevice; ssl.standardOutput = FileHandle.nullDevice
    ssl.arguments = ["req", "-x509", "-newkey", "rsa:2048", "-nodes", "-keyout", path("key.pem"), "-out", path("cert.pem"), "-days", "2", "-subj", "/CN=localhost"]
    try ssl.run(); ssl.waitUntilExit()
    let (tls, tlsPort) = try serve(["--tls", path("cert.pem"), path("key.pem")])
    defer { tls.terminate() }
    let log = root + ".log", size = Publisher.fileSize(log)
    await fails("nicht vertrauenswürdiges Zertifikat abgelehnt") { try await WebDAVClient(url: "https://localhost:\(tlsPort)/klar", user: "tester", password: "geheim-für-test").prepare() }
    check(Publisher.fileSize(log) == size, "  und keine Anfrage gesendet")

    let service = "org.screentool.selftest-\(UUID().uuidString)"
    defer { try? Keychain.delete("t", service: service) }
    do {
        try Keychain.save("eins", account: "t", service: service); try Keychain.save("zwei-ü", account: "t", service: service)
        check(try Keychain.exists("t", service: service) && Keychain.read("t", service: service) == "zwei-ü", "Schlüsselbund: speichern, ersetzen, lesen")
        try Keychain.delete("t", service: service)
        check(try Keychain.read("t", service: service) == nil, "Schlüsselbund: löschen")
    } catch { check(false, "Schlüsselbund: \(error)") }
}

/// Modell-Download gegen einen lokalen Testserver, mit kleinem Ersatzmodell.
func modelTests(base: URL) async throws {
    print("10) KI-Modell laden")
    let fm = FileManager.default, dir = base.appendingPathComponent("modell"), src = dir.appendingPathComponent("server")
    try fm.createDirectory(at: src, withIntermediateDirectories: true)
    var files: [ModelPackage.File] = []
    for (n, size) in [("config.json", 500), ("gewichte.bin", 1_000_000)] {
        let d = Data((0..<size).map { UInt8(truncatingIfNeeded: $0 &* 31 ^ ($0 >> 8)) })
        try d.write(to: src.appendingPathComponent(n))
        files.append(.init(n, Int64(size), SHA256.hash(data: d).map { String(format: "%02x", $0) }.joined()))
    }
    let script = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../scripts/test/model_server.py").standardizedFileURL.path
    let server = Process(), pipe = Pipe()
    server.executableURL = URL(fileURLWithPath: "/usr/bin/env"); server.arguments = ["python3", "-I", script, src.path]; server.standardOutput = pipe
    try server.run()
    defer { server.terminate() }
    guard let port = Int(String(decoding: pipe.fileHandleForReading.availableData, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)) else { throw ModelError("Testserver startet nicht") }
    let list = files
    func installer(_ mode: String, _ folder: String, _ f: [ModelPackage.File]? = nil) -> ModelInstaller {
        var m = ModelInstaller(package: .init(id: "t/modell", revision: "abc", baseURL: URL(string: "http://127.0.0.1:\(port)/\(mode)/")!, files: f ?? list),
                               directory: dir.appendingPathComponent(folder + "/modell").path)
        m.retryDelay = 0.01
        try? fm.createDirectory(atPath: dir.appendingPathComponent(folder).path, withIntermediateDirectories: true)
        return m
    }
    func same(_ m: ModelInstaller) -> Bool { list.allSatisfy { fm.contentsEqual(atPath: m.directory + "/" + $0.name, andPath: src.path + "/" + $0.name) } }
    func names(_ m: ModelInstaller) throws -> Set<String> { Set(try fm.contentsOfDirectory(atPath: m.directory)) }
    func requests() -> [String] { ((try? String(contentsOfFile: src.path + ".log", encoding: .utf8)) ?? "").split(separator: "\n").map(String.init) }
    func fails(_ m: ModelInstaller, _ expected: String, _ why: String) async {
        do { try await m.install { _ in }; check(false, why) } catch { check("\(error)".contains(expected), "\(why) → \(error)") }
    }
    let complete: Set = ["config.json", "gewichte.bin", ".revision"]

    let ok = installer("ok", "ok")
    check(!ok.isInstalled && ok.presentBytes == 0, "leerer Ordner: Modell fehlt")
    try await ok.install { _ in }
    check(try ok.isInstalled && same(ok) && names(ok) == complete, "geladen über Umleitung, keine Reste")
    var n = requests().count
    try await ok.install { _ in }
    check(requests().count == n, "Vorhandenes wird nur geprüft, nicht erneut geladen")
    let weights = ok.directory + "/gewichte.bin"
    var bad = try Data(contentsOf: URL(fileURLWithPath: weights)); bad[777_777] ^= 1; try bad.write(to: URL(fileURLWithPath: weights))
    try await ok.install { _ in }
    check(same(ok), "beschädigte Datei wird erkannt und ersetzt")

    let flaky = installer("flaky", "flaky")
    n = requests().count
    try await flaky.install { _ in }
    // Wie viel vor einem Abbruch ankommt, schwankt mit der Last. Fest steht: nie zurück, mehrfach fortgesetzt, Ergebnis bytegleich.
    let offsets = requests().dropFirst(n).filter { $0.contains("gewichte") }.map { Int($0.split(separator: "=").last!.dropLast()) ?? 0 }
    check(same(flaky) && offsets == offsets.sorted() && Set(offsets).count >= 3, "Verbindungsabbrüche: setzt am erreichten Stand fort \(offsets)")

    for (mode, what) in [("ok", "Fortsetzen nach Abbruch, auch über Umleitung"), ("norange", "Server ohne Fortsetzen: beginnt von vorn")] {
        let slow = installer("slow", "abbruch-" + mode)
        let work = Task { try await slow.install { _ in } }
        while slow.presentBytes < 200_000 { try await Task.sleep(for: .milliseconds(10)) }
        work.cancel()
        do { try await work.value; check(false, "Abbruch") } catch { check(error is CancellationError, "Abbruch gemeldet (\(error))") }
        let kept = slow.presentBytes
        check(try kept >= 200_000 && !slow.isInstalled && !names(slow).contains("gewichte.bin") && !names(slow).contains(".download.lock"), "Angefangenes bleibt, gilt aber nicht als Modell (\(kept) B)")
        n = requests().count
        let again = installer(mode, "abbruch-" + mode)
        try await again.install { _ in }
        check(try same(again) && names(again) == complete && requests().dropFirst(n).contains { $0.contains("bytes=\(kept - 500)-") }, what)
    }

    await fails(installer("gone", "gone"), "404", "fehlende Datei")
    n = requests().count
    await fails(installer("down", "down"), "503", "Server nicht verfügbar")
    check(requests().count - n == ModelInstaller.maxRetries + 1, "  nach begrenzten Wiederholungen (\(requests().count - n))")
    await fails(installer("plain", "plain"), "302", "Umleitung auf http abgelehnt")
    let wrong = installer("ok", "falsch", [list[0], .init("gewichte.bin", 1_000_000, String(repeating: "0", count: 64))])
    await fails(wrong, "Prüfsumme", "falsche Prüfsumme")
    check(try !wrong.isInstalled && names(wrong) == ["config.json"], "  Datei verworfen")
    await fails(installer("ok", "gross", [list[0], .init("gewichte.bin", 900_000, list[1].sha256)]), "größer", "zu große Datei")
    await fails(installer("ok", "platz", [.init("config.json", 1 << 60, list[0].sha256)]), "Zu wenig Platz", "voller Datenträger")
    var gone = installer("ok", "weg"); gone = ModelInstaller(package: gone.package, directory: "/Volumes/gibt-es-nicht/m/modell")
    await fails(gone, "Laufwerk", "Laufwerk nicht verbunden")

    var c = Config()
    check(c.vlmModelDirectory == Config.standardModelFolder + "/Qwen3-VL-4B-Instruct-4bit" && c.modelInstaller != nil, "Standardordner unverändert")
    c.setModelFolder("/Volumes/SSD/ki"); let direct = c.vlmModelDirectory
    c.setModelFolder("/Volumes/SSD/ki/Qwen3-VL-4B-Instruct-4bit")
    check(direct == "/Volumes/SSD/ki/Qwen3-VL-4B-Instruct-4bit" && c.vlmModelDirectory == direct, "Modellordner selbst gewählt: gleicher Ort")
    c.sources = ["/Volumes/SSD"]
    check((try? WorkDatabase.validate(c)) == nil, "Modell im Quellordner abgelehnt")
    c.setModelFolder(Config.standardModelFolder)
    check(c.modelDirectory == nil, "zurück zum Standardordner")
}

/// stv: Datenbank vom WebDAV-Server holen und aktuell halten.
func remoteTests(base: URL) async throws {
    print("11) Datenbank vom WebDAV-Server (stv)")
    let fm = FileManager.default, dir = base.appendingPathComponent("remote"), root = dir.appendingPathComponent("dav").path, cache = dir.appendingPathComponent("cache").path
    for d in ["ok", "flaky", "swap", "noetag", "leer", "kaputt"] { try fm.createDirectory(atPath: root + "/" + d, withIntermediateDirectories: true) }
    let script = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../scripts/test/webdav_server.py").standardizedFileURL.path
    let server = Process(), pipe = Pipe()
    server.executableURL = URL(fileURLWithPath: "/usr/bin/env"); server.arguments = ["python3", "-I", script, root]; server.standardOutput = pipe
    try server.run()
    defer { server.terminate() }
    guard let port = Int(String(decoding: pipe.fileHandleForReading.availableData, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)) else { throw SealError("Testserver startet nicht") }
    let pw = "Grün-Käse-42-tüv"
    /// Datenbank mit `note` als Unterscheidungsmerkmal und etwas Ballast
    func database(_ note: String, _ target: String, sealed: Bool = false) throws {
        let plain = dir.appendingPathComponent("bau.sqlite").path
        try? fm.removeItem(atPath: plain)
        let db = try Database(path: plain); try Schema.prepare(db, path: plain)
        try db.run("INSERT INTO meta(key,value) VALUES('note',?)", note)
        try db.run("INSERT INTO meta(key,value) VALUES('ballast',?)", (0..<40_000).map { "\($0 &* 7919)" }.joined())
        db.close()
        let tmp = root + "/" + target + ".tmp"
        if sealed { try SealedFile.seal(plain, to: tmp, password: pw) } else { try fm.moveItem(atPath: plain, toPath: tmp) }
        guard rename(tmp, root + "/" + target) == 0 else { throw SealError("rename") }
    }
    func note(_ s: RemoteSource) throws -> String? {
        guard let c = RemoteDatabase.cached(s, cache: cache) else { return nil }
        let db = try Database(path: c.path, mode: .readOnly); defer { db.close() }
        return try db.scalar("SELECT value FROM meta WHERE key = 'note'").text
    }
    func source(_ d: String, compact: Bool = false) throws -> RemoteSource { try RemoteSource(url: "http://127.0.0.1:\(port)/\(d)", user: "tester", compact: compact) }
    func remote(_ s: RemoteSource, _ password: String = "geheim-für-test") async throws -> RemoteDatabase { let r = try RemoteDatabase(source: s, password: password, cache: cache); await r.setRetryDelay(0.01); return r }
    func fails(_ r: RemoteDatabase, _ expected: String, _ why: String) async { do { _ = try await r.sync(); check(false, why) } catch { check("\(error)".contains(expected), "\(why) → \(error)") } }
    func files(_ s: RemoteSource) throws -> [String] { try fm.contentsOfDirectory(atPath: cache + "/" + s.id).sorted() }

    let s = try source("ok"), r = try await remote(s)
    try database("eins", "ok/screentool.sqlite")
    check(try await r.sync() == .updated && note(s) == "eins", "erste Fassung geladen")
    check(try await r.sync() == .unchanged, "unverändert: nichts geladen")
    try database("zwei", "ok/screentool.sqlite")
    check(try await r.sync() == .updated && note(s) == "zwei" && files(s).count == 2, "neue Fassung erkannt, alte Kopie entfernt")
    try fm.setAttributes([.modificationDate: Date(timeIntervalSinceNow: 90)], ofItemAtPath: root + "/ok/screentool.sqlite")
    let once = try await r.sync(), twice = try await r.sync()
    check(try once == .unchanged && twice == .unchanged && note(s) == "zwei", "nur neuer Zeitstempel: keine neue Fassung gemeldet")
    let again = try await remote(s)
    check(try await again.sync() == .unchanged, "Zwischenspeicher gilt nach Neustart weiter")

    await fails(try await remote(s, "falsch"), "401", "falsche Anmeldung")
    do { _ = try await remote(s, "falsch").sync() } catch { check((error as? WebDAVError)?.needsLogin == true, "  als Anmeldefehler erkennbar") }
    try database("klein", "ok/screentool-lite.sqlite")
    let lite = try source("ok", compact: true)
    check(try await remote(lite).sync() == .updated && note(lite) == "klein" && lite.id != s.id, "kompakte Fassung wählbar, eigener Zwischenspeicher")
    try fm.removeItem(atPath: root + "/ok/screentool-lite.sqlite")
    try fm.removeItem(atPath: root + "/ok/screentool.sqlite")
    await fails(r, "keine screentool-Datenbank", "Datei auf dem Server verschwunden")
    check(try note(s) == "zwei", "  bisherige Kopie bleibt nutzbar")
    try database("verschlüsselt", "ok/screentool.sqlite.enc", sealed: true)
    check(try await r.sync() == .updated && RemoteDatabase.cached(s, cache: cache)?.info.remote.name == "screentool.sqlite.enc", "Wechsel auf verschlüsselte Fassung")
    let sealedCopy = RemoteDatabase.cached(s, cache: cache)?.info.sha256
    try database("untergeschoben", "ok/screentool.sqlite"); try database("untergeschoben", "ok/screentool-lite.sqlite")
    try fm.setAttributes([.modificationDate: Date(timeIntervalSinceNow: 60)], ofItemAtPath: root + "/ok/screentool.sqlite")
    await fails(r, "jetzt unverschlüsselt", "neuerer Klartext neben verschlüsselter Fassung")
    await fails(try await remote(lite), "jetzt unverschlüsselt", "  auch als kompakte Fassung und nach Neustart")
    try fm.setAttributes([.modificationDate: Date(timeIntervalSinceNow: -9999)], ofItemAtPath: root + "/ok/screentool.sqlite")
    check(try await r.sync() == .unchanged, "  liegengebliebener alter Klartext stört nicht")
    try fm.moveItem(atPath: root + "/ok/screentool.sqlite.enc", toPath: root + "/ok/weg")
    await fails(r, "jetzt unverschlüsselt", "Klartext statt verschlüsselter Fassung")
    check(RemoteDatabase.cached(s, cache: cache)?.info.sha256 == sealedCopy, "  bisherige Kopie bleibt nutzbar")
    let off = try source("ok"); for x in [off, lite] { try RemoteDatabase.removeCache(x, cache: cache) }
    check(try await remote(off).sync() == .updated && note(off) == "untergeschoben", "  nach dem Trennen bewusst wieder möglich")

    try database("flaky", "flaky/screentool.sqlite")
    let f = try source("flaky"); _ = try await remote(f).sync()
    check(try note(f) == "flaky", "Verbindungsabbrüche: Laden wird fortgesetzt")
    try database("alt", "swap/screentool.sqlite"); try database("neu", "swap/screentool.sqlite.neu")
    let w = try source("swap"); _ = try await remote(w).sync()
    check(try note(w) == "neu" && files(w).count == 2, "Austausch während des Ladens: neue Fassung, keine Mischung")
    try database("ohne", "noetag/screentool.sqlite")
    let n = try source("noetag"), nr = try await remote(n)
    let first = try await nr.sync(), second = try await nr.sync()
    check(try first == .updated && second == .unchanged && note(n) == "ohne", "Server ohne ETag")
    await fails(try await remote(source("leer")), "keine screentool-Datenbank", "leerer Ordner")
    try Data("<html>Fehler</html>".utf8).write(to: URL(fileURLWithPath: root + "/kaputt/screentool.sqlite"))
    let k = try source("kaputt")
    await fails(try await remote(k), "keine screentool-Datenbank", "fremder Inhalt abgelehnt")
    check(try files(k).isEmpty, "  nichts übernommen")
    server.terminate(); server.waitUntilExit()
    await fails(r, "WebDAV", "Server nicht erreichbar")
    check(RemoteDatabase.cached(s, cache: cache) != nil, "  Kopie weiter vorhanden")
}

/// stv: Originaldateien unter anderem Pfad wiederfinden.
func originalsTests(base: URL) async throws {
    print("12) Originaldateien auf anderen Geräten")
    let fm = FileManager.default
    try fm.createDirectory(at: base, withIntermediateDirectories: true)
    let real = realpath(base.path, nil)!; defer { free(real) }   // /var → /private/var wie bei der Aufzählung
    let dir = String(cString: real) + "/originale"
    func put(_ p: String, _ text: String) throws -> OriginalFile {
        try fm.createDirectory(atPath: (dir + "/" + p as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        try Data(text.utf8).write(to: URL(fileURLWithPath: dir + "/" + p))
        return OriginalFile(sha256: SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined(), size: Int64(text.utf8.count), places: [])
    }
    let A = "/Users/anna/Sync/Shots", B = "/Users/anna/Desktop"
    func at(_ f: OriginalFile, _ places: (String, String)...) -> OriginalFile { var f = f; f.places = places.map { .init(root: $0, rel: $1) }; return f }
    let a = at(try put("cloud/Shots/2024/eins.png", "Bild eins"), (A, "2024/eins.png"))
    let b = at(try put("cloud/Shots/2024/Größe.png".decomposedStringWithCanonicalMapping, "Bild zwei!"), (A, "2024/Größe.png"))
    let moved = at(try put("cloud/Shots/neu/umbenannt.png", "Bild drei!!"), (A, "2023/drei.png"))
    _ = try put("cloud/Shots/2024/geändert.png", "Inhalt Y12345")
    let changed = at(OriginalFile(sha256: String(repeating: "0", count: 64), size: 13, places: []), (A, "2024/geändert.png"))
    let desk = at(try put("cloud/Tisch/vier.png", "Bild vier!!!!!"), (B, "vier.png"))
    let missing = at(OriginalFile(sha256: String(repeating: "1", count: 64), size: 999, places: []), (A, "2024/weg.png"))
    let all = [a, b, moved, changed, desk, missing]
    let shots = dir + "/cloud/Shots"

    var o = Originals()
    check(try o.locate(a) == .unassigned, "ohne Zuordnung: Ordner nötig")
    let r = try o.scan(all, folder: shots)
    check(r.total == 6 && r.inPlace == 3 && r.moved == 1 && r.missing == 2 && r.folders == [A: shots], "Abgleich: \(r)")
    check(try o.locate(a) == .found(shots + "/2024/eins.png") && o.locate(moved) == .found(shots + "/neu/umbenannt.png"), "gefunden, auch verschoben und umbenannt")
    if case .found = try o.locate(b) { check(true, "Umlaute in anderer Unicode-Form") } else { check(false, "Umlaute in anderer Unicode-Form") }
    check(try o.locate(changed) == .changed(shots + "/2024/geändert.png") && o.locate(missing) == .missing, "geänderte und fehlende Datei unterschieden")
    for (f, why) in [("/cloud", "zu hoch"), ("/cloud/Shots/2024", "zu tief")] {
        var x = Originals(); _ = try x.scan(all, folder: dir + f)
        check(x.folders[A] == shots, "Ordner \(why) gewählt: \(x.folders[A] ?? "-")")
    }
    let r2 = try o.scan(all, folder: dir + "/cloud/Tisch")
    check(o.folders == [A: shots, B: dir + "/cloud/Tisch"] && r2.inPlace == 4, "zweiter Quellordner einzeln zugeordnet")
    let file = dir + "/state/originals.json"; try o.save(file)
    check(Originals.load(file) == o, "Zuordnung gespeichert")

    var g = Originals()
    check(try g.locate(a, database: dir + "/cloud/screentool/screentool.sqlite") == .found(shots + "/2024/eins.png") && g.folders[A] == shots, "Ordner neben der Datenbank erraten")
    check(Originals.guesses("/Users/anna/Sync/Shots", database: nil, home: "/Users/ben") == [A, "/Users/ben/Sync/Shots"], "gleicher Pfad im eigenen Benutzerordner")
    _ = try put("geheim.png", "außerhalb"); let out = SHA256.hash(data: Data("außerhalb".utf8)).map { String(format: "%02x", $0) }.joined()
    let evil = OriginalFile(sha256: out, size: Int64("außerhalb".utf8.count), places: [.init(root: A, rel: "../../geheim.png"), .init(root: A, rel: dir + "/geheim.png")])
    check(try o.locate(evil) == .unassigned, "Pfade aus dem Ordner hinaus abgelehnt")
    check(OriginalFile.Place(root: "/var/x", rel: "/private/var/x/a/b.png").rel == "a/b.png", "absolute Pfade älterer Datenbanken werden gekürzt")
    check(!Originals.isSafe("x/tool.command") && !Originals.isSafe("a//b.png") && Originals.isSafe("a/b.HEIC"), "nur Bilddateien")
    do { _ = try o.scan(all, folder: dir + "/fehlt"); check(false, "fehlender Ordner") } catch { check(true, "fehlender Ordner gemeldet") }
}

func s3Server(_ root: String) throws -> (Process, Int) {
    let p = Process(), pipe = Pipe()
    p.executableURL = URL(fileURLWithPath: "/usr/bin/env"); p.standardOutput = pipe
    p.arguments = ["python3", "-I", URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../scripts/test/s3_server.py").standardizedFileURL.path, root]
    try p.run()
    guard let port = Int(String(decoding: pipe.fileHandleForReading.availableData, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)) else { throw SealError("S3-Testserver startet nicht") }
    return (p, port)
}

/// Echte Veröffentlichung für den Browser-Test (web/test): zwei Fassungen und ihre Pakete.
func s3Fixture(base: URL, store: IndexStore) async throws {
    let root = base.appendingPathComponent("s3").path, fm = FileManager.default
    try fm.createDirectory(atPath: root + "/test-bucket", withIntermediateDirectories: true)
    let (server, port) = try s3Server(root); defer { server.terminate() }
    var c = Config(); c.s3Endpoint = "http://127.0.0.1:\(port)"; c.s3Bucket = "test-bucket"; c.s3Prefix = "ab lage"; c.s3KeyID = "schreiber"
    let secrets = PublishSecrets(publishPassword: "Grün-Käse-42-tüv", s3Secret: "geheim-schreiben-für-test")
    for copy in ["erste", "zweite"] {
        let r = try await Publisher.publishAll(store: store, config: c, secrets: secrets)
        check(r.errors.isEmpty, "Veröffentlichung für den Browser-Test: \(r)")
        try fm.copyItem(atPath: root + "/test-bucket/ab lage/" + Publisher.s3Name, toPath: base.path + "/s3-" + copy + ".enc")
        try await Task.sleep(for: .seconds(1.1))   // anderer Zeitstempel
    }
}

/// Und-Verknüpfung auch für asynchrone Ausdrücke (`&&` erlaubt sie rechts nicht).
func all(_ c: Bool...) -> Bool { c.allSatisfy { $0 } }

/// Vorschaupakete und Veröffentlichen auf S3 gegen einen lokalen Testserver.
func s3Tests(base: URL) async throws {
    print("13) S3")
    let fm = FileManager.default, dir = base.appendingPathComponent("s3test").path, pw = "Grün-Käse-42-tüv"
    let root = dir + "/s3"
    try fm.createDirectory(atPath: root + "/test-bucket", withIntermediateDirectories: true)

    // Prüfwerte aus der AWS-Dokumentation (Signature Version 4, Beispiele mit examplebucket)
    let aws = S3Client(try S3Location(endpoint: "https://s3.amazonaws.com", bucket: "examplebucket", prefix: "", region: "us-east-1", keyID: "AKIAIOSFODNN7EXAMPLE"), secret: "wJalrXUtnFEMI/K7MDENG/bPxRfiCYEXAMPLEKEY")
    let day = ISOTime.parse("2013-05-24T00:00:00Z")!, empty = "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"
    func signature(_ r: URLRequest) -> String { String(r.value(forHTTPHeaderField: "Authorization")!.suffix(64)) }
    check(signature(aws.request("GET", "test.txt", headers: ["range": "bytes=0-9"], payload: empty, now: day)) == "f0e8bdb87c964420e857bd35b5d6ed310bd44f0170aba48dd91039c6036bdb41", "Signatur: Prüfwert für GET mit Range")
    let listing = aws.request("GET", "", query: ["prefix": "J", "max-keys": "2"], payload: empty, now: day)
    check(signature(listing) == "34b48302e7b5fa45bde8084f4b7868a86f0a534bc59db6670ed5711ef69dc6f7" && listing.url?.absoluteString == "https://examplebucket.s3.amazonaws.com/?max-keys=2&prefix=J", "Signatur: Prüfwert für Auflisten, Bucket im Hostnamen")
    func location(_ e: String, _ b: String = "bilder", _ p: String = "") -> S3Location? { try? S3Location(endpoint: e, bucket: b, prefix: p, region: "", keyID: "k") }
    check(location("t3.storage.dev")?.host == "bilder.t3.storage.dev" && location("https://minio.example/bilder/")?.path("a b") == "/bilder/a%20b" && location("https://x.example", "mit.punkt")?.bucketInPath == true
        && location("https://bilder.t3.storage.dev")?.host == "bilder.t3.storage.dev", "Adressformen: Hostname, Pfad, Punkte im Namen")
    for bad in ["http://nas.local", "https://u:p@host", "https://host/x?y=1", "https://host/anderer", ""] { check(location(bad) == nil, "Adresse abgelehnt: \(bad)") }
    check(location("https://host", "Gross") == nil && location("https://host", "bilder", "a/../b") == nil, "ungültiger Bucket und Ordner abgelehnt")

    let store = try IndexStore(path: dir + "/work.sqlite")
    func add(_ range: Range<Int>) async throws {
        for i in range {
            let sha = String(format: "%064x", i)
            _ = try await store.insert(image: NewImage(sha256: sha, byteSize: 9, uti: nil, width: 1, height: 1, dhash: nil, capturedAt: nil, capturedAtSource: nil, meta: [],
                previews: [PreviewImage(kind: "thumb", mime: "image/jpeg", width: 1, height: 1, data: Data(repeating: UInt8(i), count: 300 + i)), PreviewImage(kind: "readable", mime: "image/jpeg", width: 2, height: 2, data: Data(repeating: UInt8(i), count: 3000 + i))]),
                location: FileLocationInfo(sourceRoot: "/q", relPath: "\(i).png", absPath: "/q/\(i).png", filename: "\(i).png", fileExtension: "png", createdAt: nil, modifiedAt: nil, size: 9, fileID: nil), at: ISOTime.now())
        }
    }
    let normal = PreviewPacks.targetSize
    PreviewPacks.targetSize = 10_000; Publisher.s3RetryDelay = 0.01
    defer { PreviewPacks.targetSize = normal; Publisher.s3RetryDelay = 1 }
    let (server, port) = try s3Server(root); defer { server.terminate() }
    func control(_ json: String) throws { try Data(json.utf8).write(to: URL(fileURLWithPath: root + ".json")) }
    try control(#"{"page": 3}"#)
    var c = Config(); c.s3Endpoint = "http://127.0.0.1:\(port)"; c.s3Bucket = "test-bucket"; c.s3Prefix = "ab lage"; c.s3KeyID = "schreiber"
    let good = PublishSecrets(publishPassword: pw, s3Secret: "geheim-schreiben-für-test")
    let folder = root + "/test-bucket/ab lage/"
    func publish(_ s: PublishSecrets? = nil) async throws -> Publisher.Report { try await Publisher.publishAll(store: store, config: c, secrets: s ?? good) }
    func packs() throws -> Set<String> { Set(((try? fm.contentsOfDirectory(atPath: folder + "packs")) ?? []).map { "packs/" + $0 }) }
    func active() async throws -> Set<String> { Set(try await store.activePacks().map(\.name)) }
    func puts() -> Int { ((try? String(contentsOfFile: root + ".log", encoding: .utf8)) ?? "").split(separator: "\n").filter { $0.hasPrefix("PUT") && $0.hasSuffix(" 200") }.count }
    var opened = 0
    /// Öffnet die veröffentlichte Text-Datenbank wie ein Leser und prüft jedes Bild in jedem Paket.
    func readBack(_ password: String, images: Int) async throws -> Bool {
        opened += 1
        let gz = dir + "/r\(opened).gz", plain = dir + "/r\(opened).sqlite"
        try SealedFile.open(folder + Publisher.s3Name, to: gz, password: password)
        let p = Process(), h = FileHandle(forWritingAtPath: { fm.createFile(atPath: plain, contents: nil); return plain }())!
        p.executableURL = URL(fileURLWithPath: "/usr/bin/gunzip"); p.arguments = ["-c", gz]; p.standardOutput = h
        try p.run(); p.waitUntilExit()
        let db = try Database(path: plain, mode: .readOnly); defer { db.close() }
        guard try db.scalar("SELECT count(*) FROM preview").int == 0, try db.scalar("SELECT count(*) FROM pack_upload").int == 0, try db.scalar("SELECT count(*) FROM meta WHERE key = 'pack_password_check'").int == 0,
              try db.scalar("SELECT count(*) FROM image").int == Int64(images) else { return false }
        let rows = try db.query("SELECT p.name, p.key, i.position, i.offset, i.length, i.kind, b.sha256, b.id FROM pack_item i JOIN pack p ON p.id = i.pack_id JOIN image b ON b.id = i.image_id")
        for r in rows {
            let d = try Data(contentsOf: URL(fileURLWithPath: folder + r["name"].text!)), o = Int(r["offset"].int!), part = d[o..<(o + Int(r["length"].int!))]
            let nonce = try AES.GCM.Nonce(data: Data(count: 8) + withUnsafeBytes(of: UInt32(r["position"].int!).bigEndian) { Data($0) })
            let out = try AES.GCM.open(AES.GCM.SealedBox(nonce: nonce, ciphertext: part.dropLast(16), tag: part.suffix(16)), using: SymmetricKey(data: r["key"].blob!), authenticating: PreviewPacks.aad(r["sha256"].text!, r["kind"].text!))
            let original = try await store.rows("SELECT data FROM preview WHERE image_id = ? AND kind = ?", [r["id"].int!, r["kind"].text!])[0]["data"].blob
            guard out == original else { return false }
        }
        return rows.count == 2 * images
    }

    try await add(1..<11)
    var r = try await publish()
    check(try await all(r.errors.isEmpty, packs() == active(), packs().count == 4), "erste Veröffentlichung: \(try packs().count) Pakete \(r.errors)")
    check(try await readBack(pw, images: 10), "alle Vorschauen aus den Paketen lesbar und bytegleich, Text-Datenbank ohne Vorschauen")
    let bytes = try await store.rows("SELECT id, sha256 FROM pack")
    var stable = true
    for b in bytes { stable = try await all(stable, S3Client.hex(SHA256.hash(data: store.packBytes(b["id"].int!))) == b["sha256"].text) }
    check(stable, "Pakete lassen sich bytegleich neu erzeugen")
    check(try await !Publisher.isPublishDue(store: store, config: c), "danach nichts fällig")
    var n = puts(); r = try await publish()
    check(puts() == n + 1 && r.errors.isEmpty, "ohne neue Bilder wird nur die Text-Datenbank hochgeladen")
    let first = try packs(); n = puts()
    try await add(11..<13)
    r = try await publish()
    check(try await all(r.errors.isEmpty, packs().isSuperset(of: first), active().intersection(first).count == 2, puts() - n == 3, readBack(pw, images: 12)), "neue Bilder: volle Pakete bleiben, nur die letzten werden ersetzt (\(puts() - n) Uploads)")

    let gone = try await active().sorted()[0]
    try fm.removeItem(atPath: folder + gone); n = puts()
    r = try await publish()
    check(try packs().contains(gone) && puts() == n + 2, "auf dem Server gelöschtes Paket wird ersetzt")

    // Gelöschter Screenshot: sein Paket wird ersetzt, damit die Vorschau nicht auf dem Server bleibt
    try await add(50..<51); r = try await publish()
    let doomed = try await store.imageID(sha256: String(format: "%064x", 50))!
    let holding = Set(try await store.rows("SELECT p.name FROM pack p JOIN pack_item i ON i.pack_id = p.id WHERE i.image_id = ?", [doomed]).compactMap { $0["name"].text })
    _ = try await store.markGone(sourceRoot: "/q", seenPaths: (1..<13).map { "/q/\($0).png" }, at: ISOTime.now())
    let wiped = try await Deleted.remove(store: store, ids: [doomed]), due = try await Publisher.isPublishDue(store: store, config: c)
    r = try await publish()
    check(try await all(wiped == 1, due, holding.count == 2, r.errors.isEmpty, active().isDisjoint(with: holding), readBack(pw, images: 12)), "gelöschter Screenshot: Pakete ersetzt, nächste Veröffentlichung fällig und lesbar \(r.errors)")
    let other = dir + "/anders.sqlite"
    try await store.snapshot(to: other)

    // Geänderte Vorschau
    let changed = try Database(path: dir + "/work.sqlite")
    try changed.run("UPDATE preview SET data = ?, created_at = '2030-01-01T00:00:00Z' WHERE image_id = 1 AND kind = 'thumb'", Data(repeating: 99, count: 301))
    changed.close()
    let previous = try await active()
    r = try await publish()
    check(try await all(r.errors.isEmpty, active() != previous, readBack(pw, images: 12)), "geänderte Vorschau: neues Paket mit neuem Schlüssel")

    // Nonce-Eindeutigkeit: ein Schlüssel je Paket, jede Position einmal
    let nonces = try await store.rows("SELECT count(*) AS n, count(DISTINCT pack_id || ':' || position) AS d FROM pack_item")[0]
    let packKeys = try await store.rows("SELECT count(*) AS n, count(DISTINCT key) AS d, min(length(key)) AS l FROM pack")[0]
    check(nonces["n"].int == nonces["d"].int && packKeys["n"].int == packKeys["d"].int && packKeys["l"].int == 32, "jedes Paket hat einen eigenen 256-Bit-Schlüssel, keine Position doppelt")
    let k = SymmetricKey(size: .bits256), first1 = try PreviewPacks.seal(Data("eins".utf8), key: k, position: 0, sha256: "a", kind: "thumb")
    func reads(_ d: Data, _ position: Int, _ sha: String) -> Bool {
        guard let n = try? AES.GCM.Nonce(data: Data(count: 8) + withUnsafeBytes(of: UInt32(position).bigEndian) { Data($0) }),
              let s = try? AES.GCM.SealedBox(nonce: n, ciphertext: d.dropLast(16), tag: d.suffix(16)) else { return false }
        return (try? AES.GCM.open(s, using: k, authenticating: PreviewPacks.aad(sha, "thumb"))) != nil
    }
    check(reads(first1, 0, "a") && !reads(first1, 1, "a") && !reads(first1, 0, "b"), "vertauschte Vorschauen im Paket werden erkannt")

    // Inhalt geändert, ohne dass Größe oder Zeitstempel es verraten: Der alte Schlüssel darf dafür nie benutzt werden.
    let sly = try await store.rows("SELECT k.name, k.id FROM pack k JOIN pack_item i ON i.pack_id = k.id WHERE i.image_id = 2 AND i.kind = 'thumb'")[0]
    let silent = try Database(path: dir + "/work.sqlite")
    try silent.run("UPDATE preview SET data = ? WHERE image_id = 2 AND kind = 'thumb'", Data(repeating: 77, count: 302)); silent.close()
    try fm.removeItem(atPath: folder + sly["name"].text!)
    r = try await publish()
    check(try r.errors.count == 1 && !packs().contains(sly["name"].text!), "unbemerkt geänderte Vorschau: nichts mit altem Schlüssel hochgeladen \(r.errors)")
    r = try await publish()
    check(try await all(r.errors.isEmpty, readBack(pw, images: 12)), "  beim nächsten Mal mit neuem Schlüssel gepackt \(r.errors)")

    // Abbruch zwischen Paketen und Text-Datenbank
    let text = try Data(contentsOf: URL(fileURLWithPath: folder + Publisher.s3Name))
    try await add(13..<16)
    try control(#"{"fail": {"PUT": [400, 1]}, "only": "screentool-text"}"#)
    r = try await publish()
    var note = try await Publisher.UploadNote.load(store, .s3)
    check(try r.errors.first?.contains("400") == true && Data(contentsOf: URL(fileURLWithPath: folder + Publisher.s3Name)) == text && note.error != nil && note.success != nil, "Fehler bei der Text-Datenbank: alter Stand bleibt, Fehler notiert")
    let sealedOld = dir + "/alt.gz"
    try SealedFile.open(folder + Publisher.s3Name, to: sealedOld, password: pw)
    check(try await Publisher.isPublishDue(store: store, config: c), "  und Veröffentlichen bleibt fällig")
    try control(#"{"fail": {"PUT": [503, 2]}}"#)
    r = try await publish(); note = try await Publisher.UploadNote.load(store, .s3)
    check(try await all(r.errors.isEmpty, note.error == nil, readBack(pw, images: 15)), "vorübergehende Serverfehler: wiederholt \(r.errors)")
    try control(#"{"fail": {"PUT": [503, 99]}}"#)
    r = try await publish()
    check(r.errors.first?.contains("503") == true, "dauerhafter Serverfehler gemeldet: \(r.errors)")
    try control("{}")

    // Löschfrist
    let before = try packs()
    r = try await publish()
    check(try await all(try packs() == before, before.count > (try await active()).count), "ersetzte Pakete bleiben zunächst liegen")
    try Data("fremd".utf8).write(to: URL(fileURLWithPath: folder + "packs/fremd"))
    let late = try Database(path: dir + "/work.sqlite")
    try late.execute("UPDATE pack SET retired_at = '2020-01-01T00:00:00Z' WHERE retired_at IS NOT NULL"); late.close()
    r = try await publish()
    check(try await all(packs() == active().union(["packs/fremd"]), readBack(pw, images: 15)), "nach der Frist gelöscht, Fremdes bleibt liegen")

    // Passwortwechsel
    let old = try await active()
    r = try await publish(.init(publishPassword: "Ganz-neues-Passwort-7", s3Secret: "geheim-schreiben-für-test"))
    check(try await all(r.errors.isEmpty, active().isDisjoint(with: old), readBack("Ganz-neues-Passwort-7", images: 15)), "neues Passwort: alle Pakete mit neuen Schlüsseln")
    n = puts(); r = try await publish(.init(publishPassword: "Ganz-neues-Passwort-7", s3Secret: "geheim-schreiben-für-test"))
    check(puts() == n + 1, "  und danach wieder nur die Text-Datenbank")

    r = try await publish(.init(s3Secret: "geheim-schreiben-für-test"))
    check(r.messages.isEmpty && r.errors.first?.contains("Verschlüsselungs-Passwort") == true, "ohne Passwort kein Upload, nie Klartext")
    r = try await publish(.init(publishPassword: pw, s3Secret: "falsch"))
    check(r.errors.first?.contains("geheime Schlüssel passt nicht") == true && !r.errors.joined().contains("falsch"), "falscher Schlüssel: \(r.errors)")
    c.s3KeyID = "leser"
    r = try await publish(.init(publishPassword: pw, s3Secret: "geheim-lesen-für-test"))
    check(r.errors.first?.contains("keine Berechtigung") == true, "Leseschlüssel kann nicht schreiben: \(r.errors)")
    c.s3KeyID = "schreiber"
    let tester = S3Client(try c.s3Location(), secret: "geheim-schreiben-für-test"); defer { tester.close() }
    try await tester.check()
    check(try packs().allSatisfy { !$0.contains("sti-test") }, "Verbindungstest räumt auf")

    // Andere Snapshots enthalten keine Schlüssel
    var keys: [Data] = []
    for k in try await store.rows("SELECT key FROM pack") { keys.append(k["key"].blob!) }
    c.publishDirectory = dir + "/ordner"
    r = try await publish()
    for name in [Publisher.fullName, Publisher.liteName] {
        let d = try Data(contentsOf: URL(fileURLWithPath: dir + "/ordner/" + name))
        let db = try Database(path: dir + "/ordner/" + name, mode: .readOnly); defer { db.close() }
        check(try db.scalar("SELECT count(*) FROM pack").int == 0 && !keys.contains { d.range(of: $0) != nil } && db.scalar("SELECT count(*) FROM meta WHERE key LIKE 's3_last_%' AND key <> 's3_last_success' OR key = 'pack_password_check'").int == 0, "\(name) enthält weder Paketschlüssel noch Notizen")
    }
    await store.close()
}

/// `--schnell`: nur Modell-Download, WebDAV-Lesen, Originaldateien und S3 (Sekunden statt einer Minute).
func quickTests() async throws {
    let base = FileManager.default.temporaryDirectory.appendingPathComponent("st-selftest-modell-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: base) }
    if CommandLine.arguments.contains("--mcp") { try await mcpTests(base: base); print("\(passes) bestanden, \(failures) fehlgeschlagen"); exit(failures > 0 ? 1 : 0) }
    try await modelTests(base: base)
    try await remoteTests(base: base)
    try await originalsTests(base: base)
    try await s3Tests(base: base)
    try await upgradeTests(base: base)
    try await mcpTests(base: base)
    print("\(passes) bestanden, \(failures) fehlgeschlagen")
    if failures > 0 { exit(1) }
}

/// MCP-Server und Freigaben (ADR 0010).
func mcpTests(base: URL) async throws {
    print("15) Zugang für KI-Programme (MCP)")
    let fm = FileManager.default, dir = base.appendingPathComponent("mcp").path, path = dir + "/work.sqlite"
    try fm.createDirectory(atPath: dir, withIntermediateDirectories: true)
    let store = try IndexStore(path: path), jpeg = Data([0xFF, 0xD8, 0xFF, 1, 2, 3])
    func add(_ n: Int, _ folder: String, _ name: String, day: String, text: String, desc: String?, category: String?, tags: [String] = []) async throws {
        let id = try await store.insert(image: NewImage(sha256: String(format: "%064x", n), byteSize: 1, uti: "public.png", width: 100, height: 50, dhash: nil, capturedAt: day, capturedAtSource: "exif", meta: [],
                                                        previews: [PreviewImage(kind: "thumb", mime: "image/jpeg", width: 1, height: 1, data: Data([9])), PreviewImage(kind: "readable", mime: "image/jpeg", width: 1, height: 1, data: jpeg)]),
                                        location: FileLocationInfo(sourceRoot: "/q", relPath: name, absPath: folder + "/" + name, filename: name, fileExtension: "png", createdAt: nil, modifiedAt: nil, size: 1, fileID: Int64(n)), at: "2026-01-01T00:00:00Z").id
        try await store.saveOCR(OCRResult(engine: "t", engineVersion: "1", languages: ["de"], text: text, meanConfidence: 1, blocksJSON: nil, durationMs: 1), imageID: id)
        if let desc { try await store.saveVLM([VLMResult(model: "m", modelVersion: "1", promptVersion: "1", language: "de", shortDesc: desc, longDesc: desc + " ausführlich", categoryKey: category, tags: tags, rawJSON: "{}", durationMs: 1)], imageID: id) }
    }
    let keys = Schema.defaultCategories.map(\.key), chat = "chat", other = keys.first { $0 != chat }!
    try await add(1, "/q", "rechnung.png", day: "2025-03-10T10:00:00Z", text: "Rechnung Zahnarzt Dr. Beispiel 129,95 EUR", desc: "Rechnung einer Praxis", category: other, tags: ["Rechnung"])
    try await add(2, "/q/Privat\u{e4}r", "tagebuch.png", day: "2025-04-10T10:00:00Z", text: "Quittenbaum geheim", desc: "Ein Tagebuch", category: other, tags: ["nurprivat"])
    try await add(3, "/q", "plausch.png", day: "2025-05-10T10:00:00Z", text: "Zahnarzt morgen um zehn", desc: "Ein Chat", category: chat, tags: ["Termin"])
    try await add(4, "/q", "roh.png", day: "2025-06-10T10:00:00Z", text: String(repeating: "ä€", count: 15_000), desc: nil, category: nil)
    var c = Config(); c.workDatabase = path; c.sources = ["/q"]; c.mcpEnabled = true
    var calls = 0
    let server = MCPServer(version: "9.9") { calls += 1; return c }
    func send(_ s: String) throws -> [String: Any]? {
        guard let d = server.handle(s) else { return nil }
        if d.contains(10) { check(false, "Antwort enthält einen Zeilenumbruch") }
        return try JSONSerialization.jsonObject(with: d) as? [String: Any]
    }
    func code(_ s: String) throws -> Int? { (try send(s)?["error"] as? [String: Any])?["code"] as? Int }
    func tool(_ name: String, _ a: [String: Any] = [:]) throws -> (ok: Bool, text: String, content: [String: Any]) {
        let m = try JSONSerialization.data(withJSONObject: ["jsonrpc": "2.0", "id": 7, "method": "tools/call", "params": ["name": name, "arguments": a]])
        let r = try send(String(decoding: m, as: UTF8.self))?["result"] as? [String: Any], one = (r?["content"] as? [[String: Any]])?.first ?? [:]
        return (r?["isError"] as? Bool == false, one["text"] as? String ?? "", one)
    }
    func object(_ s: String) -> [String: Any] { (try? JSONSerialization.jsonObject(with: Data(s.utf8))) as? [String: Any] ?? [:] }
    func ids(_ a: [String: Any]) throws -> [Int] { (object(try tool("search_screenshots", a).text)["results"] as? [[String: Any]] ?? []).compactMap { $0["id"] as? Int } }

    // Protokoll, neue Fassung ohne Handshake
    let meta = #""_meta":{"io.modelcontextprotocol/protocolVersion":"2026-07-28","io.modelcontextprotocol/clientCapabilities":{}}"#
    let d = try send(#"{"jsonrpc":"2.0","id":"a","method":"server/discover","params":{\#(meta)}}"#)?["result"] as? [String: Any]
    check(d?["resultType"] as? String == "complete" && d?["supportedVersions"] as? [String] == ["2026-07-28"] && d?["ttlMs"] is Int && d?["cacheScope"] is String, "server/discover vollständig")
    let l = try send(#"{"jsonrpc":"2.0","id":1,"method":"tools/list","params":{\#(meta)}}"#)?["result"] as? [String: Any], listed = l?["tools"] as? [[String: Any]] ?? []
    check(l?["resultType"] as? String == "complete" && l?["ttlMs"] is Int && listed.count == 4 && listed.allSatisfy { ($0["annotations"] as? [String: Any])?["readOnlyHint"] as? Bool == true }, "vier Werkzeuge, alle als nur lesend gekennzeichnet")
    let m = try send(#"{"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"list_categories_and_tags",\#(meta)}}"#)?["result"] as? [String: Any]
    check(m?["resultType"] as? String == "complete" && m?["isError"] as? Bool == false, "Aufruf ohne Handshake")
    check(try code(#"{"jsonrpc":"2.0","id":3,"method":"tools/list","params":{"_meta":{"io.modelcontextprotocol/protocolVersion":"1900-01-01","io.modelcontextprotocol/clientCapabilities":{}}}}"#) == -32022, "unbekannte Fassung abgelehnt")
    check(try code(#"{"jsonrpc":"2.0","id":3,"method":"tools/list"}"#) == -32602, "ohne Handshake und ohne Angaben abgelehnt")
    // ältere Fassungen
    let i = try send(#"{"jsonrpc":"2.0","id":0,"method":"initialize","params":{"protocolVersion":"2025-06-18","capabilities":{},"clientInfo":{"name":"t","version":"1"}}}"#)?["result"] as? [String: Any]
    check(try i?["protocolVersion"] as? String == "2025-06-18" && (i?["serverInfo"] as? [String: Any])?["version"] as? String == "9.9" && send(#"{"jsonrpc":"2.0","method":"notifications/initialized"}"#) == nil, "initialize für ältere KI-Programme")
    check(try (send(#"{"jsonrpc":"2.0","id":1,"method":"tools/list"}"#)?["result"] as? [String: Any])?.keys.sorted() == ["tools"] && send(#"{"jsonrpc":"2.0","id":1,"method":"ping"}"#)?["result"] != nil, "tools/list und ping in älterer Form")
    check(try code("kein json") == -32700 && code("[]") == -32600 && code("3") == -32600 && code(#"{"jsonrpc":"2.0","id":true,"method":"ping"}"#) == -32600 && code(#"{"jsonrpc":"2.0","id":1,"method":"x"}"#) == -32601
          && code(#"{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"x"}}"#) == -32602 && code(#"{"jsonrpc":"2.0","id":1,"method":"tools/call","params":[1]}"#) == -32602 && send("  ") == nil, "ungültige Anfragen: passende Fehlernummern")

    // Suche und Inhalte
    check(try ids(["query": "zahnarzt rechnung"]) == [1, 3], "Begriffe mit ODER, bester Treffer zuerst")
    check(try ids([:]) == [4, 3, 2, 1] && ids(["limit": 2, "offset": 1]) == [3, 2] && object(tool("search_screenshots", ["limit": 2]).text)["next_offset"] as? Int == 2, "ohne Suchtext: neueste zuerst, blättern")
    check(try ids(["from": "2025-04", "to": "2025-05"]) == [3, 2] && ids(["from": "2025-05-10", "to": "2025-05-10"]) == [3] && ids(["to": "2024"]) == [], "Zeitraum einschließlich des letzten Tages")
    check(try ids(["category": chat]) == [3] && ids(["tag": "rechnung"]) == [1] && ids(["query": "chnun"]) == [1] && ids(["query": "€ !"]) == [], "Kategorie, Tag, Wortteil im Dateinamen, nur Satzzeichen")
    for q in ["\"", "a\" OR *", "NEAR(", "{ocr} : x", "-", "'; DROP TABLE image; --", "x\0y"] { check(try tool("search_screenshots", ["query": q]).ok, "Sonderzeichen stören die Suche nicht: \(q.debugDescription)") }
    let bad: [(String, [String: Any])] = [("search_screenshots", ["limit": 51]), ("search_screenshots", ["limit": 1.5]), ("search_screenshots", ["limit": true]), ("search_screenshots", ["offset": -1]), ("search_screenshots", ["query": 3]), ("search_screenshots", ["sql": "x"]),
        ("search_screenshots", ["from": "2025-02-30"]), ("search_screenshots", ["from": "gestern"]), ("search_screenshots", ["category": "gibtsnicht"]), ("search_screenshots", ["query": String(repeating: "x", count: 501)]),
        ("get_screenshot", [:]), ("get_screenshot", ["id": 99]), ("get_screenshot", ["id": 1, "text_offset": -1]), ("get_screenshot", ["id": 1e300]), ("get_screenshot_image", ["id": 99])]
    check(try bad.allSatisfy { let r = try tool($0.0, $0.1); return !r.ok && !r.text.isEmpty }, "falsche Angaben: verständliche Meldung statt Abbruch")
    let one = object(try tool("get_screenshot", ["id": 1]).text)
    check((one["text"] as? String)?.contains("129,95") == true && one["long_description"] != nil && (one["paths"] as? [[String: Any]])?.first?["path"] as? String == "/q/rechnung.png" && one["next_text_offset"] == nil, "Einzelansicht mit Text und Pfad")
    let long = object(try tool("get_screenshot", ["id": 4]).text), rest = object(try tool("get_screenshot", ["id": 4, "text_offset": long["next_text_offset"] as? Int ?? 0]).text)
    check((long["text"] as! String) + (rest["text"] as! String) == String(repeating: "ä€", count: 15_000) && rest["next_text_offset"] == nil, "langer Text kommt vollständig in Teilen")
    let picture = try tool("get_screenshot_image", ["id": 1]).content
    check(picture["type"] as? String == "image" && picture["mimeType"] as? String == "image/jpeg" && Data(base64Encoded: picture["data"] as? String ?? "") == jpeg, "Bild kommt aus der gespeicherten Vorschau")

    // Freigaben
    c.mcpText = false
    check(try ids(["query": "129"]) == [] && ids(["query": "praxis"]) == [1] && !tool("get_screenshot", ["id": 1]).text.contains("129"), "Text gesperrt: weder lesbar noch über die Suche zu erraten")
    c.mcpText = true; c.mcpPaths = false
    check(try !tool("get_screenshot", ["id": 2]).text.contains("Privat") && ids(["query": "privat"]) == [] && ids(["query": "rivat"]) == [] && ids(["query": "tagebuch"]) == [2], "Pfade gesperrt: Ordnernamen bleiben verborgen")
    c.mcpPaths = true; c.mcpImages = false
    check(try !tool("get_screenshot_image", ["id": 1]).ok && tool("get_screenshot", ["id": 1]).ok, "Bilder gesperrt")
    c.mcpImages = true; c.mcpExcludedFolders = ["/Q/Privata\u{308}r/"]   // andere Schreibweise desselben Ordners
    let over = object(try tool("list_categories_and_tags").text)
    check(try ids([:]) == [4, 3, 1] && ids(["query": "quittenbaum"]) == [] && ids(["tag": "nurprivat"]) == [] && !tool("get_screenshot", ["id": 2]).ok && !tool("get_screenshot_image", ["id": 2]).ok
          && over["screenshots"] as? Int == 3 && !tool("list_categories_and_tags").text.contains("nurprivat"), "ausgeschlossener Ordner: nirgends sichtbar, auch nicht in Zahlen und Tags")
    c.mcpExcludedFolders = ["/q/Privat"]
    check(try ids([:]).count == 4, "ähnlicher Ordnername schließt nichts anderes aus")
    // Kopie eines sonst sichtbaren Bildes im ausgeschlossenen Ordner
    _ = try await store.attach(location: FileLocationInfo(sourceRoot: "/q", relPath: "Privat/kopie.png", absPath: "/q/Privat/kopie.png", filename: "kopie.png", fileExtension: "png", createdAt: nil, modifiedAt: nil, size: 1, fileID: 77), to: 1, at: "2026-01-02T00:00:00Z")
    check(try ids([:]) == [4, 3, 2], "liegt eine Kopie im ausgeschlossenen Ordner, ist das Bild ausgeschlossen")
    c.mcpExcludedFolders = []; c.mcpExcludedCategories = [chat]
    check(try ids([:]) == [2, 1] && !tool("get_screenshot", ["id": 3]).ok && !tool("get_screenshot", ["id": 4]).ok, "ausgeschlossene Kategorie, auch Bilder ohne bekannte Kategorie")
    c.mcpExcludedCategories = []; c.mcpEnabled = false
    let off = try tool("search_screenshots"), before = calls
    check(!off.ok && off.text.contains("ausgeschaltet"), "ausgeschaltet: sofort kein Zugriff mehr"); _ = try tool("search_screenshots"); check(calls == before + 1, "Freigaben werden bei jedem Aufruf neu gelesen")
    check(!Config().mcpEnabled, "Zugang ist ab Werk aus")
    c.mcpEnabled = true
    do { try Archive.validateExcluded("/anderswo", sources: ["/q"]); check(false, "fremder Ordner") } catch { check((try? Archive.validateExcluded("/q/x", sources: ["/q"])) != nil, "ausschließen lässt sich nur, was in einem Quellordner liegt") }

    // KI-Abfragen in sti: Freigaben für fremde Programme gelten nicht, Belege werden ohne Modell geprüft
    var closed = c; closed.mcpEnabled = false; closed.mcpText = false; closed.mcpExcludedFolders = ["/q"]
    check(try Archive(local: closed).search(.init())["total"] as? Int == 4 && !closed.mcpEnabled, "KI-Abfragen lesen lokal alles, ohne den Zugang für andere zu öffnen")
    check(AnswerCheck.quoted("Termin: Dienstag,\n14.10.", in: "Ihr Termin:  Dienstag, 14.10.2025") && !AnswerCheck.quoted("Mittwoch", in: "Dienstag") && !AnswerCheck.quoted(" – ", in: "a – b"), "Beleg muss wörtlich im Bildtext stehen")
    let hu = ["Nächste Hauptuntersuchung 06/2026", "Wann muss das Auto zum TÜV?"]
    check(AnswerCheck.numbersCovered("Im Juni 2026 (6/2026)", by: hu) == false && AnswerCheck.numbersCovered("Im Monat 6/2026.", by: hu) && !AnswerCheck.numbersCovered("Am 06.06.2026.", by: hu)
          && AnswerCheck.numbersCovered("Am 14. Oktober 2025 um 9:40 Uhr", by: ["14.10.2025, 09:40"]) && AnswerCheck.numbersCovered("Bei Herrn Aydin", by: []), "erfundene Zahlen fallen auf")
    check(AnswerCheck.words("Wann ist mein Termin beim Zahnarzt?") == ["termin", "zahnarzt"] && AnswerCheck.words("When is my dentist appointment?") == ["dentist", "appointment"], "Füllwörter deutsch und englisch")
    check(AnswerCheck.sharesWord("Wann ist mein Termin beim Zahnarzt?", "Zahnarztpraxis") && !AnswerCheck.sharesWord("When is my dentist appointment?", "Ihr Termin beim Zahnarzt"), "Frage und Bild in verschiedenen Sprachen erkannt")
    let haystack = String(repeating: "Zahnarzt Lorem ", count: 300) + "TERMIN beim Zähnärzt am 14.10." + String(repeating: " ipsum", count: 300), cut = AnswerCheck.excerpt(haystack, words: ["termin", "zahnarzt"], length: 200)
    check(cut.count == 200 && cut.contains("14.10.") && AnswerCheck.excerpt("kurz", words: [], length: 200) == "kurz" && AnswerCheck.excerpt(haystack, words: ["fehlt"], length: 200).count == 200, "Ausschnitt trifft die Stelle mit den meisten Suchwörtern")
    check(AnswerCheck.matches(["Zahnarzt", "termin", "ZAHNARZT", "praxis", "am"], in: "Zähnarzt-Termin am Montag") == ["Zahnarzt", "termin"], "gefundene Suchwörter: nur wirklich vorhandene, ohne Dubletten")
    check(AnswerCheck.keywords(["Igel", " igel", "Bild", "hedgehog", "where"]) == ["Igel", "hedgehog"] && AnswerCheck.keywords(["Foto", "photo"]) == ["Foto", "photo"], "Suchbegriffe ohne Dubletten und Allerweltswörter, aber nie leer")
    let local = try Archive(local: closed).descriptions(1, preferring: .en)
    check(local.map(\.language) == ["de"] && local.first?.long == "Rechnung einer Praxis ausführlich", "Beschreibungen für KI-Abfragen: fehlt die gewünschte Sprache, kommt die vorhandene")
    let full = try await store.details(imageID: 1), raw = try await store.details(imageID: 4), none = try await store.details(imageID: 99)
    check(full?.filename == "kopie.png" && full?.descriptions.map(\.long) == ["Rechnung einer Praxis ausführlich"] && full?.tags == ["rechnung"] && full?.categoryDE != nil && full?.text.contains("129,95") == true && full?.textConfidence == 1
          && full?.width == 100 && full?.capturedAtSource == "exif" && full?.stages.contains { $0.name == "ocr" && $0.status == "done" } == true && full?.isPresent == true, "Einzelansicht: Beschreibung, Tags, Text, Datei und Status vollständig")
    check(full?.locations.count == 2 && full?.locations.allSatisfy { $0.path.hasPrefix("/q/") } == true && raw?.descriptions.isEmpty == true && raw?.categoryDE == nil && none == nil, "Einzelansicht: alle Fundorte, Bild ohne Beschreibung, unbekannte Nummer")

    // neben dem laufenden sti, ohne Spuren in der Datenbank
    let revision = try await store.revision(), stats = try await store.stats()
    try await withThrowingTaskGroup(of: Void.self) { g in
        g.addTask { for n in 0..<60 { try await store.setMeta("mcp_probe", "\(n)") } }
        let fixed = c
        g.addTask { for _ in 0..<60 { guard try Archive(config: fixed).search(.init())["total"] as? Int == 4 else { throw LocationError("falsche Zahl") } } }
        try await g.waitForAll()
    }
    let revisionNow = try await store.revision(), statsNow = try await store.stats()
    check(revisionNow == revision && statsNow == stats, "Lesen während sti schreibt")
    try await store.checkpoint(); await store.close()
    let print1 = try Data(contentsOf: URL(fileURLWithPath: path)); _ = try tool("search_screenshots", ["query": "zahnarzt"])
    check(try tool("list_categories_and_tags").ok && Data(contentsOf: URL(fileURLWithPath: path)) == print1, "ohne laufendes sti nutzbar, Datenbankdatei bleibt unverändert")

    // alte, fehlende Datenbank
    let old = dir + "/alt.sqlite"
    do { let db = try Database(path: old); try db.execute(Schema.migrations[0]); try db.execute("INSERT INTO meta VALUES('format','screentool-db'),('schema_version','1')"); db.close() }
    c.workDatabase = old; let r = try tool("search_screenshots"); let still = try Database(path: old, mode: .readOnly)
    check(try !r.ok && r.text.contains("aktualisiert werden") && Schema.version(still) == 1, "alte Datenbank: Hinweis statt stillem Upgrade"); still.close()
    c.workDatabase = dir + "/fehlt.sqlite"
    check(try !tool("search_screenshots").ok && !fm.fileExists(atPath: c.workDatabase), "fehlende Datenbank wird nicht angelegt")
    check(MCPServer.setupCommand(program: "/A b/it's/sti").hasSuffix("-- '/A b/it'\\''s/sti' 'mcp'") && object(MCPServer.setupJSON(program: "/A b/sti"))["mcpServers"] != nil, "Einrichtungstexte")
}

/// Upgrade vorhandener Datenbanken (ADR 0007). Läuft für jede frühere Version automatisch mit, auch für künftige Migrationen.
func upgradeTests(base: URL) async throws {
    // Passwortwechsel wird am Änderungszeitpunkt des Schlüsselbund-Eintrags erkannt; eigener Wegwerf-Eintrag
    let probe = "selbsttest-\(UUID().uuidString)", service = "org.screentool.selftest"
    defer { try? Keychain.delete(probe, service: service) }
    let none = Keychain.modified(probe, service: service)
    try Keychain.save("eins-zwei-drei-vier", account: probe, service: service); let first = Keychain.modified(probe, service: service)
    try await Task.sleep(for: .seconds(1.1))
    let same = Keychain.modified(probe, service: service)
    try Keychain.save("fünf-sechs-sieben", account: probe, service: service); let second = Keychain.modified(probe, service: service)
    check(none == nil && first != nil && first == same && second != nil && second != first, "Schlüsselbund: Passwortwechsel erkennbar, ohne das Passwort zu lesen")

    // Sprache der Oberfläche
    let files = 3, odd = "Bild {1} {0}.png"
    let phrase: Phrase = "\(files) von \(odd)"
    check(phrase.text(.en) == "3 of Bild {1} {0}.png" && phrase.text(.de) == "3 von Bild {1} {0}.png", "eingesetzte Werte bleiben wörtlich, auch mit geschweiften Klammern")
    check(UILanguage.pick(["de-AT", "en"]) == .de && UILanguage.pick(["fr-FR", "de-DE"]) == .de && UILanguage.pick(["en-US", "de"]) == .en && UILanguage.pick(["fr-FR"]) == .en, "Systemsprache bestimmt die Oberfläche, sonst Englisch")
    let setup = NSTemporaryDirectory() + "st-sprache-\(UUID().uuidString).json"
    UILanguage.use(.en); defer { UILanguage.use(.de) }
    check("\(UpgradeRequired(path: "x", from: 2, to: 3, changes: []))".hasPrefix("This database") && Schema.changes.allSatisfy { !$0.contains("ü") }, "Meldungen aus dem Kern folgen der Sprache")
    check(try Config.load(path: setup).languageMode == .english, "Neueinrichtung auf Englisch: Beschreibungen auf Englisch")
    try "{}".write(toFile: setup, atomically: true, encoding: .utf8); defer { try? FileManager.default.removeItem(atPath: setup) }
    check(try Config.load(path: setup).languageMode == .german, "vorhandene Konfiguration bleibt unverändert")
    UILanguage.use(.de)

    print("14) Datenbank-Upgrade")
    let fm = FileManager.default, dir = base.appendingPathComponent("upgrade").path, now = Schema.currentVersion
    try fm.createDirectory(atPath: dir, withIntermediateDirectories: true)
    func hash(_ s: String) -> String { S3Client.hex(SHA256.hash(data: Data(s.utf8)).prefix(8)) }
    // Veröffentlichte Migrationen sind unveränderlich. Bei einer neuen Migration hier nur ihre Prüfsumme ANHÄNGEN.
    let frozen = ["5c07fec86b143e51", "af54a1ff3690550d", "6594bd34b79165a1"]
    check(Schema.migrations.map(hash) == frozen, "Migrationen unverändert, neue eingetragen \(Schema.migrations.map(hash))")
    check(Schema.changes.count == now && Schema.changes.allSatisfy { !$0.isEmpty }, "jede Migration hat eine Beschreibung für die Rückfrage")
    let repo = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../docs").standardizedFileURL
    let sql = try String(contentsOf: repo.appendingPathComponent("schema.sql"), encoding: .utf8)
    check(sql.trimmingCharacters(in: .newlines) == Schema.migrations.joined(separator: "\n-- next migration --\n").trimmingCharacters(in: .newlines), "docs/schema.sql ist aktuell (sti-cli schema > docs/schema.sql)")

    /// Datenbank, wie sie Version `v` hinterlassen hat, mit Inhalt in allen Kerntabellen.
    func old(_ v: Int, _ name: String) throws -> String {
        let p = dir + "/\(name).sqlite", db = try Database(path: p); defer { db.close() }
        try db.execute("PRAGMA journal_mode = WAL")
        for m in Schema.migrations.prefix(v) { try db.execute(m) }
        try db.execute("INSERT INTO meta VALUES('format','screentool-db'),('schema_version','\(v)'),('db_uuid','alt-\(v)')")
        for i in 1...5 {
            try db.execute("""
                INSERT INTO image(id, sha256, byte_size, first_indexed_at, updated_at) VALUES(\(i), '\(String(format: "%064x", i))', 1, '2026-01-01T00:00:00Z', 't');
                INSERT INTO file_location(image_id, source_root, rel_path, abs_path, filename, first_seen_at, last_seen_at, is_current) VALUES(\(i), '/q', '\(i).png', '/q/\(i).png', '\(i).png', 't', 't', 1);
                INSERT INTO preview(image_id, kind, mime, width, height, byte_size, data, created_at) VALUES(\(i), 'thumb', 'image/jpeg', 1, 1, 3, x'0102\(String(format: "%02x", i))', 't'), (\(i), 'readable', 'image/jpeg', 1, 1, 3, x'0304\(String(format: "%02x", i))', 't');
                INSERT INTO ocr_result(image_id, engine, engine_version, text, is_primary, created_at) VALUES(\(i), 'a', '1', 'Text \(i) auf https://alt\(i).example.net', 1, 't');
                INSERT INTO ai_result(image_id, kind, model, model_version, language, short_desc, is_primary, created_at) VALUES(\(i), 'vlm', 'm', '1', 'de', 'Kurz \(i)', 1, 't');
                INSERT INTO tag(id, name) VALUES(\(i), 'tag\(i)'); INSERT INTO image_tag(image_id, tag_id, source) VALUES(\(i), \(i), 'ai');
                INSERT INTO search_fts(rowid, filename, ocr) VALUES(\(i), '\(i).png', 'Text \(i)');
                """)
        }
        return p
    }
    func content(_ p: String) throws -> String {
        let db = try Database(path: p, mode: .readOnly); defer { db.close() }
        return try ["SELECT id, sha256, byte_size FROM image", "SELECT image_id, abs_path FROM file_location", "SELECT image_id, kind, hex(data) FROM preview ORDER BY 2, 1", "SELECT image_id, text FROM ocr_result", "SELECT image_id, short_desc FROM ai_result", "SELECT image_id, tag_id FROM image_tag",
                    "SELECT rowid FROM search_fts WHERE search_fts MATCH 'text'", "SELECT value FROM meta WHERE key = 'db_uuid'"].map { try db.query($0).map { "\($0.values)" }.joined() }.joined(separator: "|")
    }
    func version(_ p: String) throws -> Int { let db = try Database(path: p, mode: .readOnly); defer { db.close() }; return try Schema.version(db) }
    func copies(_ name: String) throws -> [String] { try fm.contentsOfDirectory(atPath: dir).filter { $0.hasPrefix(name + "-vor-upgrade") } }
    /// Aufbau aller Tabellen, Indizes und Sichten
    func structure(_ p: String) throws -> [String] { let db = try Database(path: p, mode: .readOnly); defer { db.close() }; return try db.query("SELECT type || name || coalesce(sql, '') AS s FROM sqlite_master ORDER BY 1").map { $0["s"].text! } }
    let fresh = dir + "/neu.sqlite"; await (try IndexStore(path: fresh)).close()

    for v in 1..<now {
        let p = try old(v, "v\(v)"), before = try content(p)
        var asked: UpgradeRequired?
        do { _ = try IndexStore(path: p) } catch let e as UpgradeRequired { asked = e }
        check(try asked?.from == v && asked?.to == now && asked?.changes == Array(Schema.changes[v...]) && version(p) == v && content(p) == before && copies("v\(v)").isEmpty, "v\(v): Öffnen fragt erst nach und ändert nichts")
        let r = try DatabaseUpgrade.run(path: p)
        check(try version(p) == now && content(p) == before && structure(p) == structure(fresh), "v\(v) → v\(now): Inhalt vollständig, Aufbau wie bei einer neuen Datenbank")
        check(try version(r.backup) == v && content(r.backup) == before && ((fm.attributesOfItem(atPath: r.backup)[.posixPermissions] as? Int) == 0o600), "  Sicherungskopie enthält den alten Stand")
        let s = try IndexStore(path: p), left = try await Verifier.verify(store: s).filter { !$0.contains("ohne") }
        let images = try await s.stats()["images"]
        check(left.isEmpty && images == 5, "  danach normal nutzbar \(left)"); await s.close()
        do { try DatabaseUpgrade.run(path: p); check(false, "zweites Upgrade") } catch { check(try copies("v\(v)").count == 1, "  zweiter Aufruf ändert nichts") }
    }
    // Fehler mitten im Upgrade: nichts darf hängen bleiben
    let p = try old(1, "fehler"), before = try content(p)
    for (why, bad) in [("SQL-Fehler", "CREATE TABLE halb(x); SELECT * FROM gibt_es_nicht;"), ("verlorene Zeilen", "DELETE FROM ocr_result WHERE id = 1;"), ("fehlenden Primärschlüssel", "DROP VIEW v_image; CREATE TABLE n AS SELECT * FROM image; DROP TABLE image; ALTER TABLE n RENAME TO image;"), ("verletzte Verweise", "INSERT INTO image_tag(image_id, tag_id, source) VALUES(999, 1, 'x');")] {
        do { try DatabaseUpgrade.run(path: p, migrations: Schema.migrations + [bad]); check(false, why) }
        catch { check(try version(p) == 1 && content(p) == before && copies("fehler").isEmpty && "\(error)".contains("unverändert"), "Abbruch durch \(why): alles wie vorher") }
    }
    let rebuilt = try DatabaseUpgrade.run(path: p, migrations: Schema.migrations + ["DROP VIEW v_image; CREATE TABLE n(id INTEGER PRIMARY KEY, sha256 TEXT NOT NULL UNIQUE); INSERT INTO n SELECT id, sha256 FROM image; DROP TABLE image; ALTER TABLE n RENAME TO image;"])
    check(try rebuilt.to == now + 1 && { let db = try Database(path: p, mode: .readOnly); defer { db.close() }; return try db.scalar("SELECT count(*) FROM preview").int == 10 && db.scalar("SELECT count(*) FROM image").int == 5 }(), "Migration darf Tabellen neu aufbauen, ohne abhängige Zeilen zu löschen")
    do { _ = try IndexStore(path: p); check(false, "neuere Datenbank") } catch { check("\(error)".contains("neuer als diese App"), "Datenbank einer neueren Version: klare Meldung, keine Änderung") }
    let q = try old(1, "belegt"), holder = try WriterLock(path: q + ".lock")
    do { try DatabaseUpgrade.run(path: q); check(false, "gesperrt") } catch { check(try version(q) == 1 && copies("belegt").isEmpty, "von anderem sti-Prozess benutzt: kein Upgrade") }
    holder.release()
    let foreign = dir + "/fremd.sqlite"; do { let db = try Database(path: foreign); try db.execute("CREATE TABLE kunden(x)"); db.close() }
    do { _ = try IndexStore(path: foreign); check(false, "fremde Datei") } catch { let db = try Database(path: foreign, mode: .readOnly); defer { db.close() }; check(try db.scalar("SELECT count(*) FROM sqlite_master").int == 1, "fremde SQLite-Datei bleibt unberührt") }
}

/// Smarte Aufbewahrung der Backups: feste Daten, Zeitzone Berlin.
func strengthTests() {
    func bits(_ p: String) -> Int { PasswordStrength.estimate(p).bits }
    for p in ["Sommer2026!!", "Passwort1234", "P@ssw0rt2026", "aaaaaaaaaaaaaa", "qwertzuiop123", "123456789012", "abcabcabcabc", "24.12.2026!!", "Screentool-2026", "Berlin01051990", "IchLiebeDich"] {
        check(PasswordStrength.estimate(p).level == .weak, "schwach: \(p) (\(bits(p)) Bit)")
    }
    for p in ["Lampe-Gurke-Wolke-Fahrrad-Tisch", "tasse regal nebel anker pinsel"] { check(PasswordStrength.estimate(p).level != .weak, "fünf Wörter nicht schwach: \(bits(p)) Bit") }
    for p in ["vK7#qT2x!Rm9$Lz4", "x8f2kq9vn4mz7tw3bh6p"] { check(PasswordStrength.estimate(p).level == .strong, "zufällige Zeichen stark: \(bits(p)) Bit") }
    check(bits("") == 0 && bits("ü") > 0 && bits("👩‍👩‍👧🎄é\u{301}İß") > 0, "leere Eingabe, Umlaute und Emoji")
    check(bits("Gru\u{308}ner Käse 7") == bits("Grüner Käse 7"), "gleiche Schätzung, egal wie das ü gespeichert ist")
    let t = Date(); for p in [String(repeating: "aB3$x", count: 200), String((0..<1000).map { _ in "abcdefgh12345!?".randomElement()! })] { _ = bits(p) }
    let ms = Date().timeIntervalSince(t) * 1000
    check(ms < 500, "1.000 Zeichen ohne spürbare Verzögerung (\(Int(ms / 2)) ms, ohne Optimierung)")
}

/// Offene „nicht schlafen“-Anforderungen dieses Prozesses laut System.
func heldAwake(_ reason: String) -> Bool {
    let p = Process(), out = Pipe()
    p.executableURL = URL(fileURLWithPath: "/usr/bin/pmset"); p.arguments = ["-g", "assertions"]; p.standardOutput = out
    guard (try? p.run()) != nil else { return false }
    let text = String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
    p.waitUntilExit()
    return text.split(separator: "\n").contains { $0.contains("pid \(getpid())(") && $0.contains("IdleSystemSleep") && $0.contains(reason) }
}

func powerTests(base: URL, store: IndexStore, config: Config) async throws {
    print("7a) Stromausfall und Ruhezustand")
    let fm = FileManager.default, dir = base.appendingPathComponent("strom").path, pub = base.appendingPathComponent("strom-pub").path
    try fm.createDirectory(atPath: dir, withIntermediateDirectories: true)
    func files(_ d: String) throws -> [String] { try fm.contentsOfDirectory(atPath: d).sorted() }
    let old = "screentool-20200101-000000.sqlite.gz", foreign = "screentool-notiz.tmp", stale = "screentool-20200102-000000.sqlite.gz.tmp"
    for f in [old, foreign, stale] { try Data("alt".utf8).write(to: URL(fileURLWithPath: dir + "/" + f)) }
    for f in [foreign, stale] { try fm.setAttributes([.modificationDate: Date(timeIntervalSinceNow: -7200)], ofItemAtPath: dir + "/" + f) }
    defer { Publisher.beforeReplace = nil }
    func cut(_ p: String) throws { let h = try FileHandle(forWritingTo: URL(fileURLWithPath: p)); try h.truncate(atOffset: h.seekToEnd() / 2); try h.close() }
    func flip(_ p: String) throws {
        let h = try FileHandle(forUpdating: URL(fileURLWithPath: p)), at = try h.seekToEnd() / 2
        try h.seek(toOffset: at); let b = try h.read(upToCount: 1)![0]
        try h.seek(toOffset: at); try h.write(contentsOf: Data([b ^ 0xFF])); try h.close()
    }
    for (what, damage) in [("halb geschriebenes", cut), ("beschädigtes", flip)] {
        Publisher.beforeReplace = damage
        do { _ = try await Publisher.backup(store: store, to: dir, keep: 1); check(false, "\(what) Backup") } catch {
            check(try files(dir) == [old, foreign].sorted(), "\(what) Backup wird verworfen, das ältere bleibt")
        }
    }
    var awake = false
    Publisher.beforeReplace = { _ in awake = heldAwake("screentool erstellt ein Backup") }
    let good = try await Publisher.backup(store: store, to: dir, keep: 1)
    check(try files(dir) == [(good as NSString).lastPathComponent, foreign].sorted(), "geprüftes Backup löst das ältere ab, Fremdes bleibt liegen")
    check(awake, "Mac bleibt beim Backup wach")
    var c = Config(); c.publishDirectory = pub
    awake = false
    Publisher.beforeReplace = { _ in awake = heldAwake("ffentlicht") }   // pmset gibt Umlaute nicht als UTF-8 aus
    var r = try await Publisher.publishAll(store: store, config: c, secrets: .init())
    check(awake && r.errors.isEmpty, "Mac bleibt beim Veröffentlichen wach")
    let before = try Data(contentsOf: URL(fileURLWithPath: pub + "/" + Publisher.fullName))
    Publisher.beforeReplace = { _ in throw CocoaError(.fileWriteOutOfSpace) }
    r = try await Publisher.publishAll(store: store, config: c, secrets: .init())
    let names = try files(pub), after = try Data(contentsOf: URL(fileURLWithPath: pub + "/" + Publisher.fullName))
    check(r.errors.count == 1 && names == [Publisher.fullName, Publisher.liteName].sorted() && after == before,
          "scheitert das Sichern auf die Platte, bleibt die veröffentlichte Fassung unverändert")
    Publisher.beforeReplace = nil
    final class Flag: @unchecked Sendable { var on = false }
    let flag = Flag()
    var sc = config; sc.workDatabase = base.appendingPathComponent("work/wach.sqlite").path
    let ws = try IndexStore(path: sc.workDatabase)
    _ = try await Indexer(config: sc, store: ws) { e in if e.phase == .enumerate, !flag.on { flag.on = heldAwake("screentool indiziert Screenshots") } }.scan()
    await ws.close()
    check(flag.on, "Mac bleibt beim Einlesen wach")
    check(!heldAwake("screentool"), "danach darf er wieder schlafen")
}

func smartBackupTests(_ dir: String) throws {
    var cal = Calendar(identifier: .iso8601); cal.timeZone = TimeZone(identifier: "Europe/Berlin")!
    func at(_ y: Int, _ mo: Int, _ d: Int, _ h: Int = 12, _ mi: Int = 0) -> Date { cal.date(from: DateComponents(year: y, month: mo, day: d, hour: h, minute: mi))! }
    func name(_ d: Date) -> String { "screentool-\(Publisher.backupStamp(d)).sqlite.gz" }
    func kept(_ dates: [Date], _ keep: Int, smart: Bool = true, now: Date) -> [Date] {
        let k = Publisher.backupsToKeep(dates.map(name).shuffled(), keep: keep, smart: smart, now: now, calendar: cal)
        return dates.filter { k.contains(name($0)) }.sorted(by: >)
    }
    // 40 Tage bis Mittwoch, 23.12.2026, je drei Backups
    let now = at(2026, 12, 23, 20), many = (0..<40).flatMap { d in [9, 13, 18].map { h in cal.date(byAdding: .day, value: -d, to: at(2026, 12, 23, h))! } }
    let last = (0..<40).map { cal.date(byAdding: .day, value: -$0, to: at(2026, 12, 23, 18))! }
    check(kept(many, 3, now: now) == Array(last.prefix(3)), "Smart 3: das neueste Backup je Tag, drei Tage")
    check(kept(many, 10, now: now) == Array(last.prefix(10)), "Smart 10: noch rein nach Tagen")
    let sundays = [at(2026, 12, 13, 18), at(2026, 12, 6, 18), at(2026, 11, 29, 18), at(2026, 11, 22, 18), at(2026, 11, 15, 18)]
    check(kept(many, 11, now: now) == Array(last.prefix(7)) + sundays.prefix(4), "Smart 11: sieben Tage, davor je Woche das neueste, zusammen 11")
    check(kept(many, 50, now: now) == Array(last.prefix(7)) + sundays, "Smart 50: weniger Wochen als Plätze, Rest bleibt frei")
    check(kept(many, 2, now: now) == Array(many.sorted(by: >).prefix(2)) && kept(many, 5, smart: false, now: now) == Array(many.sorted(by: >).prefix(5)), "unter 3 oder ohne Smart bleiben schlicht die neuesten")
    let gaps = [at(2026, 12, 23), at(2026, 10, 7), at(2026, 10, 5), at(2026, 6, 1), at(2025, 3, 3)]
    check(kept(gaps, 12, now: now) == [gaps[0], gaps[1], gaps[3], gaps[4]] && kept(gaps, 5, now: now) == gaps, "Lücken: alte Stände zählen, egal wie lange her")
    let year = [at(2027, 1, 20), at(2027, 1, 3), at(2026, 12, 31), at(2026, 12, 28), at(2026, 12, 27)]
    check(kept(year, 12, now: at(2027, 1, 20)) == [year[0], year[1], year[4]], "Jahreswechsel: 28.12. bis 3.1. ist eine Woche")
    let night = [at(2026, 7, 2, 0, 30), at(2026, 7, 1, 23, 30), at(2026, 7, 1, 1, 30)]   // in UTC liegen die ersten beiden am selben Tag
    check(kept(night, 5, now: at(2026, 7, 2, 9)) == Array(night.prefix(2)), "Tage zählen in Ortszeit, nicht in UTC")
    let dst = (0..<9).map { cal.date(byAdding: .day, value: -$0, to: at(2026, 10, 28, 0, 5))! }   // Umstellung am 25.10.
    check(kept(dst, 11, now: at(2026, 10, 28, 8)) == Array(dst.prefix(7)) + [at(2026, 10, 18, 0, 5)].filter(dst.contains) , "Zeitumstellung: genau sieben Tage im Fenster")

    // 120 Tage, drei Backups täglich, nach jedem wird aufgeräumt
    var have: [Date] = [], most = 0
    for d in 0..<120 { for h in [8, 12, 22] {
        let t = cal.date(byAdding: .day, value: d, to: at(2026, 1, 5, h))!
        have.append(t); have = kept(have, 14, now: t); most = max(most, have.count)
        if !have.contains(t) { most = 999 }
    } }
    let end = at(2026, 5, 4, 22), week = have.filter { $0 < cal.date(byAdding: .day, value: -7, to: end)! }
    check(most == 14 && have.count == 14 && have.first == end && week.allSatisfy { cal.component(.weekday, from: $0) == 1 }, "120 Tage mit laufendem Aufräumen: nie mehr als 14, ältere sind die Sonntage (\(most), \(have.count))")
    check(zip(week, week.dropFirst()).allSatisfy { cal.dateComponents([.day], from: $1, to: $0).day == 7 } && week.count >= 6, "Wochenstände bleiben lückenlos erhalten (\(week.count))")

    // echte Dateien
    let fm = FileManager.default; try fm.createDirectory(atPath: dir, withIntermediateDirectories: true)
    let foreign = ["screentool-vor-Umzug.sqlite.gz", "screentool-20240101-120000 Kopie.sqlite.gz", "screentool-20249999-120000.sqlite.gz", "notiz.txt"]
    let real = (0..<5).flatMap { d in [60.0, 0].map { Date(timeIntervalSinceNow: -Double(d) * 86400 - $0) } }.map(name)
    for f in foreign + real { fm.createFile(atPath: dir + "/" + f, contents: Data()) }
    let old = "screentool-20200101-000000.sqlite.gz"; fm.createFile(atPath: dir + "/" + old, contents: Data())
    try Publisher.rotateBackups(in: dir, keep: 3, smart: true, protect: old)
    let left = Set(try fm.contentsOfDirectory(atPath: dir))
    check(left.isSuperset(of: foreign) && left.contains(old) && left.contains(real[1]) && left.count == foreign.count + 4, "Dateien: fremde Namen und das eben erstellte Backup bleiben, sonst drei (\(left.count))")
}

/// `--gross ORDNER`: 10.000 synthetische Bilder in realistischer Größe auf den S3-Testserver veröffentlichen und die Zeiten messen (braucht ca. 6 GB Platz).
func largeTest(_ dir: String) async throws {
    let fm = FileManager.default, root = dir + "/s3", count = 10_000
    try fm.createDirectory(atPath: root + "/test-bucket", withIntermediateDirectories: true)
    let store = try IndexStore(path: dir + "/work.sqlite")
    func time<T>(_ what: String, _ body: () async throws -> T) async throws -> T { let t = Date(), r = try await body(); print(String(format: "%@: %.1f s", what, -t.timeIntervalSinceNow)); return r }
    let words = (0..<6000).map { i in String((0..<Int.random(in: 3...11)).map { _ in "abcdefghijklmnoprstuvwz".randomElement()! }) + (i % 50 == 0 ? "ung" : "") }
    func text(_ n: Int) -> String { (0..<n).map { _ in words.randomElement()! }.joined(separator: " ") }
    let noise = Data((0..<400_000).map { _ in UInt8.random(in: 0...255) })
    func add(_ range: Range<Int>) async throws {
        for i in range {
            let sha = S3Client.hex(SHA256.hash(data: Data("bild\(i)".utf8))), name = "Bildschirmfoto \(i).png"
            func image(_ n: Int) -> Data { let o = Int.random(in: 0..<(noise.count - n)); return noise[o..<(o + n)] }
            let id = try await store.insert(image: NewImage(sha256: sha, byteSize: 300_000, uti: "public.png", width: 2560, height: 1440, dhash: nil, capturedAt: ISOTime.string(Date(timeIntervalSince1970: 1_600_000_000 + Double(i) * 9000)), capturedAtSource: "exif", meta: [],
                previews: [PreviewImage(kind: "thumb", mime: "image/jpeg", width: 320, height: 180, data: image(14_000)), PreviewImage(kind: "readable", mime: "image/jpeg", width: 1280, height: 720, data: image(99_000))]),
                location: FileLocationInfo(sourceRoot: "/Users/x/Bilder", relPath: name, absPath: "/Users/x/Bilder/" + name, filename: name, fileExtension: "png", createdAt: nil, modifiedAt: nil, size: 300_000, fileID: nil), at: ISOTime.now()).id
            let blocks = "[" + (0..<45).map { _ in #"{"t":"\#(text(3))","x":0.\#(Int.random(in: 100...999)),"y":0.\#(Int.random(in: 100...999)),"w":0.\#(Int.random(in: 100...999)),"h":0.\#(Int.random(in: 100...999)),"c":1}"# }.joined(separator: ",") + "]"
            try await store.saveOCR(OCRResult(engine: "test", engineVersion: "1", languages: ["de"], text: text(130) + (i == 4321 ? " nadelimheuhaufen" : ""), meanConfidence: 0.9, blocksJSON: blocks, durationMs: 1), imageID: id)
        }
    }
    try await time("anlegen") { try await add(0..<count) }
    let (server, port) = try s3Server(root); defer { server.terminate() }
    var c = Config(); c.s3Endpoint = "http://127.0.0.1:\(port)"; c.s3Bucket = "test-bucket"; c.s3KeyID = "schreiber"
    let secrets = PublishSecrets(publishPassword: "Grün-Käse-42-tüv", s3Secret: "geheim-schreiben-für-test")
    print("Arbeits-DB: \(Publisher.fileSize(store.path) / 1_000_000) MB")
    print(try await time("erste Veröffentlichung") { try await Publisher.publishAll(store: store, config: c, secrets: secrets) })
    print("Text-Datenbank: \(Publisher.fileSize(root + "/test-bucket/" + Publisher.s3Name) / 1_000_000) MB")
    try await add(count..<(count + 10))
    print(try await time("10 neue Bilder") { try await Publisher.publishAll(store: store, config: c, secrets: secrets) })
    await store.close()
}

do {
    if let i = CommandLine.arguments.firstIndex(of: "--gross"), CommandLine.arguments.count > i + 1 { try await largeTest(CommandLine.arguments[i + 1]); exit(0) }
    if CommandLine.arguments.contains("--macs") {
        let d = FileManager.default.temporaryDirectory.appendingPathComponent("st-selftest-macs-\(getpid())"); defer { try? FileManager.default.removeItem(at: d) }
        try await macTests(base: d); try await viewerMacTests(base: d); try await askTests(base: d); print("\(passes) bestanden, \(failures) fehlgeschlagen"); if failures > 0 { throw SealError("fehlgeschlagen") }
        exit(0)
    }
    try await !Set(CommandLine.arguments).isDisjoint(with: ["--schnell", "--mcp"]) ? quickTests() : main() } catch { print("ABBRUCH: \(error)"); exit(1) }
