import Foundation

public struct WebDAVError: Error, CustomStringConvertible {
    public let description: String
    public let status: Int
    /// Erneutes Versuchen hilft nicht und könnte das Konto sperren.
    public var needsLogin: Bool { status == 401 || status == 403 }
}

/// Zustand einer Datei auf dem Server.
public struct RemoteFile: Codable, Sendable, Equatable {
    public var name: String, size: Int64, etag: String?, modified: String?
    /// Ändert sich, sobald auf dem Server eine andere Fassung liegt.
    public var version: String { etag ?? "\(modified ?? "?")/\(size)" }
}

/// Kleiner WebDAV-Client: sti lädt veröffentlichte Snapshots hoch, stv lädt sie herunter (ADR 0004, 0005). Netzwerkzugriff nur, wenn der Nutzer
/// eine Adresse eingetragen hat (daneben gibt es nur den Modell-Download auf Knopfdruck, `ModelInstaller`).
public final class WebDAVClient: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    public let base: URL
    private let user: String, password: String
    /// Teil des Zwischennamens beim Hochladen, damit sich zwei Macs nicht in die Quere kommen.
    var uploadTag = ""
    private var session: URLSession!

    public init(url: String, user: String, password: String) throws {
        base = try Self.validate(url)
        self.user = user; self.password = password
        super.init()
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 60
        c.timeoutIntervalForResource = 12 * 3600
        c.requestCachePolicy = .reloadIgnoringLocalCacheData
        c.httpShouldSetCookies = false
        session = URLSession(configuration: c, delegate: self, delegateQueue: nil)
    }

    public func close() { session.finishTasksAndInvalidate() }

    /// Nur https (Zertifikat wird vom System geprüft); http ausschließlich auf diesem Rechner. Ergebnis endet auf „/“.
    public static func validate(_ text: String) throws -> URL {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard var c = URLComponents(string: t), let host = c.host, !host.isEmpty else { throw SealError(tr("WebDAV-Adresse ungültig: https://server/ordner erwartet")) }
        guard c.scheme == "https" || (c.scheme == "http" && ["localhost", "127.0.0.1", "[::1]", "::1"].contains(host)) else {
            throw SealError(tr("WebDAV nur über https:// – sonst ginge das Passwort unverschlüsselt durchs Netz"))
        }
        guard c.user == nil, c.password == nil else { throw SealError(tr("Bitte Benutzer und Passwort getrennt eintragen, nicht in der Adresse")) }
        guard c.query == nil, c.fragment == nil else { throw SealError(tr("WebDAV-Adresse darf kein ? oder # enthalten")) }
        if !c.path.hasSuffix("/") { c.path += "/" }
        guard let u = c.url else { throw SealError(tr("WebDAV-Adresse ungültig")) }
        return u
    }

    /// Prüft Anmeldung und Zielordner; ein fehlender Ordner wird angelegt (eine Ebene).
    public func prepare() async throws {
        let s = try await send("PROPFIND", base, ["Depth": "0"]).statusCode
        if s == 404 {
            let m = try await send("MKCOL", base).statusCode
            guard (200..<300).contains(m) || m == 405 else { throw Self.problem(tr("Ordner anlegen"), m) }
        } else if !(200..<300).contains(s) { throw Self.problem(tr("Verbinden"), s) }
    }

    /// Lädt unter einem Zwischennamen hoch, prüft die Größe und benennt dann um: Leser sehen nie eine halbe Datei.
    public func upload(_ file: String, as name: String) async throws {
        let target = base.appendingPathComponent(name), part = base.appendingPathComponent(".\(name)\(uploadTag.isEmpty ? "" : "." + uploadTag).part")
        let size = Publisher.fileSize(file)
        do {
            let s = try await send("PUT", part, ["Content-Type": "application/octet-stream"], file: file).statusCode
            guard (200..<300).contains(s) else { throw Self.problem(tr("Hochladen"), s) }
            let h = try await send("HEAD", part)
            if h.statusCode == 200, let n = h.value(forHTTPHeaderField: "Content-Length").flatMap(Int64.init), n != size, h.value(forHTTPHeaderField: "Content-Encoding") == nil {
                throw SealError(tr("WebDAV: unvollständig hochgeladen (\(n) von \(size) Bytes)"))
            }
            let m = try await send("MOVE", part, ["Destination": target.absoluteString, "Overwrite": "T"]).statusCode
            guard (200..<300).contains(m) else { throw Self.problem(tr("Umbenennen"), m) }
        } catch {
            // Rest entfernen, auch nach Abbruch; maßgeblich bleibt der ursprüngliche Fehler. Der feste Name wird sonst beim nächsten Mal überschrieben.
            await Task { _ = try? await self.send("DELETE", part) }.value
            throw error
        }
    }

    public func exists(_ name: String) async throws -> Bool { try await send("HEAD", base.appendingPathComponent(name)).statusCode == 200 }

    /// Wie `exists`, aber unklare Antworten sind ein Fehler: Danach wird entschieden, ob etwas überschrieben werden darf.
    func present(_ name: String) async throws -> Bool {
        let s = try await send("HEAD", base.appendingPathComponent(name)).statusCode
        guard s == 200 || s == 404 else { throw Self.problem(tr("Abfragen"), s) }
        return s == 200
    }

    // MARK: Lesen (stv)

    /// Kleine Datei in den Speicher laden; nil = nicht vorhanden.
    func small(_ name: String, limit: Int) async throws -> Data? {
        var r = URLRequest(url: base.appendingPathComponent(name))
        r.setValue("screentool", forHTTPHeaderField: "User-Agent")
        do {
            let (d, response) = try await session.data(for: r), s = (response as? HTTPURLResponse)?.statusCode ?? 0
            if s == 404 { return nil }
            guard s == 200 else { throw Self.problem(tr("Abfragen"), s) }
            guard d.count <= limit else { throw SealError(tr("WebDAV: „\(name)“ ist unerwartet groß")) }
            return d
        } catch let e as URLError {
            if e.code == .cancelled, Task.isCancelled { throw CancellationError() }
            throw SealError(tr("WebDAV: \(e.localizedDescription) (\(base.host ?? ""))"))
        }
    }

    /// Prüft Anmeldung und ob im Ordner eine Datenbank liegt. Anders als `prepare()` ohne jede Änderung am Server.
    public func checkReadable() async throws {
        for n in [Publisher.fullName, Publisher.liteName] {
            if try await stat(n + "." + SealedFile.fileExtension) != nil { return }
            if try await stat(n) != nil { return }
        }
        throw SealError(tr("In diesem WebDAV-Ordner liegt keine screentool-Datenbank: \(base.absoluteString)"))
    }

    /// nil = nicht vorhanden; andere Fehler werden geworfen.
    public func stat(_ name: String) async throws -> RemoteFile? {
        let h = try await send("HEAD", base.appendingPathComponent(name), ["Accept-Encoding": "identity"])
        if h.statusCode == 404 { return nil }
        guard h.statusCode == 200 else { throw Self.problem(tr("Abfragen"), h.statusCode) }
        guard let size = h.value(forHTTPHeaderField: "Content-Length").flatMap(Int64.init) else { throw SealError(tr("WebDAV: Der Server nennt keine Dateigröße")) }
        return RemoteFile(name: name, size: size, etag: h.value(forHTTPHeaderField: "ETag"), modified: h.value(forHTTPHeaderField: "Last-Modified"))
    }

    /// Lädt genau diese Fassung nach `path` und setzt eine angefangene Datei fort. Liegt inzwischen eine andere auf dem Server: RetryableError.
    func download(_ file: RemoteFile, to path: String, progress: @escaping @Sendable (Int64) -> Void) async throws {
        if !FileManager.default.fileExists(atPath: path), !FileManager.default.createFile(atPath: path, contents: nil, attributes: [.posixPermissions: 0o600]) {
            throw SealError(tr("Datei nicht anlegbar: \(path)"))
        }
        let have = Publisher.fileSize(path)
        if have == file.size { return }
        let t = try Transfer(path: path, offset: have, expected: file.size, what: "WebDAV", onBytes: progress)
        t.login = { [self] in answer($0) }
        t.accept = { h in
            guard [200, 206].contains(h.statusCode) else {
                if h.statusCode == 404 || h.statusCode == 412 { throw RetryableError(description: tr("WebDAV: Die Datenbank wurde während des Ladens ausgetauscht")) }
                if h.statusCode == 429 || h.statusCode >= 500 { return }   // Transfer meldet: später erneut
                throw Self.problem(tr("Herunterladen"), h.statusCode)
            }
            let etag = h.value(forHTTPHeaderField: "ETag"), modified = h.value(forHTTPHeaderField: "Last-Modified")
            let other = file.etag != nil && etag != nil ? etag != file.etag : file.modified != nil && modified != nil && modified != file.modified
            if other { throw RetryableError(description: tr("WebDAV: Die Datenbank wurde während des Ladens ausgetauscht")) }
        }
        var r = URLRequest(url: base.appendingPathComponent(file.name))
        if have > 0, let v = file.etag.flatMap({ $0.hasPrefix("W/") ? nil : $0 }) ?? file.modified { r.setValue(v, forHTTPHeaderField: "If-Range") }
        try await t.run(r)
    }

    private func send(_ method: String, _ url: URL, _ headers: [String: String] = [:], file: String? = nil) async throws -> HTTPURLResponse {
        var r = URLRequest(url: url)
        r.httpMethod = method
        r.setValue("screentool", forHTTPHeaderField: "User-Agent")
        headers.forEach { r.setValue($1, forHTTPHeaderField: $0) }
        do {
            let (_, response) = file == nil ? try await session.data(for: r) : try await session.upload(for: r, fromFile: URL(fileURLWithPath: file!))
            guard let h = response as? HTTPURLResponse else { throw SealError(tr("WebDAV: keine HTTP-Antwort")) }
            return h
        } catch let e as URLError {
            if e.code == .cancelled, Task.isCancelled { throw CancellationError() }
            throw SealError(tr("WebDAV: \(e.localizedDescription) (\(base.host ?? ""))"))
        }
    }

    private static func problem(_ what: String, _ status: Int) -> WebDAVError {
        let why = switch status {
        case 401: tr("Anmeldung abgelehnt – Benutzer oder Passwort prüfen")
        case 403: tr("keine Berechtigung für diesen Ordner")
        case 404, 409: tr("übergeordneter Ordner fehlt")
        case 405, 501: tr("der Server unterstützt hier kein WebDAV")
        case 413: tr("Datei für den Server zu groß")
        case 507: tr("kein Speicherplatz auf dem Server")
        case 300..<400: tr("der Server leitet um – bitte die endgültige Adresse eintragen")
        default: HTTPURLResponse.localizedString(forStatusCode: status)
        }
        return WebDAVError(description: tr("WebDAV: \(what) fehlgeschlagen (\(status)): \(why)"), status: status)
    }

    // Umleitungen nicht folgen: Zugangsdaten und Daten gehen nur an die eingetragene Adresse.
    public func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                           newRequest request: URLRequest) async -> URLRequest? { nil }

    public func urlSession(_ session: URLSession, task: URLSessionTask, didReceive challenge: URLAuthenticationChallenge) async -> (URLSession.AuthChallengeDisposition, URLCredential?) { answer(challenge) }

    private func answer(_ challenge: URLAuthenticationChallenge) -> (URLSession.AuthChallengeDisposition, URLCredential?) {
        let space = challenge.protectionSpace
        guard [NSURLAuthenticationMethodHTTPBasic, NSURLAuthenticationMethodHTTPDigest].contains(space.authenticationMethod) else { return (.performDefaultHandling, nil) }
        guard challenge.previousFailureCount == 0, space.host == base.host, !space.isProxy() else { return (.performDefaultHandling, nil) }
        return (.useCredential, URLCredential(user: user, password: password, persistence: .forSession))
    }
}
