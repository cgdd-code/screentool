import Foundation

/// Konsistenzprüfungen der Datenbank (für `sti-cli verify` und Tests).
public enum Verifier {
    public static func verify(store: IndexStore) async throws -> [String] {
        var problems: [String] = []
        let integrity = try await store.rows("PRAGMA integrity_check").first?.values.first?.text
        if integrity != "ok" { problems.append(tr("integrity_check: \(integrity ?? "nil")")) }
        let fk = try await store.rows("PRAGMA foreign_key_check")
        if !fk.isEmpty { problems.append(tr("\(fk.count) Fremdschlüssel-Verletzungen")) }
        func count(_ sql: String) async throws -> Int { Int(try await store.rows(sql).first?.values.first?.int ?? 0) }
        let checks: [(String, String)] = [
            ("SELECT count(*) FROM image i WHERE NOT EXISTS (SELECT 1 FROM preview p WHERE p.image_id = i.id AND p.kind = 'thumb')", tr("Bilder ohne Thumbnail")),
            ("SELECT count(*) FROM image i WHERE NOT EXISTS (SELECT 1 FROM preview p WHERE p.image_id = i.id AND p.kind = 'readable')", tr("Bilder ohne lesbare Vorschau")),
            ("SELECT count(*) FROM image i WHERE NOT EXISTS (SELECT 1 FROM file_location f WHERE f.image_id = i.id)", tr("Bilder ohne Dateiort")),
            ("SELECT count(*) FROM image i WHERE NOT EXISTS (SELECT 1 FROM search_fts s WHERE s.rowid = i.id)", tr("Bilder ohne Suchindex")),
            ("SELECT count(*) FROM search_fts s WHERE NOT EXISTS (SELECT 1 FROM image i WHERE i.id = s.rowid)", tr("verwaiste Suchindex-Einträge")),
            ("SELECT count(*) FROM (SELECT image_id FROM ocr_result WHERE is_primary = 1 GROUP BY image_id HAVING count(*) > 1)", tr("Bilder mit mehreren primären OCR-Ergebnissen")),
            ("SELECT count(*) FROM pipeline_state p WHERE stage = 'ocr' AND status = 'done' AND NOT EXISTS (SELECT 1 FROM ocr_result r WHERE r.image_id = p.image_id)", tr("Bilder als OCR-fertig markiert, aber ohne Ergebnis (sti-cli resume)")),
            ("SELECT count(*) FROM pipeline_state p WHERE stage = 'vlm' AND status = 'done' AND NOT EXISTS (SELECT 1 FROM ai_result r WHERE r.image_id = p.image_id AND r.kind = 'vlm')", tr("Bilder als KI-fertig markiert, aber ohne Beschreibung (sti-cli resume)")),
            ("SELECT count(*) FROM image WHERE length(sha256) <> 64", tr("ungültige SHA-256-Werte")),
        ]
        for (sql, label) in checks {
            let n = try await count(sql)
            if n > 0 { problems.append("\(n) \(label)") }
        }
        return problems
    }
}
