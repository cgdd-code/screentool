import Foundation

/// Vollständigkeit einer Analyse-Stufe, geprüft an den tatsächlich gespeicherten Ergebnissen (nicht nur am Status).
public struct StageCompleteness: Sendable, Equatable {
    public var total = 0, complete = 0, failed = 0
    /// Nur `vlm`: Beschreibung vorhanden, aber nicht in allen eingestellten Sprachen (Teilmenge von `open`).
    public var languageMissing = 0
    public var open: Int { total - complete - failed }
    public var missing: Int { total - complete }
}

extension IndexStore {
    static let crashNote = "Verarbeitung unterbrochen"
    static let maxCrashes = 3

    private static func hasResult(_ stage: Stage, languages: [String]) -> (sql: String, params: [SQLBindable]) {
        switch stage {
        case .ocr: return ("EXISTS (SELECT 1 FROM ocr_result r WHERE r.image_id = i.id)", [])
        case .labels: return ("EXISTS (SELECT 1 FROM ai_result r WHERE r.image_id = i.id AND r.kind = 'labels')", [])
        case .os: return ("i.os IS NOT NULL", [])
        case .vlm:
            let one = "EXISTS (SELECT 1 FROM ai_result r WHERE r.image_id = i.id AND r.kind = 'vlm' AND r.language = ?)"
            return ("(" + languages.map { _ in one }.joined(separator: " AND ") + ")", languages)
        }
    }

    /// Alle Stufen in einem Zug gelesen, damit die Zahlen auch während eines Laufs zusammenpassen.
    public func completeness(languages: [String]) throws -> [Stage: StageCompleteness] {
        try Dictionary(uniqueKeysWithValues: Stage.allCases.map { ($0, try completeness($0, languages: languages)) })
    }

    public func completeness(_ stage: Stage, languages: [String]) throws -> StageCompleteness {
        let has = Self.hasResult(stage, languages: languages)
        let r = try db.query("""
            SELECT count(*) AS total, coalesce(sum(ok AND status = 'done'), 0) AS complete, coalesce(sum(status = 'error'), 0) AS failed,
                   coalesce(sum(status = 'done' AND NOT ok AND partial), 0) AS partial
            FROM (SELECT \(has.sql) AS ok, coalesce(p.status, 'pending') AS status,
                         EXISTS (SELECT 1 FROM ai_result a WHERE a.image_id = i.id AND a.kind = 'vlm') AS partial
                  FROM image i LEFT JOIN pipeline_state p ON p.image_id = i.id AND p.stage = ?)
            """, has.params + [stage.rawValue]).first
        return StageCompleteness(total: Int(r?["total"].int ?? 0), complete: Int(r?["complete"].int ?? 0), failed: Int(r?["failed"].int ?? 0),
                                 languageMissing: stage == .vlm ? Int(r?["partial"].int ?? 0) : 0)
    }

    /// Plant alle unvollständigen Bilder einer Stufe neu ein: fehlgeschlagene, solche ohne Ergebnis und ohne Statuseintrag.
    /// Vorhandene Ergebnisse bleiben bestehen, bis neue gespeichert sind.
    @discardableResult
    public func requeueIncomplete(_ stage: Stage, languages: [String]) throws -> Int {
        let has = Self.hasResult(stage, languages: languages)
        return try db.transaction {
            let now = ISOTime.now()
            let added = try db.run("""
                INSERT INTO pipeline_state(image_id, stage, status, updated_at) SELECT i.id, ?, 'pending', ? FROM image i
                WHERE NOT EXISTS (SELECT 1 FROM pipeline_state p WHERE p.image_id = i.id AND p.stage = ?)
                """, stage.rawValue, now, stage.rawValue)
            let reset = try db.run("""
                UPDATE pipeline_state SET status = 'pending', attempts = 0, last_error = NULL, updated_at = ?
                WHERE stage = ? AND status <> 'pending'
                  AND (status = 'error' OR image_id IN (SELECT i.id FROM image i WHERE NOT \(has.sql)))
                """, [now, stage.rawValue] + has.params)
            return added + reset
        }
    }

    // MARK: - Schutz vor Abstürzen

    /// Merkt den Beginn der Verarbeitung, damit ein Bild, das sti zum Absturz bringt, nicht jeden Lauf aufs Neue blockiert.
    public func beginAttempt(_ stage: Stage, imageID: Int64) throws {
        try db.run("UPDATE pipeline_state SET attempts = attempts + 1, last_error = ? WHERE image_id = ? AND stage = ? AND status = 'pending'",
                   Self.crashNote, imageID, stage.rawValue)
    }

    /// Verarbeitung auf Wunsch abgebrochen: zählt nicht als Versuch.
    public func releaseAttempt(_ stage: Stage, imageID: Int64) throws {
        try db.run("UPDATE pipeline_state SET attempts = max(attempts - 1, 0), last_error = NULL WHERE image_id = ? AND stage = ? AND status = 'pending'",
                   imageID, stage.rawValue)
    }

    /// Kennzeichnet einen laufenden Auftrag; bleibt die Marke stehen, wurde sti mittendrin beendet.
    public func beginJob() throws {
        try db.run("INSERT INTO meta(key,value) VALUES('active_job',?) ON CONFLICT(key) DO UPDATE SET value = excluded.value", ISOTime.now())
        try db.execute("PRAGMA wal_checkpoint(PASSIVE)")   // Marke sicher auf die Platte: Sie soll gerade einen Stromausfall überstehen
    }
    public func endJob() throws { try db.run("DELETE FROM meta WHERE key IN ('active_job', 'auto_resumes')") }

    /// Zählt automatische Fortsetzungen; `endJob` setzt zurück. Vor `beginJob` aufrufen.
    public func noteAutoResume() throws {
        try db.run("INSERT INTO meta(key,value) VALUES('auto_resumes','1') ON CONFLICT(key) DO UPDATE SET value = CAST(value AS INTEGER) + 1")
    }

    /// Nach dem Öffnen (exklusive Sperre: es läuft sicher kein anderer Auftrag). Gibt den Beginn eines abgestürzten Auftrags zurück.
    static func recover(_ db: Database) throws -> String? {
        try db.transaction {
            let now = ISOTime.now()
            let job = try db.scalar("SELECT value FROM meta WHERE key = 'active_job'").text
            try db.run("DELETE FROM meta WHERE key = 'active_job'")
            try db.run("UPDATE index_run SET status = 'interrupted', finished_at = ?, notes = 'sti wurde während des Laufs beendet' WHERE status = 'running'", now)
            try db.run("UPDATE pipeline_state SET status = 'error', last_error = ?, updated_at = ? WHERE status = 'pending' AND attempts >= ?",
                       tr("sti wurde \(maxCrashes)-mal während der Verarbeitung dieses Bildes beendet"), now, maxCrashes)
            return job
        }
    }
}
