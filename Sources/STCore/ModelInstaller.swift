import CryptoKit
import Foundation

public struct ModelError: Error, CustomStringConvertible {
    public let description: String
    public init(_ d: String) { description = d }
}

/// Festgeschriebene Fassung eines KI-Modells: Revision, Größen und Prüfsummen stehen im Programm.
public struct ModelPackage: Sendable {
    public struct File: Sendable {
        public let name: String, size: Int64, sha256: String
        public init(_ name: String, _ size: Int64, _ sha256: String) { self.name = name; self.size = size; self.sha256 = sha256 }
    }
    public let id: String, revision: String, baseURL: URL, files: [File]
    public init(id: String, revision: String, baseURL: URL, files: [File]) { self.id = id; self.revision = revision; self.baseURL = baseURL; self.files = files }
    public var totalBytes: Int64 { files.reduce(0) { $0 + $1.size } }

    /// Apache-2.0, siehe ADR 0003.
    public static let standard = ModelPackage(
        id: "mlx-community/Qwen3-VL-4B-Instruct-4bit", revision: "2fd8dacbdb8f1e54b8c005f081ec5bf79c56376b",
        baseURL: URL(string: "https://huggingface.co/mlx-community/Qwen3-VL-4B-Instruct-4bit/resolve/2fd8dacbdb8f1e54b8c005f081ec5bf79c56376b/")!,
        files: [
            File("config.json", 7137, "07406d087dfb8a8849427a4da81bc9edd1dd942e518493629b5a983169b47820"),
            File("generation_config.json", 269, "8469742d1fce0de951c8909b26a2c0c0d8490837ce476efb114da9e0cefc4d44"),
            File("preprocessor_config.json", 782, "93585062a80db5e8ca038efc7726a3e6411d9db948472d81d63c6303993be8c5"),
            File("video_preprocessor_config.json", 817, "59c5c9eb52182eb14c06ffb10ca9effd29adce5f238a95de23ca14a38dbd2cb1"),
            File("tokenizer.json", 11422654, "aeb13307a71acd8fe81861d94ad54ab689df773318809eed3cbe794b4492dae4"),
            File("tokenizer_config.json", 5445, "81ec7bb9530159b326c0bef1d0b6c33d392090524014ea3f0123a3c1eb9c2af5"),
            File("special_tokens_map.json", 613, "76862e765266b85aa9459767e33cbaf13970f327a0e88d1c65846c2ddd3a1ecd"),
            File("added_tokens.json", 707, "c0284b582e14987fbd3d5a2cb2bd139084371ed9acbae488829a1c900833c680"),
            File("chat_template.jinja", 5292, "3636d0f0bd6bef02654cdffdc447b79cb2cef8ab02cc75267345946291a489e4"),
            File("chat_template.json", 5502, "6f8a6a55027e3da5160105556cda5dd69f6423f1c32645f6730d32de7773d0c4"),
            File("merges.txt", 1671853, "8831e4f1a044471340f7c0a83d7bd71306a5b867e95fd870f74d0c5308a904d5"),
            File("vocab.json", 2776833, "ca10d7e9fb3ed18575dd1e277a2579c16d108e32f27439684afa0e10b1440910"),
            File("model.safetensors.index.json", 64742, "58a7841d7bff2548dd91577d216274a83cf1b500bc6a534b809d6c1b1707cf2b"),
            File("model.safetensors", 3093767283, "90eeb02604181dbcccd0a30a1f550a4a8928ca7dcbee4aee1449239306cfdfca"),
        ])
}

/// Lädt das KI-Modell einmalig auf ausdrücklichen Wunsch. Fortsetzbar (`.part`-Dateien); jede Datei wird erst nach
/// bestandener SHA-256-Prüfung unter ihrem endgültigen Namen sichtbar.
public struct ModelInstaller: Sendable {
    public struct Progress: Sendable {
        public var done: Int64, total: Int64, checking: Bool
        public init(done: Int64, total: Int64, checking: Bool) { self.done = done; self.total = total; self.checking = checking }
    }
    public typealias Handler = @Sendable (Progress) -> Void

    public let package: ModelPackage
    public let directory: String
    var retryDelay: Double = 2
    static let maxRetries = 6   // je Datei und ohne Fortschritt

    public init(package: ModelPackage = .standard, directory: String) { self.package = package; self.directory = directory }

    /// Schnelle Prüfung (Namen und Größen), Dateien fehlen oder sind unvollständig.
    public var missing: [String] { package.files.filter { Self.size(path($0.name)) != $0.size }.map(\.name) }
    public var isInstalled: Bool { missing.isEmpty }
    /// Bereits vorhandene Bytes einschließlich angefangener Dateien.
    public var presentBytes: Int64 {
        package.files.reduce(0) { $0 + (Self.size(path($1.name)) == $1.size ? $1.size : min($1.size, Self.size(part($1)) ?? 0)) }
    }

    /// Prüft Vorhandenes per SHA-256 und lädt nur Fehlendes oder Beschädigtes. Abbruch behält Angefangenes zum Fortsetzen.
    public func install(progress report: @escaping Handler) async throws {
        let progress = Self.throttled(report)
        let fm = FileManager.default, parent = (directory as NSString).deletingLastPathComponent
        // Nur im Standardordner fehlende Ebenen anlegen; sonst ist vermutlich das Laufwerk nicht verbunden.
        if !fm.fileExists(atPath: parent), !parent.hasPrefix(Config.supportDir) {
            throw ModelError(tr("Der Ordner für das KI-Modell ist nicht erreichbar: \(parent) – ist das Laufwerk verbunden?"))
        }
        do { try fm.createDirectory(atPath: directory, withIntermediateDirectories: true) }
        catch { throw ModelError(tr("Ordner nicht beschreibbar: \(parent) (\(error.localizedDescription))")) }
        let lockPath = directory + "/.download.lock"
        let lock: WriterLock
        do { lock = try WriterLock(path: lockPath) } catch { throw ModelError(tr("Das KI-Modell wird bereits von einem anderen Programm geladen, oder der Ordner ist nicht beschreibbar: \(directory)")) }
        defer { lock.release(); try? fm.removeItem(atPath: lockPath) }
        let awake = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .idleSystemSleepDisabled], reason: tr("KI-Modell laden"))
        defer { ProcessInfo.processInfo.endActivity(awake) }

        let need = package.totalBytes - presentBytes
        if let free = try URL(fileURLWithPath: directory).resourceValues(forKeys: [.volumeAvailableCapacityKey]).volumeAvailableCapacity, need > 0, Int64(free) < need + 100_000_000 {
            let f = { (b: Int64) in ByteCountFormatter.string(fromByteCount: b, countStyle: .file) }
            throw ModelError(tr("Zu wenig Platz für das KI-Modell: noch \(f(need)) nötig, \(f(Int64(free))) frei"))
        }
        var before: Int64 = 0
        for file in package.files {
            let base = before
            let intact = Self.size(path(file.name)) == file.size ? try hash(path(file.name), base: base, progress) == file.sha256 : false
            if !intact { try await fetch(file, base: base, progress) }
            before += file.size
        }
        try Data((package.revision + "\n").utf8).write(to: URL(fileURLWithPath: path(".revision")), options: .atomic)
        progress(Progress(done: package.totalBytes, total: package.totalBytes, checking: false))
    }

    /// Höchstens fünf Meldungen je Sekunde, dazu jeder Wechsel zwischen Laden und Prüfen sowie das Ende.
    private static func throttled(_ report: @escaping Handler) -> Handler {
        let lock = NSLock()
        nonisolated(unsafe) var last = Date.distantPast, checking: Bool?
        return { p in
            let due = lock.withLock {
                guard p.checking != checking || p.done == p.total || Date().timeIntervalSince(last) >= 0.2 else { return false }
                last = Date(); checking = p.checking
                return true
            }
            if due { report(p) }
        }
    }

    private func path(_ name: String) -> String { directory + "/" + name }
    private func part(_ f: ModelPackage.File) -> String { path(f.name + ".part") }
    private static func size(_ p: String) -> Int64? {
        ((try? FileManager.default.attributesOfItem(atPath: p))?[.size] as? NSNumber)?.int64Value
    }

    private func fetch(_ file: ModelPackage.File, base: Int64, _ progress: @escaping Handler) async throws {
        let p = part(file), total = package.totalBytes
        if !FileManager.default.fileExists(atPath: p), !FileManager.default.createFile(atPath: p, contents: nil) { throw ModelError(tr("Datei nicht anlegbar: \(p)")) }
        if let s = Self.size(p), s > file.size { try FileManager.default.removeItem(atPath: p); FileManager.default.createFile(atPath: p, contents: nil) }
        var failures = 0
        while true {
            try Task.checkCancellation()
            let have = Self.size(p) ?? 0
            if have == file.size { break }
            do {
                try await Transfer(path: p, offset: have, expected: file.size, what: tr("Modell-Download")) { progress(Progress(done: base + $0, total: total, checking: false)) }
                    .run(URLRequest(url: package.baseURL.appendingPathComponent(file.name)))
            } catch let e as RetryableError {
                failures = (Self.size(p) ?? 0) > have ? 1 : failures + 1
                guard failures <= Self.maxRetries else { throw ModelError(tr("\(e.description) – bereits Geladenes bleibt erhalten, später einfach fortsetzen")) }
                try await Task.sleep(for: .seconds(min(30, retryDelay * pow(2, Double(failures - 1)))))
            }
        }
        guard try hash(p, base: base, progress) == file.sha256 else {
            try FileManager.default.removeItem(atPath: p)
            throw ModelError(tr("Prüfsumme falsch: \(file.name). Die Datei wurde verworfen, bitte erneut laden."))
        }
        guard rename(p, path(file.name)) == 0 else { throw ModelError(tr("Umbenennen fehlgeschlagen: \(file.name) (\(String(cString: strerror(errno))))")) }
    }

    private func hash(_ p: String, base: Int64, _ progress: Handler) throws -> String {
        let h = try FileHandle(forReadingFrom: URL(fileURLWithPath: p))
        defer { try? h.close() }
        var sha = SHA256(), done: Int64 = 0, more = true
        while more {
            try Task.checkCancellation()
            try autoreleasepool {
                guard let d = try h.read(upToCount: 8 << 20), !d.isEmpty else { more = false; return }
                sha.update(data: d); done += Int64(d.count)
            }
            progress(Progress(done: base + done, total: package.totalBytes, checking: true))
        }
        return sha.finalize().map { String(format: "%02x", $0) }.joined()
    }
}
