import Foundation

/// Vorsichtige Schätzung, wie schwer ein selbst gewähltes Passwort zu erraten ist. Rechnet nur hier, ohne Netz und ohne Systemdienst.
/// Wirkliche Entropie lässt sich einem Passwort nicht ansehen. Gesucht wird die billigste Zerlegung in Muster, die auch Angreifer
/// zuerst probieren: häufige Passwörter, Wörter, Jahreszahlen, Reihen, Wiederholungen. Nur der Rest zählt Zeichen für Zeichen.
public struct PasswordStrength: Equatable, Sendable {
    public enum Level: Sendable { case weak, medium, strong }
    public let bits: Int
    /// true: von sti zufällig erzeugt, der Wert ist genau.
    public let exact: Bool
    public init(bits: Int, exact: Bool = false) { self.bits = bits; self.exact = exact }

    public static let weakBelow = 45, strongFrom = 65
    public var level: Level { bits < Self.weakBelow ? .weak : bits < Self.strongFrom ? .medium : .strong }
    public var text: String {
        let name = switch level { case .weak: tr("schwach"); case .medium: tr("mittel"); case .strong: tr("stark") }
        return exact ? tr("Stärke: \(name), \(bits) Bit") : tr("Stärke: \(name), geschätzt etwa \(bits) Bit")
    }
    public static var advice: String { tr("Leicht zu erraten. Besser sind fünf oder mehr zufällig gewählte Wörter oder ein erzeugtes Passwort.") }

    /// Längere Eingaben werden nur bis hier bewertet; die Schätzung fällt dann eher zu niedrig aus.
    static let considered = 128

    public static func estimate(_ password: String) -> PasswordStrength {
        PasswordStrength(bits: Int(cost(Array(password.precomposedStringWithCanonicalMapping.prefix(considered)), nested: false)))
    }

    // MARK: Zerlegung

    private static func cost(_ c: [Character], nested: Bool) -> Double {
        let n = c.count
        guard n > 0 else { return 0 }
        let low = c.map { $0.lowercased().first ?? $0 }, plain = low.map { leet[$0] ?? $0 }
        var ends = [[(Int, Double)]](repeating: [], count: n)   // je Anfang: mögliche Muster als (Ende, Bits)
        for i in 0..<n {
            ends[i].append((i + 1, single(c[i])))
            for length in 3...12 where i + length <= n {
                let j = i + length, upper = c[i..<j].contains(where: \.isUppercase) ? 1.0 : 0
                if common.contains(String(low[i..<j])) { ends[i].append((j, 8 + upper)) }
                else if commonPlain.contains(String(plain[i..<j])) { ends[i].append((j, 10 + upper)) }
            }
            if let j = run(low, i) { ends[i].append(contentsOf: (i + 3...j).map { ($0, 5 + log2(Double($0 - i))) }) }
            for (length, bits) in [(4, 7.0), (6, 15), (8, 15), (10, 15)] where i + length <= n && isDate(low[i..<(i + length)]) { ends[i].append((i + length, bits)) }
            // Dasselbe Trennzeichen wie zuvor zwischen Wörtern
            if !c[i].isLetter, !c[i].isNumber, i > 0, c[..<i].contains(c[i]) { ends[i].append((i + 1, 1)) }
            if !nested { ends[i].append(contentsOf: repeats(c, i)) }
        }
        for (i, j) in words(c) { ends[i].append((j, j - i <= 3 ? 8 : 13 * (Double(j - i) / 8).rounded(.up) + (c[i..<j].contains(where: \.isUppercase) ? 1 : 0))) }
        var best = [Double](repeating: .infinity, count: n + 1)
        best[0] = 0
        for i in 0..<n { for (j, bits) in ends[i] { best[j] = min(best[j], best[i] + bits) } }
        return best[n]
    }

    private static func single(_ c: Character) -> Double {
        guard c.isASCII else { return c.isLetter ? 5.5 : 7 }
        return c.isNumber ? log2(10) : c.isLetter ? log2(26) : 5
    }

    /// Ganze Buchstabenfolgen, die wie Wörter aussehen („SommerUrlaub“ sind zwei). Zufällige Folgen haben meist zu wenige Vokale.
    private static func words(_ c: [Character]) -> [(Int, Int)] {
        var out: [(Int, Int)] = [], i = 0
        while i < c.count {
            guard c[i].isLetter else { i += 1; continue }
            var j = i + 1
            while j < c.count, c[j].isLetter, !(c[j].isUppercase && !c[j - 1].isUppercase) { j += 1 }
            let vowels = c[i..<j].filter { "aeiouyäöüéèàáíóú".contains($0.lowercased()) }.count
            if j - i >= 3, vowels * 5 >= j - i { out.append((i, j)) }
            i = j
        }
        return out
    }

    /// Ende einer Reihe wie „1234“, „fedc“ oder „qwertz“ ab `i` (mindestens drei Zeichen).
    private static func run(_ c: [Character], _ i: Int) -> Int? {
        var longest = i
        for step in [1, -1] {
            var j = i
            while j + 1 < c.count, let a = c[j].asciiValue, let b = c[j + 1].asciiValue, Int(b) - Int(a) == step { j += 1 }
            longest = max(longest, j)
        }
        for row in rows {
            guard var k = row.firstIndex(of: c[i]) else { continue }
            var j = i
            while j + 1 < c.count, k + 1 < row.count, row[k + 1] == c[j + 1] { j += 1; k += 1 }
            longest = max(longest, j)
        }
        return longest - i >= 2 ? longest + 1 : nil
    }

    /// Wiederholungen ab `i`: der Block einmal, dazu die Anzahl.
    private static func repeats(_ c: [Character], _ i: Int) -> [(Int, Double)] {
        var out: [(Int, Double)] = [], periods: [Int] = []
        for p in 1...max(1, (c.count - i) / 2) where !periods.contains(where: { p % $0 == 0 }) {
            var j = i + p
            while j < c.count, c[j] == c[j - p] { j += 1 }
            let times = (j - i) / p
            guard times >= 2, times * p >= 3 else { continue }
            periods.append(p)
            let block = cost(Array(c[i..<(i + p)]), nested: true)
            for t in 2...times { out.append((i + t * p, block + log2(Double(t)))) }
        }
        return out
    }

    private static func isDate(_ s: ArraySlice<Character>) -> Bool {
        let d = s.filter { $0.isASCII && $0.isNumber }.compactMap(\.wholeNumberValue), seps = s.count - d.count
        func n(_ a: Int, _ b: Int) -> Int { d[a..<b].reduce(0) { $0 * 10 + $1 } }
        func day(_ x: Int, _ y: Int) -> Bool { (1...31).contains(x) && (1...12).contains(y) || (1...12).contains(x) && (1...31).contains(y) }
        func year(_ y: Int) -> Bool { (1900...2099).contains(y) }
        let marks = s.filter { ".-/".contains($0) }.count
        switch (s.count, d.count) {
        case (4, 4): return year(n(0, 4))
        case (6, 6): return day(n(0, 2), n(2, 4)) || day(n(2, 4), n(4, 6))
        case (8, 8), (10, 8): return seps == marks && (day(n(0, 2), n(2, 4)) && year(n(4, 8)) || year(n(0, 4)) && day(n(4, 6), n(6, 8)))
        case (8, 6): return marks == 2 && day(n(0, 2), n(2, 4))
        default: return false
        }
    }

    // MARK: Bekannte Muster

    private static let leet: [Character: Character] = ["@": "a", "4": "a", "3": "e", "1": "i", "!": "i", "0": "o", "5": "s", "$": "s", "7": "t", "8": "b"]
    private static let rows = ["1234567890", "qwertzuiopü", "qwertyuiop", "asdfghjklöä", "yxcvbnm", "zxcvbnm", "1qaz2wsx3edc4rfv"].flatMap { [Array($0), Array($0.reversed())] }
    private static let common = Set("""
        passwort password passwd kennwort geheim secret login admin administrator root user test gast guest master welcome willkommen hallo hello
        schatz liebe love iloveyou ichliebedich dich mich mein meine dein und ich ist der die das the and you my sommer winter herbst frühling fruehling
        summer spring autumn montag dienstag mittwoch donnerstag freitag samstag sonntag monday friday sunday januar februar märz april mai juni juli
        august september oktober november dezember january february march june july october december berlin hamburg münchen muenchen köln koeln wien zürich
        deutschland germany schalke bayern dortmund fussball fußball football baseball dragon monkey letmein sunshine princess shadow superman batman
        computer internet windows apple iphone google screentool screenshot screenshots backup datenbank database start ficken fuck sicher sicherheit
        passwort1 abc123 hund katze maus blume familie family michael thomas andreas stefan peter daniel alexander sandra
        """.split(whereSeparator: \.isWhitespace).map(String.init))
    private static let commonPlain = Set(common.map { String($0.map { leet[$0] ?? $0 }) })
}
