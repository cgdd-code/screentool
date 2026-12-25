import Foundation
import UniformTypeIdentifiers

/// Bekannte Orte eines Bildes laut Datenbank: Quellordner auf dem Mac mit sti und Pfad relativ dazu.
public struct OriginalFile: Codable, Sendable {
    public struct Place: Codable, Sendable, Hashable {
        public var root: String, rel: String
        /// Ältere Datenbanken enthalten hinter Symlinks absolute statt relativer Pfade.
        public init(root: String, rel: String) {
            self.root = root
            let base = [root + "/", "/private" + root + "/"].first { rel.hasPrefix($0) }
            self.rel = base.map { String(rel.dropFirst($0.count)) } ?? rel
        }
    }
    public var sha256: String, size: Int64, places: [Place]
    public init(sha256: String, size: Int64, places: [Place]) { self.sha256 = sha256; self.size = size; self.places = places }
}

/// Findet Originaldateien auf einem Gerät, auf dem sie unter einem anderen absoluten Pfad liegen. Nur lesend.
public struct Originals: Codable, Sendable, Equatable {
    /// Quellordner laut Datenbank → Ordner auf diesem Gerät
    public var folders: [String: String] = [:]
    /// SHA-256 → Pfad, für Dateien, die hier an anderer Stelle liegen
    public var moved: [String: String] = [:]
    public init() {}

    public enum Finding: Sendable, Equatable {
        case found(String)
        /// Am erwarteten Ort liegt eine Datei mit anderem Inhalt.
        case changed(String)
        case missing
        /// Noch kein Ordner zugeordnet und keiner erraten.
        case unassigned
    }

    public struct Report: Codable, Sendable, Equatable {
        public var total = 0, inPlace = 0, moved = 0, missing = 0
        /// davon nur in der Cloud vorhanden (nicht heruntergeladen)
        public var onlineOnly = 0
        public var folders: [String: String] = [:]
    }

    public static func load(_ path: String) -> Originals {
        (try? Data(contentsOf: URL(fileURLWithPath: path))).flatMap { try? JSONDecoder().decode(Originals.self, from: $0) } ?? Originals()
    }
    public func save(_ path: String) throws {
        try FileManager.default.createDirectory(atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        try JSONEncoder().encode(self).write(to: URL(fileURLWithPath: path), options: .atomic)
    }

    // MARK: Einzelnes Bild

    /// Sucht das Original und prüft den Inhalt per SHA-256. Merkt sich dabei erratene Ordner. `database`: Pfad der geöffneten Datenbank als Anhaltspunkt.
    public mutating func locate(_ f: OriginalFile, database: String? = nil) throws -> Finding {
        var changed: String?, assigned = false
        for p in f.places {
            guard Self.isSafe(p.rel) else { continue }
            let known = folders[p.root]
            if known != nil { assigned = true }
            for folder in known.map({ [$0] }) ?? Self.guesses(p.root, database: database) {
                let path = folder + "/" + p.rel
                guard let st = Self.info(path) else { continue }
                if st.size == f.size, try fileSHA256(path) == f.sha256 {
                    folders[p.root] = folder
                    return .found(path)
                }
                if known != nil { changed = path }
            }
        }
        if let path = moved[f.sha256], Self.isImage(path), let st = Self.info(path), st.size == f.size, try fileSHA256(path) == f.sha256 { return .found(path) }
        if let changed { return .changed(changed) }
        return assigned ? .missing : .unassigned
    }

    /// Naheliegende Orte: derselbe Pfad, derselbe Pfad im eigenen Benutzerordner, neben der Datenbank.
    static func guesses(_ root: String, database: String?, home: String = NSHomeDirectory()) -> [String] {
        let parts = root.split(separator: "/").map(String.init)
        var out = [root]
        if parts.count > 2, ["Users", "home"].contains(parts[0]) { out.append(home + "/" + parts.dropFirst(2).joined(separator: "/")) }
        if let database, !parts.isEmpty {
            var dir = URL(fileURLWithPath: database).deletingLastPathComponent()
            for _ in 0..<4 where dir.path != "/" {
                for n in 1...min(3, parts.count) { out.append(dir.path + "/" + parts.suffix(n).joined(separator: "/")) }
                dir.deleteLastPathComponent()
            }
        }
        var seen = Set<String>()
        return out.filter { seen.insert($0).inserted }
    }

    // MARK: Abgleich eines Ordners

    /// Vergleicht `folder` mit den Pfaden aus der Datenbank. Der passende Ordner wird auch gefunden, wenn eine Ebene zu hoch oder zu tief
    /// gewählt ist. An anderer Stelle liegende Dateien werden über Größe und SHA-256 bestätigt; reine Cloud-Dateien werden nicht geladen.
    public mutating func scan(_ files: [OriginalFile], folder: String, progress: (Int, Int) -> Void = { _, _ in }) throws -> Report {
        struct Entry { let path: String, name: String, size: Int64, online: Bool }
        let extensions = Set(files.flatMap { $0.places.map { ($0.rel as NSString).pathExtension.lowercased() } })
        var bySize: [Int64: [Entry]] = [:], count = 0
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: folder, isDirectory: &isDir), isDir.boolValue,
              let en = FileManager.default.enumerator(at: URL(fileURLWithPath: folder, isDirectory: true), includingPropertiesForKeys: nil, options: [.skipsHiddenFiles, .skipsPackageDescendants]) else {
            throw SealError(tr("Ordner nicht lesbar: \(folder)"))
        }
        for case let u as URL in en where extensions.contains(u.pathExtension.lowercased()) {
            count += 1
            if count % 200 == 0 { try Task.checkCancellation(); progress(count, 0) }
            guard let st = Self.info(u.path) else { continue }
            bySize[st.size, default: []].append(Entry(path: u.path, name: Self.key(u.lastPathComponent), size: st.size, online: st.online))
        }

        // Jeder Treffer mit passendem Namen, Größe und Pfadende stimmt für den Ordner, der sich daraus ergibt.
        var votes: [String: [String: Int]] = [:]
        for f in files {
            guard let entries = bySize[f.size] else { continue }
            for p in Set(f.places) where Self.isSafe(p.rel) {
                let rel = Self.key(p.rel).split(separator: "/")
                for e in entries where e.name == String(rel.last!) {
                    let parts = e.path.split(separator: "/")
                    guard parts.count > rel.count, zip(parts.suffix(rel.count), rel).allSatisfy({ Self.key(String($0)) == $1 }) else { continue }
                    votes[p.root, default: [:]]["/" + parts.dropLast(rel.count).joined(separator: "/"), default: 0] += 1
                }
            }
        }
        for (root, v) in votes { folders[root] = v.max { ($0.value, -$0.key.count, $1.key) < ($1.value, -$1.key.count, $0.key) }!.key }

        var r = Report()
        for (i, f) in files.enumerated() {
            try Task.checkCancellation()
            if i % 50 == 0 { progress(i, files.count) }
            r.total += 1
            let known = folders
            if let st = f.places.compactMap({ p in Self.isSafe(p.rel) ? known[p.root].flatMap { Self.info($0 + "/" + p.rel) } : nil }).first(where: { $0.size == f.size }) {
                r.inPlace += 1; if st.online { r.onlineOnly += 1 }
                moved[f.sha256] = nil
                continue
            }
            let names = Set(f.places.map { Self.key(($0.rel as NSString).lastPathComponent) })
            let candidates = (bySize[f.size] ?? []).sorted { names.contains($0.name) && !names.contains($1.name) }
            // Nicht lesbare Kandidaten gelten als kein Treffer; das Ergebnis weist sie als fehlend aus.
            if let hit = try candidates.first(where: { e in
                if e.online { return names.contains(e.name) }
                do { return try fileSHA256(e.path) == f.sha256 } catch is CancellationError { throw CancellationError() } catch { return false }
            }) {
                r.moved += 1; if hit.online { r.onlineOnly += 1 }
                moved[f.sha256] = hit.path
            } else { r.missing += 1; moved[f.sha256] = nil }
        }
        progress(files.count, files.count)
        r.folders = folders.filter { root, _ in files.contains { $0.places.contains { $0.root == root } } }
        return r
    }

    // MARK: Hilfen

    private static func key(_ s: String) -> String { s.precomposedStringWithCanonicalMapping.lowercased() }

    /// Pfade stammen aus der Datenbank: nur Bilder unterhalb des zugeordneten Ordners zulassen.
    static func isSafe(_ rel: String) -> Bool {
        !rel.hasPrefix("/") && !rel.contains("\0") && !rel.split(separator: "/", omittingEmptySubsequences: false).contains { $0.isEmpty || $0 == ".." || $0 == "." } && isImage(rel)
    }
    static func isImage(_ path: String) -> Bool { UTType(filenameExtension: (path as NSString).pathExtension)?.conforms(to: .image) == true }

    private static func info(_ path: String) -> (size: Int64, online: Bool)? {
        var st = Darwin.stat()
        guard stat(path, &st) == 0, st.st_mode & S_IFMT == S_IFREG else { return nil }
        return (Int64(st.st_size), st.st_flags & 0x4000_0000 != 0)   // SF_DATALESS: Inhalt liegt nur in der Cloud
    }
}
