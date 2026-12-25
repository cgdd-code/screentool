import CryptoKit
import Foundation

/// Vorschaubilder für S3 in verschlüsselten Paketen (ADR 0006, Format in docs/DATABASE.md). Gegenstück: web/stv/src/packs.js – synchron halten.
/// Jedes Paket hat einen eigenen Zufallsschlüssel, der nur in der verschlüsselten Text-Datenbank steht. Der Inhalt eines Pakets ändert sich nie:
/// Kommt etwas hinzu oder ändert sich eine Vorschau, entsteht ein neues Paket mit neuem Schlüssel. So wird kein Schlüssel für zweierlei Inhalt benutzt.
public enum PreviewPacks {
    public static let folder = "packs/"
    nonisolated(unsafe) static var targetSize = 5_000_000   // Tests verkleinern das
    /// So lange bleiben ersetzte Pakete liegen, damit geöffnete Seiten und zwischengespeicherte Fassungen weiter funktionieren.
    static let graceDays = 7.0
    static let kinds = ["thumb", "readable"]

    static func aad(_ sha256: String, _ kind: String) -> Data { Data("STVPACK1|\(sha256)|\(kind)".utf8) }

    static func seal(_ data: Data, key: SymmetricKey, position: Int, sha256: String, kind: String) throws -> Data {
        let nonce = try AES.GCM.Nonce(data: Data(count: 8) + withUnsafeBytes(of: UInt32(position).bigEndian) { Data($0) })
        let box = try AES.GCM.seal(data, using: key, nonce: nonce, authenticating: aad(sha256, kind))
        return box.ciphertext + box.tag
    }

    static func newName() -> String { folder + (0..<16).map { _ in String(format: "%02x", UInt8.random(in: 0...255)) }.joined() }
}

struct PackInfo: Sendable { var id: Int64, name: String, byteSize: Int64, sha256: String }

extension IndexStore {
    /// Packt neue Vorschauen und mustert veraltete Pakete aus. Danach gehört jede Vorschau zu genau einem gültigen Paket.
    /// Ein anderes Passwort als beim letzten Mal ersetzt alle Pakete, denn das alte Passwort hat ihre Schlüssel offengelegt.
    func updatePacks(password: String, targetSize: Int = PreviewPacks.targetSize) throws {
        let now = ISOTime.now()
        if try !packPasswordMatches(password) {
            try db.transaction {
                try retirePacks("SELECT id FROM pack WHERE retired_at IS NULL", now)
                try setMeta(Self.packPasswordKey, nil)
            }
            try rememberPackPassword(password)
        }
        try db.transaction {
            try retirePacks("""
                SELECT DISTINCT i.pack_id FROM pack_item i LEFT JOIN preview p ON p.image_id = i.image_id AND p.kind = i.kind
                WHERE p.image_id IS NULL OR p.created_at <> i.preview_created_at OR p.byte_size <> i.length - 16
                """, now)
        }
        for kind in PreviewPacks.kinds {
            let missing = "FROM preview p WHERE p.kind = ? AND NOT EXISTS (SELECT 1 FROM pack_item i WHERE i.image_id = p.image_id AND i.kind = p.kind)"
            guard try db.scalar("SELECT 1 \(missing) LIMIT 1", kind).int != nil else { continue }
            // Das letzte, noch nicht volle Paket wird mit den neuen Bildern neu gepackt. Bis das geschehen ist, bleibt der alte Stand gültig.
            try db.transaction {
                try retirePacks("SELECT id FROM pack WHERE retired_at IS NULL AND is_full = 0 AND kind = '\(kind)'", now)
                var ids: [Int64] = [], size: Int64 = 0
                for r in try db.query("SELECT p.image_id AS id, p.byte_size AS n \(missing) ORDER BY p.image_id", kind) {
                    ids.append(r["id"].int!); size += r["n"].int! + 16
                    if size >= targetSize { try createPack(kind, ids, full: true, now); ids = []; size = 0 }
                }
                if !ids.isEmpty { try createPack(kind, ids, full: false, now) }
            }
        }
        // Nie hochgeladene, ersetzte Pakete braucht niemand mehr.
        try db.run("DELETE FROM pack WHERE retired_at IS NOT NULL AND NOT EXISTS (SELECT 1 FROM pack_upload u WHERE u.pack_id = pack.id)")
    }

    /// Der Inhalt passt nicht mehr zum Paket: ausmustern, damit der nächste Lauf mit neuem Schlüssel packt.
    func retirePack(_ id: Int64) throws { try db.transaction { try retirePacks("SELECT id FROM pack WHERE id = \(id)", ISOTime.now()) } }

    private func retirePacks(_ select: String, _ now: String) throws {
        for r in try db.query(select) {
            let id = r.values[0].int!
            try db.run("DELETE FROM pack_item WHERE pack_id = ?", id)
            try db.run("UPDATE pack SET retired_at = ? WHERE id = ?", now, id)
        }
    }

    private func createPack(_ kind: String, _ ids: [Int64], full: Bool, _ now: String) throws {
        try autoreleasepool {
            let key = SymmetricKey(size: .bits256)
            try db.run("INSERT INTO pack(name, kind, byte_size, sha256, key, is_full, created_at) VALUES(?,?,0,'',?,?,?)",
                       PreviewPacks.newName(), kind, key.withUnsafeBytes { Data($0) }, full, now)
            let pack = db.lastInsertRowID
            var offset: Int64 = 0
            for (position, id) in ids.enumerated() {
                let r = try db.query("SELECT mime, width, height, byte_size, created_at FROM preview WHERE image_id = ? AND kind = ?", id, kind)[0]
                let length = r["byte_size"].int! + 16
                try db.run("INSERT INTO pack_item(image_id, kind, pack_id, position, offset, length, mime, width, height, preview_created_at) VALUES(?,?,?,?,?,?,?,?,?,?)",
                           id, kind, pack, position, offset, length, r["mime"], r["width"], r["height"], r["created_at"])
                offset += length
            }
            let data = try packBytes(pack)
            guard data.count == offset else { throw SealError(tr("Vorschaupaket hat eine unerwartete Größe")) }
            try db.run("UPDATE pack SET byte_size = ?, sha256 = ? WHERE id = ?", offset, S3Client.hex(SHA256.hash(data: data)), pack)
        }
    }

    /// Erzeugt den Inhalt eines Pakets aus den Vorschauen; bei unveränderten Vorschauen immer bytegleich.
    func packBytes(_ pack: Int64) throws -> Data {
        guard let keyData = try db.scalar("SELECT key FROM pack WHERE id = ?", pack).blob else { throw SealError(tr("Vorschaupaket unbekannt")) }
        let key = SymmetricKey(data: keyData)
        var out = Data()
        for r in try db.query("""
            SELECT i.position, i.kind, b.sha256, p.data FROM pack_item i JOIN image b ON b.id = i.image_id
            JOIN preview p ON p.image_id = i.image_id AND p.kind = i.kind WHERE i.pack_id = ? ORDER BY i.position
            """, pack) {
            out += try PreviewPacks.seal(r["data"].blob!, key: key, position: Int(r["position"].int!), sha256: r["sha256"].text!, kind: r["kind"].text!)
        }
        return out
    }

    func activePacks() throws -> [PackInfo] {
        try db.query("SELECT id, name, byte_size, sha256 FROM pack WHERE retired_at IS NULL ORDER BY id").map {
            PackInfo(id: $0["id"].int!, name: $0["name"].text!, byteSize: $0["byte_size"].int!, sha256: $0["sha256"].text!)
        }
    }

    /// Vor dem Hochladen notieren: Auch nach einem Absturz ist dann bekannt, was auf dem Server liegen kann.
    func notePackUpload(_ pack: Int64, target: String, done: Bool) throws {
        try db.run("INSERT INTO pack_upload(target, pack_id, uploaded_at) VALUES(?,?,?) ON CONFLICT(target, pack_id) DO UPDATE SET uploaded_at = excluded.uploaded_at",
                   target, pack, done ? ISOTime.now() : nil)
    }

    /// Ersetzte Pakete, die auf diesem Ziel gelöscht werden dürfen.
    func expiredPacks(target: String, now: Date = Date()) throws -> [PackInfo] {
        try db.query("SELECT p.id, p.name, p.byte_size, p.sha256 FROM pack p JOIN pack_upload u ON u.pack_id = p.id WHERE u.target = ? AND p.retired_at < ?",
                     target, ISOTime.string(now.addingTimeInterval(-PreviewPacks.graceDays * 86400))).map {
            PackInfo(id: $0["id"].int!, name: $0["name"].text!, byteSize: $0["byte_size"].int!, sha256: $0["sha256"].text!)
        }
    }

    func forgetPackUpload(_ pack: Int64, target: String) throws {
        try db.run("DELETE FROM pack_upload WHERE pack_id = ? AND target = ?", pack, target)
        try db.run("DELETE FROM pack WHERE id = ? AND retired_at IS NOT NULL AND NOT EXISTS (SELECT 1 FROM pack_upload u WHERE u.pack_id = pack.id)", pack)
    }

    // MARK: Passwortwechsel erkennen

    static let packPasswordKey = "pack_password_check"

    /// Der Prüfwert ist ein winziger, mit dem Passwort verschlüsselter Text und damit so schwer zu erraten wie die veröffentlichten Dateien selbst.
    private func packPasswordMatches(_ password: String) throws -> Bool {
        guard let text = try meta(Self.packPasswordKey), let d = Data(base64Encoded: text) else { return false }
        return try withTemporaryFiles { a, b in
            try d.write(to: URL(fileURLWithPath: a))
            do { try SealedFile.open(a, to: b, password: password); return true } catch let e as SealError where e == .wrongPassword { return false }
        }
    }
    private func rememberPackPassword(_ password: String) throws {
        try withTemporaryFiles { a, b in
            try Data("screentool".utf8).write(to: URL(fileURLWithPath: a))
            try SealedFile.seal(a, to: b, password: password)
            try setMeta(Self.packPasswordKey, Data(contentsOf: URL(fileURLWithPath: b)).base64EncodedString())
        }
    }
    private func withTemporaryFiles<T>(_ body: (String, String) throws -> T) throws -> T {
        let base = NSTemporaryDirectory() + "sti-check-\(UUID().uuidString)"
        defer { for s in ["a", "b"] { try? FileManager.default.removeItem(atPath: base + s) } }
        return try body(base + "a", base + "b")
    }
}
