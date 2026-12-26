import CZlib
import Foundation
@testable import STCore

/// Mehrere Macs am selben Ziel (ADR 0012): Schutz vor Überschreiben, eigene Bereiche, Backups.
func macTests(base: URL) async throws {
    print("15) Mehrere Macs")
    let fm = FileManager.default, dir = base.appendingPathComponent("macs").path, pw = "Grün-Käse-42-tüv"
    try fm.createDirectory(atPath: dir + "/s3/test-bucket", withIntermediateDirectories: true)
    try fm.createDirectory(atPath: dir + "/dav", withIntermediateDirectories: true)
    let idA = "aaaaaaaaaaaaaaaa", idB = "bbbbbbbbbbbbbbbb", idC = "cccccccccccccccc"

    func store(_ name: String, _ images: Range<Int>) async throws -> IndexStore {
        let s = try IndexStore(path: "\(dir)/\(name).sqlite")
        try await add(s, images)
        return s
    }
    func add(_ s: IndexStore, _ images: Range<Int>) async throws {
        for i in images {
            _ = try await s.insert(image: NewImage(sha256: String(format: "%064x", i), byteSize: 9, uti: nil, width: 1, height: 1, dhash: nil, capturedAt: nil, capturedAtSource: nil, meta: [],
                previews: ["thumb", "readable"].map { PreviewImage(kind: $0, mime: "image/jpeg", width: 1, height: 1, data: Data(repeating: UInt8(i), count: 300)) }),
                location: FileLocationInfo(sourceRoot: "/q", relPath: "\(i).png", absPath: "/q/\(i).png", filename: "\(i).png", fileExtension: "png", createdAt: nil, modifiedAt: nil, size: 9, fileID: nil), at: ISOTime.now())
        }
    }
    let a = try await store("a", 1..<4), b = try await store("b", 10..<12)

    // MARK: Kennung
    var c = Config()
    check(c.mac == nil && c.identify(hardware: { "h1" + $0 }, name: "Büro\u{7}") && MacRegistry.isID(c.macID) && c.mac?.name == "Büro", "Kennung und Name werden vergeben, Steuerzeichen entfernt")
    let first = c.macID
    check(!c.identify(hardware: { "h1" + $0 }, name: "x") && c.macID == first, "auf demselben Mac bleibt die Kennung")
    check(!c.identify(hardware: { _ in "" }, name: "x") && c.macID == first, "Hardware nicht feststellbar: Kennung bleibt")
    check(c.identify(hardware: { "h2" + $0 }, name: "Neu") && c.macID != first && c.macName == "Neu", "kopierte Einstellungen bekommen auf einem anderen Mac eine neue Kennung")
    let conf = dir + "/config.json"
    try Data(#"{"sources":["/q"]}"#.utf8).write(to: URL(fileURLWithPath: conf))
    let one = try Config.loadIdentified(path: conf), two = try Config.loadIdentified(path: conf)
    check(one.mac != nil && one.macID == two.macID && two.sources == ["/q"], "vorhandene Einstellungen: Kennung wird einmal vergeben und gespeichert")

    // MARK: macs.json
    for bad in ["", "[]", "{}", #"{"v":2,"macs":[]}"#, #"{"v":1,"macs":["../../etc/passwd"]}"#, #"{"v":1,"root":"AAAAAAAAAAAAAAAA","macs":[]}"#,
                #"{"v":1,"macs":["aaaaaaaaaaaaaaaa\n"]}"#, "{\"v\":1,\"macs\":[" + Array(repeating: "\"\(idA)\"", count: 33).joined(separator: ",") + "]}"] {
        check((try? MacRegistry.parse(Data(bad.utf8))) == nil, "abgelehnt: \(bad.prefix(50).debugDescription)")
    }

    // MARK: Veröffentlichen, überall gleich
    let (s3, s3Port) = try s3Server(dir + "/s3"); defer { s3.terminate() }
    let dav = Process(), pipe = Pipe()
    dav.executableURL = URL(fileURLWithPath: "/usr/bin/env"); dav.standardOutput = pipe
    dav.arguments = ["python3", "-I", URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../scripts/test/webdav_server.py").standardizedFileURL.path, dir + "/dav"]
    try dav.run(); defer { dav.terminate() }
    guard let davPort = Int(String(decoding: pipe.fileHandleForReading.availableData, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)) else { throw SealError("WebDAV-Testserver startet nicht") }
    Publisher.s3RetryDelay = 0.01; defer { Publisher.s3RetryDelay = 1 }
    let secrets = PublishSecrets(publishPassword: pw, webdavPassword: "geheim-für-test", s3Secret: "geheim-schreiben-für-test")

    func config(_ t: PublishTarget, _ place: String, _ id: String, _ name: String) -> Config {
        var c = Config(); c.macID = id; c.macName = name
        switch t {
        case .folder: c.publishDirectory = "\(dir)/ordner/\(place)"
        case .webdav: c.webdavURL = "http://127.0.0.1:\(davPort)/\(place)"; c.webdavUser = "tester"
        case .s3: c.s3Endpoint = "http://127.0.0.1:\(s3Port)"; c.s3Bucket = "test-bucket"; c.s3Prefix = place; c.s3KeyID = "schreiber"
        }
        return c
    }
    func root(_ t: PublishTarget, _ place: String) -> String { switch t { case .folder: "\(dir)/ordner/\(place)"; case .webdav: "\(dir)/dav/\(place)"; case .s3: "\(dir)/s3/test-bucket/\(place)" } }
    /// Alle Dateien mit Inhalt, um „unverändert“ wirklich zu prüfen
    func tree(_ p: String, without: String? = nil) -> [String: Data] {
        var out: [String: Data] = [:]
        for f in fm.enumerator(atPath: p)?.allObjects as? [String] ?? [] where without == nil || !f.hasPrefix(without!) { if let d = fm.contents(atPath: p + "/" + f) { out[f] = d } }
        return out
    }
    func registry(_ t: PublishTarget, _ place: String) -> MacRegistry? { fm.contents(atPath: root(t, place) + "/macs.json").flatMap { try? MacRegistry.parse($0) } }
    func publish(_ s: IndexStore, _ c: Config, _ choice: MacChoice? = nil) async throws -> Publisher.Report {
        try await Publisher.publishAll(store: s, config: c, secrets: secrets, choices: choice.map { x in Dictionary(uniqueKeysWithValues: PublishTarget.allCases.map { ($0, x) }) } ?? [:])
    }
    /// Kennung, Name und Bildzahl der veröffentlichten Datenbank
    func content(_ t: PublishTarget, _ folder: String) throws -> String {
        let out = "\(dir)/lesen-\(UUID().uuidString)"
        switch t {
        case .folder: try fm.copyItem(atPath: folder + "/" + Publisher.fullName, toPath: out)
        case .webdav: try SealedFile.open(folder + "/" + Publisher.fullName + ".enc", to: out, password: pw)
        case .s3:
            try SealedFile.open(folder + "/" + Publisher.s3Name, to: out + ".gz", password: pw)
            let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/gunzip"); p.arguments = [out + ".gz"]; try p.run(); p.waitUntilExit()
        }
        let db = try Database(path: out, mode: .readOnly); defer { db.close() }
        func meta(_ k: String) throws -> String { try db.scalar("SELECT value FROM meta WHERE key = ?", k).text ?? "-" }
        return try "\(meta("mac_id").prefix(1)) \(meta("mac_name")) \(db.scalar("SELECT count(*) FROM image").int ?? 0)"
    }

    for t in PublishTarget.allCases {
        let n = t.title, A = config(t, "ziel", idA, "Büro"), B = config(t, "ziel", idB, "Zuhause"), top = root(t, "ziel")
        // Das alte Verhalten zum Vergleich: ohne Kennung ersetzt der zweite Mac den ersten
        _ = try await publish(a, config(t, "alt", "", "")); let before = tree(root(t, "alt"))
        var r = try await publish(b, config(t, "alt", "", ""))
        check(r.errors.isEmpty && !before.isEmpty && tree(root(t, "alt")) != before && registry(t, "alt") == nil, "\(n): ohne Kennung würde der zweite Mac den ersten überschreiben (nachgestellt)")

        r = try await publish(a, A); let start = try await a.stats()["images"]!
        check(try r.errors.isEmpty && content(t, top) == "a Büro \(start)" && registry(t, "ziel")?.root == idA, "\(n): erster Mac belegt den Hauptbereich \(r.errors)")
        var mine = tree(top)
        r = try await publish(b, B)
        check(r.conflicts == [t] && r.errors.count == 1 && r.messages.isEmpty && tree(top) == mine, "\(n): zweiter Mac wird angehalten, nichts verändert")
        let still = try await Publisher.isPublishDue(store: b, config: B)
        check(still, "\(n): sein Veröffentlichen bleibt fällig")
        r = try await publish(b, B, .join)
        mine["macs.json"] = nil
        let after = tree(top, without: "macs")
        check(try r.errors.isEmpty && after == mine && content(t, top + "/macs/" + idB) == "b Zuhause 2" && registry(t, "ziel")?.macs == [idB], "\(n): gemeinsam veröffentlicht, Dateien des ersten bytegleich \(r.errors)")
        let theirs = tree(top + "/macs")
        try await add(a, 4..<5); r = try await publish(a, A); let count = try await a.stats()["images"]!
        check(try r.errors.isEmpty && content(t, top) == "a Büro \(count)" && tree(top + "/macs") == theirs, "\(n): der erste veröffentlicht weiter, Bereich des zweiten bleibt")
        r = try await publish(b, B)
        check(r.errors.isEmpty, "\(n): der zweite braucht keine weitere Entscheidung")
        r = try await publish(b, config(t, "ziel", idC, "Neu"), .replace)
        check(try r.errors.isEmpty && content(t, top) == "c Neu 2" && registry(t, "ziel") == { var x = MacRegistry(); x.root = idC; x.macs = [idB]; return x }(), "\(n): bewusst ersetzt, der andere Bereich bleibt eingetragen")
        r = try await publish(a, A)
        check(r.conflicts == [t], "\(n): der verdrängte Mac wird gefragt statt zurückzuschreiben")

        // Bestand aus sti vor 0.12
        _ = try await publish(a, config(t, "bestand", "", ""))
        let old = tree(root(t, "bestand"))
        r = try await publish(b, config(t, "bestand", idB, "Zuhause"))
        check(r.conflicts == [t] && tree(root(t, "bestand")) == old, "\(n): vorhandene Datenbank ohne macs.json wird nicht überschrieben")
        r = try await publish(b, config(t, "bestand", idB, "Zuhause"), .join)
        check(r.errors.isEmpty && registry(t, "bestand")?.root == nil && registry(t, "bestand")?.macs == [idB], "\(n): beitreten, bevor der erste Mac aktualisiert ist")
        _ = try await publish(a, config(t, "bestand", "", ""))
        r = try await publish(a, config(t, "bestand", idA, "Büro"))
        check(r.errors.isEmpty && registry(t, "bestand")?.root == idA && registry(t, "bestand")?.macs == [idB], "\(n): der erste Mac erkennt nach dem Update seine eigene Datenbank \(r.errors)")

        // Nicht lesbare macs.json: nichts schreiben
        try Data("kaputt".utf8).write(to: URL(fileURLWithPath: top + "/macs.json")); let broken = tree(top)
        r = try await publish(b, B, .replace)
        check(r.errors.count == 1 && r.conflicts.isEmpty && tree(top) == broken, "\(n): unlesbare macs.json hält alles an: \(r.errors.first ?? "-")")
    }

    // Gleichzeitig: ein anderer Mac schreibt zwischen Lesen und Schreiben
    final class Shared: @unchecked Sendable { var data: Data?; var intrude: ((Shared) -> Void)? }
    func access(_ s: Shared) -> RegistryAccess { .init(read: { s.data }, write: { s.data = $0; let i = s.intrude; s.intrude = nil; i?(s) }, hasDatabase: { false }) }
    let macA = MacIdentity(id: idA, name: "A")!, race = Shared()
    race.intrude = { $0.data = Data(#"{"v":1,"root":"\#(idB)","macs":[]}"#.utf8) }
    do { _ = try await access(race).claim(macA, known: false, choice: nil); check(false, "gleichzeitig: Hauptbereich") } catch { check(error is MacConflict, "gleichzeitig: Den Hauptbereich bekommt nur einer, der andere wird gefragt") }
    race.data = Data(#"{"v":1,"root":"\#(idB)","macs":[]}"#.utf8)
    race.intrude = { $0.data = Data(#"{"v":1,"root":"\#(idB)","macs":["\#(idC)"]}"#.utf8) }
    let area = try await access(race).claim(macA, known: false, choice: .join)
    check(try area == "macs/\(idA)/" && MacRegistry.parse(race.data!).macs == [idC, idA], "gleichzeitig: ein verlorener Eintrag wird nachgetragen")

    // Kopierte Arbeits-Datenbank: gleiche db_uuid und gleicher Merkzettel, aber andere Kennung
    let A = config(.folder, "kopie", idA, "Büro")
    _ = try await publish(a, A)
    try await a.snapshot(to: dir + "/kopie.sqlite")
    let copy = try IndexStore(path: dir + "/kopie.sqlite"); let r = try await publish(copy, config(.folder, "kopie", idB, "Zuhause"))
    check(r.conflicts == [.folder], "kopierte Arbeits-Datenbank auf einem zweiten Mac wird erkannt")

    // Verschlüsselt und unverschlüsselt gemischt
    var sealed = config(.folder, "gemischt", idB, "Zuhause"); sealed.publishEncrypt = true
    _ = try await publish(a, config(.folder, "gemischt", idA, "Büro")); let mix = try await publish(b, sealed, .join)
    check(mix.errors.isEmpty && fm.fileExists(atPath: root(.folder, "gemischt") + "/" + Publisher.fullName) && fm.fileExists(atPath: root(.folder, "gemischt") + "/macs/\(idB)/" + Publisher.fullName + ".enc"), "verschlüsselt und unverschlüsselt nebeneinander, keiner löscht den anderen")

    // MARK: Backups im gemeinsamen Ordner
    let bk = dir + "/backups", mA = A.mac!, mB = sealed.mac!
    try fm.createDirectory(atPath: bk, withIntermediateDirectories: true)
    func backups() throws -> Set<String> { Set(try fm.contentsOfDirectory(atPath: bk)) }
    func legacy(_ s: IndexStore, _ stamp: String) async throws -> String {   // wie sti vor 0.12
        let tmp = "\(dir)/\(stamp).sqlite", name = "screentool-\(stamp).sqlite.gz"
        try await s.snapshot(to: tmp); try Publisher.gzipFile(from: tmp, to: bk + "/" + name); return name
    }
    let oldA = try await legacy(a, "20200101-000000"), oldB = try await legacy(b, "20200102-000000"), torn = "screentool-20200103-000000.sqlite.gz"
    try fm.contents(atPath: bk + "/" + oldA)!.dropLast(2000).write(to: URL(fileURLWithPath: bk + "/" + torn))
    var last: [String] = []
    for _ in 0..<2 { for (s, m) in [(a, mA), (b, mB)] { last.append((try await Publisher.backup(store: s, to: bk, keep: 1, mac: m) as NSString).lastPathComponent) }; try await Task.sleep(for: .seconds(1.1)) }
    check(try backups() == Set(last.suffix(2) + [torn]), "Backups: jeder Mac räumt nur seine eigenen auf (\(try backups().count)), Unlesbares bleibt")
    let kept = try backups()
    check(last[2].hasSuffix("-\(idA).sqlite.gz") && Publisher.backupUUID(bk + "/" + last[2]) != nil && kept.isDisjoint(with: [oldA, oldB]), "alte Backups ohne Kennung räumt nur der Mac auf, zu dessen Datenbank sie gehören")
    let foreign = try await legacy(b, "20200104-000000"); _ = try await Publisher.backup(store: a, to: bk, keep: 1, mac: mA)
    check(try backups().contains(foreign), "altes Backup des anderen Macs bleibt liegen")
    for s in [a, b, copy] { await s.close() }
}

/// Für den Browser-Test (web/test/test_macs.py): drei Macs am selben S3-Ziel, die ersten beiden auch in einem Ordner.
/// Mac B hat drei Bilder mit Mac A gemeinsam (eines davon dort gelöscht) und drei eigene; Mac C hat ein anderes Passwort.
func macFixture(base: URL, store: IndexStore) async throws {
    let fm = FileManager.default, dir = base.appendingPathComponent("macs-web").path, root = dir + "/s3"
    try fm.createDirectory(atPath: root + "/test-bucket", withIntermediateDirectories: true)
    let (server, port) = try s3Server(root); defer { server.terminate() }
    func copy(_ name: String, _ sql: String) async throws -> IndexStore {
        try await store.snapshot(to: "\(dir)/\(name)")
        let db = try Database(path: "\(dir)/\(name)"); defer { db.close() }
        try db.execute("DELETE FROM meta WHERE key IN ('publish_state', 'variant'); DELETE FROM pack; " + sql)
        return try IndexStore(path: "\(dir)/\(name)")
    }
    let own = "UPDATE image SET sha256 = substr(sha256, 1, 56) || '%@' WHERE id %@;"
    let b = try await copy("b.sqlite", String(format: own, "bbbbbbbb", "> 3") + """
        UPDATE file_location SET abs_path = '/Users/zwei/' || rel_path, source_root = '/Users/zwei';
        UPDATE file_location SET is_current = 0, gone_at = '2026-02-01T00:00:00Z' WHERE image_id = 2;
        """)
    let c = try await copy("c.sqlite", "DELETE FROM image WHERE id > 1;" + String(format: own, "cccccccc", "= 1"))
    for (s, id, name, pw) in [(store, "aaaaaaaaaaaaaaaa", "Mac im Büro", "Grün-Käse-42-tüv"), (b, "bbbbbbbbbbbbbbbb", "Laptop <img src=x onerror=\"window.__xss=1\">", "Grün-Käse-42-tüv"), (c, "cccccccccccccccc", "Dritter", "anderes-Passwort-für-C")] {
        var x = Config(); x.macID = id; x.macName = name
        x.s3Endpoint = "http://127.0.0.1:\(port)"; x.s3Bucket = "test-bucket"; x.s3Prefix = "ab lage"; x.s3KeyID = "schreiber"
        if id.first != "c" { x.publishDirectory = dir + "/ordner" }
        let r = try await Publisher.publishAll(store: s, config: x, secrets: PublishSecrets(publishPassword: pw, s3Secret: "geheim-schreiben-für-test"), choices: [.s3: .join, .folder: .join])
        check(r.errors.isEmpty && r.conflicts.isEmpty, "Mehrere Macs für den Browser-Test: \(r.errors)")
    }
    await b.close(); await c.close()
}

/// stv: weitere Macs neben einer lokalen Datenbank und auf einem WebDAV-Server finden.
func viewerMacTests(base: URL) async throws {
    print("16) Mehrere Macs in stv")
    let fm = FileManager.default, dir = base.appendingPathComponent("viewer-macs").path, root = dir + "/dav", cache = dir + "/cache", pw = "Grün-Käse-42-tüv"
    let a = "aaaaaaaaaaaaaaaa", b = "bbbbbbbbbbbbbbbb", c = "cccccccccccccccc"
    func put(_ rel: String, _ note: String, pad: Int = 0, sealed: Bool = false) throws {
        let to = root + "/" + rel, plain = dir + "/bau.sqlite"
        try fm.createDirectory(atPath: (to as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        for p in [plain, to] { try? fm.removeItem(atPath: p) }
        let db = try Database(path: plain); try Schema.prepare(db, path: plain)
        try db.run("INSERT INTO meta(key,value) VALUES('note',?),('pad',?)", note, String(repeating: "x", count: pad)); db.close()
        if sealed { try SealedFile.seal(plain, to: to, password: pw) } else { try fm.moveItem(atPath: plain, toPath: to) }
    }
    func list(_ place: String, _ text: String) throws { try text.write(toFile: root + "/" + place + "/macs.json", atomically: true, encoding: .utf8) }
    func note(_ path: String?) throws -> String? { guard let path else { return nil }; let db = try Database(path: path, mode: .readOnly); defer { db.close() }; return try db.scalar("SELECT value FROM meta WHERE key = 'note'").text }

    // MARK: Ordner
    let main = root + "/o/" + Publisher.fullName
    try put("o/" + Publisher.fullName, "A"); check(ViewerMacs.beside(main) == ViewerMacs(), "ohne macs.json keine weiteren Macs, kein Hinweis")
    try list("o", #"{"v":1,"root":"\#(a)","macs":["\#(b)","\#(c)"]}"#)
    try put("o/macs/\(b)/" + Publisher.fullName, "B", pad: 300_000); try put("o/macs/\(b)/" + Publisher.liteName, "b klein"); try put("o/macs/\(c)/" + Publisher.fullName + ".enc", "C", sealed: true)
    var m = ViewerMacs.beside(main)
    check(try m.root == a && m.files.map(\.id) == [b, c] && note(m.path(b)) == "B" && m.path(c)?.hasSuffix(".enc") == true && m.notes.isEmpty, "Nachbarn gefunden, auch verschlüsselt")
    check(try note(ViewerMacs.beside(main, limit: Publisher.fileSize(main) + 1000).path(b)) == "b klein", "zusammen zu groß: kompakte Fassung")
    try put("o/" + Publisher.liteName, "a klein"); check(try note(ViewerMacs.beside(root + "/o/" + Publisher.liteName).path(b)) == "b klein", "kompakt geöffnet: überall kompakt")
    try fm.removeItem(atPath: root + "/o/macs/" + c); m = ViewerMacs.beside(main); check(m.files.map(\.id) == [b] && m.notes.count == 1, "fehlende Datenbank: Hinweis, übrige bleiben")
    check(ViewerMacs.beside(root + "/o/kopie.sqlite") == ViewerMacs(), "andere Dateinamen: nur diese Datei")
    for bad in [#"{"v":1,"macs":["../../../etc"]}"#, String(repeating: " ", count: 20_000)] { try list("o", bad); m = ViewerMacs.beside(main); check(m.files.isEmpty && m.notes.count == 1, "unbrauchbare Liste: Hinweis, keine Dateien") }
    let j = try JSONSerialization.jsonObject(with: m.json()) as? [String: Any]; check(j?["macs"] as? [String] == [] && (j?["notes"] as? [String])?.count == 1, "Übergabe an die Oberfläche")

    // MARK: WebDAV
    let server = Process(), pipe = Pipe()
    server.executableURL = URL(fileURLWithPath: "/usr/bin/env"); server.standardOutput = pipe
    server.arguments = ["python3", "-I", URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../scripts/test/webdav_server.py").standardizedFileURL.path, root]
    try server.run(); defer { server.terminate() }
    guard let port = Int(String(decoding: pipe.fileHandleForReading.availableData, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)) else { throw SealError("WebDAV-Testserver startet nicht") }
    let s = try RemoteSource(url: "http://127.0.0.1:\(port)/w", user: "tester", compact: false)
    func open(limit: Int64 = ViewerMacs.limit) async throws -> RemoteMacs { let r = try RemoteMacs(source: s, password: "geheim-für-test", cache: cache, limit: limit); await r.setRetryDelay(0.01); return r }
    func now() -> RemoteMacs.Snapshot? { RemoteMacs.cached(s, cache: cache) }
    try put("w/" + Publisher.fullName, "A"); var r = try await open(); try await r.sync()
    check(try note(now()?.path) == "A" && now()?.macs.files.isEmpty == true && now()?.macs.notes.isEmpty == true, "ein Mac: wie bisher")
    let single = now()?.fingerprint
    try list("w", #"{"v":1,"root":"\#(a)","macs":["\#(b)","\#(c)"]}"#); try put("w/macs/\(b)/" + Publisher.fullName, "B", pad: 300_000); try put("w/macs/\(b)/" + Publisher.liteName, "b klein"); try put("w/macs/\(c)/" + Publisher.fullName + ".enc", "C", sealed: true)
    try await r.sync(); let both = now()
    check(try both?.macs.files.map(\.id) == [b, c] && note(both?.macs.path(b)) == "B" && both?.fingerprint != single && both?.macs.root == a, "weitere Macs geladen, als neue Fassung erkennbar")
    try await r.sync(); check(now() == both, "unverändert: gleicher Stand")
    try put("w/macs/\(b)/" + Publisher.fullName, "B2", pad: 300_000); try await r.sync(); check(try note(now()?.macs.path(b)) == "B2" && now()?.fingerprint != both?.fingerprint, "neue Fassung nur bei einem weiteren Mac")
    try put("w/macs/\(c)/" + Publisher.fullName, "untergeschoben"); try fm.removeItem(atPath: root + "/w/macs/\(c)/" + Publisher.fullName + ".enc"); try await r.sync()
    check(now()?.macs.path(c)?.hasSuffix(".enc") == true && now()?.macs.notes.count == 1, "Klartext statt Verschlüsseltem bei einem weiteren Mac: abgelehnt, bisherige Kopie bleibt")
    try list("w", #"{"v":1,"root":"\#(a)","macs":["\#(b)"]}"#); try await r.sync(); check(now()?.macs.files.map(\.id) == [b, c] && now()?.macs.notes.count == 1, "verschwundener Mac: Hinweis, letzte Fassung bleibt")
    try list("w", "kaputt"); try await r.sync(); check(now()?.macs.files.map(\.id) == [b, c] && now()?.macs.notes.count == 1, "kaputte Liste: Hinweis, bisheriger Stand bleibt")
    try list("w", #"{"v":1,"root":"\#(a)","macs":["\#(b)"]}"#); r = try await open(limit: 100_000); try await r.sync(); check(try note(now()?.macs.path(b)) == "b klein", "zusammen zu groß: kompakte Fassung vom Server")
    try fm.removeItem(atPath: root + "/w/" + Publisher.fullName)
    do { try await r.sync(); check(false, "Hauptdatenbank fehlt") } catch { check(try note(now()?.path) == "A" && now()?.macs.path(b) != nil, "Hauptdatenbank fehlt: Fehler, Kopien bleiben nutzbar") }
    try RemoteMacs.removeCache(s, cache: cache); check(try fm.contentsOfDirectory(atPath: cache).isEmpty, "Trennen entfernt alle Kopien, auch die der weiteren Macs")
}
