import Foundation

/// Eine Gruppe byte-identischer Dateien (gleicher SHA-256) an verschiedenen Orten.
public struct DuplicateGroup: Identifiable, Sendable, Encodable {
    public struct File: Identifiable, Sendable, Encodable {
        public var path: String
        public var createdAt: String?
        public var modifiedAt: String?
        public var id: String { path }
    }
    public var imageID: Int64
    public var sha256: String
    public var byteSize: Int64
    /// Mindestens zwei Dateien, älteste zuerst.
    public var files: [File]
    public var id: Int64 { imageID }
    /// Speicherplatz aller Dateien bis auf eine.
    public var redundantBytes: Int64 { byteSize * Int64(files.count - 1) }
}

public struct DuplicateReport: Sendable, Encodable {
    public var groups: [DuplicateGroup] = []
    /// Seit dem letzten Lauf verschwundene oder geänderte Dateien: nicht gewertet, erst neu indizieren.
    public var outdated: [String] = []
    /// Dateien, deren Zustand nicht prüfbar war (z. B. fehlende Rechte): nicht gewertet.
    public var unreadable: [String] = []
    public var redundantFiles: Int { groups.reduce(0) { $0 + $1.files.count - 1 } }
    public var redundantBytes: Int64 { groups.reduce(0) { $0 + $1.redundantBytes } }
}

/// Findet doppelte Dateien anhand der beim Indizieren berechneten Hashes. Liest nur Dateiattribute, ändert nichts.
public enum Duplicates {
    /// `sources`: nur Orte in diesen Quellordnern. Verweise auf dieselbe Datei (Symlink, Hardlink) zählen nicht als Kopie.
    public static func find(store: IndexStore, sources: [String]) async throws -> DuplicateReport {
        let roots = Set(sources.map { URL(fileURLWithPath: $0, isDirectory: true).standardizedFileURL.path })
        let rows = try await store.rows("""
            SELECT f.image_id, i.sha256, i.byte_size, f.source_root, f.abs_path, f.fs_size, f.fs_created_at, f.fs_modified_at
            FROM file_location f JOIN image i ON i.id = f.image_id
            WHERE f.is_current = 1 AND f.image_id IN
                (SELECT image_id FROM file_location WHERE is_current = 1 GROUP BY image_id HAVING count(*) > 1)
            ORDER BY f.image_id, f.fs_created_at, f.abs_path
            """)
        var report = DuplicateReport()
        var group: DuplicateGroup?
        var inodes: Set<String> = []
        func finish() {
            if let g = group, g.files.count > 1 { report.groups.append(g) }
        }
        for r in rows {
            guard let id = r["image_id"].int, let path = r["abs_path"].text, roots.contains(r["source_root"].text ?? "") else { continue }
            if group?.imageID != id {
                finish()
                group = DuplicateGroup(imageID: id, sha256: r["sha256"].text ?? "", byteSize: r["byte_size"].int ?? 0, files: [])
                inodes = []
            }
            var st = Darwin.stat()
            guard lstat(path, &st) == 0 else {
                if errno == ENOENT || errno == ENOTDIR { report.outdated.append(path) } else { report.unreadable.append(path) }
                continue
            }
            if st.st_mode & S_IFMT == S_IFLNK { continue }
            let modified = ISOTime.string(Date(timeIntervalSince1970: TimeInterval(st.st_mtimespec.tv_sec)))
            guard Int64(st.st_size) == r["fs_size"].int, modified == r["fs_modified_at"].text else { report.outdated.append(path); continue }
            guard inodes.insert("\(st.st_dev):\(st.st_ino)").inserted else { continue }
            group?.files.append(.init(path: path, createdAt: r["fs_created_at"].text, modifiedAt: r["fs_modified_at"].text))
        }
        finish()
        report.groups.sort { ($0.redundantBytes, $1.imageID) > ($1.redundantBytes, $0.imageID) }
        return report
    }
}
