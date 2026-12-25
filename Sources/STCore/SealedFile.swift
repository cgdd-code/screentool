import CryptoExtras
import CryptoKit
import Foundation

public struct SealError: Error, CustomStringConvertible, Equatable {
    public let description: String
    public init(_ d: String) { description = d }
    public static let wrongPassword = SealError(tr("Passwort falsch oder Datei beschädigt"))
}

/// Passwortgeschützte Datei für veröffentlichte Datenbanken (ADR 0004, Format in docs/DATABASE.md).
/// scrypt leitet aus dem Passwort einen 256-Bit-Schlüssel ab; AES-256-GCM verschlüsselt blockweise. Nur symmetrische Verfahren,
/// daher auch gegen bekannte Quantenangriffe (Grover) ausreichend. Gegenstück im Viewer: web/stv/src/crypt.js – synchron halten.
public enum SealedFile {
    public static let magic = Data("STVENC01".utf8)
    public static let fileExtension = "enc"
    public static let minPasswordLength = 12

    struct Header: Codable {
        var v = 1
        var kdf = "scrypt"
        var N = 1 << 17, r = 8, p = 1        // 128 MB Speicher je Versuch
        var salt: Data
        var cipher = "AES-256-GCM"
        var chunk = 4 << 20
        var prefix: Data
    }

    public static func checkPassword(_ password: String) throws {
        guard password.count >= minPasswordLength else { throw SealError(tr("Das Passwort braucht mindestens \(minPasswordLength) Zeichen")) }
    }

    /// Zufälliges Passwort aus 32 gut unterscheidbaren Zeichen (je 5 Bit): 52 Zeichen passen zum 256-Bit-Schlüssel,
    /// `short` sind 26 Zeichen mit 130 Bit, ebenfalls nicht zu erraten, aber leichter abzutippen.
    public static func generatePassword(short: Bool = false) -> String {
        let length = short ? 26 : 52
        let alphabet = Array("abcdefghijkmnpqrstuvwxyz23456789")
        let c = (0..<length).map { _ in alphabet[Int.random(in: 0..<alphabet.count)] }   // SystemRandomNumberGenerator, kryptografisch sicher
        return stride(from: 0, to: length, by: 5).map { String(c[$0..<min($0 + 5, length)]) }.joined(separator: "-")
    }

    /// Der Schlüssel hat 256 Bit; mehr kann auch ein längeres Passwort nicht bringen.
    public static func generatedStrength(short: Bool = false) -> PasswordStrength { PasswordStrength(bits: short ? 130 : 256, exact: true) }

    public static func isSealed(_ path: String) -> Bool { head(path, magic.count) == magic }

    static func head(_ path: String, _ n: Int) -> Data? {
        guard let h = FileHandle(forReadingAtPath: path) else { return nil }
        defer { try? h.close() }
        return try? h.read(upToCount: n)
    }

    /// `chunk` ändern nur Tests; Leser richten sich nach dem Kopf.
    public static func seal(_ source: String, to target: String, password: String, chunk: Int = 4 << 20) throws {
        try checkPassword(password)
        // Neues Salt je Datei = neuer Schlüssel: Kein Nonce kann sich unter einem Schlüssel wiederholen.
        let header = Header(salt: random(32), chunk: chunk, prefix: random(7))
        let json = try JSONEncoder().encode(header)
        let aad = magic + be32(json.count) + json
        let key = try deriveKey(password, header)
        let input = try FileHandle(forReadingFrom: URL(fileURLWithPath: source))
        defer { try? input.close() }
        guard FileManager.default.createFile(atPath: target, contents: nil, attributes: [.posixPermissions: 0o644]) else { throw SealError(tr("Datei nicht anlegbar: \(target)")) }
        let output = try FileHandle(forWritingTo: URL(fileURLWithPath: target))
        defer { try? output.close() }
        try output.write(contentsOf: aad)
        var current = try readFully(input, header.chunk), index = 0
        while true {
            let last = try autoreleasepool {
                let next = current.count == header.chunk ? try readFully(input, header.chunk) : Data()
                let box = try AES.GCM.seal(current, using: key, nonce: nonce(header.prefix, index, last: next.isEmpty), authenticating: aad)
                try output.write(contentsOf: box.ciphertext + box.tag)
                current = next
                return next.isEmpty
            }
            if last { break }
            index += 1
        }
        try output.synchronize()
    }

    public static func open(_ source: String, to target: String, password: String) throws {
        let input = try FileHandle(forReadingFrom: URL(fileURLWithPath: source))
        defer { try? input.close() }
        guard try readFully(input, magic.count) == magic else { throw SealError(tr("Keine verschlüsselte screentool-Datei")) }
        let lengthBytes = try readFully(input, 4)
        let length = lengthBytes.reduce(0) { $0 << 8 | Int($1) }
        guard lengthBytes.count == 4, (2...4096).contains(length) else { throw SealError(tr("Kopfdaten ungültig")) }
        let json = try readFully(input, length)
        let header = try JSONDecoder().decode(Header.self, from: json)
        guard header.v == 1, header.kdf == "scrypt", header.cipher == "AES-256-GCM" else { throw SealError(tr("Neueres Verschlüsselungsformat – bitte screentool aktualisieren")) }
        guard header.N >= 2, header.N <= 1 << 20, header.N & (header.N - 1) == 0, (1...16).contains(header.r), (1...4).contains(header.p),
              header.prefix.count == 7, header.salt.count >= 16, (1024...(64 << 20)).contains(header.chunk) else { throw SealError(tr("Kopfdaten ungültig")) }
        let aad = magic + lengthBytes + json
        let key = try deriveKey(password, header)
        let partial = target + ".part-\(UUID().uuidString.prefix(8))"
        guard FileManager.default.createFile(atPath: partial, contents: nil, attributes: [.posixPermissions: 0o600]) else { throw SealError(tr("Datei nicht anlegbar: \(partial)")) }
        defer { try? FileManager.default.removeItem(atPath: partial) }
        let output = try FileHandle(forWritingTo: URL(fileURLWithPath: partial))
        defer { try? output.close() }
        let size = header.chunk + 16
        var current = try readFully(input, size), index = 0
        while true {
            let last = try autoreleasepool {
                guard current.count >= 16 else { throw SealError.wrongPassword }
                let next = current.count == size ? try readFully(input, size) : Data()
                do {
                    let box = try AES.GCM.SealedBox(nonce: nonce(header.prefix, index, last: next.isEmpty), ciphertext: current.dropLast(16), tag: current.suffix(16))
                    try output.write(contentsOf: try AES.GCM.open(box, using: key, authenticating: aad))
                } catch is CryptoKitError { throw SealError.wrongPassword }
                current = next
                return next.isEmpty
            }
            if last { break }
            index += 1
        }
        guard rename(partial, target) == 0 else { throw SealError(tr("Umbenennen fehlgeschlagen: \(String(cString: strerror(errno)))")) }
    }

    static func deriveKey(_ password: String, _ h: Header) throws -> SymmetricKey {
        // NFC: „ü“ ergibt auf macOS, Windows und im Browser dieselben Bytes.
        let bytes = Data(password.precomposedStringWithCanonicalMapping.utf8)
        let key = try KDF.Scrypt.deriveKey(from: bytes, salt: h.salt, outputByteCount: 32, rounds: h.N, blockSize: h.r, parallelism: h.p, maxMemory: 2 << 30)
        return key.withUnsafeBytes { SymmetricKey(data: Data($0)) }
    }

    /// Eindeutig je Block; das Schlussbyte macht abgeschnittene Dateien erkennbar (STREAM-Konstruktion).
    private static func nonce(_ prefix: Data, _ index: Int, last: Bool) throws -> AES.GCM.Nonce {
        guard index < Int(UInt32.max) else { throw SealError(tr("Datei zu groß")) }
        return try AES.GCM.Nonce(data: prefix + be32(index) + Data([last ? 1 : 0]))
    }

    private static func be32(_ n: Int) -> Data { withUnsafeBytes(of: UInt32(n).bigEndian) { Data($0) } }
    private static func random(_ n: Int) -> Data { SymmetricKey(size: .init(bitCount: n * 8)).withUnsafeBytes { Data($0) } }

    private static func readFully(_ h: FileHandle, _ n: Int) throws -> Data {
        var d = Data()
        while d.count < n, let more = try h.read(upToCount: n - d.count), !more.isEmpty { d.append(more) }
        return d
    }
}
