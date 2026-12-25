import AppKit
import STCore
import SwiftUI
import WebKit

/// Sprache der App für SwiftUI. Ein Wechsel baut die Ansichten neu auf (`.id(language.current)` an der Wurzel).
@MainActor public final class LanguageState: ObservableObject {
    public static let shared = LanguageState()
    @Published public private(set) var current = UILanguage.current
    @Published public private(set) var chosen = UILanguage.chosen
    public func choose(_ l: UILanguage?) { UILanguage.choose(l); chosen = l; current = UILanguage.current }
}

/// Auswahl „wie das System / Deutsch / English“; bewusst zweisprachig beschriftet.
public struct LanguagePicker: View {
    @ObservedObject private var state = LanguageState.shared
    public init() {}
    public var body: some View {
        Picker("Sprache / Language", selection: Binding(get: { state.chosen }, set: { state.choose($0) })) {
            Text(tr("wie das System")).tag(UILanguage?.none)
            ForEach(UILanguage.allCases, id: \.self) { Text($0.name).tag(UILanguage?.some($0)) }
        }
    }
}

/// Anleitung (docs/anleitung.md, docs/guide.md) als Fenster; von `web/build.sh` in HTML umgewandelt und im App-Bundle enthalten.
@MainActor public enum HelpWindow {
    private static var window: NSWindow?
    private static let navigation = HelpNavigation()

    /// `section`: Sprungmarke, in beiden Sprachen gleich (steht in den Anleitungen als `<a id="…">`).
    public static func show(_ section: String? = nil) {
        let name = "guide.\(UILanguage.current.rawValue)"
        let web = WKWebView(frame: .zero)
        web.navigationDelegate = navigation
        if let url = Bundle.main.url(forResource: name, withExtension: "html") ?? development(name) {
            navigation.section = section
            web.loadFileURL(url, allowingReadAccessTo: url)
        } else { web.loadHTMLString("<p style='font:14px system-ui;padding:2em'>\(tr("Anleitung nicht gefunden"))</p>", baseURL: nil) }
        let w = window ?? NSWindow(contentRect: NSRect(x: 0, y: 0, width: 820, height: 760), styleMask: [.titled, .closable, .resizable, .miniaturizable], backing: .buffered, defer: false)
        if window == nil { w.isReleasedWhenClosed = false; w.contentMinSize = NSSize(width: 420, height: 320); w.center(); window = w }
        w.title = tr("Anleitung")
        w.contentView = web
        w.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
    private static func development(_ name: String) -> URL? {
        ViewerAssets.htmlURL().map { $0.deletingLastPathComponent().appendingPathComponent(name + ".html") }.flatMap { FileManager.default.fileExists(atPath: $0.path) ? $0 : nil }
    }
}

/// Die Anleitung lädt nichts nach. Weblinks darin öffnen erst auf Klick den Standardbrowser.
@MainActor final class HelpNavigation: NSObject, WKNavigationDelegate {
    var section: String?
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
        guard let u = action.request.url else { return .cancel }
        if u.isFileURL || u.scheme == "about" { return .allow }
        if action.navigationType == .linkActivated, u.scheme == "https" { NSWorkspace.shared.open(u) }
        return .cancel
    }
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        guard let s = section else { return }
        section = nil
        webView.callAsyncJavaScript("document.getElementById(id)?.scrollIntoView()", arguments: ["id": s], in: nil, in: .defaultClient)
    }
}

/// Projektseite auf GitHub. Öffnet erst auf Klick den Standardbrowser; das Programm selbst ruft nichts ab.
@MainActor public enum ProjectPage {
    public static let url = URL(string: "https://github.com/cgdd-code/screentool")!
    public static func open() { NSWorkspace.shared.open(url) }
}

/// Einträge im Menü „Hilfe“.
public struct HelpCommands: Commands {
    @ObservedObject private var state = LanguageState.shared
    public init() {}
    public var body: some Commands {
        CommandGroup(replacing: .help) {
            Button(tr("Anleitung")) { HelpWindow.show() }.keyboardShortcut("?")
            Button(tr("screentool auf GitHub")) { ProjectPage.open() }
        }
        CommandGroup(after: .appSettings) { LanguagePicker() }
    }
}
