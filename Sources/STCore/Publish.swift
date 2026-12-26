import CryptoKit
import Foundation
import CZlib

/// Exklusive Schreibsperre (flock) – verhindert zwei gleichzeitig schreibende sti-Instanzen.
final class WriterLock: @unchecked Sendable {
    private var fd: Int32
    init(path: String) throws {
        fd = open(path, O_RDWR | O_CREAT, 0o644)
        guard fd >= 0 else { throw DatabaseError(code: errno, message: tr("Lock-Datei nicht anlegbar: \(path)"), sql: nil) }
        if flock(fd, LOCK_EX | LOCK_NB) != 0 {
            Darwin.close(fd); fd = -1
            throw DatabaseError(code: -1, message: tr("Die Datenbank wird bereits von einem anderen sti-Prozess verwendet (\(path))"), sql: nil)
        }
    }
    func release() { if fd >= 0 { flock(fd, LOCK_UN); Darwin.close(fd); fd = -1 } }
    deinit { release() }
}

public struct PublishResult: Sendable {
    public var fullPath: String
    public var litePath: String?
    public var fullBytes: Int64
    public var liteBytes: Int64?
}

/// Veröffentlicht Snapshots in den (synchronisierten) Zielordner und erstellt komprimierte Backups.
public enum Publisher {
    public static let fullName = "screentool.sqlite"
    public static let liteName = "screentool-lite.sqlite"
    /// Nur für S3: ohne Vorschaubilder, dafür mit dem Verzeichnis der Vorschaupakete. Liegt dort komprimiert und verschlüsselt.
    static let databaseNames = [fullName, liteName].flatMap { [$0, $0 + "." + SealedFile.fileExtension] }
    static let textName = "screentool-text.sqlite"
    public static let s3Name = textName + ".gz." + SealedFile.fileExtension

    /// Veröffentlicht in den Ordner `directory`: Snapshot (voll und „lite“ ohne lesbare Vorschauen) als Temp-Datei, dann atomar umbenannt.
    /// Ergebnis: rollback-journal (DELETE), keine -wal/-shm-Dateien im Sync-Ordner. Mit `password` liegen dort nur `*.sqlite.enc`.
    public static func publish(store: IndexStore, to directory: String, lite: Bool = true, password: String? = nil) async throws -> PublishResult {
        if let password { try SealedFile.checkPassword(password) }
        return try await withSnapshots(store: store, lite: lite) { try deliver($0, to: directory, password: password) }
    }

    public struct Report: Sendable {
        public var messages: [String] = []
        public var errors: [String] = []
        /// Ziele, an denen die Datenbank eines anderen Macs liegt: Der Nutzer muss entscheiden, geschrieben wurde dort nichts.
        public var conflicts: [PublishTarget] = []
        public init(messages: [String] = [], errors: [String] = []) { self.messages = messages; self.errors = errors }
    }

    /// Alle konfigurierten Ziele. Ein Fehler an einem Ziel verhindert die anderen nicht; ohne Passwort wird nie unverschlüsselt ausgewichen.
    public static func publishAll(store: IndexStore, config c: Config, secrets: PublishSecrets, choices: [PublishTarget: MacChoice] = [:]) async throws -> Report {
        guard c.hasPublishTarget else { return Report() }
        let awake = KeepAwake(tr("screentool veröffentlicht"))
        defer { withExtendedLifetime(awake) {} }
        let state = try await publishState(store, c, secrets.passwordStamp)
        // Hat dieser Mac mit genau diesen Zielen schon vollständig veröffentlicht? Dann darf eine dort liegende Datenbank ohne `macs.json` seine eigene sein.
        let known = try await store.meta(publishedKey).map { targetPart($0) == targetPart(state) } ?? false
        // Pakete vor dem Snapshot bilden: Er enthält ihr Verzeichnis. Ein Fehler hier betrifft nur S3.
        var packs: Result<Void, Error> = .success(())
        if c.s3Active { do { try await store.updatePacks(password: try required(secrets.publishPassword)) } catch { packs = .failure(error) } }
        let prepared = packs
        return try await withSnapshots(store: store, lite: c.publishDirectory != nil || c.webdavActive, text: c.s3Active, mac: c.mac) { snaps in
            var r = Report(), complete = true
            func attempt(_ kind: PublishTarget, _ body: () async throws -> Void) async throws {
                let target = kind.title
                do { try await body() } catch is CancellationError { throw CancellationError() } catch {
                    complete = false
                    if error is MacConflict { r.conflicts.append(kind) }
                    let e = "\(error)"; r.errors.append(e.hasPrefix(target) ? e : "\(target): \(e)")
                }
            }
            if let dir = c.publishDirectory {
                try await attempt(.folder) {
                    let password = c.publishEncrypt ? try required(secrets.publishPassword) : nil
                    let p = try await inArea(.folder(dir), c.mac, known, choices[.folder]) { try deliver(snaps, to: $0.isEmpty ? dir : dir + "/" + $0.dropLast(), password: password) }
                    r.messages.append(tr("Veröffentlicht\(c.publishEncrypt ? tr(" (verschlüsselt)") : ""): \(p.fullPath)"))
                }
            }
            if c.webdavActive {
                try await attempt(.webdav) {
                    var note = UploadNote(attempt: ISOTime.now(), success: try await store.meta(UploadNote.successKey))
                    let warning: String?
                    do { warning = try await upload(snaps, config: c, secrets: secrets, known: known, choice: choices[.webdav]) } catch {
                        note.error = error is CancellationError ? tr("abgebrochen") : "\(error)"
                        try await note.save(store)
                        throw error
                    }
                    note.success = ISOTime.now(); note.warning = warning
                    try await note.save(store)
                    r.messages.append(tr("Auf WebDAV veröffentlicht\(c.webdavEncrypt ? tr(" (verschlüsselt)") : tr(", UNVERSCHLÜSSELT")): \(c.webdavURL!)"))
                    if let warning { r.errors.append(warning) }
                }
            }
            if c.s3Active {
                try await attempt(.s3) {
                    var note = UploadNote(attempt: ISOTime.now(), success: try await UploadNote.load(store, .s3).success)
                    do {
                        try prepared.get()
                        let n = try await uploadS3(snaps, store: store, config: c, secrets: secrets, known: known, choice: choices[.s3])
                        r.messages.append(tr("Auf S3 veröffentlicht (verschlüsselt): Bucket \(c.s3Bucket), \(n) neue Vorschaupakete"))
                    } catch {
                        note.error = error is CancellationError ? tr("abgebrochen") : "\(error)"
                        try await note.save(store, .s3)
                        throw error
                    }
                    note.success = ISOTime.now()
                    try await note.save(store, .s3)
                }
            }
            if complete { try await store.setMeta(publishedKey, state) }
            return r
        }
    }

    /// Führt `body` im Bereich dieses Macs aus. Ohne Kennung (Tests) ist es immer der Hauptbereich.
    private static func inArea<T>(_ access: RegistryAccess, _ mac: MacIdentity?, _ known: Bool, _ choice: MacChoice?, _ body: (String) async throws -> T) async throws -> T {
        guard let mac else { return try await body("") }
        let area = try await access.claim(mac, known: known, choice: choice), result = try await body(area)
        try await access.confirm(mac, area: area)
        return result
    }

    public enum UploadTarget: String, Sendable, CaseIterable {
        case webdav, s3
        public var title: String { self == .webdav ? "WebDAV" : "S3" }
    }

    /// Ergebnis des letzten Uploads auf einen Server, als Notiz in `meta` der Arbeits-DB (`webdav_last_*`, `s3_last_*`).
    public struct UploadNote: Sendable, Equatable {
        static let successKey = "webdav_last_success"
        public var attempt: String?
        public var success: String?
        /// Gesetzt, wenn der letzte Versuch gescheitert ist.
        public var error: String?
        public var warning: String?

        public static func load(_ store: IndexStore, _ t: UploadTarget = .webdav) async throws -> UploadNote {
            let k = t.rawValue + "_last_"
            return UploadNote(attempt: try await store.meta(k + "attempt"), success: try await store.meta(k + "success"), error: try await store.meta(k + "error"), warning: try await store.meta(k + "warning"))
        }
        func save(_ store: IndexStore, _ t: UploadTarget = .webdav) async throws {
            let k = t.rawValue + "_last_"
            try await store.setMeta(k + "attempt", attempt); try await store.setMeta(k + "success", success); try await store.setMeta(k + "error", error); try await store.setMeta(k + "warning", warning)
        }
    }

    private static let publishedKey = "published_state", backupKey = "backup_revision"

    /// Inhalt, Ziele und Passwortstand: Auch ein neues Ziel, geänderte Verschlüsselung oder ein neues Passwort verlangt erneutes Veröffentlichen.
    private static func publishState(_ store: IndexStore, _ c: Config, _ passwordStamp: String?) async throws -> String {
        let targets = ([c.publishDirectory ?? "", "\(c.publishEncrypt)", c.webdavURL ?? "", c.webdavUser, "\(c.webdavEncrypt)"] + (c.s3Active ? [(try? c.s3Location().id) ?? "?"] : []) + (passwordStamp.map { ["passwort:" + $0] } ?? [])).joined(separator: "\n")
        return try await store.revision() + ":" + SHA256.hash(data: Data(targets.utf8)).prefix(6).map { String(format: "%02x", $0) }.joined()
            + (c.mac.map { ":" + $0.id + $0.name } ?? "")   // steht in der Datenbank
    }
    private static func targetPart(_ state: String) -> Substring? { let p = state.split(separator: ":", maxSplits: 2); return p.count > 1 ? p[1] : nil }

    /// Gibt es seit dem letzten vollständigen Veröffentlichen etwas Neues? Automatische Läufe laden sonst nichts hoch.
    public static func isPublishDue(store: IndexStore, config c: Config, passwordStamp: String? = nil) async throws -> Bool {
        guard c.hasPublishTarget else { return false }
        return try await store.meta(publishedKey) != publishState(store, c, passwordStamp)
    }
    public static func isBackupDue(store: IndexStore) async throws -> Bool { try await store.meta(backupKey) != store.revision() }

    struct Snapshots: Sendable {
        var directory: String
        var files: [String]   // Dateinamen: voll, ggf. lite
        func path(_ name: String) -> String { (directory as NSString).appendingPathComponent(name) }
    }

    private static func required(_ password: String?) throws -> String {
        guard let password, !password.isEmpty else { throw SealError(tr("Kein Verschlüsselungs-Passwort gesetzt – nichts veröffentlicht")) }
        try SealedFile.checkPassword(password)
        return password
    }

    /// Erzeugt die Snapshots im privaten Temp-Ordner dieses Macs (nur für den Benutzer lesbar) und räumt sie danach weg.
    /// So gelangt bei Verschlüsselung nie Klartext in einen Sync-Ordner, auch nicht kurz.
    static func withSnapshots<T: Sendable>(store: IndexStore, lite: Bool, text: Bool = false, mac: MacIdentity? = nil, _ body: (Snapshots) async throws -> T) async throws -> T {
        let fm = FileManager.default, prefix = "sti-publish-", tmp = NSTemporaryDirectory()
        for f in (try? fm.contentsOfDirectory(atPath: tmp)) ?? [] where f.hasPrefix(prefix) {   // Reste abgestürzter Prozesse
            if let pid = Int32(f.dropFirst(prefix.count).prefix { $0 != "-" }), kill(pid, 0) != 0, errno == ESRCH { try? fm.removeItem(atPath: tmp + f) }
        }
        let dir = tmp + "\(prefix)\(ProcessInfo.processInfo.processIdentifier)-\(UUID().uuidString.prefix(8))"
        try fm.createDirectory(atPath: dir, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? fm.removeItem(atPath: dir) }
        var s = Snapshots(directory: dir, files: [fullName])
        try await store.snapshot(to: s.path(fullName))
        if text {   // vor `finalize`: nur diese Fassung behält das Verzeichnis der Pakete mit ihren Schlüsseln
            try fm.copyItem(atPath: s.path(fullName), toPath: s.path(textName))
            try finalize(s.path(textName), mac: mac, keepPacks: true)
            let db = try Database(path: s.path(textName))
            try db.execute("DELETE FROM meta WHERE key = '\(IndexStore.packPasswordKey)'; DELETE FROM preview; DELETE FROM pack_upload; DELETE FROM pack WHERE retired_at IS NOT NULL")
            try db.run("INSERT INTO meta(key,value) VALUES('variant','text') ON CONFLICT(key) DO UPDATE SET value='text'")
            try db.execute("VACUUM")
            db.close()
        }
        try finalize(s.path(fullName), mac: mac)
        if lite {
            try fm.copyItem(atPath: s.path(fullName), toPath: s.path(liteName))
            let db = try Database(path: s.path(liteName))
            try db.execute("DELETE FROM preview WHERE kind = 'readable'")
            try db.run("INSERT INTO meta(key,value) VALUES('variant','lite') ON CONFLICT(key) DO UPDATE SET value='lite'")
            try db.execute("VACUUM")
            db.close()
            s.files.append(liteName)
        }
        return try await body(s)
    }

    private static func deliver(_ s: Snapshots, to directory: String, password: String?) throws -> PublishResult {
        let fm = FileManager.default
        try fm.createDirectory(atPath: directory, withIntermediateDirectories: true)
        removeStaleTemps(in: directory)
        let suffix = password == nil ? "" : "." + SealedFile.fileExtension
        var targets: [String] = []
        for name in s.files {
            let tmp = (directory as NSString).appendingPathComponent(".\(name).tmp-\(UUID().uuidString.prefix(8))")
            do {
                if let password { try SealedFile.seal(s.path(name), to: tmp, password: password) } else { try fm.copyItem(atPath: s.path(name), toPath: tmp) }
            } catch { try? fm.removeItem(atPath: tmp); throw error }
            let target = (directory as NSString).appendingPathComponent(name + suffix)
            try atomicReplace(tmp, with: target)
            targets.append(target)
        }
        // Fassung der jeweils anderen Art entfernen: Sonst läge nach dem Einschalten der Verschlüsselung der alte Klartext weiter daneben.
        for name in [fullName, liteName] {
            let old = (directory as NSString).appendingPathComponent(password == nil ? name + "." + SealedFile.fileExtension : name)
            let ours = password == nil ? SealedFile.isSealed(old) : isScreentoolDatabase(old)
            if ours { try fm.removeItem(atPath: old) }
        }
        let lite = targets.count > 1 ? targets[1] : nil
        return PublishResult(fullPath: targets[0], litePath: lite, fullBytes: fileSize(targets[0]), liteBytes: lite.map(fileSize))
    }

    private static func isScreentoolDatabase(_ path: String) -> Bool {
        guard FileManager.default.fileExists(atPath: path), let db = try? Database(path: path, mode: .readOnly) else { return false }
        defer { db.close() }
        return (try? db.scalar("SELECT value FROM meta WHERE key = 'format'").text) == Schema.formatName
    }

    /// Liefert eine Warnung, falls auf dem Server noch eine unverschlüsselte Fassung liegt (sti löscht dort nichts Fremdes).
    private static func upload(_ s: Snapshots, config c: Config, secrets: PublishSecrets, known: Bool, choice: MacChoice?) async throws -> String? {
        let password = c.webdavEncrypt ? try required(secrets.publishPassword) : nil
        guard let login = secrets.webdavPassword else { throw SealError(tr("Kein WebDAV-Passwort gesetzt")) }
        let client = try WebDAVClient(url: c.webdavURL!, user: c.webdavUser, password: login)
        defer { client.close() }
        client.uploadTag = c.macID
        try await client.prepare()
        return try await inArea(.webdav(client), c.mac, known, choice) { area in
            guard !area.isEmpty else { return try await upload(s, to: client, password: password) }
            var inner = client.base
            for part in area.split(separator: "/") {   // MKCOL legt immer nur eine Ebene an
                inner.appendPathComponent(String(part))
                let sub = try WebDAVClient(url: inner.absoluteString, user: c.webdavUser, password: login)
                defer { sub.close() }
                try await sub.prepare()
            }
            let own = try WebDAVClient(url: inner.absoluteString, user: c.webdavUser, password: login)
            defer { own.close() }
            own.uploadTag = c.macID
            return try await upload(s, to: own, password: password)
        }
    }

    private static func upload(_ s: Snapshots, to client: WebDAVClient, password: String?) async throws -> String? {
        for name in s.files {
            if let password {
                let sealed = s.path(name + "." + SealedFile.fileExtension)
                try SealedFile.seal(s.path(name), to: sealed, password: password)
                try await client.upload(sealed, as: name + "." + SealedFile.fileExtension)
                try FileManager.default.removeItem(atPath: sealed)
            } else { try await client.upload(s.path(name), as: name) }
        }
        guard password != nil else { return nil }
        var plain: [String] = []
        for name in s.files where try await client.exists(name) { plain.append(name) }
        return plain.isEmpty ? nil : tr("WebDAV: Auf dem Server liegt noch eine unverschlüsselte Fassung (\(plain.joined(separator: ", "))). Bitte dort löschen.")
    }

    /// Erst neue Pakete, dann die Text-Datenbank, die auf sie verweist: Leser sehen immer einen vollständigen Stand. Liefert die Zahl neuer Pakete.
    private static func uploadS3(_ s: Snapshots, store: IndexStore, config c: Config, secrets: PublishSecrets, known: Bool, choice: MacChoice?) async throws -> Int {
        let password = try required(secrets.publishPassword)
        guard let secret = secrets.s3Secret, !secret.isEmpty else { throw SealError(tr("Kein geheimer S3-Schlüssel gespeichert")) }
        let whole = try c.s3Location(), top = S3Client(whole, secret: secret)
        defer { top.close() }
        top.retryDelay = s3RetryDelay
        return try await inArea(.s3(top), c.mac, known, choice) { try await uploadS3(s, store: store, to: whole.within($0), secret: secret, password: password) }
    }

    private static func uploadS3(_ s: Snapshots, store: IndexStore, to location: S3Location, secret: String, password: String) async throws -> Int {
        let client = S3Client(location, secret: secret), fm = FileManager.default
        defer { client.close() }
        client.retryDelay = s3RetryDelay
        // Maßgeblich ist, was wirklich auf dem Server liegt: So heilen auch dort gelöschte Dateien und zurückgespielte Backups.
        let present = try await client.list(PreviewPacks.folder)
        var new = 0
        for p in try await store.activePacks() {
            if present[p.name] == p.byteSize { try await store.notePackUpload(p.id, target: location.id, done: true); continue }
            let data = try await store.packBytes(p.id)
            guard Int64(data.count) == p.byteSize, S3Client.hex(SHA256.hash(data: data)) == p.sha256 else {
                try await store.retirePack(p.id)
                throw SealError(tr("Eine Vorschau hat sich während des Hochladens geändert – beim nächsten Mal wird neu gepackt"))
            }
            try await store.notePackUpload(p.id, target: location.id, done: false)
            try await client.put(data, as: p.name)
            try await store.notePackUpload(p.id, target: location.id, done: true)
            new += 1
        }
        let gz = s.path(textName + ".gz"), sealed = s.path(s3Name)
        try gzipFile(from: s.path(textName), to: gz)
        try SealedFile.seal(gz, to: sealed, password: password)
        try await client.put(file: sealed, as: s3Name)
        for f in [gz, sealed] { try fm.removeItem(atPath: f) }
        for p in try await store.expiredPacks(target: location.id) {
            try await client.delete(p.name)
            try await store.forgetPackUpload(p.id, target: location.id)
        }
        return new
    }
    nonisolated(unsafe) static var s3RetryDelay = 1.0   // Tests verkürzen das

    /// Entfernt eigene Temp-Dateien, die ein abgestürzter Lauf hinterlassen hat (älter als eine Stunde).
    static func removeStaleTemps(in directory: String, mac: MacIdentity? = nil) {
        let fm = FileManager.default
        for f in (try? fm.contentsOfDirectory(atPath: directory)) ?? [] where f.hasPrefix(".\(fullName).tmp-") || f.hasPrefix(".\(liteName).tmp-")
            || (f.hasSuffix(".tmp") && backupDate(String(f.dropLast(4))) != nil && [nil, mac?.id].contains(backupMac(String(f.dropLast(4))))) {
            let p = (directory as NSString).appendingPathComponent(f)
            if let d = (try? fm.attributesOfItem(atPath: p))?[.modificationDate] as? Date, d.timeIntervalSinceNow < -3600 { try? fm.removeItem(atPath: p) }
        }
    }

    /// Erzeugt `screentool-YYYYMMDD-HHMMSS-<Kennung des Macs>.sqlite.gz` und räumt danach auf (siehe `backupsToKeep`), aber nur unter den Backups dieses Macs.
    @discardableResult
    public static func backup(store: IndexStore, to directory: String, keep: Int, smart: Bool = false, mac: MacIdentity? = nil) async throws -> String {
        let awake = KeepAwake(tr("screentool erstellt ein Backup"))
        defer { withExtendedLifetime(awake) {} }
        let fm = FileManager.default
        try fm.createDirectory(atPath: directory, withIntermediateDirectories: true)
        removeStaleTemps(in: directory, mac: mac)
        let stamp = backupStamp()
        let tmpDB = NSTemporaryDirectory() + "screentool-backup-\(UUID().uuidString).sqlite"
        defer { try? fm.removeItem(atPath: tmpDB) }
        let revision = try await store.revision()
        try await store.snapshot(to: tmpDB)
        try finalize(tmpDB, mac: mac, keepPacks: true)   // Backup dieses Macs: sonst müssten nach dem Zurückspielen alle Pakete neu hochgeladen werden
        let target = (directory as NSString).appendingPathComponent("screentool-\(stamp)\(mac.map { "-" + $0.id } ?? "").sqlite.gz")
        let tmpGz = target + ".tmp"
        defer { try? fm.removeItem(atPath: tmpGz) }   // nach Erfolg schon umbenannt
        try gzipFile(from: tmpDB, to: tmpGz)
        // Ältere Backups fallen erst weg, wenn das neue sicher auf der Platte liegt und sich vollständig zurücklesen lässt.
        try atomicReplace(tmpGz, with: target) { try verifyGzip(tmpGz, matches: tmpDB) }
        let foreign = mac == nil ? [] : try await foreignBackups(in: directory, store: store, keep: keep, mac: mac!)
        try rotateBackups(in: directory, keep: keep, smart: smart, protect: (target as NSString).lastPathComponent, mac: mac, sparing: foreign)
        try await store.setMeta(backupKey, revision)
        return target
    }

    /// Löscht überzählige Backups. Dateien, deren Name nicht genau dem Muster entspricht (z. B. umbenannte Kopien), bleiben unberührt.
    public static func rotateBackups(in directory: String, keep: Int, smart: Bool = false, protect: String? = nil, mac: MacIdentity? = nil, sparing foreign: Set<String> = []) throws {
        let fm = FileManager.default
        guard keep > 0 else { return }
        let names = try fm.contentsOfDirectory(atPath: directory).filter { backupDate($0) != nil && [nil, mac?.id].contains(backupMac($0)) && !foreign.contains($0) }
        var kept = backupsToKeep(names, keep: keep, smart: smart)
        if let protect { kept.insert(protect) }   // auch bei verstellter Uhr nie das gerade erstellte löschen
        for f in names where !kept.contains(f) { try fm.removeItem(atPath: (directory as NSString).appendingPathComponent(f)) }
    }

    /// Backups ohne Kennung (sti vor 0.12), die nicht zu dieser Datenbank gehören oder sich nicht prüfen lassen. Sie bleiben liegen.
    /// Dafür muss jedes einmal entpackt werden; das Ergebnis merkt sich die Arbeits-DB.
    private static func foreignBackups(in directory: String, store: IndexStore, keep: Int, mac: MacIdentity) async throws -> Set<String> {
        let names = try FileManager.default.contentsOfDirectory(atPath: directory).filter { backupDate($0) != nil && [nil, mac.id].contains(backupMac($0)) }
        let old = names.filter { backupMac($0) == nil }
        guard names.count > keep, !old.isEmpty else { return [] }   // es wird nichts gelöscht
        let own = try await store.meta("db_uuid")
        var known = try await store.meta(ownersKey).flatMap { try? JSONDecoder().decode([String: Bool].self, from: Data($0.utf8)) } ?? [:], now: [String: Bool] = [:]
        for n in old {
            let path = (directory as NSString).appendingPathComponent(n), key = "\(n)/\(fileSize(path))"
            now[key] = known.removeValue(forKey: key) ?? (own != nil && backupUUID(path) == own)
        }
        try await store.setMeta(ownersKey, String(decoding: JSONEncoder().encode(now), as: UTF8.self))
        return Set(old.filter { now["\($0)/\(fileSize((directory as NSString).appendingPathComponent($0)))"] != true })
    }
    private static let ownersKey = "backup_owners"

    /// `db_uuid` aus einem Backup; nil, wenn es sich nicht vollständig lesen lässt.
    static func backupUUID(_ gz: String) -> String? {
        let tmp = NSTemporaryDirectory() + "sti-check-\(UUID().uuidString).sqlite"
        defer { try? FileManager.default.removeItem(atPath: tmp) }
        guard FileManager.default.createFile(atPath: tmp, contents: nil, attributes: [.posixPermissions: 0o600]), let out = FileHandle(forWritingAtPath: tmp), let z = gzopen(gz, "rb") else { return nil }
        var buffer = [UInt8](repeating: 0, count: 1 << 20), n: Int32 = 0
        repeat {
            n = gzread(z, &buffer, UInt32(buffer.count))
            if n > 0, (try? out.write(contentsOf: buffer[0..<Int(n)])) == nil { n = -1 }
        } while n > 0
        let complete = gzclose(z) == Z_OK && n == 0
        try? out.close()
        guard complete, let db = try? Database(path: tmp, mode: .readOnly) else { return nil }
        defer { db.close() }
        return try? db.scalar("SELECT value FROM meta WHERE key = 'db_uuid'").text
    }

    /// Ab mehr als so vielen Backups verteilt „Smart“ zusätzlich auf Wochen.
    public static let smartDailyLimit = 10
    public static let smartDays = 7

    /// Welche Backups bleiben; höchstens `keep`, immer die neuesten zuerst.
    /// Ohne `smart` (oder unter 3) alle. Mit `smart` das neueste je Tag; bei mehr als 10 nur für die letzten 7 Kalendertage, davor das neueste je Woche.
    public static func backupsToKeep(_ names: [String], keep: Int, smart: Bool, now: Date = Date(), calendar: Calendar? = nil) -> Set<String> {
        let all = names.compactMap { n in backupDate(n).map { (name: n, date: $0) } }.sorted { ($0.date, $0.name) > ($1.date, $1.name) }
        guard smart, keep >= Config.smartBackupsMinimum else { return Set(all.prefix(max(keep, 0)).map(\.name)) }
        var cal = Calendar(identifier: .iso8601)   // Woche beginnt am Montag, Tage in Ortszeit
        cal.timeZone = .current
        if let calendar { cal = calendar }
        let today = cal.startOfDay(for: now), windowStart = cal.date(byAdding: .day, value: 1 - smartDays, to: today) ?? today
        var days = Set<Date>(), weeks = Set<Date>(), kept: [String] = []
        for b in all {
            let day = cal.startOfDay(for: b.date), week = cal.dateInterval(of: .weekOfYear, for: b.date)?.start ?? day
            let daily = keep <= smartDailyLimit || day >= windowStart
            // Eine Woche, aus der schon ein neueres Backup bleibt, braucht kein weiteres.
            guard daily ? !days.contains(day) : !weeks.contains(week) else { continue }
            days.insert(day); weeks.insert(week); kept.append(b.name)
        }
        return Set(kept.prefix(keep))
    }

    /// Zeitpunkt aus `screentool-YYYYMMDD-HHMMSS[-<Kennung>].sqlite.gz` (UTC); nil bei jedem anderen Namen.
    static func backupDate(_ name: String) -> Date? {
        guard name.hasPrefix("screentool-"), name.hasSuffix(".sqlite.gz") else { return nil }
        let stamp = String(name.dropFirst(11).dropLast(backupMac(name) == nil ? 10 : 27))
        guard let d = stampFormatter().date(from: stamp), stampFormatter().string(from: d) == stamp else { return nil }
        return d
    }

    static func backupMac(_ name: String) -> String? {
        let p = name.dropLast(10).split(separator: "-", omittingEmptySubsequences: false)
        return p.count == 4 && MacRegistry.isID(String(p[3])) ? String(p[3]) : nil
    }

    static func backupStamp(_ date: Date = Date()) -> String { stampFormatter().string(from: date) }

    private static func stampFormatter() -> DateFormatter {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "yyyyMMdd-HHmmss"
        f.isLenient = false
        return f
    }

    private static func finalize(_ path: String, mac: MacIdentity? = nil, keepPacks: Bool = false) throws {
        let db = try Database(path: path)
        try db.execute("PRAGMA journal_mode = DELETE")
        try db.run("INSERT INTO meta(key,value) VALUES('published_at',?) ON CONFLICT(key) DO UPDATE SET value=excluded.value",
                   ISOTime.now())
        try db.execute("PRAGMA secure_delete = ON")   // Schlüssel nicht in freien Seiten zurücklassen
        // betrifft nur diesen Mac, kann den Servernamen enthalten
        try db.execute("DELETE FROM meta WHERE key IN ('webdav_last_attempt','webdav_last_error','webdav_last_warning','s3_last_attempt','s3_last_error','s3_last_warning','backup_owners','mac_id','mac_name')")
        if let mac { try db.run("INSERT INTO meta(key,value) VALUES('mac_id',?),('mac_name',?)", mac.id, mac.name) }
        if !keepPacks { try db.execute("DELETE FROM pack_upload; DELETE FROM pack_item; DELETE FROM pack; DELETE FROM meta WHERE key = '\(IndexStore.packPasswordKey)'") }
        db.close()
    }

    nonisolated(unsafe) static var beforeReplace: ((String) throws -> Void)?   // nur für Tests

    /// Erst Inhalt sichern (und prüfen), dann umbenennen, dann den Ordnereintrag sichern:
    /// So steht nach einem Stromausfall die alte oder die neue Datei da, nie eine halbe.
    private static func atomicReplace(_ tmp: String, with target: String, verify: () throws -> Void = {}) throws {
        do {
            try beforeReplace?(tmp)
            try WorkDatabase.syncToDisk(tmp)
            try verify()
        } catch { try? FileManager.default.removeItem(atPath: tmp); throw error }
        // rename(2) ersetzt atomar auf demselben Volume.
        if rename(tmp, target) != 0 {
            let e = errno
            try? FileManager.default.removeItem(atPath: tmp)
            throw DatabaseError(code: e, message: tr("Umbenennen fehlgeschlagen: \(tmp) → \(target): \(String(cString: strerror(e)))"), sql: nil)
        }
        try syncDirectory((target as NSString).deletingLastPathComponent)
    }

    private static func syncDirectory(_ path: String) throws {
        let fd = Darwin.open(path, O_RDONLY)
        guard fd >= 0 else { throw LocationError(tr("Ordner nicht sicher schreibbar: \(String(cString: strerror(errno)))")) }
        defer { Darwin.close(fd) }
        if fcntl(fd, F_FULLFSYNC) == 0 || fsync(fd) == 0 { return }
        // Manche Netzlaufwerke kennen das für Ordner nicht; der Inhalt der Datei ist dann trotzdem schon gesichert.
        if ![EINVAL, ENOTSUP, EBADF, ENOTTY].contains(errno) { throw LocationError(tr("Ordner nicht sicher schreibbar: \(String(cString: strerror(errno)))")) }
    }

    /// Entpackt das Backup probeweise und vergleicht es mit dem Original.
    static func verifyGzip(_ gz: String, matches source: String) throws {
        let bad = DatabaseError(code: -1, message: tr("Das neue Backup ist unvollständig und wurde verworfen; ältere Backups bleiben erhalten"), sql: nil)
        guard let z = gzopen(gz, "rb") else { throw bad }
        defer { gzclose(z) }
        let original = try FileHandle(forReadingFrom: URL(fileURLWithPath: source))
        defer { try? original.close() }
        var buffer = [UInt8](repeating: 0, count: 1 << 20), done = false
        while !done {
            try autoreleasepool {
                let n = gzread(z, &buffer, UInt32(buffer.count))
                guard n >= 0 else { throw bad }
                if n == 0 {
                    var code: Int32 = 0
                    _ = gzerror(z, &code)
                    guard code == Z_OK || code == Z_STREAM_END, try (original.read(upToCount: 1) ?? Data()).isEmpty else { throw bad }
                    done = true
                    return
                }
                var expected = Data()
                while expected.count < Int(n), let more = try original.read(upToCount: Int(n) - expected.count), !more.isEmpty { expected.append(more) }
                guard expected.elementsEqual(buffer[0..<Int(n)]) else { throw bad }
            }
        }
    }

    static func fileSize(_ path: String) -> Int64 {
        ((try? FileManager.default.attributesOfItem(atPath: path)[.size]) as? NSNumber)?.int64Value ?? 0
    }

    /// gzip-Kompression (zlib, RFC 1952) – mit Standardwerkzeugen auf allen Plattformen entpackbar.
    public static func gzipFile(from src: String, to dst: String, level: Int32 = 6) throws {
        guard let input = InputStream(fileAtPath: src), let output = OutputStream(toFileAtPath: dst, append: false) else {
            throw DatabaseError(code: -1, message: tr("gzip: Datei nicht öffenbar"), sql: nil)
        }
        input.open(); output.open()
        defer { input.close(); output.close() }
        var strm = z_stream()
        guard deflateInit2_(&strm, level, Z_DEFLATED, 15 + 16, 8, Z_DEFAULT_STRATEGY, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size)) == Z_OK else {
            throw DatabaseError(code: -1, message: tr("gzip: deflateInit fehlgeschlagen"), sql: nil)
        }
        defer { deflateEnd(&strm) }
        let chunk = 1 << 20
        var inBuf = [UInt8](repeating: 0, count: chunk)
        var outBuf = [UInt8](repeating: 0, count: chunk)
        var flush = Z_NO_FLUSH
        repeat {
            let n = input.read(&inBuf, maxLength: chunk)
            if n < 0 { throw DatabaseError(code: -1, message: tr("gzip: Lesefehler"), sql: nil) }
            flush = n == 0 ? Z_FINISH : Z_NO_FLUSH
            try inBuf.withUnsafeMutableBufferPointer { inPtr in
                strm.next_in = inPtr.baseAddress
                strm.avail_in = UInt32(n)
                repeat {
                    try outBuf.withUnsafeMutableBufferPointer { outPtr in
                        strm.next_out = outPtr.baseAddress
                        strm.avail_out = UInt32(chunk)
                        let rc = deflate(&strm, flush)
                        if rc == Z_STREAM_ERROR { throw DatabaseError(code: rc, message: tr("gzip: deflate-Fehler"), sql: nil) }
                        let have = chunk - Int(strm.avail_out)
                        if have > 0, output.write(outPtr.baseAddress!, maxLength: have) != have {
                            throw DatabaseError(code: -1, message: tr("gzip: Schreibfehler"), sql: nil)
                        }
                    }
                } while strm.avail_out == 0
            }
        } while flush != Z_FINISH
    }
}
