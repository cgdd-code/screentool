import CryptoKit
import Foundation

public struct S3Error: Error, CustomStringConvertible {
    public let description: String
    public let status: Int
    public let code: String
}

/// Ziel bei einem S3-kompatiblen Anbieter. Adressregeln wie `normalize`/`address` in web/stv/src/s3.js – synchron halten.
public struct S3Location: Sendable, Equatable {
    public let endpoint: String, bucket: String, prefix: String, region: String, keyID: String
    let scheme: String, host: String, bucketInPath: Bool

    public init(endpoint: String, bucket: String, prefix: String, region: String, keyID: String) throws {
        let t = endpoint.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let c = URLComponents(string: t.contains("://") ? t : "https://" + t), let h = c.host?.lowercased(), !h.isEmpty, let scheme = c.scheme?.lowercased() else {
            throw SealError(tr("S3-Adresse ungültig, erwartet wird z. B. https://t3.storage.dev"))
        }
        let local = ["localhost", "127.0.0.1"].contains(h)
        guard scheme == "https" || (scheme == "http" && local) else { throw SealError(tr("S3 nur über https://")) }
        guard c.user == nil, c.password == nil, c.query == nil, c.fragment == nil else { throw SealError(tr("S3-Adresse darf keine Zugangsdaten, kein ? und kein # enthalten")) }
        let b = bucket.trimmingCharacters(in: .whitespacesAndNewlines)
        guard b.range(of: "^[a-z0-9][a-z0-9.-]{1,61}[a-z0-9]$", options: .regularExpression) != nil else { throw SealError(tr("S3: Bucket-Name ungültig")) }
        let slashes = CharacterSet(charactersIn: "/"), path = c.path.trimmingCharacters(in: slashes)
        guard path.isEmpty || path == b else { throw SealError(tr("S3-Adresse darf hinter dem Server nur den Bucket-Namen enthalten")) }
        let folder = prefix.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: slashes)
        guard !folder.split(separator: "/", omittingEmptySubsequences: false).contains(where: { [".", ".."].contains($0) }) else { throw SealError(tr("S3-Ordner ungültig")) }
        let id = keyID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !id.isEmpty, !id.contains(where: { $0 == "/" || $0 == "," || $0.isWhitespace }) else { throw SealError(tr("S3: Schlüssel-ID fehlt oder ist ungültig")) }
        let r = region.trimmingCharacters(in: .whitespacesAndNewlines)
        let standard = scheme == "https" ? 443 : 80, server = h + (c.port.map { $0 == standard ? "" : ":\($0)" } ?? "")
        bucketInPath = !path.isEmpty || local || h.range(of: "^[0-9.]+$|^\\[", options: .regularExpression) != nil || b.contains(".")
        host = bucketInPath || server.hasPrefix(b + ".") ? server : b + "." + server
        self.scheme = scheme; self.bucket = b; self.prefix = folder; self.keyID = id
        self.region = r.isEmpty ? "auto" : r
        self.endpoint = "\(scheme)://\(server)" + (path.isEmpty ? "" : "/" + path)
    }

    /// Derselbe Speicher, ein Ordner tiefer.
    func within(_ area: String) throws -> S3Location {
        area.isEmpty ? self : try S3Location(endpoint: endpoint, bucket: bucket, prefix: key(area), region: region, keyID: keyID)
    }

    /// Schlüsselbund-Eintrag; ein Schlüssel geht nie an einen anderen Server oder Bucket.
    public var account: String { "s3:\(keyID)@\(host)/\(bucket)" }
    /// Kennung für den Stand des Hochladens.
    var id: String { "s3 \(scheme)://\(host)/\(bucket)/\(prefix)" }
    func key(_ name: String) -> String { prefix.isEmpty ? name : prefix + "/" + name }
    func path(_ key: String) -> String { (bucketInPath ? "/" + Self.quote(bucket) : "") + "/" + key.split(separator: "/", omittingEmptySubsequences: false).map { Self.quote(String($0)) }.joined(separator: "/") }

    private static let plain = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_.~")
    static func quote(_ s: String) -> String { s.addingPercentEncoding(withAllowedCharacters: plain)! }
}

/// Kleiner S3-Client zum Veröffentlichen (ADR 0006): Signatur Version 4, nur an die vom Nutzer eingetragene Adresse, ohne Umleitungen.
public final class S3Client: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    public let location: S3Location
    private let secret: String
    private var session: URLSession!
    /// Wartezeit vor dem ersten erneuten Versuch; verdoppelt sich.
    var retryDelay = 1.0

    public init(_ location: S3Location, secret: String) {
        self.location = location; self.secret = secret.trimmingCharacters(in: .whitespacesAndNewlines)
        super.init()
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 60; c.timeoutIntervalForResource = 12 * 3600
        c.requestCachePolicy = .reloadIgnoringLocalCacheData; c.httpShouldSetCookies = false
        session = URLSession(configuration: c, delegate: self, delegateQueue: nil)
    }
    public func close() { session.finishTasksAndInvalidate() }

    public func put(_ data: Data, as name: String) async throws {
        _ = try await send("PUT", location.key(name), payload: Self.hex(SHA256.hash(data: data)), what: tr("Hochladen"), body: .data(data))
    }
    public func put(file: String, as name: String) async throws {
        _ = try await send("PUT", location.key(name), payload: try fileSHA256(file), what: tr("Hochladen"), body: .file(URL(fileURLWithPath: file)))
    }
    /// Kleines Objekt; nil = nicht vorhanden.
    func small(_ name: String) async throws -> Data? {
        let (d, h) = try await send("GET", location.key(name), what: tr("Abfragen"), allowed: [404])
        if h.statusCode == 404 {
            if String(decoding: d.prefix(4096), as: UTF8.self).contains("NoSuchBucket") { throw Self.problem(tr("Abfragen"), 404, d) }
            return nil
        }
        return d
    }
    /// Fehlt das Objekt, gilt das als gelöscht.
    public func delete(_ name: String) async throws { _ = try await send("DELETE", location.key(name), what: tr("Löschen"), allowed: [404]) }

    /// Objekte unter `folder` (relativ zum Ordner des Ziels) mit Größe.
    public func list(_ folder: String) async throws -> [String: Int64] {
        var out: [String: Int64] = [:], token: String?
        let base = location.key(folder)
        repeat {
            var q = ["list-type": "2", "prefix": base]
            q["continuation-token"] = token
            let page = ListPage(try await send("GET", "", query: q, what: tr("Auflisten")).0)
            guard page.ok else { throw SealError(tr("S3: Antwort auf „Auflisten“ nicht lesbar")) }
            for (k, n) in page.objects where k.hasPrefix(base) { out[String(k.dropFirst(location.prefix.isEmpty ? 0 : location.prefix.count + 1))] = n }
            guard page.next == nil || page.next != token else { throw SealError(tr("S3: „Auflisten“ liefert immer dieselbe Seite")) }
            token = page.next
        } while token != nil
        return out
    }

    /// Prüft Schreiben, Auflisten und Löschen mit einem winzigen Testobjekt.
    public func check() async throws {
        let name = PreviewPacks.folder + "sti-test-" + UUID().uuidString.prefix(8).lowercased()
        try await put(Data("screentool".utf8), as: name)
        let seen = try await list(name)
        try await delete(name)
        guard seen[name] == 10 else { throw SealError(tr("S3: Testobjekt wurde geschrieben, erscheint aber nicht in der Liste")) }
    }

    // MARK: Anfragen

    private enum Body { case none, data(Data), file(URL) }

    private func send(_ method: String, _ key: String, query: [String: String] = [:], payload: String = "UNSIGNED-PAYLOAD", what: String, body: Body = .none, allowed: Set<Int> = []) async throws -> (Data, HTTPURLResponse) {
        var attempt = 0
        while true {
            try Task.checkCancellation()
            let failure: Error
            do {
                let r = request(method, key, query: query, payload: payload)
                let (data, response) = switch body {
                case .none: try await session.data(for: r)
                case .data(let d): try await session.upload(for: r, from: d)
                case .file(let f): try await session.upload(for: r, fromFile: f)
                }
                guard let h = response as? HTTPURLResponse else { throw SealError(tr("S3: keine HTTP-Antwort")) }
                if (200..<300).contains(h.statusCode) || allowed.contains(h.statusCode) { return (data, h) }
                let e = Self.problem(what, h.statusCode, data)
                guard h.statusCode == 429 || h.statusCode >= 500 else { throw e }
                failure = e
            } catch let e as URLError {
                if e.code == .cancelled, Task.isCancelled { throw CancellationError() }
                failure = SealError("S3: \(e.localizedDescription) (\(location.host))")
                guard [.timedOut, .networkConnectionLost, .cannotConnectToHost, .notConnectedToInternet, .dnsLookupFailed, .cannotFindHost].contains(e.code) else { throw failure }
            }
            attempt += 1
            guard attempt < 4 else { throw failure }
            try await Task.sleep(for: .seconds(retryDelay * pow(2, Double(attempt - 1))))
        }
    }

    func request(_ method: String, _ key: String, query: [String: String] = [:], headers: [String: String] = [:], payload: String, now: Date = Date()) -> URLRequest {
        let stamp = Self.stamp(now), day = String(stamp.prefix(8)), scope = "\(day)/\(location.region)/s3/aws4_request"
        let path = location.path(key), q = query.map { (S3Location.quote($0), S3Location.quote($1)) }.sorted { $0.0 < $1.0 }.map { "\($0)=\($1)" }.joined(separator: "&")
        var h = headers
        h["x-amz-date"] = stamp; h["x-amz-content-sha256"] = payload
        var signed = h.map { ($0.lowercased(), $1) }; signed.append(("host", location.host)); signed.sort { $0.0 < $1.0 }
        let names = signed.map(\.0).joined(separator: ";")
        let canonical = [method, path, q, signed.map { "\($0):\($1)\n" }.joined(), names, payload].joined(separator: "\n")
        let text = ["AWS4-HMAC-SHA256", stamp, scope, Self.hex(SHA256.hash(data: Data(canonical.utf8)))].joined(separator: "\n")
        var k = Data(("AWS4" + secret).utf8)
        for part in [day, location.region, "s3", "aws4_request", text] { k = Data(HMAC<SHA256>.authenticationCode(for: Data(part.utf8), using: SymmetricKey(data: k))) }
        var r = URLRequest(url: URL(string: "\(location.scheme)://\(location.host)\(path)\(q.isEmpty ? "" : "?" + q)")!)
        r.httpMethod = method
        h.forEach { r.setValue($1, forHTTPHeaderField: $0) }
        r.setValue("AWS4-HMAC-SHA256 Credential=\(location.keyID)/\(scope),SignedHeaders=\(names),Signature=\(Self.hex(k))", forHTTPHeaderField: "Authorization")
        r.setValue("screentool", forHTTPHeaderField: "User-Agent")
        if method == "PUT" { r.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type") }
        return r
    }

    static func hex<S: Sequence<UInt8>>(_ b: S) -> String { b.map { String(format: "%02x", $0) }.joined() }

    private static func stamp(_ d: Date) -> String { ISOTime.string(d).filter { $0 != "-" && $0 != ":" } }

    private static func problem(_ what: String, _ status: Int, _ body: Data) -> S3Error {
        let text = String(decoding: body.prefix(4096), as: UTF8.self)
        let code = text.range(of: "(?<=<Code>)[A-Za-z0-9]+(?=</Code>)", options: .regularExpression).map { String(text[$0]) } ?? ""
        let why = switch code {
        case "SignatureDoesNotMatch": tr("der geheime Schlüssel passt nicht")
        case "InvalidAccessKeyId": tr("diese Schlüssel-ID kennt der Server nicht")
        case "RequestTimeTooSkewed": tr("die Uhr dieses Macs geht falsch")
        case "NoSuchBucket": tr("diesen Bucket gibt es nicht")
        case "AuthorizationHeaderMalformed": tr("die Region passt nicht")
        default: status == 403 ? tr("keine Berechtigung für diesen Bucket") : (300..<400).contains(status) ? tr("der Server leitet um – bitte Adresse und Region prüfen") : HTTPURLResponse.localizedString(forStatusCode: status) + (code.isEmpty ? "" : ", \(code)")
        }
        return S3Error(description: tr("S3: \(what) fehlgeschlagen (\(status)): \(why)"), status: status, code: code)
    }

    public func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest) async -> URLRequest? { nil }

    /// Antwort von ListObjectsV2.
    private final class ListPage: NSObject, XMLParserDelegate {
        var objects: [(String, Int64)] = [], next: String?, ok = false
        private var text = "", key = "", inContents = false
        init(_ d: Data) { super.init(); let p = XMLParser(data: d); p.delegate = self; ok = p.parse() && ok }
        func parser(_ p: XMLParser, didStartElement e: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String]) {
            text = ""
            if e == "ListBucketResult" { ok = true }
            if e == "Contents" { inContents = true; key = "" }
        }
        func parser(_ p: XMLParser, foundCharacters s: String) { text += s }
        func parser(_ p: XMLParser, didEndElement e: String, namespaceURI: String?, qualifiedName: String?) {
            switch e {
            case "Key" where inContents: key = text
            case "Size" where inContents: objects.append((key, Int64(text) ?? -1))
            case "Contents": inContents = false
            case "NextContinuationToken": next = text
            default: break
            }
        }
    }
}
