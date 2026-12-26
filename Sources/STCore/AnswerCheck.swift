import Foundation

/// Prüfungen rund um KI-Abfragen, die kein Modell brauchen (ADR 0011).
public enum AnswerCheck {
    /// Steht das Zitat wirklich im Text? Leerzeichen, Zeilenumbrüche und Satzzeichen zählen nicht.
    public static func quoted(_ quote: String, in text: String) -> Bool {
        let q = flat(quote)
        return !q.isEmpty && flat(text).contains(q)
    }
    /// Nennt die Antwort einen Zeitpunkt? „Alle 3 Monate“ beantwortet kein „Wann“.
    public static func namesTime(_ s: String) -> Bool {
        let time = #"\d{1,4}[.:/-]\s?\d{1,2}|\b(19|20)\d\d\b|\b\d{1,2}\s?(uhr|h|am|pm|a\.m\.|p\.m\.)(?!\w)|\b(jan(uary?)?|feb(ruary?)?|märz?|mar(ch)?|apr(il)?|mai|may|jun[ie]?|jul[iy]?|aug(ust)?|sept?(ember)?|o[kc]t(ober)?|nov(ember)?|de[zc](ember)?)\b|(mon|diens|donners|frei|sams|sonn)tag|mittwoch|(mon|tues|wednes|thurs|fri|satur|sun)day|heute|morgen|today|tomorrow|mittag|mitternacht|noon|midnight"#
        return s.lowercased().range(of: time, options: .regularExpression) != nil
    }
    /// Enthält die Stelle ein richtiges Wort, nicht nur Zahlen, Datum oder Währung?
    public static func hasWord(_ s: String) -> Bool { s.split { !$0.isLetter }.contains { $0.count >= 4 } }
    /// Der Beleg, wie er im Bild steht. Hat das Modell drumherum etwas verändert, zählt nur die echte Zeile mit derselben Kennung (mindestens vier Zeichen, mit Ziffern),
    /// sofern auch die Antwort diese Kennung nennt. Ein Datum oder Betrag genügt dafür nicht, die stehen oft mehrfach da.
    public static func passage(_ quote: String, answer: String, in text: String) -> String? {
        if quoted(quote, in: text) { return quote }
        let codes = quote.split { !($0.isLetter || $0.isNumber || $0 == "-") }.map(String.init).filter { $0.count >= 4 && $0.contains(where: \.isNumber) && $0.contains(where: \.isLetter) && answer.contains($0) }
        for code in codes { if let line = text.split(whereSeparator: \.isNewline).first(where: { $0.contains(code) }) { return String(line.trimmingCharacters(in: .whitespaces).prefix(200)) } }
        return nil
    }
    private static func flat(_ s: String) -> String { String(s.lowercased().filter { $0.isLetter || $0.isNumber }) }

    /// Jede Zahl der Antwort muss mindestens so oft in Text oder Frage vorkommen: aus „06/2026“ darf nicht „06.06.2026“ werden.
    public static func numbersCovered(_ answer: String, by sources: [String]) -> Bool {
        var left: [String: Int] = [:]
        for s in sources { for n in numbers(s) { left[n, default: 0] += 1 } }
        for n in numbers(answer) { guard let c = left[n], c > 0 else { return false }; left[n] = c - 1 }
        return true
    }
    private static func numbers(_ s: String) -> [String] {
        s.split { !($0.isASCII && $0.isNumber) }.map { let t = $0.drop { $0 == "0" }; return t.isEmpty ? "0" : String(t) }
    }

    private static let filler = Set("""
        wann was wer wo wie viel viele hoch lange welche welcher welches welchen welchem warum wem wen ist war sind hat habe hatte hatten wird wurde muss kann soll ich mein meine meinen meiner meinem wir uns unser unsere der die das den dem des \
        ein eine einen einer einem für beim von vom zum zur mit auf im in am an bei und oder es steht lautet kostet kosten laut mir mich zeig zeige bild bilder foto fotos screenshot screenshots ort platz lage \
        when what who where how much many long which why whom is was are has have had will must can should do does did my our we us the a an for of to with on in at by and or it i me cost costs show image images photo photos picture pictures location place position
        """.split(whereSeparator: \.isWhitespace).map(String.init))
    /// Suchbegriffe des Modells ohne Dubletten und Allerweltswörter; bliebe nichts übrig, bleiben sie unverändert.
    public static func keywords(_ all: [String]) -> [String] {
        var seen = Set<String>()
        let unique = all.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty && seen.insert($0.lowercased()).inserted }
        let useful = unique.filter { !filler.contains($0.lowercased()) }
        return useful.isEmpty ? unique : useful
    }
    /// Fragt der Satz nach einem Zeitpunkt? Nur dann darf das Aufnahmedatum als Antwort dienen.
    public static func asksWhen(_ question: String) -> Bool {
        question.range(of: #"\b(wann|when|an welchem tag|welches datum|in welchem (jahr|monat)|(on )?(what|which) (day|date|year|month))\b"#, options: [.regularExpression, .caseInsensitive]) != nil
    }

    /// Bedeutungstragende Wörter der Frage.
    public static func words(_ question: String) -> [String] {
        question.lowercased().components(separatedBy: CharacterSet.alphanumerics.inverted).filter { $0.count > 1 && !filler.contains($0) }
    }

    /// Kommt ein bedeutungstragendes Wort der Frage im Text vor? Wenn nicht, sprechen beide vermutlich verschiedene Sprachen.
    public static func sharesWord(_ question: String, _ text: String) -> Bool {
        words(question).contains { $0.count > 3 && text.range(of: $0, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
    }

    /// Suchwörter, die im Text vorkommen, in der Reihenfolge der Suche und ohne Dubletten: der nachprüfbare Teil der Begründung.
    public static func matches(_ words: [String], in text: String) -> [String] {
        var seen = Set<String>()
        return words.filter { w in
            w.count > 2 && seen.insert(w.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)).inserted
                && text.range(of: w, options: [.caseInsensitive, .diacriticInsensitive]) != nil
        }
    }

    /// Ausschnitt mit den meisten verschiedenen Suchwörtern, seltene zählen mehr; lange Bildtexte passen nicht vollständig in die Anfrage an das Modell.
    public static func excerpt(_ text: String, words: [String], length: Int) -> String {
        guard text.count > length else { return text }
        let chars = Array(text), plain = chars.map { String($0).folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).first ?? $0 }
        let terms = Set(words.map { $0.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil) }).filter { $0.count > 2 }.map(Array.init)
        var found: [(at: Int, term: Int)] = []
        for (n, t) in terms.enumerated() where t.count <= plain.count {
            for i in 0...(plain.count - t.count) where plain[i] == t[0] && plain[i..<(i + t.count)].elementsEqual(t) { found.append((i, n)) }
        }
        let lead = length / 4
        let count = Dictionary(grouping: found, by: \.term).mapValues { 1 / Double($0.count) }
        var best = (start: 0, score: 0.0)
        for f in found {
            let start = max(0, min(f.at - lead, chars.count - length))
            let score = Set(found.filter { $0.at >= start && $0.at < start + length }.map(\.term)).reduce(0) { $0 + count[$1, default: 0] } + count[f.term, default: 0] / 2
            if score > best.score { best = (start, score) }
        }
        return String(chars[best.start..<(best.start + length)])
    }
}
