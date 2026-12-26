import Foundation

/// Ein indizierter Screenshot, dessen Datei in keinem Quellordner mehr liegt (gelöscht, hinausverschoben oder überschrieben).
public struct DeletedImage: Identifiable, Sendable, Hashable {
    public var id: Int64
    /// Letzter bekannter Ort.
    public var path: String
    public var goneAt: String?
    public var byteSize: Int64
    public var filename: String { (path as NSString).lastPathComponent }
    public var folder: String { (path as NSString).deletingLastPathComponent }
}

public struct DeletedReport: Sendable {
    /// Zuletzt verschwundene zuerst.
    public var images: [DeletedImage] = []
    /// Als verschwunden geführt, aber dort liegt wieder eine Datei: nicht aufgeführt, erst neu indizieren.
    public var returned = 0
    /// Zustand nicht prüfbar (z. B. fehlende Rechte): nicht aufgeführt.
    public var unreadable = 0
}

/// Findet Einträge ohne Datei und entfernt sie auf Wunsch aus der Datenbank. Dateien werden nur abgefragt, nie verändert.
public enum Deleted {
    /// Grundlage ist der letzte Lauf: Fehlt ein ganzes Laufwerk, hat er nichts als verschwunden markiert. Zusätzlich wird jeder bekannte Ort jetzt geprüft.
    public static func find(store: IndexStore) async throws -> DeletedReport {
        let rows = try await store.rows("""
            SELECT i.id, i.byte_size, f.abs_path, f.gone_at,
                   EXISTS (SELECT 1 FROM file_location o WHERE o.abs_path = f.abs_path AND o.is_current = 1) AS replaced
            FROM image i JOIN file_location f ON f.image_id = i.id
            WHERE NOT EXISTS (SELECT 1 FROM file_location c WHERE c.image_id = i.id AND c.is_current = 1)
            ORDER BY i.id, f.gone_at DESC, f.last_seen_at DESC
            """)
        var report = DeletedReport()
        var i = 0
        while i < rows.count {
            let id = rows[i]["id"].int!, first = rows[i]
            var back = false, unclear = false
            while i < rows.count, rows[i]["id"].int == id {
                // Liegt dort inzwischen ein anderes bekanntes Bild, ist dieser Inhalt trotzdem weg.
                if rows[i]["replaced"].int == 0 {
                    var st = Darwin.stat()
                    if lstat(rows[i]["abs_path"].text ?? "", &st) == 0 { back = true } else if errno != ENOENT && errno != ENOTDIR { unclear = true }
                }
                i += 1
            }
            if back { report.returned += 1 } else if unclear { report.unreadable += 1 } else {
                report.images.append(.init(id: id, path: first["abs_path"].text ?? "", goneAt: first["gone_at"].text, byteSize: first["byte_size"].int ?? 0))
            }
        }
        report.images.sort { ($0.goneAt ?? "", $0.id) > ($1.goneAt ?? "", $1.id) }
        return report
    }

    /// Löscht die Einträge endgültig aus der Arbeits-Datenbank. Ist eine Datei inzwischen wieder da, bleibt ihr Eintrag. Gibt die Zahl der gelöschten zurück.
    @discardableResult
    public static func remove(store: IndexStore, ids: Set<Int64>) async throws -> Int {
        let still = try await find(store: store).images.map(\.id).filter(ids.contains)
        return try await store.forget(still)
    }
}

extension IndexStore {
    func forget(_ ids: [Int64]) throws -> Int {
        // Gelöschter Text soll auch nicht in freien Seiten der Datei stehen bleiben.
        let before = try db.scalar("PRAGMA secure_delete").int ?? 0
        try db.execute("PRAGMA secure_delete = ON")
        defer { try? db.execute("PRAGMA secure_delete = \(before)") }
        let removed = try db.transaction {
            let now = ISOTime.now()
            var n = 0
            for id in ids {
                guard try db.scalar("SELECT 1 FROM image WHERE id = ? AND NOT EXISTS (SELECT 1 FROM file_location WHERE image_id = image.id AND is_current = 1)", id).int == 1 else { continue }
                // Pakete mit diesem Bild ersetzen, sonst bliebe seine Vorschau auf S3 liegen.
                try retirePacks("SELECT DISTINCT pack_id FROM pack_item WHERE image_id = \(id)", now)
                try db.run("DELETE FROM search_fts WHERE rowid = ?", id)
                try db.run("DELETE FROM search_trigram WHERE rowid = ?", id)
                try db.run("DELETE FROM image WHERE id = ?", id)   // alles Übrige hängt per ON DELETE CASCADE daran
                n += 1
            }
            guard n > 0 else { return 0 }
            try db.run("DELETE FROM tag WHERE NOT EXISTS (SELECT 1 FROM image_tag WHERE tag_id = tag.id)")
            try bumpRevision()
            return n
        }
        if removed > 0 {
            // FTS5 merkt Löschungen nur vor; erst das Zusammenführen entfernt die Wörter auch aus Index und Kopien.
            for t in ["search_fts", "search_trigram"] { try db.run("INSERT INTO \(t)(\(t)) VALUES('optimize')") }
            try checkpoint()
        }
        return removed
    }
}
