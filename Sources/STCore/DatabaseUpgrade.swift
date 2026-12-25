import Foundation

/// Die Datenbank stammt aus einer älteren Version. Geändert ist noch nichts; `DatabaseUpgrade.run` hebt sie nach Zustimmung an.
public struct UpgradeRequired: Error, CustomStringConvertible, Sendable, Equatable {
    public let path: String
    public let from: Int, to: Int
    /// Was jede fehlende Version bringt, für die Rückfrage.
    public let changes: [String]
    public var description: String { tr("Die Datenbank stammt aus einer älteren Version von screentool (Schema v\(from), aktuell ist v\(to)) und muss vor der Nutzung aktualisiert werden: \(path)") }
}

/// Hebt eine vorhandene Arbeits-DB auf das aktuelle Schema (ADR 0007).
/// Grundsatz: erst eine geprüfte Sicherungskopie, dann alle Schritte in einer Transaktion. Scheitert etwas, bleibt die Datenbank, wie sie war.
public enum DatabaseUpgrade {
    public struct Result: Sendable {
        public var from: Int, to: Int
        /// Kopie des alten Stands neben der Datenbank; sti löscht sie nie.
        public var backup: String
    }

    /// In diesen Tabellen darf ein Upgrade keine Zeilen verlieren.
    static let protected = ["image", "file_location", "preview", "ocr_result", "ai_result", "tag", "image_tag", "image_meta", "index_run"]

    @discardableResult
    public static func run(path: String, migrations: [String] = Schema.migrations) throws -> Result {
        let fm = FileManager.default
        guard fm.fileExists(atPath: path) else { throw LocationError(tr("Datei nicht gefunden: \(path)")) }
        let lock = try WriterLock(path: path + ".lock")
        defer { lock.release() }
        let db = try Database(path: path)
        defer { db.close() }
        let from = try Schema.version(db, newest: migrations.count)
        guard from > 0, from < migrations.count else { throw LocationError(tr("Die Datenbank ist bereits aktuell: \(path)")) }
        guard try db.scalar("PRAGMA quick_check").text == "ok" else { throw LocationError(tr("Die Datenbank ist beschädigt und wird deshalb nicht aktualisiert. Bitte ein Backup verwenden: \(path)")) }

        let size = Publisher.fileSize(path) + Publisher.fileSize(path + "-wal"), dir = (path as NSString).deletingLastPathComponent
        if let free = try URL(fileURLWithPath: dir).resourceValues(forKeys: [.volumeAvailableCapacityKey]).volumeAvailableCapacity, Int64(free) < 2 * size + 20_000_000 {
            let f = { (b: Int64) in ByteCountFormatter.string(fromByteCount: b, countStyle: .file) }
            throw LocationError(tr("Zu wenig Platz für Sicherungskopie und Aktualisierung: \(f(2 * size + 20_000_000)) nötig, \(f(Int64(free))) frei. Es wurde nichts geändert."))
        }
        let backup = try safetyCopy(db, path: path, version: from)
        do {
            try Schema.apply(db, from: from, migrations: migrations)
        } catch {
            // Zurückgerollt: Die Kopie wäre nur ein Duplikat. Bei jedem Zweifel bleibt sie liegen.
            if (try? Schema.version(db, newest: migrations.count)) == from, (try? db.scalar("PRAGMA quick_check").text) == "ok" {
                try? fm.removeItem(atPath: backup)
                throw LocationError(tr("Aktualisierung fehlgeschlagen, die Datenbank ist unverändert: \(error)"))
            }
            throw LocationError(tr("Aktualisierung fehlgeschlagen: \(error). Der alte Stand liegt hier: \(backup)"))
        }
        return Result(from: from, to: migrations.count, backup: backup)
    }

    private static func safetyCopy(_ db: Database, path: String, version: Int) throws -> String {
        let fm = FileManager.default, stem = (path as NSString).deletingPathExtension
        let target = "\(stem)-vor-upgrade-v\(version)-\(Publisher.backupStamp())-\(UUID().uuidString.prefix(4).lowercased()).sqlite", tmp = target + ".tmp"
        do {
            try db.run("VACUUM INTO ?", tmp)
            try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: tmp)
            let copy = try Database(path: tmp, mode: .readOnly)
            defer { copy.close() }
            guard try copy.scalar("PRAGMA integrity_check").text == "ok", try counts(copy) == counts(db) else { throw LocationError(tr("Die Kopie ist unvollständig")) }
            try WorkDatabase.syncToDisk(tmp)
            guard renamex_np(tmp, target, UInt32(RENAME_EXCL)) == 0 else { throw LocationError(String(cString: strerror(errno))) }
        } catch {
            try? fm.removeItem(atPath: tmp)
            throw LocationError(tr("Sicherungskopie nicht möglich, es wurde nichts geändert: \(error)"))
        }
        return target
    }

    /// Zeilenzahl der geschützten Tabellen, soweit vorhanden.
    static func counts(_ db: Database) throws -> [String: Int64] {
        var out: [String: Int64] = [:]
        for t in protected where try db.scalar("SELECT count(*) FROM sqlite_master WHERE type = 'table' AND name = ?", t).int == 1 { out[t] = try db.scalar("SELECT count(*) FROM \(t)").int }
        return out
    }
}
