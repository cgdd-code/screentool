import CryptoKit
import Foundation

/// Datenbanken weiterer Macs für die gemeinsame Suche in stv (ADR 0012). Die Web-UI holt die Liste über `/db/macs` und jede Datei über `/db/<Kennung>`.
/// Gegenstück: windows/stv-win/Core/ViewerMacs.cs – synchron halten.
public struct ViewerMacs: Sendable, Equatable {
    public struct File: Sendable, Equatable { public let id: String, path: String }
    /// Kennung des Macs im Hauptbereich laut Liste; leer = unbekannt
    public var root = ""
    public var files: [File] = []
    /// Hinweise für den Nutzer, z. B. auf fehlende Datenbanken
    public var notes: [String] = []
    public init() {}

    /// Alle Datenbanken liegen im Arbeitsspeicher. Darüber hinaus kommt von weiteren Macs die kompakte Fassung.
    public static let limit: Int64 = 1_000_000_000

    public func path(_ id: String) -> String? { files.first { $0.id == id }?.path }
    public func json() -> Data { (try? JSONSerialization.data(withJSONObject: ["root": root, "macs": files.map(\.id), "notes": notes] as [String: Any])) ?? Data() }

    /// Nachbarn einer Datenbank im Publish-Ordner. Ohne `macs.json` daneben gibt es keine.
    public static func beside(_ database: String, limit: Int64 = limit) -> ViewerMacs {
        var out = ViewerMacs()
        let dir = (database as NSString).deletingLastPathComponent, file = dir + "/" + MacRegistry.fileName
        guard Publisher.databaseNames.contains((database as NSString).lastPathComponent), FileManager.default.fileExists(atPath: file) else { return out }
        let r: MacRegistry
        do {
            guard Publisher.fileSize(file) <= Int64(MacRegistry.maxBytes) else { throw SealError(tr("Die Liste der Macs ist nicht lesbar")) }
            r = try MacRegistry.parse(Data(contentsOf: URL(fileURLWithPath: file)))
        } catch { out.notes = [tr("Weitere Macs konnten nicht geprüft werden: \("\(error)")")]; return out }
        out.root = r.root ?? ""
        let compact = (database as NSString).lastPathComponent.hasPrefix(Publisher.liteName)
        var sum = Publisher.fileSize(database)
        for id in r.macs where id != r.root {
            func found(_ name: String) -> String? { ["." + SealedFile.fileExtension, ""].map { "\(dir)/\(MacRegistry.area(id))/\(name)\($0)" }.first { FileManager.default.fileExists(atPath: $0) } }
            let full = found(Publisher.fullName), lite = found(Publisher.liteName)
            let small = compact || full.map { sum + Publisher.fileSize($0) > limit } ?? true
            guard let hit = small ? lite ?? full : full else { out.notes.append(tr("Ein weiterer Mac hat hier keine Datenbank. Vielleicht ist sie noch nicht aus der Cloud geladen.")); continue }
            sum += Publisher.fileSize(hit)
            out.files.append(.init(id: id, path: hit))
        }
        return out
    }
}

/// Alle Datenbanken in einem WebDAV-Ordner: die im Hauptbereich und je eine Kopie der weiteren Macs.
/// Probleme mit weiteren Macs werden Hinweise; nur ein Fehler im Hauptbereich bricht ab.
public actor RemoteMacs {
    /// Zuletzt geladener Stand, auch ohne Netz nutzbar.
    public struct Snapshot: Sendable, Equatable {
        public var path: String, name: String
        public var macs: ViewerMacs
        /// Ändert sich genau dann, wenn eine der Datenbanken neuen Inhalt hat.
        public var fingerprint: String
    }
    private struct Saved: Codable { var root = ""; var macs: [Entry] = []; var notes: [String] = []; struct Entry: Codable { var id: String, compact: Bool } }

    private let source: RemoteSource, password: String, cache: String, main: RemoteDatabase, client: WebDAVClient
    private var others: [String: RemoteDatabase] = [:]
    private let limit: Int64
    private var retryDelay: Double = 2

    public init(source: RemoteSource, password: String, cache: String) throws { try self.init(source: source, password: password, cache: cache, limit: ViewerMacs.limit) }
    init(source: RemoteSource, password: String, cache: String, limit: Int64) throws {
        self.source = source; self.password = password; self.cache = cache; self.limit = limit
        main = try RemoteDatabase(source: source, password: password, cache: cache)
        client = try WebDAVClient(url: source.url, user: source.user, password: password)
    }
    deinit { client.close() }
    func setRetryDelay(_ s: Double) async { retryDelay = s; await main.setRetryDelay(s) }

    private static func list(_ s: RemoteSource, _ cache: String) -> String {
        cache + "/macs-" + SHA256.hash(data: Data("\(s.url)\n\(s.user)".utf8)).prefix(8).map { String(format: "%02x", $0) }.joined() + ".json"
    }
    private static func saved(_ s: RemoteSource, _ cache: String) -> Saved {
        guard let d = try? Data(contentsOf: URL(fileURLWithPath: list(s, cache))), var v = try? JSONDecoder().decode(Saved.self, from: d) else { return Saved() }
        v.macs.removeAll { !MacRegistry.isID($0.id) }
        return v
    }
    static func area(_ s: RemoteSource, _ id: String, compact: Bool) throws -> RemoteSource {
        try RemoteSource(url: (s.url.hasSuffix("/") ? s.url : s.url + "/") + MacRegistry.area(id), user: s.user, compact: compact)
    }

    public static func cached(_ s: RemoteSource, cache: String) -> Snapshot? {
        guard let c = RemoteDatabase.cached(s, cache: cache) else { return nil }
        let v = saved(s, cache)
        var out = Snapshot(path: c.path, name: c.info.remote.name, macs: ViewerMacs(), fingerprint: c.info.sha256)
        out.macs.root = v.root; out.macs.notes = v.notes
        for m in v.macs {
            guard let a = try? area(s, m.id, compact: m.compact), let hit = RemoteDatabase.cached(a, cache: cache) else { continue }
            out.macs.files.append(.init(id: m.id, path: hit.path)); out.fingerprint += "," + m.id + hit.info.sha256
        }
        return out
    }

    /// Entfernt alle Kopien dieses Servers, auch die der weiteren Macs.
    public static func removeCache(_ s: RemoteSource, cache: String) throws {
        for compact in [true, false] {
            for m in saved(s, cache).macs { try RemoteDatabase.removeCache(area(s, m.id, compact: compact), cache: cache) }
            var x = s; x.compact = compact
            try RemoteDatabase.removeCache(x, cache: cache)
        }
        if FileManager.default.fileExists(atPath: list(s, cache)) { try FileManager.default.removeItem(atPath: list(s, cache)) }
    }

    /// Fragt den Server und lädt, was neu ist.
    public func sync(progress: @escaping @Sendable (Int64, Int64) -> Void = { _, _ in }) async throws {
        _ = try await main.sync(progress: progress)
        let before = Self.saved(source, cache)
        var now = Saved()
        let r: MacRegistry
        do { r = try await client.small(MacRegistry.fileName, limit: MacRegistry.maxBytes).map(MacRegistry.parse) ?? MacRegistry() }
        catch is CancellationError { throw CancellationError() }
        catch { now = before; now.notes = [tr("Weitere Macs konnten nicht geprüft werden: \("\(error)")")]; return try save(now) }
        now.root = r.root ?? ""
        var sum = Publisher.fileSize(RemoteDatabase.cached(source, cache: cache)?.path ?? "")
        for id in r.macs where id != r.root {
            let old = before.macs.first { $0.id == id }
            do {
                var compact = source.compact
                if !compact { compact = try await fullSize(id).map { sum + $0 > limit } ?? false }
                // Eintragen, bevor geladen wird: So findet „Trennen“ auch eine angefangene Kopie.
                var known = before; known.macs = now.macs + before.macs.filter { b in !now.macs.contains { $0.id == b.id } && b.id != id } + [.init(id: id, compact: compact)]
                if old?.compact != compact { try save(known) }
                let key = id + (compact ? "-" : "+"), db: RemoteDatabase
                if let d = others[key] { db = d } else { db = try RemoteDatabase(source: Self.area(source, id, compact: compact), password: password, cache: cache); await db.setRetryDelay(retryDelay); others[key] = db }
                now.macs.append(.init(id: id, compact: compact))
                _ = try await db.sync(progress: progress)
                sum += Publisher.fileSize(RemoteDatabase.cached(try Self.area(source, id, compact: compact), cache: cache)?.path ?? "")
            } catch is CancellationError { throw CancellationError() } catch {
                if !now.macs.contains(where: { $0.id == id }), let old { now.macs.append(old) }
                now.notes.append(tr("Ein weiterer Mac fehlt in der Suche oder ist nicht aktuell: \("\(error)")"))
            }
        }
        // Nicht still verschwinden lassen: Der Server könnte einen Mac unterschlagen.
        for m in before.macs where !r.macs.contains(m.id) && m.id != r.root {
            guard try RemoteDatabase.cached(Self.area(source, m.id, compact: m.compact), cache: cache) != nil else { continue }
            now.macs.append(m); now.notes.append(tr("Ein Mac steht nicht mehr in der Liste der Macs. Angezeigt wird seine letzte geladene Fassung."))
        }
        try save(now)
    }

    /// Größe der vollen Fassung; nil = es gibt keine.
    private func fullSize(_ id: String) async throws -> Int64? {
        let c = try WebDAVClient(url: Self.area(source, id, compact: false).url, user: source.user, password: password); defer { c.close() }
        let sealed = try await c.stat(Publisher.fullName + "." + SealedFile.fileExtension)
        if let sealed { return sealed.size }
        return try await c.stat(Publisher.fullName)?.size
    }

    private func save(_ v: Saved) throws {
        try Task.checkCancellation()
        try JSONEncoder().encode(v).write(to: URL(fileURLWithPath: Self.list(source, cache)), options: .atomic)
    }
}
