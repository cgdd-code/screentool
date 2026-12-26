import Foundation

/// Suchlogik (identisch in web/stv/src/search.js umgesetzt – bei Änderungen beide pflegen).
/// Jedes Wort wird als Präfix gesucht (UND-Verknüpfung) in allen Textfeldern; zusätzlich
/// Teilstring-Suche (Trigramm, Wörter ≥ 3 Zeichen) in Dateinamen und Pfaden.
public enum SearchQuery {
    /// Bereiche, die sich abwählen lassen. Pfade enthalten den Dateinamen, deshalb gehören beide zusammen.
    public enum Area: String, CaseIterable, Sendable {
        case name, text, description, tags, category
        var columns: String {
            switch self {
            case .name: "filename paths"
            case .text: "ocr"
            case .description: "short_desc long_desc"
            case .tags: "tags"
            case .category: "category"
            }
        }
    }

    /// Schränkt einen FTS-Ausdruck auf die übrigen Spalten ein; nur feste Spaltennamen, nie Eingaben.
    static func within(_ fts: String?, without: Set<Area>) -> String? {
        let keep = Area.allCases.filter { !without.contains($0) }
        guard let fts, !without.isEmpty, !keep.isEmpty else { return fts }
        return "{\(keep.map(\.columns).joined(separator: " "))} : (\(fts))"
    }

    public static func tokens(_ q: String) -> [String] {
        q.split(whereSeparator: { $0.isWhitespace }).map { $0.replacingOccurrences(of: "\"", with: "") }.filter { !$0.isEmpty }
    }

    /// FTS5-Ausdruck: "wort1"* AND "wort2"*
    public static func ftsExpression(_ q: String) -> String? {
        // Reine Satz-/Währungszeichen kennt der FTS-Tokenizer nicht; mit UND verknüpft ergäben sie immer 0 Treffer.
        let t = tokens(q).filter { $0.range(of: #"[\p{L}\p{N}\p{Co}]"#, options: .regularExpression) != nil }
        return t.isEmpty ? nil : t.map { "\"\($0)\"*" }.joined(separator: " AND ")
    }

    public static func trigramExpression(_ q: String) -> String? {
        let t = tokens(q).filter { $0.count >= 3 }
        return t.isEmpty ? nil : t.map { "\"\($0)\"" }.joined(separator: " AND ")
    }

    public static func build(_ q: String, limit: Int = 200, without: Set<Area> = []) -> (sql: String, params: [SQLBindable]) {
        var parts: [String] = []
        var params: [SQLBindable] = []
        if let f = within(ftsExpression(q), without: without) { parts.append("SELECT rowid FROM search_fts WHERE search_fts MATCH ?"); params.append(f) }
        if !without.contains(.name), let t = trigramExpression(q) { parts.append("SELECT rowid FROM search_trigram WHERE search_trigram MATCH ?"); params.append(t) }
        let filter = parts.isEmpty ? "" : "WHERE v.id IN (\(parts.joined(separator: " UNION ")))"
        return ("SELECT v.* FROM v_image v \(filter) ORDER BY coalesce(v.captured_at, v.first_indexed_at) DESC LIMIT \(limit)", params)
    }
}
