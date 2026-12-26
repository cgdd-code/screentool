import SwiftUI
import AppKit
import UniformTypeIdentifiers
import STCore
import STViewerKit

// stv-mac – native macOS-Hülle des screentool-Viewers. Öffnet eine screentool-Datenbank nur lesend, lokal oder von einem WebDAV-Server.

@MainActor
final class ViewerState: ObservableObject {
    @Published var dbURL: URL?
    @Published var name = ""
    @Published var token = 0
    @Published var refresh = 0
    @Published var connecting = false
    /// Angezeigt wird die Kopie vom WebDAV-Server statt einer lokalen Datei.
    @Published private(set) var usesRemote = false
    let remote = RemoteState()
    private let key = "stv.lastDatabasePath", remoteKey = "stv.usesWebDAV"

    init() {
        remote.onFirstCopy = { [weak self] in self?.showRemote() }
        if remote.source != nil, UserDefaults.standard.bool(forKey: remoteKey) || ProcessInfo.processInfo.environment["STV_SUPPORT"] != nil {
            useRemote()
        } else if let p = UserDefaults.standard.string(forKey: key), FileManager.default.isReadableFile(atPath: p) {
            dbURL = URL(fileURLWithPath: p); name = dbURL!.lastPathComponent
        }
    }

    var passwordAccount: String? { usesRemote ? remote.passwordAccount : dbURL.map { "database:" + $0.path } }

    func open(_ url: URL) {
        if usesRemote { usesRemote = false; remote.stop(); remote.markHidden() }
        dbURL = url
        name = url.lastPathComponent
        token += 1
        UserDefaults.standard.set(url.path, forKey: key)
        UserDefaults.standard.set(false, forKey: remoteKey)
        NSDocumentController.shared.noteNewRecentDocumentURL(url)
    }

    /// Zeigt sofort die letzte Kopie und prüft danach den Server.
    func useRemote() {
        guard remote.source != nil else { connecting = true; return }
        usesRemote = true
        UserDefaults.standard.set(true, forKey: remoteKey)
        dbURL = nil; name = ""; token += 1
        remote.markHidden()
        if remote.cached != nil { showRemote() }
        remote.start()
    }

    /// Neueste Kopie anzeigen; ist schon eine offen, bleiben Suche und Filter stehen.
    func showRemote() {
        guard usesRemote, let c = remote.cached else { return }
        let first = dbURL == nil
        dbURL = URL(fileURLWithPath: c.path)
        name = c.name
        if first { token += 1 } else { refresh += 1 }
        remote.markShown()
    }

    func disconnected() {
        guard usesRemote else { return }
        usesRemote = false
        UserDefaults.standard.set(false, forKey: remoteKey)
        dbURL = nil; name = ""; token += 1
    }

    func reload() { if usesRemote { Task { await remote.check(manual: true); showRemote() } } else { token += 1 } }

    func chooseFile() {
        let panel = NSOpenPanel()
        panel.title = tr("screentool-Datenbank öffnen")
        panel.allowedContentTypes = [UTType(filenameExtension: "sqlite") ?? .data, .data]
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let u = panel.url { open(u) }
    }
}

struct ContentView: View {
    @EnvironmentObject var state: ViewerState
    var body: some View {
        VStack(spacing: 0) {
            ViewerWebView(databaseURL: state.dbURL, displayName: state.name, reloadToken: state.token, refreshToken: state.refresh,
                          passwordAccount: state.passwordAccount, originalsPath: RemoteState.support + "/originals.json",
                          databaseHome: state.usesRemote ? nil : state.dbURL?.path, offersWebDAV: true, remote: state.usesRemote,
                          findMacs: { state.usesRemote ? state.remote.cached?.macs ?? ViewerMacs() : state.dbURL.map { ViewerMacs.beside($0.path) } ?? ViewerMacs() })
            if state.usesRemote {
                Divider()
                RemoteBar(show: state.showRemote) { state.connecting = true }
            }
        }
        .environmentObject(state.remote)
        .frame(minWidth: 640, minHeight: 420)
        .navigationTitle(state.name.isEmpty ? "screentool viewer" : state.name)
        .toolbar {
            ToolbarItemGroup {
                Button { state.chooseFile() } label: { Label(tr("Öffnen"), systemImage: "folder") }
                    .help(tr("Datenbank öffnen (⌘O)"))
                Button { state.connecting = true } label: { Label("WebDAV", systemImage: "externaldrive.connected.to.line.below") }
                    .help(tr("Mit WebDAV-Server verbinden (⇧⌘K)"))
                Button { state.reload() } label: { Label(tr("Neu laden"), systemImage: "arrow.clockwise") }
                    .help(tr("Datenbank neu einlesen (⌘R)"))
                    .disabled(state.dbURL == nil && !state.usesRemote)
            }
        }
        .sheet(isPresented: $state.connecting) {
            ConnectSheet(connected: state.useRemote, disconnected: state.disconnected).environmentObject(state.remote)
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

@main
struct STVApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate
    @StateObject private var state = ViewerState()
    @ObservedObject private var language = LanguageState.shared
    var body: some Scene {
        WindowGroup("screentool viewer") {
            ContentView().environmentObject(state).id(language.current)
                .onOpenURL { state.open($0) }
        }
        .commands {
            HelpCommands()
            CommandGroup(replacing: .newItem) {
                Button(tr("Datenbank öffnen …")) { state.chooseFile() }.keyboardShortcut("o")
                Button(tr("Datenbank vom WebDAV-Server")) { state.useRemote() }
                Button(tr("WebDAV-Verbindung …")) { state.connecting = true }.keyboardShortcut("k", modifiers: [.command, .shift])
                Divider()
                Button(tr("Neu laden")) { state.reload() }.keyboardShortcut("r")
            }
        }
    }
}
