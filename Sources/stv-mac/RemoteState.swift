import AppKit
import STCore
import SwiftUI

/// Verbindung zum WebDAV-Server: hält eine lokale Kopie aktuell und meldet neue Fassungen.
@MainActor
final class RemoteState: ObservableObject {
    enum Status: Equatable { case idle, checking, loading(Int64, Int64), ok(Date), failed(String, retry: Bool) }

    @Published private(set) var source: RemoteSource?
    @Published private(set) var status: Status = .idle
    /// Eine neuere Fassung ist geladen, wird aber noch nicht angezeigt.
    @Published private(set) var newCopy = false
    /// Aufgerufen, wenn noch nichts angezeigt wird und die erste Fassung da ist.
    var onFirstCopy: (() -> Void)?

    static let interval: Double = 300
    static let support: String = ProcessInfo.processInfo.environment["STV_SUPPORT"]
        ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!.path + "/screentool-viewer"
    private static let cache = support + "/webdav", settings = support + "/webdav.json"

    private var database: RemoteDatabase?
    private var loop: Task<Void, Never>?
    private var checking: Task<Void, Never>?
    private var shown: String?

    init() {
        if let d = try? Data(contentsOf: URL(fileURLWithPath: Self.settings)) { source = try? JSONDecoder().decode(RemoteSource.self, from: d) }
        for n in [NSApplication.didBecomeActiveNotification] {
            NotificationCenter.default.addObserver(forName: n, object: nil, queue: .main) { [weak self] _ in Task { @MainActor in self?.checkIfStale() } }
        }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in Task { @MainActor in self?.checkIfStale() } }
    }

    var cached: (path: String, info: RemoteDatabase.Copy)? { source.flatMap { RemoteDatabase.cached($0, cache: Self.cache) } }
    var passwordAccount: String? { source.map { "database:" + $0.url } }

    private static func password(_ s: RemoteSource) throws -> String? {
        try ProcessInfo.processInfo.environment["STV_WEBDAV_PASSWORD"] ?? Keychain.read(s.account, service: Keychain.viewerService)
    }

    /// Prüft Anmeldung und Inhalt, speichert erst danach. Leeres Passwort = das gespeicherte verwenden.
    func connect(url: String, user: String, password: String, compact: Bool) async throws {
        let s = try RemoteSource(url: url, user: user, compact: compact)
        guard let pw = password.isEmpty ? try Self.password(s) : password else { throw SealError(tr("Bitte das WebDAV-Passwort eingeben")) }
        let client = try WebDAVClient(url: s.url, user: s.user, password: pw)
        defer { client.close() }
        try await client.checkReadable()
        if !password.isEmpty { try Keychain.save(password, account: s.account, service: Keychain.viewerService) }
        try FileManager.default.createDirectory(atPath: Self.support, withIntermediateDirectories: true)
        try JSONEncoder().encode(s).write(to: URL(fileURLWithPath: Self.settings), options: .atomic)
        stop()
        source = s; shown = nil; newCopy = false
        start()
    }

    /// Entfernt Zugang, Passwörter und die lokale Kopie. Auf dem Server ändert sich nichts.
    func disconnect() throws {
        guard let s = source else { return }
        stop()
        try Keychain.delete(s.account, service: Keychain.viewerService)
        try Keychain.delete("database:" + s.url, service: Keychain.viewerService)
        for compact in [true, false] { var x = s; x.compact = compact; try RemoteDatabase.removeCache(x, cache: Self.cache) }
        if FileManager.default.fileExists(atPath: Self.settings) { try FileManager.default.removeItem(atPath: Self.settings) }
        source = nil; status = .idle; newCopy = false; shown = nil
    }

    func start() {
        guard source != nil, loop == nil else { return }
        loop = Task { [weak self] in
            while !Task.isCancelled {
                await self?.check()
                try? await Task.sleep(for: .seconds(Self.interval))
            }
        }
    }

    func stop() { loop?.cancel(); loop = nil; checking?.cancel(); checking = nil; database = nil; status = .idle }

    /// Beim Aktivieren der App oder nach dem Ruhezustand, höchstens einmal je Minute.
    private func checkIfStale() {
        guard loop != nil else { return }
        if case .ok(let d) = status, d.timeIntervalSinceNow > -60 { return }
        Task { await check() }
    }

    /// `manual`: auch nach abgelehnter Anmeldung erneut versuchen.
    func check(manual: Bool = false) async {
        guard let source else { return }
        if let checking { return await checking.value }
        // Abgelehnte Anmeldung nicht automatisch wiederholen: Manche Server sperren sonst das Konto.
        if case .failed(_, retry: false) = status, !manual { return }
        let t = Task { await sync(source) }
        checking = t
        await t.value
        if checking == t { checking = nil }
    }

    private func sync(_ source: RemoteSource) async {
        status = .checking
        do {
            if database == nil {
                guard let pw = try Self.password(source) else { status = .failed(tr("Kein WebDAV-Passwort gespeichert – bitte neu verbinden"), retry: false); return }
                database = try RemoteDatabase(source: source, password: pw, cache: Self.cache)
            }
            _ = try await database!.sync { done, total in
                Task { @MainActor [weak self] in
                    guard let self, self.source == source else { return }
                    switch self.status { case .checking, .loading: self.status = .loading(done, total); default: break }
                }
            }
            guard !Task.isCancelled, self.source == source else { return }
            status = .ok(Date())
            if shown == nil { onFirstCopy?() } else { newCopy = cached.map { $0.info.sha256 != shown } ?? false }
        } catch is CancellationError { } catch {
            guard !Task.isCancelled, self.source == source else { return }
            let login = (error as? WebDAVError)?.needsLogin == true
            if login { database = nil }   // Passwort beim nächsten Versuch neu lesen
            status = .failed("\(error)", retry: !login)
        }
    }

    func markShown() { shown = cached?.info.sha256; newCopy = false }
    func markHidden() { shown = nil; newCopy = false }
}

struct RemoteBar: View {
    @EnvironmentObject var remote: RemoteState
    let show: () -> Void
    let edit: () -> Void

    private func size(_ b: Int64) -> String { ByteCountFormatter.string(fromByteCount: b, countStyle: .file) }

    var body: some View {
        HStack(spacing: 8) {
            if remote.newCopy {
                Label(tr("Auf dem Server liegt eine neue Fassung der Datenbank."), systemImage: "sparkles").fontWeight(.medium)
                Button(tr("Jetzt anzeigen"), action: show).buttonStyle(.borderedProminent)
                Text(tr("Suche und Filter bleiben erhalten")).foregroundStyle(.secondary)
            } else {
                switch remote.status {
                case .idle, .checking: ProgressView().controlSize(.small); Text(tr("WebDAV wird geprüft …")).foregroundStyle(.secondary)
                case .loading(let d, let t):
                    ProgressView(value: Double(min(d, t)), total: Double(max(t, 1))).frame(width: 140)
                    Text(tr("Lade Datenbank: \(size(d)) von \(size(t))")).monospacedDigit().foregroundStyle(.secondary)
                case .ok(let d):
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                    Text(tr("WebDAV: aktuell, geprüft um \(fmtDate(d, time: true))")).foregroundStyle(.secondary)
                case .failed(let why, let retry):
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                    Text(why + (remote.cached == nil ? "" : tr(" – angezeigt wird die zuletzt geladene Fassung"))).lineLimit(2).help(why)
                    if !retry { Button(tr("Anmeldung prüfen …"), action: edit) }
                }
            }
            Spacer()
            Button { Task { await remote.check(manual: true) } } label: { Image(systemName: "arrow.clockwise") }
                .buttonStyle(.borderless).help(tr("Jetzt auf dem Server nachsehen")).accessibilityLabel(tr("Jetzt auf dem Server nachsehen"))
        }
        .font(.callout).padding(.horizontal, 12).padding(.vertical, 6)
    }
}

struct ConnectSheet: View {
    @EnvironmentObject var remote: RemoteState
    @Environment(\.dismiss) private var dismiss
    let connected: () -> Void
    let disconnected: () -> Void
    @State private var url = ""
    @State private var user = ""
    @State private var password = ""
    @State private var compact = false
    @State private var error: String?
    @State private var busy = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Form {
                Section {
                    TextField(tr("Adresse"), text: $url, prompt: Text("https://server/ordner"))
                    TextField(tr("Benutzer"), text: $user)
                    SecureField(tr("Passwort"), text: $password, prompt: Text(remote.source == nil ? "" : tr("gespeichert – zum Ändern neu eingeben")))
                    Picker(tr("Fassung"), selection: $compact) {
                        Text(tr("Voll (große Vorschauen)")).tag(false)
                        Text(tr("Kompakt (weniger Daten)")).tag(true)
                    }
                } header: { Text(tr("Datenbank vom WebDAV-Server")) } footer: {
                    Text(tr("Dieselbe Adresse wie in sti. Das Passwort kommt in den Schlüsselbund. stv liest nur und behält eine lokale Kopie, damit die Suche auch ohne Netz geht. Ist die Datenbank verschlüsselt, fragt stv danach nach deren Passwort."))
                        .font(.caption).foregroundStyle(.secondary)
                }
                if let error { Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(.red).fixedSize(horizontal: false, vertical: true) }
            }.formStyle(.grouped)
            HStack {
                if remote.source != nil {
                    Button(tr("Trennen"), role: .destructive) {
                        do { try remote.disconnect(); disconnected(); dismiss() } catch { self.error = "\(error)" }
                    }.help(tr("Zugang, gespeicherte Passwörter und lokale Kopie auf diesem Mac entfernen; der Server bleibt unverändert"))
                }
                Spacer()
                if busy { ProgressView().controlSize(.small) }
                Button(tr("Abbrechen"), role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(tr("Verbinden")) { Task { await connect() } }.keyboardShortcut(.defaultAction).disabled(busy || url.isEmpty)
            }.padding([.horizontal, .bottom], 20)
        }
        .frame(width: 520)
        .onAppear { if let s = remote.source { url = s.url; user = s.user; compact = s.compact } }
    }

    private func connect() async {
        busy = true; error = nil
        defer { busy = false }
        do {
            try await remote.connect(url: url, user: user, password: password, compact: compact)
            connected(); dismiss()
        } catch { self.error = "\(error)" }
    }
}
