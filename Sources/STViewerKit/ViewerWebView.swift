import Foundation
import STCore
import SwiftUI
import WebKit

/// Findet die gebaute Web-UI `stv.html`: im App-Bundle (Resources) oder – in der Entwicklung – unter dist/.
public enum ViewerAssets {
    public static func htmlURL() -> URL? {
        if let u = Bundle.main.url(forResource: "stv", withExtension: "html") { return u }
        if let env = ProcessInfo.processInfo.environment["STV_HTML"] { return URL(fileURLWithPath: env) }
        var dir = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        for _ in 0..<5 {
            let c = dir.appendingPathComponent("dist/stv.html")
            if FileManager.default.fileExists(atPath: c.path) { return c }
            dir.deleteLastPathComponent()
        }
        return nil
    }
}

/// Liefert HTML und Datenbank über das eigene Schema `stv://app/…` aus (gleicher Ursprung, kein Netzwerk).
@MainActor final class STVSchemeHandler: NSObject, WKURLSchemeHandler {
    var htmlURL: URL?
    var databaseURL: URL?
    /// Weitere Macs neben der Datenbank; bei jedem Laden der Liste neu bestimmt.
    var findMacs: (@MainActor () -> ViewerMacs)?
    private var macs = ViewerMacs()

    func webView(_ webView: WKWebView, start task: any WKURLSchemeTask) {
        guard let url = task.request.url else { return }
        let file: URL?
        let mime: String
        if url.path == "/db/macs", let findMacs { macs = findMacs(); return answer(task, url, macs.json(), "application/json") }
        switch url.path {
        case "/", "/index.html": file = htmlURL; mime = "text/html"
        case "/db": file = databaseURL; mime = "application/vnd.sqlite3"
        default: file = url.path.hasPrefix("/db/") ? macs.path(String(url.path.dropFirst(4))).map { URL(fileURLWithPath: $0) } : nil; mime = "application/vnd.sqlite3"
        }
        guard let file, let data = try? Data(contentsOf: file, options: .mappedIfSafe) else {
            task.didReceive(HTTPURLResponse(url: url, statusCode: 404, httpVersion: "HTTP/1.1", headerFields: nil)!)
            task.didFinish()
            return
        }
        answer(task, url, data, mime)
    }

    private func answer(_ task: any WKURLSchemeTask, _ url: URL, _ data: Data, _ mime: String) {
        task.didReceive(HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1",
                                        headerFields: ["Content-Type": mime, "Content-Length": "\(data.count)",
                                                       "Cache-Control": "no-store"])!)
        task.didReceive(data)
        task.didFinish()
    }

    func webView(_ webView: WKWebView, stop task: any WKURLSchemeTask) {}
}

/// Navigation: Links aus der DB nie im WebView öffnen (kein Netzwerk). Externe Links werden ignoriert.
@MainActor final class STVNavigationDelegate: NSObject, WKNavigationDelegate {
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
        guard let scheme = action.request.url?.scheme else { return .cancel }
        return ["stv", "blob", "about", "data"].contains(scheme) ? .allow : .cancel
    }
}

/// Ermöglicht `<input type="file">` (Öffnen-Schaltfläche der Web-UI) über einen nativen Dateidialog.
@MainActor final class STVUIDelegate: NSObject, WKUIDelegate {
    @MainActor
    func webView(_ webView: WKWebView, runOpenPanelWith parameters: WKOpenPanelParameters,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping @MainActor @Sendable ([URL]?) -> Void) {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = parameters.allowsMultipleSelection
        panel.canChooseDirectories = false
        panel.begin { completionHandler($0 == .OK ? panel.urls : nil) }
    }
}

/// SwiftUI-Ansicht des Web-Viewers. `databaseURL` = lokaler SQLite-Snapshot (nur gelesen).
public struct ViewerWebView: NSViewRepresentable {
    public var databaseURL: URL?
    public var displayName: String
    /// Ändern, um ein Neuladen zu erzwingen (z. B. nach neuem Snapshot).
    public var reloadToken: Int
    /// Ändern, um nur die Datenbank auszutauschen; Suche und Filter bleiben stehen.
    public var refreshToken: Int
    /// Schlüsselbund-Eintrag für das Passwort dieser Datenbank; nil = Merken nicht anbieten.
    public var passwordAccount: String?
    /// Datei, in der die Zuordnung der Originalordner auf diesem Gerät liegt.
    public var originalsPath: String
    /// Wo die Datenbank ursprünglich liegt (Anhaltspunkt für die Originale); nil bei WebDAV.
    public var databaseHome: String?
    /// Hinweis auf die WebDAV-Verbindung der Hülle zeigen.
    public var offersWebDAV: Bool
    /// Die Datenbank kommt von einem Server: stv warnt dann vor einer älteren Fassung als der zuletzt gesehenen.
    public var remote: Bool
    /// Datenbanken weiterer Macs, die mit durchsucht werden; nil = nur diese Datenbank.
    public var findMacs: (@MainActor () -> ViewerMacs)?

    public init(databaseURL: URL?, displayName: String = "screentool.sqlite", reloadToken: Int = 0, refreshToken: Int = 0,
                passwordAccount: String? = nil, originalsPath: String, databaseHome: String? = nil, offersWebDAV: Bool = false, remote: Bool = false, findMacs: (@MainActor () -> ViewerMacs)? = nil) {
        self.findMacs = findMacs
        self.remote = remote
        self.offersWebDAV = offersWebDAV
        self.refreshToken = refreshToken
        self.passwordAccount = passwordAccount
        self.originalsPath = originalsPath
        self.databaseHome = databaseHome
        self.databaseURL = databaseURL
        self.displayName = displayName
        self.reloadToken = reloadToken
    }

    @MainActor public final class Coordinator {
        let handler = STVSchemeHandler()
        let nav = STVNavigationDelegate()
        let ui = STVUIDelegate()
        let bridge = STVBridge()
        var lastRefresh = 0
        var lastToken = -1
        var lastDB: URL?
    }

    public func makeCoordinator() -> Coordinator { Coordinator() }

    public func makeNSView(context: Context) -> WKWebView {
        let cfg = WKWebViewConfiguration()
        cfg.setURLSchemeHandler(context.coordinator.handler, forURLScheme: "stv")
        cfg.websiteDataStore = .default()   // merkt sich nur Ansichtseinstellungen (localStorage), nie Inhalte
        cfg.userContentController.addScriptMessageHandler(context.coordinator.bridge, contentWorld: .page, name: "stv")
        let wv = WKWebView(frame: .zero, configuration: cfg)
        context.coordinator.bridge.webView = wv
        wv.navigationDelegate = context.coordinator.nav
        wv.uiDelegate = context.coordinator.ui
        wv.setValue(false, forKey: "drawsBackground")
        return wv
    }

    public func updateNSView(_ wv: WKWebView, context: Context) {
        let c = context.coordinator
        c.bridge.passwordAccount = passwordAccount
        c.bridge.originalsPath = originalsPath
        c.bridge.databaseHome = databaseHome
        c.handler.findMacs = findMacs
        if c.lastRefresh != refreshToken, c.lastToken == reloadToken, databaseURL != nil {
            c.lastRefresh = refreshToken
            c.lastDB = databaseURL
            c.handler.databaseURL = databaseURL
            wv.callAsyncJavaScript("window.stv.openURL('stv://app/db', name, { keep: true })", arguments: ["name": displayName], in: nil, in: .page)
            return
        }
        c.lastRefresh = refreshToken
        guard c.lastToken != reloadToken || c.lastDB != databaseURL else { return }
        c.lastToken = reloadToken
        c.lastDB = databaseURL
        c.handler.htmlURL = ViewerAssets.htmlURL()
        c.handler.databaseURL = databaseURL
        let ucc = wv.configuration.userContentController
        ucc.removeAllUserScripts()
        ucc.addUserScript(WKUserScript(source: "window.STV_NATIVE = { password: \(passwordAccount != nil), webdav: \(offersWebDAV), remote: \(remote), lang: '\(UILanguage.current.rawValue)' };",
                                       injectionTime: .atDocumentStart, forMainFrameOnly: true))
        if databaseURL != nil {
            let name = displayName.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "'", with: "\\'")
            ucc.addUserScript(WKUserScript(source: "window.STV_DB_URL = 'stv://app/db'; window.STV_DB_NAME = '\(name)';",
                                           injectionTime: .atDocumentStart, forMainFrameOnly: true))
        }
        if c.handler.htmlURL == nil {
            wv.loadHTMLString("<p style='font:14px system-ui;padding:2em'>stv.html: web/build.sh</p>", baseURL: nil)
        } else {
            wv.load(URLRequest(url: URL(string: "stv://app/index.html")!))
        }
    }
}
