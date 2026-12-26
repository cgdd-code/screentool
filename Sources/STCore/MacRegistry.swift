import CryptoKit
import Foundation
import SystemConfiguration

/// Dieser Mac: zufällige Kennung und Name. Die Kennung steht in Dateinamen am Ziel, der Name nur in der Datenbank (ADR 0012).
public struct MacIdentity: Sendable, Equatable {
    public let id: String, name: String
    public init?(id: String, name: String) {
        guard MacRegistry.isID(id) else { return nil }
        self.id = id; self.name = Self.clean(name)
    }

    public static func newID() -> String { (0..<8).map { _ in String(format: "%02x", UInt8.random(in: 0...255)) }.joined() }
    public static var computerName: String { clean((SCDynamicStoreCopyComputerName(nil, nil) as String?) ?? "Mac") }
    public static func clean(_ s: String) -> String {
        let t = String(String.UnicodeScalarView(s.unicodeScalars.filter { !CharacterSet.controlCharacters.contains($0) })).trimmingCharacters(in: .whitespaces)
        return t.isEmpty ? "Mac" : String(t.prefix(60))
    }
    /// Merkmal der Hardware, nur als Prüfwert mit der Kennung als Salz. Damit fällt auf, wenn die Einstellungen auf einen anderen Mac kopiert wurden.
    public static func hardware(_ id: String) -> String {
        var u = [UInt8](repeating: 0, count: 16), wait = timespec(tv_sec: 5, tv_nsec: 0)
        guard gethostuuid(&u, &wait) == 0 else { return "" }
        return SHA256.hash(data: Data(id.utf8) + u).prefix(8).map { String(format: "%02x", $0) }.joined()
    }
}

/// Wohin sti veröffentlicht.
public enum PublishTarget: String, Sendable, CaseIterable {
    case folder, webdav, s3
    public var title: String { switch self { case .folder: tr("Publish-Ordner"); case .webdav: "WebDAV"; case .s3: "S3" } }
}

/// Entscheidung des Nutzers, wenn am Ziel schon die Datenbank eines anderen Macs liegt.
public enum MacChoice: String, Sendable { case join, replace }

/// Am Ziel liegt die Datenbank eines anderen Macs; es wurde nichts geschrieben.
public struct MacConflict: Error, CustomStringConvertible {
    public let description = tr("Hier liegt schon die Datenbank eines anderen Macs. Es wurde nichts überschrieben. Bitte in sti unter „Übersicht“ entscheiden, wie veröffentlicht werden soll.")
}

/// `macs.json` am Ziel: Wem gehört der Hauptbereich, und welche Macs haben einen eigenen Ordner `macs/<Kennung>/`?
/// Der Inhalt ist nicht vertrauenswürdig; Leser prüfen zusätzlich `meta.mac_id` in der Datenbank. Gegenstücke: web/stv/src/macs.js, windows/stv-win/Core.
public struct MacRegistry: Codable, Sendable, Equatable {
    public static let fileName = "macs.json", limit = 32, maxBytes = 16_384
    var v = 1
    /// nil: Im Hauptbereich liegt eine Datenbank von sti vor 0.12, deren Mac sich noch nicht gemeldet hat.
    public var root: String?
    public var macs: [String] = []

    public static func isID(_ s: String) -> Bool { s.utf8.count == 16 && s.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) } }
    public static func area(_ id: String) -> String { "macs/" + id + "/" }

    public static func parse(_ d: Data) throws -> MacRegistry {
        let bad = SealError(tr("„\(fileName)“ am Ziel ist nicht lesbar. Zur Sicherheit wurde nichts verändert."))
        guard d.count <= maxBytes, let r = try? JSONDecoder().decode(MacRegistry.self, from: d) else { throw bad }
        guard r.v == 1 else { throw SealError(tr("„\(fileName)“ am Ziel stammt aus einer neueren sti-Version. Bitte sti aktualisieren.")) }
        guard r.macs.count <= limit, (r.macs + [r.root].compactMap { $0 }).allSatisfy(isID) else { throw bad }
        return r
    }
    func data() throws -> Data { let e = JSONEncoder(); e.outputFormatting = .sortedKeys; return try e.encode(self) }

    /// Bereich dieses Macs, oder nil, wenn er noch keinen hat.
    func area(of id: String) -> String? { root == id ? "" : macs.contains(id) ? Self.area(id) : nil }
}

/// Zugriff auf kleine Dateien am Ziel; „nicht vorhanden“ ist nil, alles andere ein Fehler.
struct RegistryAccess {
    var read: () async throws -> Data?
    var write: (Data) async throws -> Void
    /// Liegt im Hauptbereich schon eine veröffentlichte Datenbank?
    var hasDatabase: () async throws -> Bool

    private func load() async throws -> MacRegistry? { try await read().map(MacRegistry.parse) }

    /// Ermittelt den Bereich dieses Macs und trägt ihn vor dem Hochladen ein.
    /// `known`: Dieser Mac hat hier nach eigener Notiz schon veröffentlicht, der Hauptbereich darf also von ihm sein.
    func claim(_ mac: MacIdentity, known: Bool, choice: MacChoice?) async throws -> String {
        let now = try await load()
        if let area = now?.area(of: mac.id) { return area }
        var r = now ?? MacRegistry()
        let ownerless = r.root == nil
        let occupied = if ownerless { try await hasDatabase() } else { true }
        if !occupied || (ownerless && known) || choice == .replace { r.root = mac.id }
        else if choice == .join {
            guard r.macs.count < MacRegistry.limit else { throw SealError(tr("Hier sind schon \(MacRegistry.limit) Macs eingetragen, mehr sind nicht vorgesehen.")) }
            r.macs.append(mac.id)
        } else { throw MacConflict() }
        try await write(r.data())
        let area = r.area(of: mac.id)!
        try await confirm(mac, area: area)
        return area
    }

    /// Hat gleichzeitig ein anderer Mac geschrieben? Ein verlorener Eintrag wird nachgetragen; den Hauptbereich bekommt nur einer.
    /// Liefert die Zahl der Macs an diesem Ziel.
    @discardableResult func confirm(_ mac: MacIdentity, area: String) async throws -> Int {
        for _ in 0..<3 {
            guard var r = try await load() else { throw SealError(tr("„\(MacRegistry.fileName)“ ließ sich am Ziel nicht speichern")) }
            if r.area(of: mac.id) == area { return r.macs.count + (r.root == nil ? 0 : 1) }
            guard !area.isEmpty else { throw MacConflict() }
            r.macs.append(mac.id)
            try await write(r.data())
        }
        throw SealError(tr("Mehrere Macs veröffentlichen gerade gleichzeitig. Bitte später erneut versuchen."))
    }

    static func folder(_ directory: String) -> RegistryAccess {
        let fm = FileManager.default, file = directory + "/" + MacRegistry.fileName
        // Ältere iCloud-Platzhalter: Datei vorhanden, Inhalt noch nicht geladen
        func placeholder(_ name: String) -> Bool { fm.fileExists(atPath: "\(directory)/.\(name).icloud") }
        return RegistryAccess(read: {
            guard fm.fileExists(atPath: file) else {
                if placeholder(MacRegistry.fileName) { throw SealError(tr("„\(MacRegistry.fileName)“ ist noch nicht aus der Cloud geladen. Bitte später erneut versuchen.")) }
                return nil
            }
            return try Data(contentsOf: URL(fileURLWithPath: file))
        }, write: {
            try fm.createDirectory(atPath: directory, withIntermediateDirectories: true)
            try $0.write(to: URL(fileURLWithPath: file), options: .atomic)
        }, hasDatabase: { Publisher.databaseNames.contains { fm.fileExists(atPath: directory + "/" + $0) || placeholder($0) } })
    }

    static func webdav(_ c: WebDAVClient) -> RegistryAccess {
        RegistryAccess(read: { try await c.small(MacRegistry.fileName, limit: MacRegistry.maxBytes) }, write: { d in
            let tmp = NSTemporaryDirectory() + "sti-macs-" + UUID().uuidString
            defer { try? FileManager.default.removeItem(atPath: tmp) }
            try d.write(to: URL(fileURLWithPath: tmp))
            try await c.upload(tmp, as: MacRegistry.fileName)
        }, hasDatabase: { for n in Publisher.databaseNames where try await c.present(n) { return true }; return false })
    }

    static func s3(_ c: S3Client) -> RegistryAccess {
        RegistryAccess(read: { try await c.small(MacRegistry.fileName) }, write: { try await c.put($0, as: MacRegistry.fileName) },
                       hasDatabase: { try await c.list(Publisher.s3Name)[Publisher.s3Name] != nil })
    }
}
