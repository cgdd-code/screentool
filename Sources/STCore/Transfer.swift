import Foundation

struct RetryableError: Error { let description: String }

/// Ein Download-Versuch ab `offset`; hängt an die vorhandene Datei an. Zustand nur auf der seriellen Delegate-Queue.
final class Transfer: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    private let handle: FileHandle, expected: Int64, what: String, onBytes: @Sendable (Int64) -> Void
    /// Prüft die Antwort, bevor Daten geschrieben werden.
    var accept: ((HTTPURLResponse) throws -> Void)?
    /// Gesetzt: Anmeldung am Server; Umleitungen werden dann nicht verfolgt.
    var login: ((URLAuthenticationChallenge) -> (URLSession.AuthChallengeDisposition, URLCredential?))?
    private var offset: Int64
    private var failure: Error?
    private var continuation: CheckedContinuation<Void, Error>?

    init(path: String, offset: Int64, expected: Int64, what: String, onBytes: @escaping @Sendable (Int64) -> Void) throws {
        handle = try FileHandle(forWritingTo: URL(fileURLWithPath: path))
        try handle.seekToEnd()
        self.offset = offset; self.expected = expected; self.what = what; self.onBytes = onBytes
    }

    func run(_ request: URLRequest) async throws {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 60
        c.timeoutIntervalForResource = 7 * 24 * 3600
        c.requestCachePolicy = .reloadIgnoringLocalCacheData
        c.httpShouldSetCookies = false
        c.urlCache = nil
        let session = URLSession(configuration: c, delegate: self, delegateQueue: nil)
        defer { session.finishTasksAndInvalidate(); try? handle.close() }
        var r = request
        r.setValue("screentool", forHTTPHeaderField: "User-Agent")
        r.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
        if offset > 0 { r.setValue("bytes=\(offset)-", forHTTPHeaderField: "Range") }
        let task = session.dataTask(with: r)
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation = $0; task.resume() }
        } onCancel: { task.cancel() }
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
                    completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        do {
            let h = response as? HTTPURLResponse, status = h?.statusCode ?? 0
            if let h { try accept?(h) }
            switch status {
            case 206 where h?.value(forHTTPHeaderField: "Content-Range")?.hasPrefix("bytes \(offset)-") == true: break
            case 200: try handle.truncate(atOffset: 0); offset = 0   // Server kann nicht fortsetzen: von vorn
            case 408, 429, 500...599: throw RetryableError(description: tr("\(what): Der Server ist gerade nicht verfügbar (\(status))"))
            default: throw ModelError(tr("\(what) abgelehnt (\(status)): \(dataTask.originalRequest?.url?.lastPathComponent ?? "")"))
            }
            completionHandler(.allow)
        } catch { failure = error; completionHandler(.cancel) }
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        guard failure == nil else { return }
        do {
            guard offset + Int64(data.count) <= expected else { throw ModelError(tr("\(what): Datei ist größer als erwartet")) }
            do { try handle.write(contentsOf: data) } catch { throw ModelError(tr("Schreiben fehlgeschlagen: \(error.localizedDescription)")) }
            offset += Int64(data.count)
            onBytes(offset)
        } catch { failure = error; dataTask.cancel() }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        var result = failure
        if result == nil, let error {
            result = (error as? URLError)?.code == .cancelled ? CancellationError() : RetryableError(description: tr("\(what) unterbrochen: \(error.localizedDescription)"))
        }
        if result == nil, offset < expected { result = RetryableError(description: tr("\(what) unterbrochen: Verbindung vorzeitig beendet")) }
        if let result { continuation?.resume(throwing: result) } else { continuation?.resume() }
        continuation = nil
    }

    /// Der Anbieter leitet auf sein Verteilnetz um. Nur https (Tests: loopback); die Prüfsumme sichert den Inhalt.
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        guard login == nil, let u = request.url, u.scheme == "https" || u.host == "127.0.0.1" else { return completionHandler(nil) }
        var r = request
        if let range = task.originalRequest?.value(forHTTPHeaderField: "Range") { r.setValue(range, forHTTPHeaderField: "Range") }
        completionHandler(r)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didReceive challenge: URLAuthenticationChallenge,
                    completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        let (d, c) = login?(challenge) ?? (.performDefaultHandling, nil)
        completionHandler(d, c)
    }
}
