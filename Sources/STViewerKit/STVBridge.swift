import AppKit
import STCore
import WebKit

/// Befehle der Web-UI an die Hülle: Originaldateien öffnen und zuordnen, Passwort merken. Antwort ist immer ein Objekt;
/// Fehler stehen in `error`.
@MainActor final class STVBridge: NSObject, WKScriptMessageHandlerWithReply {
    weak var webView: WKWebView?
    var passwordAccount: String?
    var originalsPath = ""
    var databaseHome: String?
    private var scan: Task<(Originals, Originals.Report), Error>?

    func userContentController(_ c: WKUserContentController, didReceive message: WKScriptMessage) async -> (Any?, String?) {
        // Nur die eigene Seite, nie eine fremde Herkunft.
        guard message.frameInfo.isMainFrame, message.frameInfo.securityOrigin.protocol == "stv",
              let m = message.body as? [String: Any], let command = m["cmd"] as? String else { return (nil, tr("Ungültige Anfrage")) }
        do { return (try await run(command, m), nil) } catch is CancellationError { return (["cancelled": true], nil) } catch { return (["error": "\(error)"], nil) }
    }

    private func run(_ command: String, _ m: [String: Any]) async throws -> [String: Any] {
        switch command {
        case "open", "reveal":
            guard let f = Self.files([m["file"] as Any]).first else { throw SealError(tr("Kein Dateiort in der Datenbank")) }
            let path = originalsPath, home = databaseHome
            let (found, state) = try await Task.detached {
                var o = Originals.load(path)
                let before = o
                let r = try o.locate(f, database: home)
                return (r, o == before ? nil : o)
            }.value
            try state?.save(path)
            switch found {
            case .found(let p):
                let url = URL(fileURLWithPath: p)
                if command == "reveal" { NSWorkspace.shared.activateFileViewerSelecting([url]) }
                else if !NSWorkspace.shared.open(url) { throw SealError(tr("Kein Programm für diese Datei gefunden: \(p)")) }
                return ["status": "ok", "path": p]
            case .changed(let p):
                if command == "reveal" { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: p)]) }
                return ["status": "changed", "path": p]
            case .missing: return ["status": "missing"]
            case .unassigned: return ["status": "unassigned"]
            }
        case "folders": return ["folders": Originals.load(originalsPath).folders]
        case "pickFolder":
            let p = NSOpenPanel()
            p.message = tr("Ordner mit den Original-Screenshots auf diesem Mac wählen")
            p.prompt = tr("Abgleichen")
            p.canChooseDirectories = true; p.canChooseFiles = false
            return p.runModal() == .OK ? ["folder": p.url?.path ?? ""] : ["cancelled": true]
        case "scan":
            guard scan == nil else { throw SealError(tr("Es läuft schon ein Abgleich")) }
            guard let folder = m["folder"] as? String, let raw = m["files"] as? [Any] else { throw SealError(tr("Ungültige Anfrage")) }
            let files = Self.files(raw), path = originalsPath
            let task = Task.detached { [weak self] in
                var o = Originals.load(path)
                let r = try o.scan(files, folder: folder) { done, total in
                    Task { @MainActor in self?.webView?.callAsyncJavaScript("window.stv.scanProgress(d, t)", arguments: ["d": done, "t": total], in: nil, in: .page) }
                }
                return (o, r)
            }
            scan = task
            defer { scan = nil }
            let (state, r) = try await task.value
            try state.save(path)
            return ["total": r.total, "inPlace": r.inPlace, "moved": r.moved, "missing": r.missing, "onlineOnly": r.onlineOnly, "folders": r.folders]
        case "help": HelpWindow.show((m["section"] as? String).flatMap { $0.isEmpty ? nil : "g-" + $0 }); return [:]
        case "project": ProjectPage.open(); return [:]
        case "cancelScan": scan?.cancel(); return [:]
        case "password":
            guard let a = passwordAccount else { return [:] }
            return try Keychain.read(a, service: Keychain.viewerService).map { ["password": $0] } ?? [:]
        case "rememberPassword":
            guard let a = passwordAccount, let p = m["password"] as? String else { throw SealError(tr("Merken ist hier nicht möglich")) }
            try Keychain.save(p, account: a, service: Keychain.viewerService)
            return [:]
        default: throw SealError(tr("Unbekannter Befehl"))
        }
    }

    private static func files(_ raw: [Any]) -> [OriginalFile] {
        raw.compactMap { e in
            guard let d = e as? [String: Any], let sha = d["sha256"] as? String, let size = (d["size"] as? NSNumber)?.int64Value, let p = d["places"] as? [[String]] else { return nil }
            return OriginalFile(sha256: sha, size: size, places: p.filter { $0.count == 2 }.map { .init(root: $0[0], rel: $0[1]) })
        }
    }
}
