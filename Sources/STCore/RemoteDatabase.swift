import CryptoKit
import Foundation

/// Verbindung von stv zu einem WebDAV-Ordner, in den sti veröffentlicht.
public struct RemoteSource: Codable, Sendable, Equatable {
    public var url: String
    public var user: String
    /// Kompakte Fassung (ohne große Vorschauen) laden.
    public var compact: Bool

    public init(url: String, user: String, compact: Bool) throws {
        self.url = try WebDAVClient.validate(url).absoluteString
        self.user = user.trimmingCharacters(in: .whitespaces)
        self.compact = compact
    }
    public var account: String { "webdav:\(user)@\(URL(string: url)?.host ?? ""):\(URL(string: url)?.port ?? 443)" }
    /// Eigener Zwischenspeicher je Server, Benutzer und Fassung.
    var id: String { SHA256.hash(data: Data("\(url)\n\(user)\n\(compact)".utf8)).prefix(8).map { String(format: "%02x", $0) }.joined() }
}

/// Lokale Kopie einer Datenbank auf einem WebDAV-Server. Die bisherige Kopie bleibt nutzbar, bis eine neue vollständig
/// geladen und geprüft ist; Änderungen auf dem Server während des Ladens werden erkannt.
public actor RemoteDatabase {
    public enum Outcome: Sendable, Equatable { case unchanged, updated }
    public struct Copy: Codable, Sendable, Equatable {
        public var remote: RemoteFile
        public var sha256: String
        /// Dateiname im Zwischenspeicher
        var file: String
    }

    public nonisolated let source: RemoteSource
    private let directory: String, cache: String, client: WebDAVClient
    private var copy: Copy?
    private var syncing = false
    var retryDelay: Double = 2

    public init(source: RemoteSource, password: String, cache: String) throws {
        self.source = source
        client = try WebDAVClient(url: source.url, user: source.user, password: password)
        self.cache = cache
        directory = cache + "/" + source.id
        copy = Self.readCopy(directory)
    }
    deinit { client.close() }

    func setRetryDelay(_ s: Double) { retryDelay = s }

    private static func readCopy(_ directory: String) -> Copy? {
        guard let d = try? Data(contentsOf: URL(fileURLWithPath: directory + "/state.json")), let c = try? JSONDecoder().decode(Copy.self, from: d),
              Publisher.fileSize(directory + "/" + c.file) == c.remote.size else { return nil }
        return c
    }

    /// Zuletzt geladene Fassung, auch ohne Netz und ohne Passwort nutzbar.
    public static func cached(_ source: RemoteSource, cache: String) -> (path: String, info: Copy)? {
        let dir = cache + "/" + source.id
        return readCopy(dir).map { (dir + "/" + $0.file, $0) }
    }

    public static func removeCache(_ source: RemoteSource, cache: String) throws {
        let dir = cache + "/" + source.id
        for p in [dir, pin(source, cache)] where FileManager.default.fileExists(atPath: p) { try FileManager.default.removeItem(atPath: p) }
    }

    /// Merker „hier wurde verschlüsselt veröffentlicht“, je Server und Benutzer für beide Fassungen; bleibt bis zum Trennen der Verbindung.
    private static func pin(_ s: RemoteSource, _ cache: String) -> String {
        cache + "/verschluesselt-" + SHA256.hash(data: Data("\(s.url)\n\(s.user)".utf8)).prefix(8).map { String(format: "%02x", $0) }.joined()
    }
    private var expectsSealed: Bool { copy?.remote.name.hasSuffix("." + SealedFile.fileExtension) == true || FileManager.default.fileExists(atPath: Self.pin(source, cache)) }

    /// Gewünschte Fassung, sonst die andere. Liegen verschlüsselt und unverschlüsselt nebeneinander, gilt die neuere.
    /// Wurde hier schon einmal verschlüsselt veröffentlicht, gilt Klartext als untergeschoben.
    private func find() async throws -> RemoteFile {
        let order = source.compact ? [Publisher.liteName, Publisher.fullName] : [Publisher.fullName, Publisher.liteName]
        for name in order {
            let sealed = try await client.stat(name + "." + SealedFile.fileExtension), plain = try await client.stat(name)
            if expectsSealed, let plain, sealed.map({ Self.date(plain) > Self.date($0) }) ?? true {
                throw SealError(tr("Auf dem Server liegt „\(name)“ jetzt unverschlüsselt, bisher war die Datenbank dort verschlüsselt. Sie wird nicht geöffnet. Wenn du die Verschlüsselung in sti selbst ausgeschaltet hast: Verbindung trennen und neu verbinden"))
            }
            if let sealed, let plain { return Self.date(plain) > Self.date(sealed) ? plain : sealed }
            if let hit = sealed ?? plain { return hit }
        }
        throw SealError(tr("In diesem WebDAV-Ordner liegt keine screentool-Datenbank: \(source.url)"))
    }

    private static func date(_ f: RemoteFile) -> Date {
        let d = DateFormatter()
        d.locale = Locale(identifier: "en_US_POSIX"); d.timeZone = TimeZone(identifier: "GMT"); d.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
        return f.modified.flatMap(d.date) ?? .distantPast
    }

    /// Fragt den Server und lädt bei Bedarf die neue Fassung. Bei jedem Fehler bleibt die bisherige Kopie unverändert.
    public func sync(progress: @escaping @Sendable (Int64, Int64) -> Void = { _, _ in }) async throws -> Outcome {
        guard !syncing else { return .unchanged }
        syncing = true
        defer { syncing = false }
        let fm = FileManager.default
        try fm.createDirectory(atPath: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        var failures = 0
        while true {
            try Task.checkCancellation()
            let remote = try await find()
            if let copy, copy.remote.version == remote.version, copy.remote.name == remote.name, Publisher.fileSize(directory + "/" + copy.file) == copy.remote.size { return .unchanged }
            let part = directory + "/laden-" + SHA256.hash(data: Data((remote.name + remote.version).utf8)).prefix(8).map { String(format: "%02x", $0) }.joined() + ".part"
            for f in try fm.contentsOfDirectory(atPath: directory) where f.hasSuffix(".part") && directory + "/" + f != part { try fm.removeItem(atPath: directory + "/" + f) }
            if Publisher.fileSize(part) > remote.size { try fm.removeItem(atPath: part) }
            if let free = try URL(fileURLWithPath: directory).resourceValues(forKeys: [.volumeAvailableCapacityKey]).volumeAvailableCapacity,
               Int64(free) < remote.size - Publisher.fileSize(part) + 50_000_000 { throw SealError(tr("Zu wenig Speicherplatz für die Datenbank (\(ByteCountFormatter.string(fromByteCount: remote.size, countStyle: .file)))")) }
            let before = Publisher.fileSize(part)
            do {
                try await client.download(remote, to: part) { progress($0, remote.size) }
                // Wurde die Datei währenddessen ersetzt, gilt das Geladene nicht: Es könnte aus zwei Fassungen bestehen.
                guard try await client.stat(remote.name)?.version == remote.version else { throw RetryableError(description: tr("WebDAV: Die Datenbank wurde während des Ladens ausgetauscht")) }
            } catch let e as RetryableError {
                failures = Publisher.fileSize(part) > before ? 1 : failures + 1
                guard failures <= 4 else { throw SealError(e.description) }
                try await Task.sleep(for: .seconds(retryDelay * pow(2, Double(failures - 1))))
                continue
            }
            do { try Self.check(part, sealed: remote.name.hasSuffix("." + SealedFile.fileExtension)) } catch { try? fm.removeItem(atPath: part); throw error }
            if remote.name.hasSuffix("." + SealedFile.fileExtension) { try Data().write(to: URL(fileURLWithPath: Self.pin(source, cache))) }
            return try adopt(part, remote)
        }
    }

    private func adopt(_ part: String, _ remote: RemoteFile) throws -> Outcome {
        let fm = FileManager.default, sha = try fileSHA256(part), old = copy
        if var same = old, same.sha256 == sha, same.remote.name == remote.name, Publisher.fileSize(directory + "/" + same.file) == remote.size {
            same.remote = remote   // nur neue Kennung auf dem Server, gleicher Inhalt
            try save(same)
            try fm.removeItem(atPath: part)
            return .unchanged
        }
        let file = "\(sha.prefix(12))-\(remote.name)"
        guard rename(part, directory + "/" + file) == 0 else { throw SealError(tr("Umbenennen fehlgeschlagen: \(String(cString: strerror(errno)))")) }
        try save(Copy(remote: remote, sha256: sha, file: file))
        if let old, old.file != file { try? fm.removeItem(atPath: directory + "/" + old.file) }   // Reste stören nicht, maßgeblich ist state.json
        return .updated
    }

    private func save(_ c: Copy) throws {
        try JSONEncoder().encode(c).write(to: URL(fileURLWithPath: directory + "/state.json"), options: .atomic)
        copy = c
    }

    /// Verschlüsselte Dateien prüft der Viewer beim Öffnen vollständig; hier nur, dass es keine Fehlerseite o. Ä. ist.
    private static func check(_ path: String, sealed: Bool) throws {
        if sealed {
            guard SealedFile.isSealed(path) else { throw SealError(tr("Die Datei auf dem Server ist keine verschlüsselte screentool-Datenbank")) }
            return
        }
        guard SealedFile.head(path, 15) == Data("SQLite format 3".utf8), let db = try? Database(path: path, mode: .readOnly) else { throw SealError(tr("Die Datei auf dem Server ist keine screentool-Datenbank")) }
        defer { db.close() }
        guard (try? db.scalar("SELECT value FROM meta WHERE key = 'format'").text) == Schema.formatName,
              (try? db.scalar("PRAGMA quick_check").text) == "ok" else { throw SealError(tr("Die Datenbank auf dem Server ist beschädigt oder unvollständig")) }
    }
}

/// SHA-256 einer Datei in Blöcken; bricht bei Task-Abbruch ab.
func fileSHA256(_ path: String) throws -> String {
    let h = try FileHandle(forReadingFrom: URL(fileURLWithPath: path))
    defer { try? h.close() }
    var sha = SHA256(), more = true
    while more {
        try Task.checkCancellation()
        try autoreleasepool {
            guard let d = try h.read(upToCount: 8 << 20), !d.isEmpty else { more = false; return }
            sha.update(data: d)
        }
    }
    return sha.finalize().map { String(format: "%02x", $0) }.joined()
}
