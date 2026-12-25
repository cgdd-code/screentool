import Foundation

/// Verständliche Meldung für Fehler rund um Speicherorte (ohne SQLite-Fehlercode).
public struct LocationError: Error, CustomStringConvertible {
    public let description: String
    public init(_ d: String) { description = d }
}

/// Speicherort der Arbeits-DB: prüfen, öffnen, verschieben, wechseln.
/// Grundsatz: Die bisherige Datei wird erst gelöscht, wenn die Kopie geprüft und die Konfiguration gespeichert ist.
public enum WorkDatabase {
    public static let defaultName = "work.sqlite"
    public static var defaultPath: String { Config().workDatabase }

    public struct MoveResult: Sendable {
        /// Bereits gespeicherte neue Konfiguration.
        public var config: Config
        public var bytes: Int64
        /// Alte Dateien, die sich nicht löschen ließen (die neue DB ist trotzdem aktiv).
        public var leftovers: [String]
    }

    /// Ordner → `work.sqlite` darin; sonst der Pfad selbst.
    public static func resolve(_ path: String) -> String {
        var isDir: ObjCBool = false
        let p = URL(fileURLWithPath: (path as NSString).expandingTildeInPath).standardizedFileURL.path
        return FileManager.default.fileExists(atPath: p, isDirectory: &isDir) && isDir.boolValue ? p + "/" + defaultName : p
    }

    // MARK: - Öffnen

    /// Öffnet die konfigurierte Arbeits-DB. Fehlt ihr Ordner (z. B. Laufwerk nicht verbunden), wird keine leere DB angelegt.
    public static func open(_ config: Config) throws -> IndexStore {
        let dir = (config.workDatabase as NSString).deletingLastPathComponent
        if config.workDatabase != defaultPath, !FileManager.default.fileExists(atPath: dir) {
            throw LocationError(tr("Der Ordner der Arbeits-Datenbank ist nicht erreichbar: \(dir) – ist das Laufwerk verbunden?"))
        }
        return try IndexStore(path: config.workDatabase)
    }

    // MARK: - Prüfen

    /// Prüft das Zusammenspiel aller Speicherorte; wirft bei unzulässigen Kombinationen.
    public static func validate(_ config: Config) throws {
        for s in config.sources {
            if let p = config.publishDirectory, isInside(p, s) {
                throw LocationError(tr("Publish-Ordner darf nicht im Quellordner liegen (Quellen bleiben unverändert): \(s)"))
            }
            if let b = config.backupDirectory, isInside(b, s) {
                throw LocationError(tr("Backup-Ordner darf nicht im Quellordner liegen (Quellen bleiben unverändert): \(s)"))
            }
            if let m = config.modelDirectory, isInside(m, s) {
                throw LocationError(tr("Das KI-Modell darf nicht im Quellordner liegen (Quellen bleiben unverändert): \(s)"))
            }
            if isInside(config.workDatabase, s) {
                throw LocationError(tr("Die Arbeits-Datenbank darf nicht im Quellordner liegen (Quellen bleiben unverändert): \(s)"))
            }
        }
        if let p = config.publishDirectory, isInside(config.workDatabase, p) {
            throw LocationError(tr("Die Arbeits-Datenbank darf nicht im Publish-Ordner liegen (dort liegen nur fertige Snapshots): \(p)"))
        }
    }

    /// Zusätzliche Regeln für einen neuen Speicherort der Arbeits-DB (WAL verträgt weder Sync-Dienste noch Netzlaufwerke).
    static func validateTarget(_ path: String, config: Config) throws {
        var c = config
        c.workDatabase = path
        try validate(c)
        let real = canonical(path)
        let home = canonical(NSHomeDirectory())
        let syncRoots = ["Library/CloudStorage", "Library/Mobile Documents", "Dropbox", "OneDrive", "Google Drive", "Proton Drive"]
        if syncRoots.contains(where: { isInside(real, home + "/" + $0) }) {
            throw LocationError(tr("Die Arbeits-Datenbank darf nicht in einem Sync-Ordner liegen (Gefahr von Beschädigung). Dafür ist der Publish-Ordner da."))
        }
        let existing = nearestExisting(URL(fileURLWithPath: path).deletingLastPathComponent())
        let parts = real.split(separator: "/")
        if parts.count > 2, parts[0] == "volumes", !FileManager.default.fileExists(atPath: "/Volumes/" + parts[1]) {
            throw LocationError(tr("Das Laufwerk ist nicht verbunden: \(path)"))
        }
        let v = try existing.resourceValues(forKeys: [.volumeIsLocalKey, .volumeIsReadOnlyKey])
        if v.volumeIsLocal == false { throw LocationError(tr("Die Arbeits-Datenbank darf nicht auf einem Netzlaufwerk liegen: \(path)")) }
        if v.volumeIsReadOnly == true { throw LocationError(tr("Das Ziellaufwerk ist schreibgeschützt: \(path)")) }
    }

    private static func nearestExisting(_ url: URL) -> URL {
        var u = url
        while !FileManager.default.fileExists(atPath: u.path), u.path != "/" { u.deleteLastPathComponent() }
        return u
    }

    /// Symlinks des existierenden Teils auflösen, Groß/Klein angleichen (APFS unterscheidet standardmäßig nicht).
    private static func canonical(_ path: String) -> String {
        let url = URL(fileURLWithPath: path).standardizedFileURL
        let base = nearestExisting(url)
        let rest = url.pathComponents.dropFirst(base.pathComponents.count)
        let real = Darwin.realpath(base.path, nil).map { p in defer { free(p) }; return String(cString: p) } ?? base.path
        return rest.reduce(real) { ($0 == "/" ? "" : $0) + "/" + $1 }.precomposedStringWithCanonicalMapping.lowercased()
    }

    static func isInside(_ path: String, _ dir: String) -> Bool {
        let p = canonical(path), d = canonical(dir)
        return p == d || p.hasPrefix(d == "/" ? d : d + "/")
    }

    // MARK: - Verschieben

    /// Verschiebt die Arbeits-DB nach `target` (Datei oder vorhandener Ordner). `store` ist danach geschlossen, sobald
    /// die Funktion erfolgreich war; bei einem Fehler bleibt er offen und die alte DB unverändert aktiv.
    public static func move(store: IndexStore, config: Config, to target: String,
                            configPath: String = Config.defaultPath) async throws -> MoveResult {
        let fm = FileManager.default
        let new = resolve(target)
        guard canonical(new) != canonical(store.path) else { throw LocationError(tr("Die Arbeits-Datenbank liegt bereits dort: \(new)")) }
        try validateTarget(new, config: config)
        try requireFree(new)
        let dir = (new as NSString).deletingLastPathComponent
        try fm.createDirectory(atPath: dir, withIntermediateDirectories: true)

        let lock = try WriterLock(path: new + ".lock")
        var keepLock = false
        defer { lock.release(); if !keepLock { try? fm.removeItem(atPath: new + ".lock") } }

        try await store.checkpoint()
        let size = Publisher.fileSize(store.path)
        if let free = try URL(fileURLWithPath: dir).resourceValues(forKeys: [.volumeAvailableCapacityKey]).volumeAvailableCapacity,
           Int64(free) < size + size / 10 {
            let f = { (b: Int64) in ByteCountFormatter.string(fromByteCount: b, countStyle: .file) }
            throw LocationError(tr("Zu wenig Platz am Ziel: \(f(size)) nötig, \(f(Int64(free))) frei"))
        }

        let tmp = dir + "/." + (new as NSString).lastPathComponent + ".tmp-" + UUID().uuidString.prefix(8)
        do {
            try await store.snapshot(to: tmp)
            try await verifyCopy(tmp, of: store)
            try syncToDisk(tmp)
            guard renamex_np(tmp, new, UInt32(RENAME_EXCL)) == 0 else {
                throw LocationError(tr("Umbenennen am Ziel fehlgeschlagen: \(String(cString: strerror(errno)))"))
            }
        } catch {
            try? fm.removeItem(atPath: tmp)
            throw error
        }
        var changed = config
        changed.workDatabase = new
        do { try changed.save(path: configPath) } catch {
            try? fm.removeItem(atPath: new)   // eigene, eben erzeugte Kopie; Original ist unverändert
            throw LocationError(tr("Konfiguration nicht speicherbar, Datenbank bleibt am alten Ort: \(error)"))
        }
        keepLock = true
        return MoveResult(config: changed, bytes: Publisher.fileSize(new), leftovers: await store.closeAndDelete())
    }

    private static func requireFree(_ path: String) throws {
        for p in [path, path + "-wal", path + "-shm"] where FileManager.default.fileExists(atPath: p) {
            throw LocationError(tr("Am Ziel gibt es bereits eine Datei, sie wird nicht überschrieben: \(p)"))
        }
    }

    private static func verifyCopy(_ copy: String, of store: IndexStore) async throws {
        let db = try Database(path: copy, mode: .readOnly)
        defer { db.close() }
        let integrity = try db.scalar("PRAGMA integrity_check").text
        guard integrity == "ok" else { throw LocationError(tr("Die Kopie ist fehlerhaft (\(integrity ?? tr("keine Antwort"))); Datenbank bleibt am alten Ort")) }
        let list = "SELECT name FROM sqlite_master WHERE type = 'table' AND name NOT LIKE 'sqlite_%' ORDER BY name"
        let tables = try await store.rows(list).compactMap { $0["name"].text }
        guard try db.query(list).compactMap({ $0["name"].text }) == tables else { throw LocationError(tr("Die Kopie ist unvollständig (Tabellen fehlen)")) }
        for t in tables {
            let sql = "SELECT count(*) AS n FROM \"\(t)\""
            guard try await store.rows(sql).first?["n"].int == db.query(sql).first?["n"].int else {
                throw LocationError(tr("Die Kopie ist unvollständig (Tabelle \(t)); Datenbank bleibt am alten Ort"))
            }
        }
    }

    static func syncToDisk(_ path: String) throws {
        let fd = Darwin.open(path, O_RDONLY)
        guard fd >= 0 else { throw LocationError(tr("Kopie nicht lesbar: \(path)")) }
        defer { Darwin.close(fd) }
        guard fcntl(fd, F_FULLFSYNC) == 0 || fsync(fd) == 0 else {
            throw LocationError(tr("Kopie nicht sicher schreibbar: \(String(cString: strerror(errno)))"))
        }
    }

    // MARK: - Wechseln

    /// Stellt auf eine andere vorhandene (oder mit `create` neue, leere) Arbeits-DB um. Die bisherige Datei bleibt liegen.
    public static func use(_ target: String, config: Config, create: Bool = false,
                           configPath: String = Config.defaultPath) async throws -> Config {
        let new = resolve(target)
        try validateTarget(new, config: config)
        if create {
            try requireFree(new)
            try FileManager.default.createDirectory(atPath: (new as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
            try await IndexStore(path: new).close()
        } else {
            guard FileManager.default.fileExists(atPath: new) else { throw LocationError(tr("Datei nicht gefunden: \(new)")) }
            try requireScreentoolDatabase(new)
        }
        var changed = config
        changed.workDatabase = new
        try changed.save(path: configPath)
        return changed
    }

    private static func requireScreentoolDatabase(_ path: String) throws {
        let version: Int?, variant: String?
        do {
            let db = try Database(path: path, mode: .readOnly)
            defer { db.close() }
            version = try db.scalar("SELECT value FROM meta WHERE key = 'schema_version'").text.flatMap { Int($0) }
            variant = try db.scalar("SELECT value FROM meta WHERE key = 'variant'").text
        } catch { throw LocationError(tr("Keine screentool-Datenbank: \(path) (\(error))")) }
        guard let version else { throw LocationError(tr("Keine screentool-Datenbank: \(path)")) }
        guard version <= Schema.currentVersion else {
            throw LocationError(tr("Die Datenbank stammt aus einer neueren screentool-Version (Schema \(version)): \(path)"))
        }
        guard variant != "lite" else {
            throw LocationError(tr("Das ist eine Lite-Fassung ohne lesbare Vorschauen; bitte screentool.sqlite oder ein Backup verwenden: \(path)"))
        }
    }
}
