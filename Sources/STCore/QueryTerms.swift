import Foundation

/// Suchbegriffe einer KI-Abfrage, nach Bedeutung geordnet (ADR 0011). Alles hier kommt ohne Modell aus.
public struct QueryTerms: Sendable, Equatable {
    /// Die gesuchte Sache, ihre Eigenschaften (Farbe, Ort, Name), andere Wörter dafür und Oberbegriffe.
    public var thing: [String], traits: [String], synonyms: [String], broader: [String]
    /// Die gesuchte Angabe (Preis, Garantie): hilft nur zusammen mit der Sache.
    public var wanted: [String]
    /// Bedeutungstragende Wörter der Frage selbst: Das Modell übersieht manchmal eines.
    public var question: [String]
    public init(question: String, thing: [String], traits: [String] = [], synonyms: [String] = [], broader: [String] = [], wanted: [String] = []) {
        // Die gesuchte Angabe zählt nie als Sache: Sonst passt jedes Bild mit „Garantie“.
        var seen = Set(wanted.map(Self.key))
        let fresh = { (l: [String]) in l.compactMap(Self.useful).filter { seen.insert(Self.key($0)).inserted } }
        (self.thing, self.traits, self.synonyms, self.broader) = (fresh(thing), fresh(traits), fresh(synonyms), fresh(broader))
        self.wanted = wanted
        self.question = AnswerCheck.words(question).compactMap(Self.useful)
        if self.thing.isEmpty { self.thing = self.question.isEmpty ? AnswerCheck.words(question) : self.question }
    }
    /// Alle Begriffe des Modells, das Wichtigste zuerst.
    public var all: [String] { thing + traits + synonyms + broader }

    /// Nachträglich gefundene Wörter für die Sache; liefert die wirklich neuen.
    public mutating func add(_ words: [String]) -> [String] {
        var seen = Set((all + wanted).map(Self.key))
        let new = words.compactMap(Self.useful).filter { seen.insert(Self.key($0)).inserted }
        synonyms += new
        return new
    }

    /// Wörter über den Kauf, die Zeit oder die Frage selbst: Sie stehen auf Hunderten Bildern und sagen nichts über die gesuchte Sache.
    private static let generic = Set("""
        kaufen kauf gekauft kaufe käufe einkauf bestellen bestellt datum uhrzeit zeit zeitpunkt zeitraum jahr jahre monat monate woche tag tage wann preis betrag summe teuer glaube glauben denke meine ungefähr etwa circa \
        vielleicht war wurde neu neue neuer neues neuen genau damals mal gab gibt habe hatte bekomme bekommen kommt komme kommen \
        buy bought buying purchase purchased order ordered date time year years month months week day days price amount cost expensive think believe about around maybe perhaps new exactly get got come coming did
        """.split(whereSeparator: \.isWhitespace).map { key(String($0)) })
    static func key(_ w: String) -> String { w.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil) }
    /// Ohne Allerweltswörter und Jahreszahlen; nil, wenn nichts übrig bleibt.
    static func useful(_ term: String) -> String? {
        let words = SearchQuery.tokens(term).filter { w in
            let bare = w.trimmingCharacters(in: .punctuationCharacters)
            return bare.count > 1 && !generic.contains(key(bare)) && bare.range(of: #"^(19|20)\d\d$"#, options: .regularExpression) == nil && AnswerCheck.words(bare).isEmpty == false
        }
        return words.isEmpty ? nil : words.joined(separator: " ")
    }

    /// Wortstamm für die Suche nach Wortanfängen: „schwarze“ soll „schwarzer“ finden, „Sneaker“ auch „sneakers“.
    public static func stem(_ word: String) -> String {
        guard word.count > 4, word.allSatisfy(\.isLetter) else { return word }
        let low = word.lowercased()
        for end in ["ern", "en", "er", "em", "es", "e", "s", "n"] where low.hasSuffix(end) && word.count - end.count >= 4 { return String(word.dropLast(end.count)) }
        return word
    }
    /// Ein Begriff als FTS5-Ausdruck. Kurze Wörter gelten nur ganz: „TV“ soll nicht „tvöd“ finden.
    static func expression(_ term: String) -> String? {
        // wie der Zerleger der Volltextsuche an allem trennen, was weder Buchstabe noch Ziffer ist
        let parts = term.components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }
        return parts.isEmpty ? nil : "(" + parts.map { $0.count < 4 ? "\"\($0)\"" : "\"\(stem($0))\"*" }.joined(separator: " AND ") + ")"
    }
    static func any(_ terms: [String]) -> String? {
        let e = terms.compactMap(expression)
        return e.isEmpty ? nil : "(" + e.joined(separator: " OR ") + ")"
    }

    /// Die einzelnen Suchen mit ihrem Gewicht: genaue Wörter vor Synonymen vor Oberbegriffen; Sache samt Eigenschaft zählt am meisten.
    var searches: [(expression: String, weight: Double)] {
        var out: [(String, Double)] = []
        let add = { (e: String?, w: Double) in if let e { out.append((e, w)) } }
        add(Self.any(thing), 1); add(Self.any(synonyms), 0.8); add(Self.any(broader), 0.4); add(Self.any(question), 0.8)
        if let t = Self.any(traits) {
            if let s = Self.any(thing + synonyms) { add("(\(s) AND \(t))", 1.2) }
            if let b = Self.any(broader) { add("(\(b) AND \(t))", 0.6) }
        }
        if let w = Self.any(wanted), let s = Self.any(thing + synonyms + broader) { add("(\(s) AND \(w))", 0.8) }
        add(Self.any(all + question + wanted), 0.6)
        // Zusammengesetzte Wörter: „Kindergarten“ und „Kindertagesstätte“ haben nur den Anfang gemeinsam.
        let heads = Set((thing + synonyms).flatMap { $0.components(separatedBy: CharacterSet.alphanumerics.inverted) }.filter { $0.count >= 8 }.map { $0.lowercased().prefix(6) })
        if !heads.isEmpty { add("(" + heads.sorted().map { "\"\($0)\"*" }.joined(separator: " OR ") + ")", 0.4) }
        return out
    }

    /// Reciprocal Rank Fusion: Was in mehreren Ranglisten weit oben steht, gewinnt. Die Werte verschiedener Suchen selbst sind nicht vergleichbar.
    public static func fuse(_ lists: [(ids: [Int], weight: Double)], limit: Int) -> [Int] {
        var score: [Int: Double] = [:]
        for l in lists { for (n, id) in l.ids.enumerated() { score[id, default: 0] += l.weight / Double(10 + n) } }
        return Array(score.sorted { ($0.value, $1.key) > ($1.value, $0.key) }.prefix(limit).map(\.key))
    }
}
