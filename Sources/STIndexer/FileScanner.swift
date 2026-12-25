import Foundation
import STCore

/// Dateiinformationen aus stat(2) – ohne den Inhalt zu lesen.
public struct ScannedFile: Sendable {
    public var url: URL
    public var location: FileLocationInfo
    /// Online-only-Platzhalter eines Sync-Dienstes (File Provider, SF_DATALESS).
    public var isPlaceholder: Bool
}

public enum FileScanner {
    /// SF_DATALESS aus <sys/stat.h>: Inhalt liegt nur in der Cloud.
    static let SF_DATALESS: UInt32 = 0x4000_0000

    /// Listet alle Bilddateien unter `root` (rekursiv, ohne versteckte Dateien und Pakete).
    public static func enumerate(root: String, extensions: Set<String>) throws -> [URL] {
        let rootURL = URL(fileURLWithPath: root, isDirectory: true).standardizedFileURL
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: rootURL.path, isDirectory: &isDir), isDir.boolValue else {
            throw AnalyzerError(tr("Quellordner nicht vorhanden: \(root)"))
        }
        var errors: [String] = []
        guard let en = FileManager.default.enumerator(at: rootURL, includingPropertiesForKeys: [.isRegularFileKey],
                                                      options: [.skipsHiddenFiles, .skipsPackageDescendants],
                                                      errorHandler: { url, err in errors.append("\(url.path): \(err)"); return true }) else {
            throw AnalyzerError(tr("Ordner nicht lesbar: \(root)"))
        }
        var out: [URL] = []
        for case let url as URL in en where extensions.contains(url.pathExtension.lowercased()) {
            out.append(url)
        }
        if !errors.isEmpty { FileHandle.standardError.write(Data(tr("Warnung: \(errors.count) Pfade nicht lesbar, z. B. \(errors[0])\n").utf8)) }
        return out.sorted { $0.path < $1.path }
    }

    public static func stat(url: URL, root: String) throws -> ScannedFile {
        var st = Darwin.stat()
        guard lstat(url.path, &st) == 0 else {
            throw AnalyzerError(tr("stat fehlgeschlagen: \(url.path): \(String(cString: strerror(errno)))"))
        }
        let rootPath = URL(fileURLWithPath: root).standardizedFileURL.path
        var rel = url.path
        // Die Aufzählung löst Symlinks im Quellordner auf (z. B. /var → /private/var); dann gegen den echten Pfad kürzen.
        let real = realpath(rootPath, nil).map { p in defer { free(p) }; return String(cString: p) }
        for base in [rootPath, real].compactMap({ $0 }) where rel.hasPrefix(base + "/") { rel = String(rel.dropFirst(base.count + 1)); break }
        func date(_ ts: timespec) -> String { ISOTime.string(Date(timeIntervalSince1970: TimeInterval(ts.tv_sec))) }
        let loc = FileLocationInfo(
            sourceRoot: rootPath, relPath: rel, absPath: url.path, filename: url.lastPathComponent,
            fileExtension: url.pathExtension.lowercased(), createdAt: date(st.st_birthtimespec), modifiedAt: date(st.st_mtimespec),
            size: Int64(st.st_size), fileID: Int64(bitPattern: UInt64(st.st_ino)))
        return ScannedFile(url: url, location: loc, isPlaceholder: (st.st_flags & SF_DATALESS) != 0)
    }

    /// Liest erweiterte Attribute (z. B. Herkunfts-URL kMDItemWhereFroms) – nur lesend.
    public static func xattrs(path: String) -> [MetaEntry] {
        let size = listxattr(path, nil, 0, XATTR_NOFOLLOW)
        guard size > 0 else { return [] }
        var buf = [CChar](repeating: 0, count: size)
        guard listxattr(path, &buf, size, XATTR_NOFOLLOW) == size else { return [] }
        let names = buf.split(separator: 0).map { String(decoding: $0.map { UInt8(bitPattern: $0) }, as: UTF8.self) }
        var out: [MetaEntry] = []
        for name in names where !name.hasPrefix("com.apple.FinderInfo") && !name.hasPrefix("com.apple.ResourceFork")
            && !name.hasPrefix("com.apple.provenance") && !name.hasPrefix("com.apple.fileprovider") {
            let len = getxattr(path, name, nil, 0, 0, XATTR_NOFOLLOW)
            guard len > 0, len <= 64 * 1024 else { continue }
            var data = Data(count: len)
            let got = data.withUnsafeMutableBytes { getxattr(path, name, $0.baseAddress, len, 0, XATTR_NOFOLLOW) }
            guard got == len else { continue }
            out.append(MetaEntry("xattr", name, decode(data)))
        }
        return out
    }

    /// bplist → lesbarer Text, sonst UTF-8, sonst Hex (gekürzt).
    static func decode(_ data: Data) -> String {
        if let obj = try? PropertyListSerialization.propertyList(from: data, format: nil) {
            if let a = obj as? [Any] { return a.map { "\($0)" }.joined(separator: " | ") }
            if let d = obj as? Date { return ISOTime.string(d) }
            return "\(obj)"
        }
        if let s = String(data: data, encoding: .utf8), !s.contains("\u{0}") { return String(s.prefix(4000)) }
        return "hex:" + data.prefix(256).map { String(format: "%02x", $0) }.joined()
    }
}
