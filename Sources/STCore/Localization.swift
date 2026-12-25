import Foundation
import Synchronization

/// Sprache der Oberfläche (nicht der KI-Beschreibungen, siehe `LanguageMode`).
public enum UILanguage: String, CaseIterable, Sendable {
    case de, en

    private static let key = "uiLanguage"
    /// Vom Nutzer gewählt (je App gemerkt); nil = wie das System.
    public static var chosen: UILanguage? { UserDefaults.standard.string(forKey: key).flatMap(UILanguage.init) }
    /// Deutsch, wenn die erste deutsche oder englische Sprache des Systems Deutsch ist, sonst Englisch.
    static func pick(_ preferred: [String]) -> UILanguage {
        preferred.lazy.compactMap { UILanguage(rawValue: String($0.prefix(2)).lowercased()) }.first ?? .en
    }
    public static var system: UILanguage {
        let global = UserDefaults.standard.persistentDomain(forName: UserDefaults.globalDomain)?["AppleLanguages"] as? [String]
        return pick(global ?? Locale.preferredLanguages)
    }

    private static let state = Mutex(ProcessInfo.processInfo.environment["STI_LANGUAGE"].flatMap(UILanguage.init) ?? chosen ?? pick(Locale.preferredLanguages))
    public static var current: UILanguage { state.withLock { $0 } }
    /// Gilt sofort für alle Texte der App; Menüs, die macOS stellt, folgen nach dem nächsten Start.
    public static func choose(_ l: UILanguage?) {
        let d = UserDefaults.standard
        if let l { d.set(l.rawValue, forKey: key); d.set([l.rawValue], forKey: "AppleLanguages") } else { d.removeObject(forKey: key); d.removeObject(forKey: "AppleLanguages") }
        use(l ?? system)
    }
    /// Ohne Merken, z. B. für Tests.
    public static func use(_ l: UILanguage) { state.withLock { $0 = l } }
    /// Sprache der Oberfläche mit den Datums- und Zahlenformaten der eingestellten Region.
    public var locale: Locale { Locale(identifier: rawValue + "_" + (Locale.current.region?.identifier ?? (self == .de ? "DE" : "US"))) }
    public var name: String { self == .de ? "Deutsch" : "English" }
}

/// Übersetzbarer Text: Der deutsche Wortlaut ist der Schlüssel, eingesetzte Werte werden zu {0}, {1}, …
public struct Phrase: ExpressibleByStringInterpolation, Sendable {
    let key: String, values: [String]
    public init(stringLiteral value: String) { key = value; values = [] }
    public init(stringInterpolation s: StringInterpolation) { key = s.key; values = s.values }
    public struct StringInterpolation: StringInterpolationProtocol {
        var key = "", values: [String] = []
        public init(literalCapacity: Int, interpolationCount: Int) {}
        public mutating func appendLiteral(_ s: String) { key += s }
        public mutating func appendInterpolation<T>(_ v: T) { key += "{\(values.count)}"; values.append("\(v)") }
    }
    func text(_ language: UILanguage) -> String {
        let pattern = language == .de ? key : english[key] ?? key
        guard !values.isEmpty else { return pattern }
        // In einem Durchgang ersetzen: Ein eingesetzter Wert kann selbst „{1}“ enthalten (Dateinamen).
        var out = "", rest = pattern[...]
        while let open = rest.firstIndex(of: "{") {
            out += rest[..<open]
            let tail = rest[rest.index(after: open)...]
            if let close = tail.firstIndex(of: "}"), let n = Int(tail[..<close]), values.indices.contains(n) { out += values[n]; rest = tail[tail.index(after: close)...] }
            else { out += "{"; rest = tail }
        }
        return out + rest
    }
}

/// Datum mit Uhrzeit, mit `time` nur die Uhrzeit.
public func fmtDate(_ d: Date, time: Bool = false) -> String {
    d.formatted(Date.FormatStyle(date: time ? .omitted : .abbreviated, time: .shortened, locale: UILanguage.current.locale))
}

/// Text in der Sprache der Oberfläche. Jeder Schlüssel braucht einen Eintrag in `English.swift` (`scripts/check-texts.py` prüft das).
public func tr(_ p: Phrase) -> String { p.text(UILanguage.current) }
