import Foundation
import Security

/// Passwörter für das Veröffentlichen. Ablage nur im macOS-Schlüsselbund, nie in config.json oder Protokollen.
/// Für Automatisierung/Tests haben STI_PUBLISH_PASSWORD, STI_WEBDAV_PASSWORD und STI_S3_SECRET Vorrang.
public struct PublishSecrets: Sendable {
    public var publishPassword: String?
    public var webdavPassword: String?
    public var s3Secret: String?
    /// Wann das Verschlüsselungs-Passwort zuletzt gespeichert wurde. Daran erkennt sti einen Wechsel, ohne das Passwort zu vergleichen.
    public var passwordStamp: String?
    public init(publishPassword: String? = nil, webdavPassword: String? = nil, s3Secret: String? = nil, passwordStamp: String? = nil) {
        self.passwordStamp = passwordStamp
        self.publishPassword = publishPassword; self.webdavPassword = webdavPassword; self.s3Secret = s3Secret
    }

    /// Liest nur, was die Konfiguration braucht (jeder Zugriff kann eine Rückfrage von macOS auslösen).
    public static func load(_ c: Config) throws -> PublishSecrets {
        let env = ProcessInfo.processInfo.environment
        var s = PublishSecrets()
        s.passwordStamp = passwordStamp(c)   // vor dem Lesen: Ein Wechsel zwischendurch bleibt so fällig
        if c.needsPublishPassword { s.publishPassword = try env["STI_PUBLISH_PASSWORD"] ?? Keychain.read(Keychain.publishAccount) }
        if let account = c.webdavAccount { s.webdavPassword = try env["STI_WEBDAV_PASSWORD"] ?? Keychain.read(account) }
        if c.s3Active { s.s3Secret = try env["STI_S3_SECRET"] ?? Keychain.read(try c.s3Location().account) }
        return s
    }

    /// Fragt nur den Änderungszeitpunkt ab, nicht das Geheimnis (keine Rückfrage von macOS).
    public static func passwordStamp(_ c: Config) -> String? { c.needsPublishPassword ? Keychain.modified(Keychain.publishAccount) : nil }
}

public enum Keychain {
    public static let service = "org.screentool.sti"
    public static let viewerService = "org.screentool.stv"
    public static let publishAccount = "publish-password"

    private static func query(_ account: String, _ service: String) -> [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: account]
    }

    private static func check(_ status: OSStatus, _ what: String) throws {
        guard status == errSecSuccess else {
            throw SealError(tr("Schlüsselbund: \(what) fehlgeschlagen (\(SecCopyErrorMessageString(status, nil) as String? ?? "\(status)"))"))
        }
    }

    public static func read(_ account: String, service: String = service) throws -> String? {
        var q = query(account, service), out: CFTypeRef?
        q[kSecReturnData] = true
        let status = SecItemCopyMatching(q as CFDictionary, &out)
        if status == errSecItemNotFound { return nil }
        try check(status, tr("Lesen"))
        return (out as? Data).map { String(decoding: $0, as: UTF8.self) }
    }

    /// Vorhandensein ohne Lesen des Geheimnisses (keine Rückfrage von macOS).
    public static func exists(_ account: String, service: String = service) -> Bool {
        SecItemCopyMatching(query(account, service) as CFDictionary, nil) == errSecSuccess
    }

    public static func modified(_ account: String, service: String = service) -> String? {
        var q = query(account, service), out: CFTypeRef?
        q[kSecReturnAttributes] = true
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess else { return nil }
        return ((out as? [CFString: Any])?[kSecAttrModificationDate] as? Date).map { String($0.timeIntervalSinceReferenceDate) }
    }

    public static func save(_ password: String, account: String, service: String = service) throws {
        let data = Data(password.utf8)
        var status = SecItemUpdate(query(account, service) as CFDictionary, [kSecValueData: data] as CFDictionary)
        if status == errSecItemNotFound {
            var q = query(account, service)
            q[kSecValueData] = data
            q[kSecAttrLabel] = "screentool: \(account)"
            status = SecItemAdd(q as CFDictionary, nil)
        }
        try check(status, tr("Speichern"))
    }

    public static func delete(_ account: String, service: String = service) throws {
        let status = SecItemDelete(query(account, service) as CFDictionary)
        if status != errSecItemNotFound { try check(status, tr("Löschen")) }
    }
}
