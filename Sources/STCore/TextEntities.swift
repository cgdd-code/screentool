import Foundation

/// Domains (aus sichtbaren URLs) und E-Mail-Adressen aus dem erkannten Text. Rein regelbasiert, ohne KI und ohne Netzwerk.
public enum TextEntities {
    /// Erhöhen, wenn sich die Regeln ändern: sti wertet dann den vorhandenen OCR-Text aller Bilder neu aus.
    public static let version = "1"

    private static let host = #"(?:[\p{L}\p{N}](?:[\p{L}\p{N}-]{0,61}[\p{L}\p{N}])?\.)+\p{L}{2,24}"#
    /// Host muss vollständig sein: nicht mitten im Wort enden und nicht mit Auslassungspunkten abgeschnitten.
    private static let end = #"(?![\p{L}\p{N}_@-]|\.[\p{L}\p{N}]|\.{2}|…)"#

    /// Endungen, die ohne `https://` oder `www.` als Domain gelten. Bewusst ohne Endungen, die meist Dateien sind (py, md, sh, app, zip …).
    private static let bareTLDs: Set<String> = Set("""
        com org net edu gov info biz de at ch li eu uk fr it es nl be pl cz sk dk se fi ie pt gr hu ro bg hr si ru ua tr jp cn kr au nz ca us br mx \
        za il io ai dev me tv cloud online shop store tech xyz site blog wiki news bayern berlin hamburg koeln wien
        """.split(whereSeparator: \.isWhitespace).map(String.init))

    private static let schemeURL = regex(#"(?i)(?<![\p{L}\p{N}])(?:https?|ftp|wss?)\s?:\s?/{1,2}\s?(?:[^\s/@]+@)?("# + host + ")" + end)
    private static let wwwURL = regex(#"(?i)(?<![\p{L}\p{N}@._-])(www\."# + host + ")" + end)
    // „console.info(“ ist Programmcode, „Satz.De“ ein fehlendes Leerzeichen → Endung klein und keine Klammer dahinter.
    private static let bareURL = regex(#"(?<![\p{L}\p{N}@._/\\-])("# + host + ")" + end + #"(?!\()"#)
    private static let mail = regex(#"(?i)(?<![\p{L}\p{N}._%+-])([\p{L}\p{N}](?:[\p{L}\p{N}._%+-]*[\p{L}\p{N}_-])?@"# + host + ")" + end)

    private static func regex(_ p: String) -> NSRegularExpression {
        do { return try NSRegularExpression(pattern: p) } catch { fatalError("Ungültiger Ausdruck \(p): \(error)") }
    }

    private static func matches(_ r: NSRegularExpression, _ text: String) -> [(at: Int, value: String)] {
        let ns = text as NSString
        return r.matches(in: text, range: NSRange(location: 0, length: ns.length)).map { ($0.range(at: 1).location, ns.substring(with: $0.range(at: 1))) }
    }

    private static func unique(_ found: [(at: Int, value: String)]) -> [String] {
        var seen = Set<String>()
        return found.sorted { $0.at < $1.at }.map { $0.value.lowercased() }.filter { seen.insert($0).inserted }
    }

    /// Domains sichtbarer URLs in Lesereihenfolge, klein geschrieben, ohne Pfad und ohne führendes `www.`.
    public static func fqdns(in text: String) -> [String] {
        let bare = matches(bareURL, text).filter { m in
            guard let tld = m.value.split(separator: ".").last.map(String.init) else { return false }
            return bareTLDs.contains(tld)
        }
        return unique((matches(schemeURL, text) + matches(wwwURL, text) + bare).map { m in
            (m.at, m.value.lowercased().hasPrefix("www.") && m.value.split(separator: ".").count > 2 ? String(m.value.dropFirst(4)) : m.value)
        })
    }

    public static func emails(in text: String) -> [String] { unique(matches(mail, text)) }
}

/// Herkunftssystem aus Dateinamen und Metadaten – nur Rückfallebene, wenn das Bild selbst nichts erkennen lässt.
public enum OSHint {
    /// Verbindet Bilderkennung und Metadaten. Das Bild hat Vorrang (z. B. Windows im Fernzugriff auf dem Mac), nur zwischen
    /// Android und iOS entscheiden eindeutige Metadaten: Handy-Screenshots zeigen immer das eigene Gerät.
    public static func resolve(seen: String?, hint: String?) -> (os: String, source: String?) {
        let apple: Set<String> = ["iOS", "iPadOS"]
        if let hint, let seen, (hint == "Android" && apple.contains(seen)) || (hint == "iOS" && seen == "Android") { return (hint, "metadata") }
        if let seen { return (seen, "ai") }
        return hint.map { ($0, "metadata") } ?? ("", nil)
    }

    public static func guess(filenames: [String], meta: [(namespace: String, key: String, value: String)]) -> String? {
        if meta.contains(where: { $0.namespace == "xattr" && $0.key.contains("kMDItemIsScreenCapture") }) { return "macOS" }
        let software = meta.filter { $0.key == "Software" }.map { $0.value.lowercased() }
        if software.contains(where: { $0.contains("android") }) { return "Android" }
        if software.contains(where: { $0.contains("windows") }) { return "Windows" }
        if meta.contains(where: { $0.namespace == "exif" && $0.key == "UserComment" && $0.value == "Screenshot" }) { return "iOS" }
        for f in filenames {
            func m(_ p: String) -> Bool { f.range(of: p, options: .regularExpression) != nil }
            if m(#"^(Bildschirmfoto \d{4}-\d\d-\d\d um |Screenshot \d{4}-\d\d-\d\d at |Screen Shot \d{4}-\d\d-\d\d at )"#) { return "macOS" }
            if m(#"^Screenshot_\d{8}[-_]\d{6}"#) { return "Android" }
            if m(#"^Screenshot( \(\d+\)| \d{4}-\d\d-\d\d \d{6})\."#) { return "Windows" }
        }
        return nil
    }
}
