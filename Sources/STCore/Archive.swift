import Foundation

/// Nur lesender Zugang zur Arbeits-DB für Agenten (ADR 0010). Hier gelten die Freigaben: Was nicht freigegeben ist, ist weder
/// abrufbar noch über die Suche erschließbar. Schlüssel (`pack.key`) und Zugangsdaten gibt diese Schicht nie heraus.
public final class Archive {
    public struct Query: Sendable {
        public var text = "", from: String?, to: String?, category: String?, tag: String?
        public var limit = 20, offset = 0
        public init() {}
    }
    public static let maxLimit = 50, maxQuery = 500, maxText = 20_000

    private let db: Database
    private let config: Config
    /// Bedingung über `i.id`, die ausgeschlossene Bilder entfernt.
    private let visible: (sql: String, params: [SQLBindable])

    /// Für KI-Abfragen in sti selbst: Der Inhalt verlässt den Mac nicht, deshalb gelten die Freigaben für fremde KI-Programme hier nicht.
    public convenience init(local config: Config) throws {
        var c = Config(); c.workDatabase = config.workDatabase; c.mcpEnabled = true
        try self.init(config: c)
    }

    /// Öffnet die vorhandene DB. Legt nichts an und hebt nichts an (ADR 0007), neben einem laufenden sti möglich.
    public init(config: Config) throws {
        guard config.mcpEnabled else { throw LocationError(tr("Der Zugang für KI-Programme ist ausgeschaltet. Einschalten in sti unter „Quellen & Einstellungen“ oder mit „sti-cli init --mcp on“.")) }
        let path = config.workDatabase
        guard FileManager.default.fileExists(atPath: path) else { throw LocationError(tr("Datei nicht gefunden: \(path)")) }
        db = try Database(path: path, mode: .readOnly)
        self.config = config
        try db.execute("PRAGMA query_only = ON")
        let v = try Schema.version(db)
        guard v == Schema.currentVersion else { throw UpgradeRequired(path: path, from: v, to: Schema.currentVersion, changes: Array(Schema.changes[v...])) }

        var rules: [String] = [], params: [SQLBindable] = []
        if !config.mcpExcludedCategories.isEmpty {
            // Ohne Beschreibung ist die Kategorie unbekannt: dann lieber nicht zeigen.
            let list = try Archive.json(config.mcpExcludedCategories)
            rules.append("EXISTS (SELECT 1 FROM ai_result a WHERE a.image_id = i.id AND a.kind = 'vlm' AND a.category_key IS NOT NULL)")
            rules.append("NOT EXISTS (SELECT 1 FROM ai_result a WHERE a.image_id = i.id AND a.category_key IN (SELECT value FROM json_each(?)))")
            params.append(list)
        }
        if !config.mcpExcludedFolders.isEmpty {
            // Auch frühere Fundorte und Kopien zählen. Vergleich in Swift: SQLite kennt weder Umlaut-Normalisierung noch deren Kleinschreibung.
            let folders = config.mcpExcludedFolders.map { Archive.comparable($0) + "/" }
            let ids = try db.query("SELECT image_id, abs_path FROM file_location").compactMap { r -> Int64? in
                let p = Archive.comparable(r["abs_path"].text ?? "")
                return folders.contains { p.hasPrefix($0) } ? r["image_id"].int : nil
            }
            rules.append("i.id NOT IN (SELECT value FROM json_each(?))")
            params.append(try Archive.json(Array(Set(ids))))
        }
        visible = (rules.isEmpty ? "1" : rules.joined(separator: " AND "), params)
    }

    deinit { db.close() }

    static func comparable(_ path: String) -> String {
        var p = path.precomposedStringWithCanonicalMapping.lowercased()
        while p.count > 1, p.hasSuffix("/") { p.removeLast() }
        return p
    }
    private static func json<T: Encodable>(_ v: [T]) throws -> String { String(decoding: try JSONEncoder().encode(v), as: UTF8.self) }

    /// Prüft einen auszuschließenden Ordner: Nur innerhalb eines Quellordners hat er eine Wirkung.
    public static func validateExcluded(_ folder: String, sources: [String]) throws {
        let p = comparable(folder)
        guard sources.contains(where: { p == comparable($0) || p.hasPrefix(comparable($0) + "/") }) else {
            throw LocationError(tr("Der Ordner liegt in keinem Quellordner: \(folder)"))
        }
    }

    // MARK: - Suche

    /// Begriffe mit ODER verknüpft, passendste zuerst: Agenten fragen mit mehreren Synonymen. Die Suche in stv (`SearchQuery.build`) verknüpft mit UND.
    static func matchExpression(_ q: String, config: Config) -> String? {
        let words = SearchQuery.tokens(q).filter { $0.range(of: #"[\p{L}\p{N}\p{Co}]"#, options: .regularExpression) != nil }
        guard !words.isEmpty else { return nil }
        return columns(config) + "(" + words.map { "\"\($0)\"*" }.joined(separator: " OR ") + ")"
    }

    private static func columns(_ config: Config) -> String {
        "{" + (["filename", "short_desc", "long_desc", "tags", "category"] + (config.mcpText ? ["ocr"] : []) + (config.mcpPaths ? ["paths"] : [])).joined(separator: " ") + "} : "
    }

    /// Kandidaten für KI-Abfragen: mehrere Suchen, zu einer Rangliste vereint. Der Zeitraum gibt nur Vorrang und schließt nichts aus, denn beim Jahr irrt man sich leicht.
    /// `unsure`: Der Fragende ist beim Zeitraum selbst unsicher, der Vorrang ist dann kleiner.
    public func candidates(_ terms: QueryTerms, from: String? = nil, to: String? = nil, unsure: Bool = false, limit: Int) throws -> [Int] {
        // Ein unbrauchbarer Zeitraum vom Modell darf die Suche nicht verhindern.
        let start = from.flatMap { try? Self.day($0).start }, end = to.flatMap { try? Self.day($0).end }, dated = start != nil || end != nil
        var lists: [(ids: [Int], weight: Double)] = []
        for (expression, weight) in terms.searches {
            // Beschreibung und Tags zählen mehr als beiläufiger Text im Bild. Reihenfolge der Spalten wie in search_fts.
            let base = "SELECT i.id AS id FROM search_fts JOIN image i ON i.id = search_fts.rowid WHERE search_fts MATCH ? AND \(visible.sql)"
            let order = " ORDER BY bm25(search_fts, 1, 1, 1, 4, 2, 3, 1), i.id DESC LIMIT \(max(limit, 30))"
            let match: [SQLBindable] = [Self.columns(config) + expression] + visible.params
            lists.append((try db.query(base + order, match).compactMap { $0["id"].int.map(Int.init) }, weight))
            guard dated else { continue }
            var sql = base, params = match
            if let start { sql += " AND coalesce(i.captured_at, i.first_indexed_at) >= ?"; params.append(ISOTime.string(start)) }
            if let end { sql += " AND coalesce(i.captured_at, i.first_indexed_at) < ?"; params.append(ISOTime.string(end)) }
            lists.append((try db.query(sql + order, params).compactMap { $0["id"].int.map(Int.init) }, weight * (unsure ? 0.5 : 1.5)))
        }
        return QueryTerms.fuse(lists, limit: limit)
    }

    public func search(_ q: Query) throws -> [String: Any] {
        guard q.text.count <= Self.maxQuery else { throw LocationError(tr("Der Suchtext ist zu lang (höchstens \(Self.maxQuery) Zeichen)")) }
        guard (1...Self.maxLimit).contains(q.limit), (0...1_000_000).contains(q.offset) else { throw LocationError(tr("limit muss zwischen 1 und \(Self.maxLimit) liegen, offset darf nicht negativ sein")) }
        let text = q.text.replacingOccurrences(of: "\0", with: " ")
        var with = "", join = "", order = "coalesce(i.captured_at, i.first_indexed_at) DESC, i.id DESC", params: [SQLBindable] = []
        if !SearchQuery.tokens(text).isEmpty {
            var hits: [String] = []
            if let m = Self.matchExpression(text, config: config) { hits.append("SELECT rowid AS id, rank AS score FROM search_fts WHERE search_fts MATCH ?"); params.append(m) }
            if let t = SearchQuery.trigramExpression(text) {   // Wortteile in Dateinamen, hinter den Volltreffern
                hits.append("SELECT rowid AS id, 0.0 AS score FROM search_trigram WHERE search_trigram MATCH ?")
                params.append("{filename\(config.mcpPaths ? " paths" : "")} : (\(t))")
            }
            if hits.isEmpty { hits.append("SELECT 0 AS id, 0.0 AS score WHERE 0") }
            with = "WITH found AS MATERIALIZED (\(hits.joined(separator: " UNION ALL "))), best AS (SELECT id, min(score) AS score FROM found GROUP BY id) "
            join = "JOIN best ON best.id = i.id"
            order = "best.score, " + order
        }
        var rules = [visible.sql]; params += visible.params
        if let f = q.from { rules.append("coalesce(i.captured_at, i.first_indexed_at) >= ?"); params.append(ISOTime.string(try Self.day(f).start)) }
        if let t = q.to { rules.append("coalesce(i.captured_at, i.first_indexed_at) < ?"); params.append(ISOTime.string(try Self.day(t).end)) }
        if let c = q.category {
            guard try db.scalar("SELECT count(*) FROM category WHERE key = ?", c).int == 1 else { throw LocationError(tr("Unbekannte Kategorie: \(c)")) }
            rules.append("(SELECT v.category_key FROM v_image v WHERE v.id = i.id) = ?"); params.append(c)
        }
        if let t = q.tag { rules.append("EXISTS (SELECT 1 FROM image_tag it JOIN tag t ON t.id = it.tag_id WHERE it.image_id = i.id AND t.name = ?)"); params.append(t) }
        let filter = "FROM image i \(join) WHERE \(rules.joined(separator: " AND "))"
        let total = Int(try db.query(with + "SELECT count(*) AS n " + filter, params).first?["n"].int ?? 0)
        let ids = try db.query(with + "SELECT i.id AS id \(filter) ORDER BY \(order) LIMIT \(q.limit) OFFSET \(q.offset)", params).compactMap { $0["id"].int }
        var out: [String: Any] = ["total": total, "offset": q.offset, "results": try ids.compactMap { try row($0) }.map(summary)]
        if q.offset + ids.count < total { out["next_offset"] = q.offset + ids.count }
        return out
    }

    /// Tag, Monat oder Jahr (JJJJ-MM-TT, JJJJ-MM, JJJJ) in der Zeitzone des Macs.
    static func day(_ s: String, calendar: Calendar = .init(identifier: .gregorian)) throws -> (start: Date, end: Date) {
        let parts = s.split(separator: "-", omittingEmptySubsequences: false), n = parts.compactMap { Int($0) }
        let bad = LocationError(tr("Ungültiges Datum: \(s) (erwartet JJJJ-MM-TT, JJJJ-MM oder JJJJ)"))
        guard s.range(of: #"^\d{4}(-\d{2}){0,2}$"#, options: .regularExpression) != nil, n.count == parts.count else { throw bad }
        let c = DateComponents(year: n[0], month: n.count > 1 ? n[1] : 1, day: n.count > 2 ? n[2] : 1)
        guard c.isValidDate(in: calendar), let start = calendar.date(from: c),
              let end = calendar.date(byAdding: [.year, .month, .day][n.count - 1], value: 1, to: start) else { throw bad }
        return (start, end)
    }

    // MARK: - Einzelnes Bild

    private func row(_ id: Int64) throws -> Row? {
        try db.query("SELECT * FROM v_image i WHERE i.id = ? AND \(visible.sql)", [id] + visible.params).first
    }

    private func required(_ id: Int64) throws -> Row {
        // Kein Unterschied zwischen „gibt es nicht“ und „nicht freigegeben“.
        guard let r = try row(id) else { throw LocationError(tr("Kein Screenshot mit der Nummer \(id)")) }
        return r
    }

    private func summary(_ r: Row) -> [String: Any] {
        var out: [String: Any] = ["id": Int(r["id"].int ?? 0), "still_exists": r["is_present"].int == 1]
        for (name, column) in [("filename", "filename"), ("description", "short_desc"), ("category", "category_key")] { if let t = r[column].text, !t.isEmpty { out[name] = t } }
        if let t = r["tags"].text, !t.isEmpty { out["tags"] = t }
        if let d = r["captured_at"].text { out["captured_at"] = Self.local(d) }
        return out
    }

    private static func local(_ s: String) -> String {
        guard let d = ISOTime.parse(s) else { return s }
        return d.formatted(Date.ISO8601FormatStyle(timeZone: .current).year().month().day().dateSeparator(.dash).time(includingFractionalSeconds: false).timeSeparator(.colon).timeZone(separator: .colon))
    }

    public func screenshot(_ id: Int64, textOffset: Int = 0) throws -> [String: Any] {
        guard textOffset >= 0 else { throw LocationError(tr("text_offset darf nicht negativ sein")) }
        let r = try required(id)
        var out = summary(r)
        if let t = r["long_desc"].text, !t.isEmpty { out["long_description"] = t }
        if let t = r["os"].text { out["operating_system"] = t }
        if let w = r["width"].int, let h = r["height"].int { out["width"] = Int(w); out["height"] = Int(h) }
        if config.mcpPaths {
            out["paths"] = try db.query("SELECT abs_path, is_current FROM file_location WHERE image_id = ? ORDER BY is_current DESC, last_seen_at DESC LIMIT 20", id)
                .map { ["path": $0["abs_path"].text ?? "", "still_exists": $0["is_current"].int == 1] as [String: Any] }
        }
        if config.mcpText {
            let text = r["ocr_text"].text ?? "", part = String(text.dropFirst(textOffset).prefix(Self.maxText))
            out["text"] = part
            if textOffset + part.count < text.count { out["next_text_offset"] = textOffset + part.count }
        } else { out["text_withheld"] = true }
        return out
    }

    /// Gültige Beschreibungen je Sprache, die Sprache der Oberfläche zuerst.
    public func descriptions(_ id: Int64, preferring language: UILanguage = .current) throws -> [(language: String, short: String, long: String)] {
        _ = try required(id)
        return try db.query("SELECT language, short_desc, long_desc FROM ai_result WHERE image_id = ? AND kind = 'vlm' AND is_primary = 1 ORDER BY language = ? DESC, language, created_at DESC", [id, language.rawValue])
            .map { ($0["language"].text ?? "", $0["short_desc"].text ?? "", $0["long_desc"].text ?? "") }
    }

    /// Gespeicherte lesbare Vorschau, nie die Originaldatei.
    public func image(_ id: Int64) throws -> (data: Data, mime: String) {
        guard config.mcpImages else { throw LocationError(tr("Bilder sind für KI-Programme nicht freigegeben")) }
        _ = try required(id)
        guard let p = try db.query("SELECT data, mime FROM preview WHERE image_id = ? AND kind = 'readable'", id).first, let d = p["data"].blob, let m = p["mime"].text else {
            throw LocationError(tr("Zu diesem Screenshot gibt es kein Vorschaubild"))
        }
        return (d, m)
    }

    // MARK: - Überblick

    public func overview() throws -> [String: Any] {
        let shown = "FROM image i WHERE \(visible.sql)", p = visible.params
        let span = try db.query("SELECT count(*) AS n, min(i.captured_at) AS a, max(i.captured_at) AS b \(shown)", p).first
        var out: [String: Any] = ["screenshots": Int(span?["n"].int ?? 0)]
        if let a = span?["a"].text, let b = span?["b"].text { out["oldest"] = Self.local(a); out["newest"] = Self.local(b) }
        out["categories"] = try db.query("""
            WITH shown AS (SELECT (SELECT v.category_key FROM v_image v WHERE v.id = i.id) AS k \(shown))
            SELECT c.key, c.label_de, c.label_en, count(*) AS n FROM shown JOIN category c ON c.key = shown.k GROUP BY c.key ORDER BY n DESC, c.key
            """, p).map { ["key": $0["key"].text ?? "", "label_de": $0["label_de"].text ?? "", "label_en": $0["label_en"].text ?? "", "count": Int($0["n"].int ?? 0)] as [String: Any] }
        out["top_tags"] = try db.query("""
            SELECT t.name, count(DISTINCT it.image_id) AS n FROM image_tag it JOIN tag t ON t.id = it.tag_id
            WHERE it.image_id IN (SELECT i.id \(shown)) GROUP BY t.id ORDER BY n DESC, t.name LIMIT 100
            """, p).map { ["tag": $0["name"].text ?? "", "count": Int($0["n"].int ?? 0)] as [String: Any] }
        return out
    }
}
