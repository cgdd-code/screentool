import Foundation

/// Schreibender Zugriff auf die Arbeits-Datenbank. Ein Actor serialisiert alle Schreibvorgänge;
/// rechenintensive Arbeit (Hash, Vorschau, OCR, KI) findet außerhalb parallel statt.
public actor IndexStore {
    public nonisolated let path: String
    let db: Database
    private let lock: WriterLock
    /// Beginn eines Auftrags, der beim letzten Mal nicht ordentlich beendet wurde (Absturz, Stromausfall, „Sofort beenden“).
    public nonisolated let interruptedJob: String?
    /// So oft wurde dieser Auftrag schon automatisch fortgesetzt, ohne fertig zu werden.
    public nonisolated let autoResumes: Int

    /// Öffnet (oder erzeugt) die Arbeits-DB im WAL-Modus und sperrt sie exklusiv für diesen Prozess.
    /// Wirft `UpgradeRequired`, wenn sie aus einer älteren Version stammt.
    public init(path: String) throws {
        self.path = path
        try FileManager.default.createDirectory(atPath: (path as NSString).deletingLastPathComponent,
                                                withIntermediateDirectories: true)
        lock = try WriterLock(path: path + ".lock")
        db = try Database(path: path)
        try Schema.prepare(db, path: path)   // zuerst: Eine ältere Datenbank bleibt bis zur Zustimmung unberührt
        try db.execute("PRAGMA journal_mode = WAL")
        try db.execute("PRAGMA synchronous = NORMAL")
        autoResumes = try db.scalar("SELECT value FROM meta WHERE key = 'auto_resumes'").text.flatMap { Int($0) } ?? 0
        interruptedJob = try Self.recover(db)
        try Self.updateEntities(db)
    }

    /// Trägt Domains und E-Mail-Adressen für vorhandene OCR-Texte nach (neue Spalten oder geänderte Regeln).
    private static func updateEntities(_ db: Database) throws {
        guard try db.scalar("SELECT value FROM meta WHERE key = 'entities_version'").text != TextEntities.version else { return }
        try db.transaction {
            for r in try db.query("SELECT id, ocr_text FROM v_image WHERE ocr_text IS NOT NULL") {
                try saveEntities(db, r["ocr_text"].text ?? "", imageID: r["id"].int!)
            }
            try db.run("INSERT INTO meta(key,value) VALUES('entities_version',?) ON CONFLICT(key) DO UPDATE SET value = excluded.value", TextEntities.version)
        }
    }

    private static func saveEntities(_ db: Database, _ text: String, imageID: Int64) throws {
        try db.run("UPDATE image SET fqdns = ?, emails = ? WHERE id = ?", TextEntities.fqdns(in: text).joined(separator: ", "),
                   TextEntities.emails(in: text).joined(separator: ", "), imageID)
    }

    // MARK: - Scan / Dateiorte

    public func knownLocation(absPath: String) throws -> KnownLocation? {
        let rows = try db.query("""
            SELECT id, image_id, fs_size, fs_modified_at, is_current FROM file_location
            WHERE abs_path = ? ORDER BY is_current DESC, last_seen_at DESC LIMIT 1
            """, absPath)
        guard let r = rows.first else { return nil }
        return KnownLocation(locationID: r["id"].int!, imageID: r["image_id"].int!, size: r["fs_size"].int,
                             modifiedAt: r["fs_modified_at"].text, isCurrent: r["is_current"].int == 1)
    }

    /// Datei unverändert gesehen: nur `last_seen_at` aktualisieren.
    public func touch(locationID: Int64, at now: String) throws {
        if try db.scalar("SELECT is_current FROM file_location WHERE id = ?", locationID).int == 0 { try bumpRevision() }
        try db.run("UPDATE file_location SET last_seen_at = ?, is_current = 1, gone_at = NULL WHERE id = ?", now, locationID)
    }

    public func imageID(sha256: String) throws -> Int64? {
        try db.scalar("SELECT id FROM image WHERE sha256 = ?", sha256).int
    }

    /// Ordnet einen Dateiort einem bekannten Bild zu (Verschiebung, Umbenennung, Kopie oder Rückkehr).
    /// Gibt `true` zurück, wenn es ein neuer Ort für das Bild ist (= Verschiebung/Umbenennung/Kopie).
    @discardableResult
    public func attach(location loc: FileLocationInfo, to imageID: Int64, at now: String) throws -> Bool {
        try db.transaction {
            try retireOtherImages(atPath: loc.absPath, except: imageID, now: now)
            let existing = try db.scalar("SELECT id FROM file_location WHERE image_id = ? AND abs_path = ?", imageID, loc.absPath).int
            if let existing {
                try db.run("""
                    UPDATE file_location SET last_seen_at = ?, is_current = 1, gone_at = NULL,
                        fs_created_at = ?, fs_modified_at = ?, fs_size = ?, fs_file_id = ?, source_root = ?, rel_path = ?
                    WHERE id = ?
                    """, now, loc.createdAt, loc.modifiedAt, loc.size, loc.fileID, loc.sourceRoot, loc.relPath, existing)
                try bumpRevision()
                return false
            }
            try insertLocation(loc, imageID: imageID, now: now)
            try refreshSearch(imageID: imageID)
            return true
        }
    }

    /// Legt ein neues Bild inkl. Ort, Metadaten und Vorschauen an und markiert alle Analyse-Stufen als offen.
    /// Existiert der Hash bereits (z. B. parallel verarbeitete Kopie), wird nur der Ort angehängt.
    /// Rückgabe: (Bild-ID, neu angelegt?)
    public func insert(image img: NewImage, location loc: FileLocationInfo, at now: String) throws -> (id: Int64, created: Bool) {
        if let existing = try imageID(sha256: img.sha256) {
            try attach(location: loc, to: existing, at: now)
            return (existing, false)
        }
        return try db.transaction {
            try db.run("""
                INSERT INTO image(sha256, byte_size, uti, width, height, dhash, captured_at, captured_at_source,
                                  first_indexed_at, updated_at)
                VALUES(?,?,?,?,?,?,?,?,?,?)
                """, img.sha256, img.byteSize, img.uti, img.width, img.height, img.dhash, img.capturedAt,
                       img.capturedAtSource, now, now)
            let id = db.lastInsertRowID
            try retireOtherImages(atPath: loc.absPath, except: id, now: now)
            try insertLocation(loc, imageID: id, now: now)
            for m in img.meta {
                try db.run("INSERT OR REPLACE INTO image_meta(image_id, namespace, key, value) VALUES(?,?,?,?)",
                           id, m.namespace, m.key, m.value)
            }
            for p in img.previews {
                try db.run("""
                    INSERT OR REPLACE INTO preview(image_id, kind, mime, width, height, byte_size, data, created_at)
                    VALUES(?,?,?,?,?,?,?,?)
                    """, id, p.kind, p.mime, p.width, p.height, p.data.count, p.data, now)
            }
            for s in Stage.allCases {
                try db.run("INSERT INTO pipeline_state(image_id, stage, status, updated_at) VALUES(?,?, 'pending', ?)",
                           id, s.rawValue, now)
            }
            try refreshSearch(imageID: id)
            return (id, true)
        }
    }

    private func insertLocation(_ loc: FileLocationInfo, imageID: Int64, now: String) throws {
        try db.run("""
            INSERT INTO file_location(image_id, source_root, rel_path, abs_path, filename, extension, fs_created_at,
                                      fs_modified_at, fs_size, fs_file_id, first_seen_at, last_seen_at, is_current, extra_json)
            VALUES(?,?,?,?,?,?,?,?,?,?,?,?,1,?)
            """, imageID, loc.sourceRoot, loc.relPath, loc.absPath, loc.filename, loc.fileExtension, loc.createdAt,
                   loc.modifiedAt, loc.size, loc.fileID, now, now, loc.extraJSON)
    }

    /// Wurde eine Datei an einem Pfad durch anderen Inhalt ersetzt, gilt der alte Ort als verschwunden.
    private func retireOtherImages(atPath path: String, except imageID: Int64, now: String) throws {
        try db.run("UPDATE file_location SET is_current = 0, gone_at = ? WHERE abs_path = ? AND image_id <> ? AND is_current = 1",
                   now, path, imageID)
    }

    /// Markiert alle aktuellen Orte unter `sourceRoot`, die in diesem Lauf nicht gesehen wurden, als verschwunden.
    public func markGone(sourceRoot: String, seenPaths: [String], at now: String) throws -> Int {
        try db.transaction {
            try db.execute("CREATE TEMP TABLE IF NOT EXISTS seen_path(path TEXT PRIMARY KEY); DELETE FROM seen_path;")
            for p in seenPaths { try db.run("INSERT OR IGNORE INTO seen_path(path) VALUES(?)", p) }
            let n = try db.run("""
                UPDATE file_location SET is_current = 0, gone_at = ?
                WHERE source_root = ? AND is_current = 1 AND abs_path NOT IN (SELECT path FROM seen_path)
                """, now, sourceRoot)
            try db.execute("DELETE FROM seen_path")
            if n > 0 { try bumpRevision() }
            return n
        }
    }

    public func currentLocationCount(sourceRoot: String) throws -> Int {
        Int(try db.scalar("SELECT count(*) FROM file_location WHERE source_root = ? AND is_current = 1", sourceRoot).int ?? 0)
    }

    // MARK: - Pipeline

    public func pending(stage: Stage, limit: Int, includeErrors: Bool = false) throws -> [PendingItem] {
        let statuses = includeErrors ? "('pending','error')" : "('pending')"
        let rows = try db.query("""
            SELECT ps.image_id,
                   (SELECT abs_path FROM file_location fl WHERE fl.image_id = ps.image_id AND fl.is_current = 1
                    ORDER BY last_seen_at DESC LIMIT 1) AS abs_path
            FROM pipeline_state ps
            WHERE ps.stage = ? AND ps.status IN \(statuses)
            ORDER BY ps.image_id LIMIT ?
            """, stage.rawValue, limit)
        return rows.map { PendingItem(imageID: $0["image_id"].int!, absPath: $0["abs_path"].text) }
    }

    public func pendingCount(stage: Stage) throws -> Int {
        Int(try db.scalar("SELECT count(*) FROM pipeline_state WHERE stage = ? AND status = 'pending'", stage.rawValue).int ?? 0)
    }

    /// Schreibt das Ergebnis einer Stufe. Der Versuch wurde in `beginAttempt` schon gezählt.
    public func setStage(_ stage: Stage, imageID: Int64, status: String, error: String? = nil, engineVersion: String? = nil) throws {
        try db.run("""
            INSERT INTO pipeline_state(image_id, stage, status, attempts, last_error, engine_version, updated_at)
            VALUES(?,?,?,1,?,?,?)
            ON CONFLICT(image_id, stage) DO UPDATE SET status = excluded.status, attempts = max(attempts, 1),
                last_error = excluded.last_error,
                engine_version = coalesce(excluded.engine_version, engine_version), updated_at = excluded.updated_at
            """, imageID, stage.rawValue, status, error, engineVersion, ISOTime.now())
    }

    /// Setzt eine Stufe für alle (oder eine Auswahl) Bilder zurück, z. B. nach Modellwechsel.
    public func resetStage(_ stage: Stage) throws -> Int {
        try db.run("UPDATE pipeline_state SET status = 'pending', attempts = 0, last_error = NULL, engine_version = NULL, updated_at = ? WHERE stage = ?",
                   ISOTime.now(), stage.rawValue)
    }

    public func thumbnail(imageID: Int64) throws -> Data? {
        try db.scalar("SELECT data FROM preview WHERE image_id = ? AND kind = 'thumb'", imageID).blob
    }

    public func readablePreview(imageID: Int64) throws -> Data? {
        try db.scalar("SELECT data FROM preview WHERE image_id = ? AND kind = 'readable'", imageID).blob
    }

    public func ocr(imageID: Int64) throws -> (text: String?, blocksJSON: String?) {
        let r = try db.query("SELECT text, blocks_json FROM ocr_result WHERE image_id = ? ORDER BY is_primary DESC, created_at DESC LIMIT 1", imageID).first
        return (r?["text"].text, r?["blocks_json"].text)
    }

    public func categories() throws -> [(key: String, de: String, en: String)] {
        try db.query("SELECT key, label_de, label_en FROM category ORDER BY sort_order").map {
            ($0["key"].text!, $0["label_de"].text!, $0["label_en"].text!)
        }
    }

    public func saveOCR(_ r: OCRResult, imageID: Int64, primary: Bool = true) throws {
        try db.transaction {
            let now = ISOTime.now()
            if primary { try db.run("UPDATE ocr_result SET is_primary = 0 WHERE image_id = ?", imageID) }
            try db.run("""
                INSERT INTO ocr_result(image_id, engine, engine_version, languages, text, mean_confidence, blocks_json,
                                       duration_ms, is_primary, created_at)
                VALUES(?,?,?,?,?,?,?,?,?,?)
                ON CONFLICT(image_id, engine, engine_version) DO UPDATE SET text = excluded.text,
                    languages = excluded.languages, mean_confidence = excluded.mean_confidence,
                    blocks_json = excluded.blocks_json, duration_ms = excluded.duration_ms,
                    is_primary = excluded.is_primary, created_at = excluded.created_at
                """, imageID, r.engine, r.engineVersion, r.languages.joined(separator: ","), r.text, r.meanConfidence,
                       r.blocksJSON, r.durationMs, primary, now)
            if primary { try Self.saveEntities(db, r.text, imageID: imageID) }
            try setStage(.ocr, imageID: imageID, status: "done", engineVersion: "\(r.engine)@\(r.engineVersion)")
            try refreshSearch(imageID: imageID)
        }
    }

    public func saveLabels(_ r: LabelResult, imageID: Int64) throws {
        try db.transaction {
            let now = ISOTime.now()
            try db.run("DELETE FROM ai_result WHERE image_id = ? AND kind = 'labels'", imageID)
            let json = "[" + r.labels.map { "{\"label\":\(jsonString($0.name)),\"confidence\":\(String(format: "%.3f", $0.confidence))}" }
                .joined(separator: ",") + "]"
            try db.run("""
                INSERT INTO ai_result(image_id, kind, model, model_version, raw_json, duration_ms, is_primary, created_at)
                VALUES(?, 'labels', ?, ?, ?, ?, 1, ?)
                """, imageID, r.model, r.modelVersion, json, r.durationMs, now)
            try db.run("DELETE FROM image_tag WHERE image_id = ? AND source = 'vision'", imageID)
            for l in r.labels { try addTag(l.name, imageID: imageID, source: "vision", confidence: l.confidence) }
            try setStage(.labels, imageID: imageID, status: "done", engineVersion: "\(r.model)@\(r.modelVersion)")
            try refreshSearch(imageID: imageID)
        }
    }

    /// `os` leer = nichts erkennbar. Quelle: `ai` (Bildinhalt) oder `metadata` (Dateiname/Metadaten).
    public func saveOS(_ os: String, source: String?, engineVersion: String, imageID: Int64) throws {
        try db.transaction {
            try db.run("UPDATE image SET os = ?, os_source = ? WHERE id = ?", os, source, imageID)
            try setStage(.os, imageID: imageID, status: "done", engineVersion: engineVersion)
            try refreshSearch(imageID: imageID)
        }
    }

    public func osHint(imageID: Int64) throws -> String? {
        OSHint.guess(filenames: try db.query("SELECT filename FROM file_location WHERE image_id = ? ORDER BY first_seen_at, id", imageID).compactMap { $0["filename"].text },
                     meta: try db.query("SELECT namespace, key, value FROM image_meta WHERE image_id = ?", imageID).map {
                         ($0["namespace"].text ?? "", $0["key"].text ?? "", $0["value"].text ?? "") })
    }

    /// Sprachen, die beim nächsten Durchgang erhalten bleiben: War die Stufe schon einmal fertig, fehlt nur eine Sprache.
    /// Nach `resetStage` ist `engine_version` leer, dann wird alles neu erzeugt.
    public func reusableVLMLanguages(imageID: Int64) throws -> Set<String> {
        Set(try db.query("""
            SELECT DISTINCT a.language FROM ai_result a JOIN pipeline_state p ON p.image_id = a.image_id AND p.stage = 'vlm'
            WHERE a.image_id = ? AND a.kind = 'vlm' AND a.is_primary = 1 AND p.engine_version IS NOT NULL
            """, imageID).compactMap { $0["language"].text })
    }

    /// Speichert alle übergebenen Sprachfassungen gemeinsam (ganz oder gar nicht); Tags sind die Vereinigung.
    /// `adding`: weitere Sprache zu vorhandenen Beschreibungen, deren Tags bleiben erhalten.
    public func saveVLM(_ results: [VLMResult], imageID: Int64, adding: Bool = false) throws {
        guard let last = results.last else { return try setStage(.vlm, imageID: imageID, status: "done") }
        try db.transaction {
            let now = ISOTime.now()
            if !adding { try db.run("DELETE FROM image_tag WHERE image_id = ? AND source = 'ai'", imageID) }
            for r in results {
                let validCategory = try r.categoryKey.flatMap { k in
                    try db.scalar("SELECT key FROM category WHERE key = ?", k).text
                } ?? (r.categoryKey == nil ? nil : "other")
                try db.run("UPDATE ai_result SET is_primary = 0 WHERE image_id = ? AND kind = 'vlm' AND language = ?", imageID, r.language)
                try db.run("""
                    INSERT INTO ai_result(image_id, kind, model, model_version, prompt_version, language, short_desc, long_desc,
                                          category_key, raw_json, duration_ms, is_primary, created_at)
                    VALUES(?, 'vlm', ?, ?, ?, ?, ?, ?, ?, ?, ?, 1, ?)
                    """, imageID, r.model, r.modelVersion, r.promptVersion, r.language, r.shortDesc, r.longDesc,
                           validCategory, r.rawJSON, r.durationMs, now)
                for t in r.tags { try addTag(t, imageID: imageID, source: "ai", confidence: nil) }
            }
            try setStage(.vlm, imageID: imageID, status: "done", engineVersion: "\(last.model)@\(last.modelVersion)/\(last.promptVersion)")
            try refreshSearch(imageID: imageID)
        }
    }

    private func addTag(_ raw: String, imageID: Int64, source: String, confidence: Double?) throws {
        let name = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !name.isEmpty, name.count <= 64 else { return }
        try db.run("INSERT OR IGNORE INTO tag(name) VALUES(?)", name)
        let tagID = try db.scalar("SELECT id FROM tag WHERE name = ?", name).int!
        try db.run("INSERT OR REPLACE INTO image_tag(image_id, tag_id, source, confidence) VALUES(?,?,?,?)",
                   imageID, tagID, source, confidence)
    }

    /// Baut die Suchindex-Einträge für ein Bild aus den Quelltabellen neu auf.
    func refreshSearch(imageID: Int64) throws {
        try bumpRevision()
        guard let r = try db.query("""
            SELECT
              (SELECT group_concat(filename, ' ') FROM (SELECT DISTINCT filename FROM file_location WHERE image_id = v.id)) AS filenames,
              (SELECT group_concat(abs_path, ' ') FROM (SELECT DISTINCT abs_path FROM file_location WHERE image_id = v.id)) AS paths,
              v.ocr_text, v.tags, v.category_key, v.os,
              (SELECT group_concat(short_desc, ' ') FROM ai_result WHERE image_id = v.id AND kind = 'vlm' AND is_primary = 1) AS short_desc,
              (SELECT group_concat(long_desc, ' ') FROM ai_result WHERE image_id = v.id AND kind = 'vlm' AND is_primary = 1) AS long_desc,
              (SELECT c.label_de || ' ' || c.label_en FROM category c WHERE c.key = v.category_key) AS category_labels
            FROM v_image v WHERE v.id = ?
            """, imageID).first else { return }
        let category = [r["category_key"].text, r["category_labels"].text, r["os"].text].compactMap { $0 }.joined(separator: " ")
        try db.run("DELETE FROM search_fts WHERE rowid = ?", imageID)
        try db.run("INSERT INTO search_fts(rowid, filename, paths, ocr, short_desc, long_desc, tags, category) VALUES(?,?,?,?,?,?,?,?)",
                   imageID, r["filenames"].text ?? "", r["paths"].text ?? "", r["ocr_text"].text ?? "",
                   r["short_desc"].text ?? "", r["long_desc"].text ?? "", r["tags"].text ?? "", category)
        try db.run("DELETE FROM search_trigram WHERE rowid = ?", imageID)
        try db.run("INSERT INTO search_trigram(rowid, filename, paths) VALUES(?,?,?)",
                   imageID, r["filenames"].text ?? "", r["paths"].text ?? "")
    }

    public func rebuildSearchIndex() throws {
        let ids = try db.query("SELECT id FROM image").compactMap { $0["id"].int }
        try db.transaction { for id in ids { try refreshSearch(imageID: id) } }
    }

    // MARK: - Läufe & Statistik

    public func beginRun(sourceRoot: String, appVersion: String) throws -> Int64 {
        try db.run("INSERT INTO index_run(started_at, source_root, host, app_version, status) VALUES(?,?,?,?, 'running')",
                   ISOTime.now(), sourceRoot, ProcessInfo.processInfo.hostName, appVersion)
        return db.lastInsertRowID
    }

    public func finishRun(_ id: Int64, counters c: RunCounters, status: String, notes: String? = nil) throws {
        try db.run("""
            UPDATE index_run SET finished_at = ?, files_seen = ?, files_new = ?, files_moved = ?, files_gone = ?,
                files_error = ?, status = ?, notes = ? WHERE id = ?
            """, ISOTime.now(), c.seen, c.new, c.moved, c.gone, c.errors, status, notes, id)
    }

    // MARK: - Notizen in `meta`

    public func meta(_ key: String) throws -> String? { try db.scalar("SELECT value FROM meta WHERE key = ?", key).text }

    public func setMeta(_ key: String, _ value: String?) throws {
        if let value { try db.run("INSERT INTO meta(key,value) VALUES(?,?) ON CONFLICT(key) DO UPDATE SET value = excluded.value", key, value) }
        else { try db.run("DELETE FROM meta WHERE key = ?", key) }
    }

    /// Zählt inhaltliche Änderungen. Damit erkennt sti, ob seit dem letzten Veröffentlichen oder Backup etwas Neues dazukam.
    public func revision() throws -> String { try meta("content_revision") ?? "0" }

    private func bumpRevision() throws {
        try db.run("INSERT INTO meta(key,value) VALUES('content_revision','1') ON CONFLICT(key) DO UPDATE SET value = CAST(value AS INTEGER) + 1")
    }

    public func stats() throws -> [String: Int] {
        var s: [String: Int] = [:]
        s["images"] = Int(try db.scalar("SELECT count(*) FROM image").int ?? 0)
        s["locations_current"] = Int(try db.scalar("SELECT count(*) FROM file_location WHERE is_current = 1").int ?? 0)
        s["locations_total"] = Int(try db.scalar("SELECT count(*) FROM file_location").int ?? 0)
        s["preview_bytes"] = Int(try db.scalar("SELECT coalesce(sum(byte_size),0) FROM preview").int ?? 0)
        for st in Stage.allCases {
            for status in ["pending", "done", "error", "skipped"] {
                s["\(st.rawValue)_\(status)"] = Int(try db.scalar(
                    "SELECT count(*) FROM pipeline_state WHERE stage = ? AND status = ?", st.rawValue, status).int ?? 0)
            }
        }
        return s
    }

    /// Lesezugriff für Prüf-/Diagnosezwecke (z. B. `sti-cli verify`, Selbsttests).
    public func rows(_ sql: String, _ params: [SQLBindable] = []) throws -> [Row] {
        try db.query(sql, params)
    }

    public func checkpoint() throws { try db.execute("PRAGMA wal_checkpoint(TRUNCATE)") }

    /// Konsistenter Snapshot der Arbeits-DB in eine neue Datei (für Publish/Backup).
    public func snapshot(to target: String) throws {
        if FileManager.default.fileExists(atPath: target) { try FileManager.default.removeItem(atPath: target) }
        try db.run("VACUUM INTO ?", target)
    }

    public func close() { db.close(); lock.release() }

    /// Schließt die DB und löscht ihre Dateien (nach dem Verschieben). Gibt nicht löschbare Dateien zurück.
    func closeAndDelete() -> [String] {
        db.close()
        var left: [String] = []
        for p in ["", "-wal", "-shm", ".lock"].map({ path + $0 }) where FileManager.default.fileExists(atPath: p) {
            do { try FileManager.default.removeItem(atPath: p) } catch { left.append(p) }
        }
        lock.release()
        return left
    }
}

func jsonString(_ s: String) -> String {
    let data = (try? JSONSerialization.data(withJSONObject: [s], options: [.withoutEscapingSlashes])) ?? Data("[\"\"]".utf8)
    let arr = String(decoding: data, as: UTF8.self)
    return String(arr.dropFirst().dropLast())
}
