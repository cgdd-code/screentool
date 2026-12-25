import Foundation

/// Suchlogik (identisch in web/stv/src/search.js umgesetzt – bei Änderungen beide pflegen).
/// Jedes Wort wird als Präfix gesucht (UND-Verknüpfung) in allen Textfeldern; zusätzlich
/// Teilstring-Suche (Trigramm, Wörter ≥ 3 Zeichen) in Dateinamen und Pfaden.
public enum SearchQuery {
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

    public static func build(_ q: String, limit: Int = 200) -> (sql: String, params: [SQLBindable]) {
        var parts: [String] = []
        var params: [SQLBindable] = []
        if let f = ftsExpression(q) { parts.append("SELECT rowid FROM search_fts WHERE search_fts MATCH ?"); params.append(f) }
        if let t = trigramExpression(q) { parts.append("SELECT rowid FROM search_trigram WHERE search_trigram MATCH ?"); params.append(t) }
        let filter = parts.isEmpty ? "" : "WHERE v.id IN (\(parts.joined(separator: " UNION ")))"
        return ("SELECT v.* FROM v_image v \(filter) ORDER BY coalesce(v.captured_at, v.first_indexed_at) DESC LIMIT \(limit)", params)
    }
}
