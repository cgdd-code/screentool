import SwiftUI
import AppKit
import class Combine.AnyCancellable
import ServiceManagement
import STCore
import STIndexer
import STVLM
import STViewerKit
import UniformTypeIdentifiers

// sti – screentool indexer (macOS). Steuert die Indizierung und enthält den Viewer zur Kontrolle.

@MainActor
final class IndexerModel: ObservableObject {
    @Published var config: Config
    @Published var running = false
    @Published var cancelling = false
    @Published var completeness: [Stage: StageCompleteness] = [:]
    /// Beginn eines Auftrags, der unerwartet endete (Absturz, „Sofort beenden“).
    @Published var interruptedSince: String?
    /// Arbeits-DB wird gerade verschoben/gewechselt: keine anderen Aktionen zulassen.
    @Published var relocating = false
    @Published var phase = ""
    @Published var done = 0
    @Published var total = 0
    @Published var eta: Double?
    @Published var message = ""
    @Published var log: [String] = []
    @Published var stats: [String: Int] = [:]
    @Published var errors: [IndexStore.Problem] = []
    @Published var acceptedErrors: [IndexStore.Problem] = []
    /// Im Bereich „Fehler“ die akzeptierten statt der offenen zeigen.
    @Published var showAccepted = false
    @Published var runs: [RunRow] = []
    @Published var duplicates: DuplicateReport?
    @Published var deleted: DeletedReport?
    @Published var viewerDB: URL?
    @Published var viewerToken = 0
    @Published var lastError: String?

    struct RunRow: Identifiable { let id: Int64; let started: String; let status: String; let summary: String }

    /// Die Arbeits-DB stammt aus einer älteren Version: Bis zur Zustimmung läuft nichts, was sie braucht.
    @Published var pendingUpgrade: UpgradeRequired?
    @Published var showUpgrade = false
    @Published var upgrading = false

    private var store: IndexStore?
    private var task: Task<Void, Never>?

    init() {
        Self.removeStaleSnapshots()
        do { config = try Config.loadIdentified() } catch { config = Config(); _ = config.identify(); lastError = tr("Konfiguration nicht lesbar: \(error)") }
    }

    static let shared = IndexerModel()

    @Published var publishing = false
    @Published var uploads: [Publisher.UploadTarget: Publisher.UploadNote] = [:]
    func isActive(_ t: Publisher.UploadTarget) -> Bool { t == .webdav ? config.webdavActive : config.s3Active }
    var uploadFailed: Bool { uploads.contains { $0.value.error != nil && isActive($0.key) } }
    /// Ziele, an denen die Datenbank eines anderen Macs liegt. Dort wird nichts geschrieben, bis der Nutzer entscheidet.
    @Published var conflicts: Set<PublishTarget> = []
    /// Fehler eines automatischen Laufs: erscheint in Übersicht und Menüleiste statt als Dialog.
    @Published var autoProblem: String?
    @Published var nextAutoRun: Date?
    private var lastRunEnd: Date?
    private var openedAt = Date()
    private var scheduler: Task<Void, Never>?

    /// Prüft regelmäßig die Uhrzeit statt lange zu schlafen: So stimmt der Zeitplan auch nach dem Ruhezustand.
    func startScheduler() {
        guard scheduler == nil else { return }
        scheduler = Task {
            while !Task.isCancelled {
                await runIfDue()
                try? await Task.sleep(for: .seconds(20))
            }
        }
    }

    private var uploadRetries = 0
    /// Gescheiterten Upload (WebDAV, S3) zwischen zwei Läufen nachholen. Nicht nach abgelehnter Anmeldung: Das könnte das Konto sperren.
    private func retryUpload() async {
        let due = uploads.filter { t, u in
            guard isActive(t), !conflicts.contains(where: { $0.rawValue == t.rawValue }), let e = u.error, !["(401)", "(403)"].contains(where: e.contains), let at = u.attempt.flatMap(ISOTime.parse) else { return false }
            return at.timeIntervalSinceNow < -600
        }
        guard config.publishAfterRun, uploadRetries < 3, !due.isEmpty else { return }
        uploadRetries += 1
        appendLog(tr("Upload (\(due.keys.map(\.title).sorted().joined(separator: ", "))) wird erneut versucht (\(uploadRetries) von 3)"))
        autoProblem = nil
        do { await publish(try openStore(), config) { self.autoProblem = $0 } } catch { autoProblem = "\(error)" }
        await refresh()
    }

    func runIfDue() async {
        guard config.autoIndexMinutes > 0, !config.sources.isEmpty else { nextAutoRun = nil; return }
        guard !running, !relocating, !publishing else { return }
        let interval = Double(config.autoIndexMinutes) * 60
        do {
            // Auch Läufe von Hand und über sti-cli zählen.
            let last = try await openStore().rows("SELECT max(started_at) AS t FROM index_run").first.flatMap { $0["t"].text }.flatMap(ISOTime.parse)
            let next = AutoSchedule.next(last: max(last ?? .distantPast, lastRunEnd ?? .distantPast), interval: interval,
                                         interrupted: interruptedSince != nil, resumes: store?.autoResumes ?? 0, opened: openedAt)
            nextAutoRun = max(next, Date())
            if next <= Date() { uploadRetries = 0; start(auto: true) } else { await retryUpload() }
        } catch {
            let e = tr("Automatischer Lauf nicht möglich: \(error)")
            if autoProblem != e { autoProblem = e; appendLog(e) }
        }
    }

    func openStore() throws -> IndexStore {
        if let store { return store }
        guard !relocating else { throw LocationError(tr("Die Arbeits-Datenbank wird gerade umgezogen")) }
        let s: IndexStore
        do { s = try WorkDatabase.open(config) } catch let e as UpgradeRequired {
            if pendingUpgrade != e { pendingUpgrade = e; showUpgrade = true; viewerDB = nil; stats = [:]; appendLog("\(e)") }
            throw e
        }
        pendingUpgrade = nil
        store = s
        interruptedSince = s.interruptedJob
        openedAt = Date()
        if let since = s.interruptedJob { appendLog(tr("Der Auftrag vom \(since) wurde unerwartet beendet; bisherige Ergebnisse sind gespeichert")) }
        return s
    }

    /// false = Datenbank wartet auf die Aktualisierung; zeigt dann die Rückfrage erneut.
    func databaseReady() -> Bool {
        if pendingUpgrade != nil { showUpgrade = true }
        return pendingUpgrade == nil
    }

    func upgradeDatabase() async {
        guard let p = pendingUpgrade, !running, !relocating else { return }
        relocating = true; upgrading = true
        do {
            let r = try await Task.detached { try DatabaseUpgrade.run(path: p.path) }.value
            pendingUpgrade = nil; autoProblem = nil
            appendLog(tr("Datenbank aktualisiert von Schema v\(r.from) auf v\(r.to). Sicherungskopie: \(r.backup)"))
        } catch { lastError = "\(error)"; appendLog("\(error)") }
        relocating = false; upgrading = false; showUpgrade = false
        await refresh()
    }

    func saveConfig() {
        do { try config.save() } catch { lastError = tr("Speichern fehlgeschlagen: \(error)") }
    }

    /// Übernimmt eine Änderung an den Ordnern nur, wenn die Speicherorte zusammenpassen.
    func changeLocations(_ change: (inout Config) -> Void) {
        var c = config
        change(&c)
        do { try WorkDatabase.validate(c); config = c; saveConfig() } catch { lastError = "\(error)" }
    }

    func moveDatabase(to target: URL) async {
        guard databaseReady() else { return }
        await relocate {
            let old = self.config.workDatabase
            let r = try await WorkDatabase.move(store: try self.store ?? WorkDatabase.open(self.config), config: self.config, to: target.path)
            self.config = r.config
            self.appendLog(tr("Arbeits-Datenbank verschoben: \(old) → \(r.config.workDatabase)"))
            if !r.leftovers.isEmpty { self.lastError = tr("Verschoben, aber alte Dateien ließen sich nicht löschen:\n") + r.leftovers.joined(separator: "\n") }
        }
    }

    func useDatabase(_ target: URL, create: Bool) async {
        await relocate {
            let old = self.config.workDatabase
            self.config = try await WorkDatabase.use(target.path, config: self.config, create: create)
            await self.store?.close()
            self.appendLog(tr("Arbeits-Datenbank gewechselt: \(self.config.workDatabase) (bisherige bleibt liegen: \(old))"))
        }
    }

    private func relocate(_ body: () async throws -> Void) async {
        guard !running, !relocating else { return }
        relocating = true
        let before = config.workDatabase
        do { try await body() } catch { lastError = "\(error)"; appendLog(tr("Arbeits-Datenbank unverändert: \(error)")) }
        if config.workDatabase != before { store = nil; pendingUpgrade = nil }
        relocating = false
        await refresh()
        if viewerDB != nil { await refreshViewer() }
    }

    func appendLog(_ s: String) {
        let t = DateFormatter.localizedString(from: Date(), dateStyle: .none, timeStyle: .medium)
        log.append("\(t)  \(s)")
        if log.count > 500 { log.removeFirst(log.count - 500) }
    }

    // MARK: KI-Modell

    @Published var modelProgress: ModelInstaller.Progress?
    @Published var modelInstalled = true   // bis zur ersten Prüfung kein Hinweis
    @Published var modelPresent: Int64 = 0
    private var modelTask: Task<Void, Never>?

    func refreshModel() {
        let m = config.modelInstaller
        modelInstalled = m?.isInstalled ?? FileManager.default.fileExists(atPath: config.vlmModelDirectory + "/config.json")
        modelPresent = m?.presentBytes ?? 0
    }

    func chooseModelFolder(_ path: String) {
        guard modelProgress == nil else { return }
        changeLocations { $0.setModelFolder(path) }
        refreshModel()
    }

    func downloadModel() {
        guard modelProgress == nil, let m = config.modelInstaller else { return }
        modelProgress = .init(done: m.presentBytes, total: m.package.totalBytes, checking: false)
        appendLog(tr("KI-Modell wird geladen: \(m.directory)"))
        modelTask = Task {
            do {
                try await m.install { p in Task { @MainActor in if self.modelProgress != nil { self.modelProgress = p } } }
                appendLog(tr("KI-Modell ist vollständig und geprüft"))
            } catch is CancellationError {
                appendLog(tr("Laden des KI-Modells angehalten; Geladenes bleibt erhalten"))
            } catch { lastError = tr("KI-Modell: \(error)"); appendLog(tr("KI-Modell: \(error)")) }
            modelProgress = nil
            refreshModel()
        }
    }

    func cancelModelDownload() { modelTask?.cancel() }

    func refresh() async {
        refreshModel()
        do {
            let s = try openStore()
            stats = try await s.stats()
            for t in Publisher.UploadTarget.allCases { uploads[t] = try await Publisher.UploadNote.load(s, t) }
            completeness = try await s.completeness(languages: config.languageMode.descriptionLanguages)
            errors = try await s.problems(accepted: false)
            acceptedErrors = try await s.problems(accepted: true)
            runs = try await s.rows("SELECT id, started_at, status, files_seen, files_new, files_moved, files_gone, files_error, notes FROM index_run ORDER BY id DESC LIMIT 20").map {
                RunRow(id: $0["id"].int ?? 0, started: $0["started_at"].text ?? "", status: $0["status"].text ?? "",
                       summary: tr("gesehen \($0["files_seen"].int ?? 0) · neu \($0["files_new"].int ?? 0) · verschoben \($0["files_moved"].int ?? 0) · weg \($0["files_gone"].int ?? 0) · Fehler \($0["files_error"].int ?? 0)"))
            }
        } catch is UpgradeRequired {   // eigene Rückfrage statt Fehlermeldung
        } catch {
            lastError = "\(error)"
        }
    }

    func setAccepted(_ accepted: Bool, _ problems: [IndexStore.Problem]) async {
        guard !problems.isEmpty, !relocating, databaseReady() else { return }
        do { try await openStore().setAccepted(accepted, problems) } catch { lastError = "\(error)" }
        await refresh()
    }

    func findDuplicates() async {
        guard !relocating, databaseReady() else { return }
        do { duplicates = try await Duplicates.find(store: try openStore(), sources: config.sources) }
        catch { lastError = tr("Duplikatsuche fehlgeschlagen: \(error)") }
    }

    func findDeleted() async {
        guard !relocating, databaseReady() else { return }
        do { deleted = try await Deleted.find(store: try openStore()) }
        catch { lastError = tr("Suche nach gelöschten Screenshots fehlgeschlagen: \(error)") }
    }

    /// Nicht während eines Laufs oder Uploads: Beide halten Bildnummern und Vorschaupakete fest.
    var canDelete: Bool { !running && !publishing && !relocating }

    /// Endgültig, die Rückfrage stellt die Oberfläche. Liefert, ob alle Einträge entfernt wurden.
    func deleteEntries(_ ids: [Int64]) async -> Bool {
        guard !ids.isEmpty, canDelete, databaseReady() else { return false }
        var n = 0
        do {
            n = try await Deleted.remove(store: try openStore(), ids: Set(ids))
            if n < ids.count { lastError = tr("\(ids.count - n) Einträge wurden nicht gelöscht, weil ihre Datei wieder da ist oder sich nicht prüfen ließ.") }
        } catch { lastError = tr("Löschen fehlgeschlagen: \(error)") }
        if n > 0 {
            appendLog(tr("Gelöschte Screenshots: \(n) Einträge aus der Datenbank entfernt"))
            viewerDB = nil; try? FileManager.default.removeItem(at: Self.viewerSnapshot)   // enthält sie noch; „Viewer“ erzeugt ihn neu
        }
        await findDeleted(); await refresh()
        return n == ids.count
    }

    func details(_ imageID: Int64) async -> ImageDetails? { try? await store?.details(imageID: imageID) }

    func thumbnail(_ imageID: Int64, readable: Bool = false) async -> NSImage? {
        guard let store, let data = try? await readable ? store.readablePreview(imageID: imageID) : store.thumbnail(imageID: imageID) else { return nil }
        return NSImage(data: data)
    }

    /// `catchUp`: nur Fehlendes und Fehlgeschlagenes nachholen, ohne die Quellordner zu durchsuchen.
    /// `auto`: Lauf nach Zeitplan; meldet Fehler ohne Dialog und veröffentlicht nur, wenn es Neues gibt.
    func start(catchUp: Bool = false, vlm: Bool = true, auto: Bool = false) {
        guard !running, !relocating, databaseReady() else { return }
        guard catchUp || !config.sources.isEmpty else { lastError = tr("Bitte zuerst einen Quellordner hinzufügen."); return }
        running = true
        if !auto { lastError = nil }
        autoProblem = nil
        nextAutoRun = nil
        let resuming = auto && interruptedSince != nil
        interruptedSince = nil
        func report(_ text: String) { if auto { autoProblem = text } else { lastError = text } }
        appendLog(resuming ? tr("Unterbrochener Lauf wird fortgesetzt") : auto ? tr("Automatischer Lauf gestartet") : catchUp ? tr("Nachholen gestartet") : tr("Indizierung gestartet"))
        let cfg = config
        Task { while running { await refresh(); try? await Task.sleep(for: .seconds(3)) } }   // Zahlen laufend aktualisieren
        task = Task {
            do {
                let s = try openStore()
                var describer: MLXDescriber?
                if vlm { do { describer = try AIQueries.shared.engine(cfg) } catch { appendLog(tr("KI-Beschreibungen übersprungen: \(error)")) } }
                let indexer = Indexer(config: cfg, store: s, describer: describer) { e in
                    Task { @MainActor in self.apply(e) }
                }
                if resuming { try await s.noteAutoResume() }
                try await s.beginJob()
                if catchUp {
                    _ = try await indexer.requeueIncomplete()
                    appendLog(tr("Es fehlen: \(try await indexer.openWork())"))
                } else {
                    let c = try await indexer.scan()
                    appendLog(tr("Scan: neu \(c.new), verschoben \(c.moved), unverändert \(c.unchanged), verschwunden \(c.gone), Platzhalter \(c.skippedPlaceholders), Fehler \(c.errors)"))
                }
                let r = try await indexer.runVisionStages()
                appendLog(tr("OCR/Labels: \(r.done) verarbeitet, \(r.errors) Fehler"))
                if describer != nil {
                    do {
                        let r = try await indexer.runDescriptionStage(limit: cfg.vlmLimitPerRun > 0 ? cfg.vlmLimitPerRun : Int.max)
                        appendLog(tr("KI-Beschreibungen: \(r.done) verarbeitet, \(r.errors) Fehler"))
                    } catch let e where !(e is CancellationError) {
                        report(tr("KI-Beschreibungen: \(e)"))
                        appendLog(tr("KI-Beschreibungen abgebrochen: \(e)"))
                    }
                }
                try await s.endJob()
                try await s.checkpoint()
                if cfg.publishAfterRun {
                    let due = try await Publisher.isPublishDue(store: s, config: cfg, passwordStamp: PublishSecrets.passwordStamp(cfg))
                    if !auto || due { await publish(s, cfg, [:], report) } else if cfg.hasPublishTarget { appendLog(tr("Nichts Neues zu veröffentlichen")) }
                }
                let backupDue = try await Publisher.isBackupDue(store: s)
                if cfg.backupAfterRun, !auto || backupDue, let dir = cfg.backupDirectory {
                    appendLog(tr("Backup: \(try await Publisher.backup(store: s, to: dir, keep: cfg.keepBackups, smart: cfg.smartBackupsActive, mac: cfg.mac))"))
                }
                appendLog(tr("Fertig"))
            } catch is CancellationError {
                appendLog(tr("Abgebrochen – bisherige Ergebnisse sind gespeichert, der Rest lässt sich nachholen"))
                do {
                    let s = try openStore()
                    try await s.endJob()
                    try await s.checkpoint()
                    // Eigener Task: Der Lauf ist abgebrochen, der Zwischenstand soll trotzdem vollständig hinausgehen.
                    if !quitting, cfg.publishAfterRun { await Task { await publish(s, cfg, [:], report) }.value }
                } catch { report("\(error)"); appendLog(tr("Fehler: \(error)")) }
            } catch {
                report("\(error)")
                appendLog(tr("Fehler: \(error)"))
                do { try await store?.endJob() } catch { appendLog(tr("Fehler: \(error)")) }
            }
            running = false
            cancelling = false
            lastRunEnd = Date()
            if quitting { return }
            AIQueries.shared.releaseLater()
            phase = ""
            await refresh()
            if !auto || viewerDB != nil { await refreshViewer(report) }
            await runIfDue()   // nächsten Termin gleich berechnen
        }
    }

    func cancel() { cancelling = true; task?.cancel() }

    private var quitting = false
    /// Beim Beenden der App: Lauf geordnet abbrechen, höchstens `seconds` warten.
    func stopForQuit(seconds: Double) async {
        quitting = true
        cancel()
        let deadline = Date().addingTimeInterval(seconds)
        while running, Date() < deadline { try? await Task.sleep(for: .milliseconds(100)) }
    }

    private func apply(_ e: ProgressEvent) {
        phase = e.phase.rawValue
        done = e.done
        total = e.total
        eta = e.etaSeconds
        message = e.message ?? ""
    }

    /// `choice` gilt nur für die Ziele, an denen der Konflikt angezeigt wurde.
    func publishNow(_ choice: MacChoice? = nil) async {
        guard config.hasPublishTarget, !publishing, databaseReady() else { return }
        let choices = choice.map { c in Dictionary(uniqueKeysWithValues: conflicts.map { ($0, c) }) } ?? [:]
        do { await publish(try openStore(), config, choices) { self.lastError = $0 } } catch { lastError = "\(error)" }
        await refresh()
    }

    /// Veröffentlicht an alle Ziele. Fehler erscheinen in der Oberfläche und im Protokoll, bereits Gespeichertes bleibt unberührt.
    private func publish(_ s: IndexStore, _ cfg: Config, _ choices: [PublishTarget: MacChoice] = [:], _ report: (String) -> Void) async {
        guard cfg.hasPublishTarget else { return }
        publishing = true
        defer { publishing = false }
        if cfg.webdavActive { appendLog(tr("Lade auf den WebDAV-Server hoch …")) }
        if cfg.s3Active { appendLog(tr("Lade auf den S3-Speicher hoch …")) }
        do {
            let r = try await Publisher.publishAll(store: s, config: cfg, secrets: try await Task.detached { try PublishSecrets.load(cfg) }.value, choices: choices)
            conflicts = Set(r.conflicts)
            r.messages.forEach(appendLog)
            r.errors.forEach { appendLog(tr("Nicht vollständig veröffentlicht – \($0)")) }
            if !r.errors.isEmpty { report(tr("Nicht vollständig veröffentlicht:\n") + r.errors.joined(separator: "\n")) }
        } catch { report(tr("Veröffentlichen fehlgeschlagen: \(error)")); appendLog(tr("Veröffentlichen fehlgeschlagen: \(error)")) }
    }

    func backupNow() async {
        guard databaseReady() else { return }
        guard let dir = config.backupDirectory else { lastError = tr("Kein Backup-Ordner konfiguriert"); return }
        do { appendLog(tr("Backup: \(try await Publisher.backup(store: try openStore(), to: dir, keep: config.keepBackups, smart: config.smartBackupsActive, mac: config.mac))")) }
        catch { lastError = "\(error)" }
    }

    /// Ansichts-Snapshots abgestürzter Instanzen entfernen (Prozess existiert nicht mehr).
    private static func removeStaleSnapshots() {
        let fm = FileManager.default, dir = fm.temporaryDirectory
        for f in (try? fm.contentsOfDirectory(atPath: dir.path)) ?? [] where f.hasPrefix("sti-viewer-snapshot-") && f.hasSuffix(".sqlite") {
            if let pid = Int32(f.dropFirst(20).dropLast(7)), kill(pid, 0) != 0, errno == ESRCH { try? fm.removeItem(at: dir.appendingPathComponent(f)) }
        }
    }

    /// Je Prozess eigene Datei, damit sich zwei Instanzen nicht gegenseitig die Ansicht überschreiben.
    static let viewerSnapshot = FileManager.default.temporaryDirectory.appendingPathComponent("sti-viewer-snapshot-\(ProcessInfo.processInfo.processIdentifier).sqlite")

    /// Erzeugt einen Snapshot der Arbeits-DB für den eingebetteten Viewer (Arbeits-DB bleibt unberührt).
    func refreshViewer(_ report: ((String) -> Void)? = nil) async {
        do {
            let target = Self.viewerSnapshot
            try await openStore().snapshot(to: target.path)
            viewerDB = target
            viewerToken += 1
        } catch is UpgradeRequired { showUpgrade = true
        } catch { let e = tr("Viewer-Snapshot fehlgeschlagen: \(error)"); if let report { report(e) } else { lastError = e } }
    }
}

// MARK: - Ansichten

enum SidebarItem: String, CaseIterable, Identifiable {
    case overview, settings, duplicates, errors, viewer, queries
    var id: Self { self }
    var title: String {
        switch self { case .overview: tr("Übersicht"); case .settings: tr("Quellen & Einstellungen"); case .duplicates: tr("Duplikate & Gelöschtes"); case .errors: tr("Fehler"); case .viewer: tr("Viewer"); case .queries: tr("KI-Abfragen") }
    }
    var icon: String {
        switch self { case .overview: "gauge.with.dots.needle.33percent"; case .settings: "folder.badge.gearshape"
        case .duplicates: "doc.on.doc"; case .errors: "exclamationmark.triangle"; case .viewer: "magnifyingglass"; case .queries: "text.bubble" }
    }
}

struct RootView: View {
    @EnvironmentObject var model: IndexerModel
    @ObservedObject private var language = LanguageState.shared
    @State private var section: SidebarItem? = .overview
    var body: some View {
        NavigationSplitView {
            List(SidebarItem.allCases, selection: $section) { s in
                Label(s.title, systemImage: s.icon).tag(s)
            }
            .navigationSplitViewColumnWidth(min: 230, ideal: 230)
            .safeAreaInset(edge: .bottom) {
                VStack(alignment: .leading, spacing: 8) {
                    Button { HelpWindow.show() } label: { Label(tr("Anleitung"), systemImage: "questionmark.circle") }
                    Button { ProjectPage.open() } label: { Label(tr("screentool auf GitHub"), systemImage: "link") }.help(ProjectPage.url.absoluteString)
                }.buttonStyle(.link).frame(maxWidth: .infinity, alignment: .leading).padding(14)
            }
        } detail: {
            VStack(spacing: 0) {
                Divider()
                Group {
                    switch section ?? .overview {
                    case .overview: OverviewView(openAccepted: { model.showAccepted = true; section = .errors })
                    case .settings: SettingsView()
                    case .duplicates: CleanupView()
                    case .errors: ErrorsView()
                    case .viewer: ViewerTab()
                    case .queries: QueryView(openSettings: { section = .settings })
                    }
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .frame(minWidth: 560, minHeight: 420)
            // Hintergrund und Trennlinie der Titelleiste ragen sonst 2 pt in die Seitenleiste; daher eigene Trennlinie oben.
            .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
        }
        .id(language.current)   // Sprachwechsel: alles neu aufbauen, der gewählte Bereich bleibt
        .task { await model.refresh() }
        .sheet(isPresented: $model.showUpgrade) { UpgradeSheet().environmentObject(model) }
        .alert(tr("Hinweis"), isPresented: Binding(get: { model.lastError != nil }, set: { if !$0 { model.lastError = nil } })) {
            Button("OK") { model.lastError = nil }
        } message: { Text(model.lastError ?? "") }
    }
}

/// Rückfrage, wenn das Programm nach einem Update auf eine ältere Datenbank trifft.
struct UpgradeSheet: View {
    @EnvironmentObject var model: IndexerModel
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(tr("Datenbank aktualisieren?"), systemImage: "arrow.up.circle").font(.title2.bold())
            if let p = model.pendingUpgrade {
                Text(tr("Diese Datenbank stammt aus einer älteren Version (Schema v\(p.from), aktuell ist v\(p.to)). sti kann sie erst nach der Aktualisierung verwenden. Alle Bilder, Texte und Beschreibungen bleiben erhalten."))
                VStack(alignment: .leading, spacing: 4) {
                    Text(tr("Neu:")).bold()
                    ForEach(p.changes, id: \.self) { Text("• " + $0) }
                }
                Text(tr("Vorher legt sti eine Sicherungskopie des alten Stands neben die Datenbank. Schlägt etwas fehl, bleibt die Datenbank unverändert. Ältere sti-Versionen können sie danach nicht mehr öffnen."))
                    .foregroundStyle(.secondary)
                Text(p.path).font(.caption).foregroundStyle(.secondary).textSelection(.enabled).lineLimit(2).truncationMode(.middle).help(p.path)
            }
            HStack {
                if model.upgrading { ProgressView().controlSize(.small); Text(tr("Wird gesichert und aktualisiert …")).foregroundStyle(.secondary) }
                Spacer()
                Button(tr("Später"), role: .cancel) { model.showUpgrade = false }.keyboardShortcut(.cancelAction)
                Button(tr("Sichern und aktualisieren")) { Task { await model.upgradeDatabase() } }.keyboardShortcut(.defaultAction)
            }.disabled(model.upgrading)
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(20).frame(width: 480)
        .interactiveDismissDisabled(model.upgrading)
    }
}

func fmtDuration(_ s: Double) -> String {
    let f = DateComponentsFormatter()
    f.calendar?.locale = UILanguage.current.locale
    f.allowedUnits = s >= 3600 ? [.hour, .minute] : [.minute, .second]
    f.unitsStyle = .abbreviated
    return f.string(from: s) ?? "\(Int(s)) s"
}

struct StatTile: View {
    let title: String, value: String
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.title2.monospacedDigit()).bold()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 10))
    }
}

struct OverviewView: View {
    @EnvironmentObject var model: IndexerModel
    let openAccepted: () -> Void
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    Text(tr("Indizierung")).font(.largeTitle.bold())
                    Spacer()
                    if model.running {
                        Button(role: .cancel) { model.cancel() } label: { Label(model.cancelling ? tr("Wird abgebrochen …") : tr("Abbrechen"), systemImage: "stop.fill") }
                            .disabled(model.cancelling).help(tr("Bereits Verarbeitetes bleibt gespeichert"))
                    } else {
                        Button { model.start() } label: { Label(tr("Indizieren"), systemImage: "play.fill") }
                            .buttonStyle(.borderedProminent).keyboardShortcut("i").disabled(model.relocating)
                    }
                }
                if model.running {
                    VStack(alignment: .leading, spacing: 6) {
                        if model.total > 0 {
                            ProgressView(value: Double(model.done), total: Double(max(model.total, 1)))
                        } else {
                            ProgressView().progressViewStyle(.linear)
                        }
                        HStack {
                            Text("\(phaseName(model.phase))  \(model.total > 0 ? "\(model.done) / \(model.total)" : "")").monospacedDigit()
                            Spacer()
                            if let eta = model.eta { Text(tr("Rest ca. \(fmtDuration(eta))")).monospacedDigit() }
                        }.font(.callout)
                        Text(model.message).font(.caption).foregroundStyle(.secondary)
                    }
                    .padding(12).background(.background.secondary, in: RoundedRectangle(cornerRadius: 10))
                }
                if model.pendingUpgrade != nil {
                    HStack {
                        Label(tr("Die Datenbank stammt aus einer älteren Version und wartet auf die Aktualisierung."), systemImage: "arrow.up.circle").fixedSize(horizontal: false, vertical: true)
                        Spacer()
                        Button(tr("Aktualisieren …")) { model.showUpgrade = true }.buttonStyle(.borderedProminent)
                    }
                    .padding(12).background(.orange.opacity(0.15), in: RoundedRectangle(cornerRadius: 10))
                }
                MacConflictBox()
                let s = model.stats
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 4), spacing: 12) {
                    StatTile(title: tr("Screenshots"), value: "\(s["images"] ?? 0)")
                    StatTile(title: tr("Dateiorte aktuell"), value: "\(s["locations_current"] ?? 0)")
                    StatTile(title: tr("Fehler"), value: "\(Stage.allCases.reduce(0) { $0 + (s["\($1.rawValue)_error"] ?? 0) })")
                    StatTile(title: tr("Vorschauen"), value: ByteCountFormatter.string(fromByteCount: Int64(s["preview_bytes"] ?? 0), countStyle: .file))
                }
                CompletenessBox(openAccepted: openAccepted)
                AutomationBox()
                HStack {
                    Button(tr("Jetzt veröffentlichen")) { Task { await model.publishNow() } }.disabled(model.running || model.relocating || model.publishing || !model.config.hasPublishTarget)
                    if model.publishing { ProgressView().controlSize(.small) }
                    Button(tr("Backup erstellen")) { Task { await model.backupNow() } }.disabled(model.running || model.relocating || model.config.backupDirectory == nil)
                    Button(tr("Aktualisieren")) { Task { await model.refresh() } }
                }
                GroupBox(tr("Letzte Läufe")) {
                    VStack(alignment: .leading, spacing: 4) {
                        if model.runs.isEmpty { Text(tr("Noch keine Läufe.")).foregroundStyle(.secondary) }
                        ForEach(model.runs) { r in
                            HStack(alignment: .firstTextBaseline) {
                                Text(ISOTime.parse(r.started).map { fmtDate($0) } ?? r.started).monospacedDigit().frame(width: 170, alignment: .leading)
                                Text(r.status).foregroundStyle(r.status == "ok" ? .green : .orange).frame(width: 60, alignment: .leading)
                                Text(r.summary).foregroundStyle(.secondary)
                            }.font(.callout)
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }
                GroupBox(tr("Protokoll")) {
                    ScrollView {
                        Text(model.log.suffix(200).joined(separator: "\n")).font(.system(.caption, design: .monospaced))
                            .frame(maxWidth: .infinity, alignment: .leading).textSelection(.enabled)
                    }.frame(minHeight: 120, maxHeight: 260)
                }
            }
            .padding(24)
        }
    }
    func phaseName(_ p: String) -> String {
        ["enumerate": tr("Dateien suchen"), "ingest": tr("Einlesen (Hash, Metadaten, Vorschau)"), "ocr": tr("Texterkennung & Labels"),
         "vlm": tr("KI-Beschreibung"), "publish": tr("Veröffentlichen"), "backup": tr("Backup")][p] ?? p
    }
}

/// Am Ziel liegt die Datenbank eines anderen Macs: gemeinsam veröffentlichen oder ersetzen?
struct MacConflictBox: View {
    @EnvironmentObject var model: IndexerModel
    @State private var asking = false
    var body: some View {
        if !model.conflicts.isEmpty {
            let places = model.conflicts.map(\.title).sorted().joined(separator: ", ")
            VStack(alignment: .leading, spacing: 10) {
                Label(tr("Ein anderer Mac veröffentlicht schon hierhin: \(places)"), systemImage: "exclamationmark.triangle").font(.headline)
                Text(tr("Es wurde nichts überschrieben. Beim gemeinsamen Veröffentlichen bekommt dieser Mac am Ziel einen eigenen Bereich, und stv durchsucht alle Macs zusammen. Verwende dafür auf allen Macs dasselbe Verschlüsselungs-Passwort."))
                    .font(.callout).fixedSize(horizontal: false, vertical: true)
                HStack {
                    Button(tr("Gemeinsam veröffentlichen")) { Task { await model.publishNow(.join) } }.buttonStyle(.borderedProminent)
                    Button(tr("Ersetzen …")) { asking = true }
                }.disabled(model.running || model.publishing || model.relocating)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12).background(.orange.opacity(0.15), in: RoundedRectangle(cornerRadius: 10))
            .alert(tr("Datenbank des anderen Macs ersetzen?"), isPresented: $asking) {
                Button(tr("Ersetzen"), role: .destructive) { Task { await model.publishNow(.replace) } }
                Button(tr("Abbrechen"), role: .cancel) {}.keyboardShortcut(.defaultAction)   // Eingabetaste bricht ab
            } message: {
                Text(tr("Betroffen: \(places). Die Datenbank des anderen Macs wird dort durch die dieses Macs ersetzt. Sinnvoll ist das, wenn der andere Mac nicht mehr benutzt wird. Seine Screenshots und seine eigene Datenbank bleiben unberührt."))
            }
        }
    }
}

/// Zeitplan und Ergebnis der letzten Uploads.
struct AutomationBox: View {
    @EnvironmentObject var model: IndexerModel

    private func when(_ iso: String?) -> String? { iso.flatMap(ISOTime.parse).map { fmtDate($0) } }

    var body: some View {
        let targets = Publisher.UploadTarget.allCases.filter { model.isActive($0) || model.uploads[$0]?.attempt != nil }, hasUpload = !targets.isEmpty
        if hasUpload || model.config.autoIndexMinutes > 0 || model.autoProblem != nil {
            GroupBox(tr("Veröffentlichen & Zeitplan")) {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(targets, id: \.self) { uploadStatus($0) }
                    if model.config.autoIndexMinutes > 0 {
                        Label(model.running ? tr("Lauf ist gerade aktiv") : model.config.sources.isEmpty ? tr("Zeitplan wartet: noch kein Quellordner")
                              : tr("Nächster automatischer Lauf: \(model.nextAutoRun.map { $0.timeIntervalSinceNow < 30 ? tr("gleich") : fmtDate($0) } ?? tr("wird berechnet"))"), systemImage: "clock")
                    }
                    if let p = model.autoProblem {
                        Label(tr("Letzter automatischer Lauf: \(p)"), systemImage: "exclamationmark.triangle").foregroundStyle(.orange).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                    }
                }.font(.callout).frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    @ViewBuilder private func uploadStatus(_ target: Publisher.UploadTarget) -> some View {
        let u = model.uploads[target], name = target.title
        if model.publishing && model.isActive(target) {
            Label(tr("\(name): Upload läuft …"), systemImage: "arrow.up.circle")
        } else if let e = u?.error {
            Label(tr("\(name): letzter Upload \(when(u?.attempt) ?? "") gescheitert – \(e)"), systemImage: "xmark.circle.fill").foregroundStyle(.red).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
            Text(tr("Zuletzt erfolgreich: \(when(u?.success) ?? tr("noch nie"))")).foregroundStyle(.secondary)
        } else if let t = when(u?.success) {
            Label(tr("\(name): zuletzt erfolgreich hochgeladen \(t)"), systemImage: "checkmark.circle.fill").foregroundStyle(.green)
            if let w = u?.warning { Label(w, systemImage: "exclamationmark.triangle").foregroundStyle(.orange).textSelection(.enabled).fixedSize(horizontal: false, vertical: true) }
        } else {
            Label(tr("\(name): noch nichts hochgeladen"), systemImage: "circle.dotted").foregroundStyle(.secondary)
        }
    }
}

/// Zeitplan, Hintergrundbetrieb und Start bei der Anmeldung.
struct AutomationSection: View {
    @EnvironmentObject var model: IndexerModel
    @State private var atLogin = false
    @State private var note = ""

    private func label(_ m: Int) -> String {
        switch m { case 0: tr("aus"); case 60: tr("jede Stunde"); case 1440: tr("einmal täglich"); case let m where m % 60 == 0: tr("alle \(m / 60) Stunden"); default: tr("alle \(m) Minuten") }
    }

    var body: some View {
        Section {
            Picker(tr("Automatisch indizieren und veröffentlichen"), selection: $model.config.autoIndexMinutes) {
                ForEach(Array(Set([0, 15, 30, 60, 180, 360, 720, 1440, model.config.autoIndexMinutes])).sorted(), id: \.self) { Text(label($0)).tag($0) }
            }
            if model.config.autoIndexMinutes > 0 && !model.config.publishAfterRun {
                Label(tr("„Nach jedem Lauf veröffentlichen“ ist aus, es wird nur indiziert"), systemImage: "exclamationmark.triangle").font(.caption).foregroundStyle(.orange)
            }
            Toggle(tr("Im Hintergrund weiterlaufen (Symbol in der Menüleiste)"), isOn: $model.config.keepInBackground)
            Toggle(tr("Bei der Anmeldung im Hintergrund starten"), isOn: Binding(get: { atLogin }, set: setAtLogin))
            if !note.isEmpty { Text(note).font(.caption).foregroundStyle(.orange) }
        } header: { Text(tr("Zeitplan & Hintergrund")) } footer: {
            Text(tr("Der Zeitplan gilt, solange sti läuft; mit Hintergrundbetrieb also auch bei geschlossenem Fenster. Hochgeladen wird nur, wenn es seit dem letzten Mal etwas Neues gibt. Im Ruhezustand pausiert der Zeitplan und läuft danach weiter."))
                .font(.caption).foregroundStyle(.secondary)
        }
        .onAppear(perform: refresh)
        .onChange(of: model.config.autoIndexMinutes) { model.saveConfig(); Task { await model.runIfDue() } }
        .onChange(of: model.config.keepInBackground) { model.saveConfig() }
    }

    private func refresh() {
        let s = SMAppService.mainApp.status
        atLogin = s == .enabled || s == .requiresApproval
        note = s == .requiresApproval ? tr("macOS verlangt noch eine Freigabe: Systemeinstellungen > Allgemein > Anmeldeobjekte") : ""
    }

    private func setAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register(); model.config.keepInBackground = true } else { try SMAppService.mainApp.unregister() }
            refresh()
        } catch { refresh(); note = tr("Nicht möglich: \(error.localizedDescription)") }
    }
}

/// Freigaben für KI-Programme, die über MCP in den Screenshots suchen (ADR 0010).
struct AgentSection: View {
    @EnvironmentObject var model: IndexerModel
    @State private var asking = false
    @State private var note = ""

    /// Aus dem Installationsabbild oder dem Download-Ordner startet macOS die App unter einem wechselnden Pfad.
    private var program: String? {
        guard let p = Bundle.main.executablePath, !p.contains("/AppTranslocation/"),
              (try? Bundle.main.bundleURL.resourceValues(forKeys: [.volumeIsReadOnlyKey]))?.volumeIsReadOnly != true else { return nil }
        return p
    }

    private func bind(_ key: WritableKeyPath<Config, Bool>) -> Binding<Bool> {
        Binding(get: { model.config[keyPath: key] }, set: { model.config[keyPath: key] = $0; model.saveConfig() })
    }
    private func category(_ key: String) -> Binding<Bool> {
        Binding(get: { model.config.mcpExcludedCategories.contains(key) }, set: { on in
            model.config.mcpExcludedCategories.removeAll { $0 == key }
            if on { model.config.mcpExcludedCategories.append(key) }
            model.saveConfig()
        })
    }

    var body: some View {
        Section {
            Toggle(tr("KI-Programme dürfen in den Screenshots suchen"), isOn: Binding(get: { model.config.mcpEnabled }, set: { on in
                if on { asking = true } else { model.config.mcpEnabled = false; model.saveConfig() }
            }))
            .alert(tr("Zugang für KI-Programme einschalten?"), isPresented: $asking) {
                Button(tr("Einschalten")) { model.config.mcpEnabled = true; model.saveConfig() }
                Button(tr("Abbrechen"), role: .cancel) {}
            } message: {
                Text(tr("Was ein KI-Programm hier liest, schickt es meist an seinen Anbieter, auch private Texte und Bilder. Nur mit einem lokalen KI-Modell bleibt alles auf dem Mac. Du kannst einzelne Inhalte sperren und den Zugang jederzeit ausschalten."))
            }
            if model.config.mcpEnabled {
                Toggle(tr("Erkannten Text freigeben"), isOn: bind(\.mcpText))
                Toggle(tr("Bilder freigeben"), isOn: bind(\.mcpImages))
                Toggle(tr("Dateipfade freigeben"), isOn: bind(\.mcpPaths))
                ForEach(model.config.mcpExcludedFolders, id: \.self) { f in
                    HStack {
                        Image(systemName: "eye.slash")
                        Text(f).lineLimit(1).truncationMode(.middle)
                        Spacer()
                        Button(role: .destructive) { model.config.mcpExcludedFolders.removeAll { $0 == f }; model.saveConfig() } label: { Image(systemName: "minus.circle") }
                            .buttonStyle(.borderless).help(tr("Ordner wieder freigeben")).accessibilityLabel(tr("Ordner wieder freigeben"))
                    }
                }
                HStack {
                    Button(tr("Ordner sperren …"), action: exclude).disabled(model.config.sources.isEmpty)
                    Menu(model.config.mcpExcludedCategories.isEmpty ? tr("Kategorien sperren") : tr("Gesperrte Kategorien: \(model.config.mcpExcludedCategories.count)")) {
                        ForEach(Schema.defaultCategories, id: \.key) { c in Toggle(UILanguage.current == .de ? c.de : c.en, isOn: category(c.key)) }
                    }.fixedSize()
                    Spacer()
                    Menu(tr("Einrichtung kopieren")) {
                        Button(tr("Befehl für Claude Code")) { copy { MCPServer.setupCommand(program: $0) } }
                        Button(tr("Eintrag für Claude Desktop und andere")) { copy { MCPServer.setupJSON(program: $0) } }
                    }.fixedSize()
                }
                if !note.isEmpty { Text(note).font(.caption).foregroundStyle(.secondary) }
            }
        } header: { Text(tr("KI-Programme (MCP)")) } footer: {
            Text(tr("KI-Programme wie Claude können damit Fragen zu deinen Screenshots beantworten. Sie lesen nur und ändern nichts. Kategorien vergibt die KI und irrt sich manchmal; verlässlich gesperrt sind nur Ordner."))
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private func exclude() {
        guard let u = pickFolder() else { return }
        do {
            try Archive.validateExcluded(u.path, sources: model.config.sources)
            if !model.config.mcpExcludedFolders.contains(u.path) { model.config.mcpExcludedFolders.append(u.path); model.saveConfig() }
        } catch { model.lastError = "\(error)" }
    }

    private func copy(_ text: (String) -> String) {
        guard let program else { note = tr("Bitte sti zuerst in den Ordner „Programme“ ziehen und von dort öffnen."); return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text(program), forType: .string)
        note = tr("Kopiert. Wie es weitergeht, steht in der Anleitung.")
    }
}

/// Inhalt des Symbols in der Menüleiste.
struct MenuBarContent: View {
    @ObservedObject var model: IndexerModel
    @Environment(\.openWindow) private var openWindow
    var body: some View {
        Text(status)
        if model.autoProblem != nil { Text(tr("Letzter Lauf mit Fehler – siehe Übersicht")) }
        ForEach(Publisher.UploadTarget.allCases, id: \.self) { t in
            if model.isActive(t), let e = model.uploads[t]?.error { Text(tr("\(t.title)-Upload gescheitert: \(e.prefix(60))")) }
        }
        Divider()
        Button(tr("sti öffnen")) { NSApp.setActivationPolicy(.regular); openWindow(id: STIApp.mainWindow); NSApp.activate(ignoringOtherApps: true) }
        if model.running { Button(tr("Lauf abbrechen")) { model.cancel() }.disabled(model.cancelling) }
        else { Button(tr("Jetzt indizieren")) { model.start(auto: true) }.disabled(model.relocating || model.config.sources.isEmpty) }
        Divider()
        Button(tr("Anleitung")) { HelpWindow.show() }
        Button(tr("screentool auf GitHub")) { ProjectPage.open() }
            Button(tr("sti beenden")) { NSApp.terminate(nil) }
    }
    private var status: String {
        if model.running { return model.total > 0 ? tr("Läuft: \(model.done) von \(model.total)") : tr("Läuft …") }
        if let n = model.nextAutoRun { return tr("Nächster Lauf: \(fmtDate(n, time: true))") }
        return tr("Bereit")
    }
}

/// Stärke des Passworts während der Eingabe.
struct StrengthView: View {
    let strength: PasswordStrength
    var body: some View {
        let color: Color = switch strength.level { case .weak: .orange; case .medium: .yellow; case .strong: .green }
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                ProgressView(value: Double(min(strength.bits, 100)), total: 100).tint(color).frame(width: 120).accessibilityHidden(true)
                Text(strength.text).font(.caption).fixedSize(horizontal: false, vertical: true)
            }
            if strength.level == .weak {
                Label(PasswordStrength.advice, systemImage: "exclamationmark.triangle").font(.caption).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// Zeigt je Analyse-Stufe, was fehlt, und holt es auf Knopfdruck nach.
struct CompletenessBox: View {
    @EnvironmentObject var model: IndexerModel
    let openAccepted: () -> Void
    private let names: [(Stage, String)] = [(.ocr, tr("Texterkennung (OCR)")), (.labels, tr("Bild-Labels")), (.os, tr("Betriebssystem")), (.vlm, tr("KI-Beschreibung"))]
    var body: some View {
        let missing = model.completeness.values.reduce(0) { $0 + $1.missing }
        let vision = (model.completeness[.ocr]?.missing ?? 0) + (model.completeness[.labels]?.missing ?? 0)
        GroupBox(tr("Vollständigkeit")) {
            VStack(alignment: .leading, spacing: 8) {
                if let since = model.interruptedSince {
                    Label(tr("Der Auftrag vom \(since) wurde unerwartet beendet. Bisherige Ergebnisse sind gespeichert."), systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
                }
                ForEach(names, id: \.0) { stage, name in
                    if let c = model.completeness[stage], c.total > 0 {
                        HStack(alignment: .firstTextBaseline) {
                            Image(systemName: c.missing == 0 ? "checkmark.circle.fill" : "circle.dotted").foregroundStyle(c.missing == 0 ? .green : .orange)
                            Text(name).frame(width: 150, alignment: .leading)
                            Text(tr("\(c.complete) von \(c.total)")).monospacedDigit().frame(width: 110, alignment: .leading)
                            let d = detail(c)
                            if !d.isEmpty { Text(d).foregroundStyle(.secondary) }
                            if c.accepted > 0 {
                                Text(c.accepted == 1 ? tr("1 Problem durch Nutzer geprüft und akzeptiert") : tr("\(c.accepted) Probleme durch Nutzer geprüft und akzeptiert")).foregroundStyle(.secondary)
                                Button(tr("Anzeigen"), action: openAccepted).buttonStyle(.link).help(tr("Liste der akzeptierten Probleme öffnen"))
                            }
                        }.font(.callout)
                    }
                }
                if (model.completeness[.ocr]?.total ?? 0) == 0 { Text(tr("Noch keine Bilder eingelesen.")).foregroundStyle(.secondary) }
                if !model.modelInstalled {
                    Label(model.modelProgress == nil ? tr("Das KI-Modell fehlt noch. Es lässt sich unter „Quellen & Einstellungen“ laden; bis dahin entfallen KI-Beschreibung und Betriebssystem.")
                          : tr("Das KI-Modell wird gerade geladen."), systemImage: "arrow.down.circle")
                        .foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
                }
                if missing > 0 {
                    HStack {
                        Button { model.start(catchUp: true) } label: { Label(tr("Fehlendes nachholen"), systemImage: "arrow.clockwise") }
                            .help(tr("Holt fehlende und fehlgeschlagene Ergebnisse nach, ohne die Quellordner neu zu durchsuchen"))
                        if vision > 0 {
                            Button(tr("Nur OCR und Labels")) { model.start(catchUp: true, vlm: false) }.help(tr("Ohne die langsameren KI-Beschreibungen"))
                        }
                    }.disabled(model.running || model.relocating)
                }
            }.frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func detail(_ c: StageCompleteness) -> String {
        var parts: [String] = []
        if c.open > 0 { parts.append(tr("\(c.open) fehlen")) }
        if c.languageMissing > 0 { parts.append(tr("davon \(c.languageMissing) nur in einer Sprache")) }
        if c.failed > 0 { parts.append(tr("\(c.failed) fehlgeschlagen")) }
        return parts.joined(separator: " · ")
    }
}

struct SettingsView: View {
    @EnvironmentObject var model: IndexerModel
    @State private var macName = ""
    @FocusState private var macNameFocused: Bool
    var body: some View {
        Form {
            Section { LanguagePicker() }
            Group { locations }.disabled(model.running || model.relocating)
            Group { AutomationSection() }.disabled(model.running || model.relocating)
            AgentSection()   // Ausschalten muss jederzeit gehen
            ModelSection()   // bleibt während eines Laufs bedienbar (Laden anhalten)
            Group { analysis }.disabled(model.running || model.relocating)
        }
        .formStyle(.grouped)
        .onChange(of: model.config.publishAfterRun) { model.saveConfig() }
        .onChange(of: model.config.backupAfterRun) { model.saveConfig() }
        .onChange(of: model.config.keepBackups) { model.saveConfig() }
        .onChange(of: model.config.smartBackups) { model.saveConfig() }
        .onChange(of: model.config.languageMode) { model.saveConfig(); Task { await model.refresh() } }
        .onChange(of: model.config.readPlaceholders) { model.saveConfig() }
        .onChange(of: model.config.vlmLimitPerRun) { model.saveConfig() }
        .onChange(of: model.config.workers) { model.saveConfig() }
    }

    @ViewBuilder private var locations: some View {
            Section(tr("Quellordner (werden nur gelesen, nie verändert)")) {
                ForEach(model.config.sources, id: \.self) { s in
                    HStack {
                        Image(systemName: "folder")
                        Text(s).lineLimit(1).truncationMode(.middle)
                        Spacer()
                        Button(role: .destructive) { model.config.sources.removeAll { $0 == s }; model.saveConfig() } label: { Image(systemName: "minus.circle") }
                            .buttonStyle(.borderless).help(tr("Aus der Liste entfernen (Dateien bleiben unberührt)"))
                    }
                }
                Button(tr("Ordner hinzufügen …")) {
                    if let u = pickFolder() { model.changeLocations { $0.sources = Array(Set($0.sources + [u.path])).sorted() } }
                }
                Toggle(tr("Online-Platzhalter von Sync-Diensten herunterladen und lesen"), isOn: $model.config.readPlaceholders)
            }
            Section(tr("Veröffentlichen & Backup")) {
                pathRow(tr("Publish-Ordner (darf im Sync-Ordner liegen)"), path: \.publishDirectory)
                Toggle(tr("Nach jedem Lauf veröffentlichen"), isOn: $model.config.publishAfterRun)
                TextField(text: $macName, prompt: Text(verbatim: MacIdentity.computerName)) {
                    Text(tr("Name dieses Macs"))
                    Text(tr("Steht in stv bei jedem Screenshot, wenn mehrere Macs gemeinsam veröffentlichen.")).font(.caption).foregroundStyle(.secondary)
                }
                .onAppear { macName = model.config.macName }
                .onSubmit(saveMacName)
                .onChange(of: macNameFocused) { if !macNameFocused { saveMacName() } }
                .focused($macNameFocused)
                pathRow(tr("Backup-Ordner"), path: \.backupDirectory)
                Stepper(tr("Backups behalten: \(model.config.keepBackups)"), value: $model.config.keepBackups, in: 1...200)
                Toggle(isOn: Binding(get: { model.config.smartBackupsActive }, set: { model.config.smartBackups = $0 })) {
                    Text(tr("Smart: über Tage und Wochen verteilen"))
                    Text(smartHint).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }.disabled(model.config.keepBackups < Config.smartBackupsMinimum)
                Toggle(tr("Nach jedem Lauf Backup erstellen"), isOn: $model.config.backupAfterRun)
            }
            PublishSecuritySection()
            S3Section()
    }

    private func saveMacName() {
        macName = macName.trimmingCharacters(in: .whitespaces).isEmpty ? MacIdentity.computerName : MacIdentity.clean(macName)
        if model.config.macName != macName { model.config.macName = macName; model.saveConfig() }
    }

    private var smartHint: String {
        let n = model.config.keepBackups
        if n < Config.smartBackupsMinimum { return tr("Ab \(Config.smartBackupsMinimum) Backups verfügbar.") }
        let rule = n > Publisher.smartDailyLimit ? tr("Letzte \(Publisher.smartDays) Tage je ein Backup, davor eines pro Woche, zusammen höchstens \(n).")
            : tr("Höchstens ein Backup pro Tag, für die letzten \(n) Tage mit Backup.")
        return rule + (model.config.smartBackupsActive ? tr(" Überzählige löscht sti nach dem nächsten Backup.") : "")
    }

    @ViewBuilder private var analysis: some View {
            Section(tr("Analyse")) {
                Picker(tr("Sprache der Beschreibungen"), selection: $model.config.languageMode) {
                    Text(tr("Deutsch")).tag(LanguageMode.german)
                    Text(tr("Englisch")).tag(LanguageMode.english)
                    Text(tr("Deutsch + Englisch")).tag(LanguageMode.both)
                }
                Picker(tr("KI-Beschreibungen pro Lauf"), selection: $model.config.vlmLimitPerRun) {
                    ForEach(Array(Set([0, 500, 1000, 2500, 5000, model.config.vlmLimitPerRun])).sorted(), id: \.self) { n in
                        Text(n == 0 ? tr("alle") : tr("höchstens \(n)")).tag(n)
                    }
                }.help(tr("Teilt lange Läufe auf; nach jedem Lauf wird der Zwischenstand veröffentlicht"))
                Stepper(tr("Parallele Worker: \(model.config.workers == 0 ? tr("automatisch (\(model.config.effectiveWorkers))") : "\(model.config.workers)")"),
                        value: $model.config.workers, in: 0...16)
            }
            Section {
                VStack(alignment: .leading, spacing: 4) {
                    Text(tr("Speicherort"))
                    Text(model.config.workDatabase).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                        .lineLimit(2).truncationMode(.middle)
                }
                HStack {
                    Button(tr("Verschieben …")) {
                        if let u = pickDatabaseTarget(title: tr("Arbeits-Datenbank verschieben"), button: tr("Verschieben")) { Task { await model.moveDatabase(to: u) } }
                    }.help(tr("Kopiert die Datenbank an den neuen Ort, prüft die Kopie und löscht danach das Original"))
                    Button(tr("Andere öffnen …")) {
                        if let u = pickExistingDatabase() { Task { await model.useDatabase(u, create: false) } }
                    }.help(tr("Vorhandene screentool-Datenbank verwenden; die bisherige bleibt liegen"))
                    Button(tr("Neue anlegen …")) {
                        if let u = pickDatabaseTarget(title: tr("Neue, leere Arbeits-Datenbank"), button: tr("Anlegen")) { Task { await model.useDatabase(u, create: true) } }
                    }.help(tr("Beginnt mit einer leeren Datenbank; die bisherige bleibt liegen"))
                    Menu(tr("Mehr")) {
                        Button(tr("Im Finder zeigen")) { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: model.config.workDatabase)]) }
                        Button(tr("Zurück an den Standardort verschieben")) {
                            Task { await model.moveDatabase(to: URL(fileURLWithPath: WorkDatabase.defaultPath)) }
                        }.disabled(model.config.workDatabase == WorkDatabase.defaultPath)
                    }.fixedSize()
                    if model.relocating { ProgressView().controlSize(.small); Text(tr("Bitte warten …")).foregroundStyle(.secondary) }
                }
            } header: { Text(tr("Arbeits-Datenbank")) } footer: {
                Text(tr("Muss auf einem lokalen Laufwerk liegen, nicht in einem Sync-, Quell- oder Publish-Ordner.")).font(.caption).foregroundStyle(.secondary)
            }
    }

    private func pickDatabaseTarget(title: String, button: String) -> URL? {
        let p = NSSavePanel()
        p.title = title
        p.prompt = button
        p.nameFieldStringValue = (model.config.workDatabase as NSString).lastPathComponent
        p.allowedContentTypes = [UTType(filenameExtension: "sqlite") ?? .data]
        p.canCreateDirectories = true
        return p.runModal() == .OK ? p.url : nil
    }

    private func pickExistingDatabase() -> URL? {
        let p = NSOpenPanel()
        p.title = tr("Vorhandene Arbeits-Datenbank öffnen")
        p.allowedContentTypes = [UTType(filenameExtension: "sqlite") ?? .data, .data]
        return p.runModal() == .OK ? p.url : nil
    }

    func pathRow(_ title: String, path: WritableKeyPath<Config, String?>) -> some View {
        HStack {
            VStack(alignment: .leading) {
                Text(title)
                Text(model.config[keyPath: path] ?? tr("nicht gesetzt")).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            }
            Spacer()
            Button(tr("Wählen …")) {
                if let u = pickFolder() { model.changeLocations { $0[keyPath: path] = u.path } }
            }
        }
    }

}

@MainActor func pickFolder() -> URL? {
    let p = NSOpenPanel()
    p.canChooseDirectories = true
    p.canChooseFiles = false
    p.canCreateDirectories = true
    return p.runModal() == .OK ? p.url : nil
}

/// Einmaliger Download des KI-Modells an einen wählbaren Ort.
struct ModelSection: View {
    @EnvironmentObject var model: IndexerModel

    private func size(_ b: Int64) -> String { ByteCountFormatter.string(fromByteCount: b, countStyle: .file) }

    var body: some View {
        let installer = model.config.modelInstaller, loading = model.modelProgress != nil
        Section {
            LabeledContent(tr("Modell"), value: (model.config.vlmModel as NSString).lastPathComponent)
            HStack {
                VStack(alignment: .leading) {
                    Text(tr("Speicherort"))
                    Text(model.config.vlmModelDirectory).font(.caption).foregroundStyle(.secondary).textSelection(.enabled).lineLimit(2).truncationMode(.middle)
                }
                Spacer()
                if installer != nil {
                    Button(tr("Wählen …")) { if let u = pickFolder() { model.chooseModelFolder(u.path) } }
                        .help(tr("Ordner wählen, in dem der Modellordner liegt oder angelegt werden soll"))
                    if model.config.modelDirectory != nil {
                        Button(tr("Standard")) { model.chooseModelFolder(Config.standardModelFolder) }.help(tr("Zurück zum Standardordner; Dateien bleiben liegen"))
                    }
                }
            }.disabled(loading || model.running || model.relocating)
            if let p = model.modelProgress {
                VStack(alignment: .leading, spacing: 6) {
                    ProgressView(value: Double(min(p.done, p.total)), total: Double(max(p.total, 1)))
                    HStack {
                        Text(tr("\(p.checking ? tr("Prüfe") : tr("Lade")) … \(size(p.done)) von \(size(p.total))")).font(.callout).monospacedDigit()
                        Spacer()
                        Button(tr("Anhalten")) { model.cancelModelDownload() }.help(tr("Bereits Geladenes bleibt erhalten und wird später fortgesetzt"))
                    }
                }
            } else if model.modelInstalled {
                Label(tr("Modell ist vorhanden"), systemImage: "checkmark.circle.fill").foregroundStyle(.green)
            } else if let installer {
                HStack {
                    Label(model.modelPresent > 0 ? tr("Unvollständig: \(size(model.modelPresent)) von \(size(installer.package.totalBytes))") : tr("An diesem Ort noch nicht geladen"),
                          systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
                    Spacer()
                    Button(model.modelPresent > 0 ? tr("Fortsetzen") : tr("Herunterladen (\(size(installer.package.totalBytes)))")) { model.downloadModel() }.buttonStyle(.borderedProminent)
                }
            } else {
                Label(tr("Eigenes Modell nicht gefunden"), systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
            }
        } header: { Text(tr("KI-Modell")) } footer: {
            Text(tr("Für KI-Beschreibungen und Betriebssystem nötig. Wird einmalig von huggingface.co geladen und per Prüfsumme geprüft; danach arbeitet die KI ohne Netzwerk. Nach einem Wechsel des Ortes bleibt das Modell am alten Ort liegen."))
                .font(.caption).foregroundStyle(.secondary)
        }
        .onAppear { model.refreshModel() }
    }
}

/// Verschlüsselung veröffentlichter Datenbanken und WebDAV-Ziel (ADR 0004).
struct PublishSecuritySection: View {
    @EnvironmentObject var model: IndexerModel
    @State private var publishPassword = ""
    @State private var showPassword = false
    @State private var publishSaved = false
    /// Ein vorhandenes Passwort wurde ersetzt; veröffentlicht ist noch mit dem alten.
    @State private var replaced = false
    @State private var url = ""
    @State private var user = ""
    @State private var webdavPassword = ""
    @State private var webdavSaved = false
    @State private var status = ""
    @State private var failed = false
    @State private var testing = false
    @State private var generated: (password: String, short: Bool)?
    @State private var savedWeak = false

    private var needed: Bool { model.config.publishEncrypt || (model.config.webdavActive && model.config.webdavEncrypt) || model.config.s3Active }

    var body: some View {
        Section {
            Toggle(tr("Datenbanken im Publish-Ordner verschlüsseln"), isOn: $model.config.publishEncrypt)
            LabeledContent(tr("Passwort")) {
                HStack {
                    Group {
                        if showPassword { TextField("", text: $publishPassword) } else { SecureField("", text: $publishPassword) }
                    }.labelsHidden().textFieldStyle(.roundedBorder).frame(minWidth: 160)
                        .accessibilityLabel(tr("Passwort für veröffentlichte Datenbanken"))
                    Button { showPassword.toggle() } label: { Image(systemName: showPassword ? "eye.slash" : "eye") }
                        .buttonStyle(.borderless).help(showPassword ? tr("Passwort verbergen") : tr("Passwort zeigen"))
                    Menu(tr("Erzeugen")) {
                        Button(tr("Sehr lang (256 Bit)")) { generate(short: false) }
                        Button(tr("Kürzer zum Abtippen (130 Bit)")) { generate(short: true) }
                    } primaryAction: { generate(short: false) }
                        .fixedSize()
                        .help(tr("Zufälliges, sehr starkes Passwort vorschlagen"))
                    Button(tr("Speichern")) { savePublishPassword() }.disabled(publishPassword.isEmpty)
                }
            }
            // Vollständig zeigen: Im schmalen Feld wäre ein langes Passwort abgeschnitten und würde womöglich nur halb notiert.
            if showPassword, let generated, generated.password == publishPassword {
                HStack(alignment: .firstTextBaseline) {
                    Text(verbatim: publishPassword).font(.system(.callout, design: .monospaced)).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    Button(tr("Kopieren")) { copyPassword() }.help(tr("Passwort in die Zwischenablage kopieren, zum Beispiel für dein Passwort-Programm"))
                }
            }
            if let strength { StrengthView(strength: strength) }
            else if savedWeak { Label(tr("Das gespeicherte Passwort ist schwach.") + " " + PasswordStrength.advice, systemImage: "exclamationmark.triangle").font(.caption).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true) }
            if replaced, needed, model.config.hasPublishTarget {
                HStack {
                    Label(tr("Bereits Veröffentlichtes öffnet sich noch mit dem alten Passwort, bis neu veröffentlicht wird."), systemImage: "exclamationmark.triangle").font(.caption).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
                    Button(tr("Jetzt veröffentlichen")) { Task { await model.publishNow(); if model.lastError == nil { replaced = false } } }.disabled(model.running || model.relocating || model.publishing)
                }
            }
            if !publishPassword.isEmpty { EmptyView() }   // das eingetippte ist noch nicht gespeichert
            else if publishSaved { Label(tr("Passwort ist im Schlüsselbund gespeichert"), systemImage: "checkmark.circle.fill").font(.caption).foregroundStyle(.green) }
            else if needed { Label(tr("Noch kein Passwort gespeichert – so lange wird nichts verschlüsselt veröffentlicht"), systemImage: "exclamationmark.triangle").font(.caption).foregroundStyle(.orange) }
        } header: { Text(tr("Verschlüsselung")) } footer: {
            Text(tr("AES-256 mit Schlüssel aus dem Passwort; gilt mit starkem Passwort auch gegenüber Quantencomputern als sicher. Der Viewer fragt beim Öffnen danach. Bitte getrennt notieren: Ohne Passwort sind die Dateien nicht lesbar. Die Arbeits-Datenbank und Backups bleiben unverschlüsselt auf diesem Mac."))
                .font(.caption).foregroundStyle(.secondary)
        }
        Section {
            TextField(tr("Adresse"), text: $url, prompt: Text("https://server/ordner"))
            TextField(tr("Benutzer"), text: $user)
            SecureField(tr("Passwort"), text: $webdavPassword, prompt: Text(webdavSaved ? tr("gespeichert – zum Ändern neu eingeben") : ""))
            Toggle(tr("Auf dem Server verschlüsseln (empfohlen)"), isOn: $model.config.webdavEncrypt)
            if model.config.webdavActive && !model.config.webdavEncrypt {
                Label(tr("Ohne Verschlüsselung kann jeder mit Zugriff auf den Server Texte und Vorschaubilder lesen"), systemImage: "exclamationmark.triangle").font(.caption).foregroundStyle(.orange)
            }
            HStack {
                Button(tr("Speichern und testen")) { Task { await saveWebDAV() } }.disabled(testing || url.isEmpty)
                Button(tr("Entfernen")) { removeWebDAV() }.disabled(testing || !model.config.webdavActive)
                    .help(tr("WebDAV-Ziel und Passwort hier löschen; Dateien auf dem Server bleiben liegen"))
                if testing { ProgressView().controlSize(.small) }
                Text(status).font(.caption).foregroundStyle(failed ? .red : .secondary).fixedSize(horizontal: false, vertical: true)
            }
        } header: { Text(tr("WebDAV-Server")) } footer: {
            Text(tr("Lädt die veröffentlichten Datenbanken zusätzlich hoch, nur über https. Ohne eingetragene Adresse lädt sti nichts hoch."))
                .font(.caption).foregroundStyle(.secondary)
        }
        .onAppear { url = model.config.webdavURL ?? ""; user = model.config.webdavUser; refresh() }
        .onChange(of: model.config.publishEncrypt) { model.saveConfig() }
        .onChange(of: model.config.webdavEncrypt) { model.saveConfig() }
    }

    private func refresh() {
        publishSaved = Keychain.exists(Keychain.publishAccount)
        webdavSaved = model.config.webdavAccount.map { Keychain.exists($0) } ?? false
    }

    private var strength: PasswordStrength? {
        if publishPassword.isEmpty { return nil }
        if let generated, generated.password == publishPassword { return SealedFile.generatedStrength(short: generated.short) }
        return .estimate(publishPassword)
    }

    private func generate(short: Bool) {
        let p = SealedFile.generatePassword(short: short)
        generated = (p, short); publishPassword = p; showPassword = true
    }

    private func copyPassword() {
        let board = NSPasteboard.general
        board.clearContents()
        board.setString(publishPassword, forType: .string)
        board.setString("", forType: NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType"))   // Verlaufs-Programme sollen es nicht aufheben
    }

    private func savePublishPassword() {
        do {
            try SealedFile.checkPassword(publishPassword)
            let had = Keychain.exists(Keychain.publishAccount)
            try Keychain.save(publishPassword, account: Keychain.publishAccount)
            replaced = had
            savedWeak = strength?.level == .weak
            generated = nil
            publishPassword = ""; showPassword = false
        } catch { model.lastError = "\(error)" }
        refresh()
    }

    private func saveWebDAV() async {
        testing = true; status = ""; failed = false
        defer { testing = false; refresh() }
        do {
            var c = model.config
            c.webdavURL = try WebDAVClient.validate(url).absoluteString
            c.webdavUser = user.trimmingCharacters(in: .whitespaces)
            guard let account = c.webdavAccount else { throw SealError(tr("WebDAV-Adresse ungültig")) }
            if !webdavPassword.isEmpty { try Keychain.save(webdavPassword, account: account) }
            guard let password = try Keychain.read(account) else { throw SealError(tr("Bitte das WebDAV-Passwort eingeben")) }
            model.config = c; model.saveConfig()
            url = c.webdavURL ?? ""; webdavPassword = ""
            let client = try WebDAVClient(url: url, user: c.webdavUser, password: password)
            defer { client.close() }
            try await client.prepare()
            status = tr("Verbindung in Ordnung")
        } catch { status = "\(error)"; failed = true }
    }

    private func removeWebDAV() {
        do { if let a = model.config.webdavAccount { try Keychain.delete(a) } } catch { model.lastError = "\(error)" }
        model.config.webdavURL = nil; model.config.webdavUser = ""; model.saveConfig()
        url = ""; user = ""; webdavPassword = ""; status = tr("Entfernt"); failed = false
        refresh()
    }
}

/// S3-kompatibler Speicher (ADR 0006): Ziel für die lokale stv.html im Browser.
struct S3Section: View {
    @EnvironmentObject var model: IndexerModel
    @State private var endpoint = ""
    @State private var bucket = ""
    @State private var folder = ""
    @State private var region = "auto"
    @State private var keyID = ""
    @State private var secret = ""
    @State private var saved = false
    @State private var status = ""
    @State private var failed = false
    @State private var testing = false

    var body: some View {
        Section {
            TextField(tr("Adresse"), text: $endpoint, prompt: Text("https://t3.storage.dev"))
            TextField("Bucket", text: $bucket)
            TextField(tr("Ordner"), text: $folder, prompt: Text("optional"))
            TextField("Region", text: $region, prompt: Text("auto"))
            TextField(tr("Schlüssel-ID"), text: $keyID)
            SecureField(tr("Geheimer Schlüssel"), text: $secret, prompt: Text(saved ? tr("gespeichert – zum Ändern neu eingeben") : ""))
            HStack {
                Button(tr("Speichern und testen")) { Task { await save() } }.disabled(testing || endpoint.isEmpty || bucket.isEmpty || keyID.isEmpty)
                Button(tr("Entfernen"), action: remove).disabled(testing || !model.config.s3Active)
                    .help(tr("S3-Ziel und Schlüssel hier löschen; Dateien im Speicher bleiben liegen"))
                if testing { ProgressView().controlSize(.small) }
                Text(status).font(.caption).foregroundStyle(failed ? .red : .secondary).fixedSize(horizontal: false, vertical: true)
            }
        } header: { Text(tr("S3-Speicher")) } footer: {
            Text(tr("Für die Webseite stv.html, die du lokal im Browser öffnest. Wird immer mit dem Passwort oben verschlüsselt; Vorschaubilder liegen in kleinen Paketen, daher werden nur neue hochgeladen. sti braucht einen Schlüssel mit Schreibrecht. Für die Webseite bitte einen zweiten anlegen, der nur lesen darf."))
                .font(.caption).foregroundStyle(.secondary)
        }
        .onAppear {
            let c = model.config
            endpoint = c.s3Endpoint ?? ""; bucket = c.s3Bucket; folder = c.s3Prefix; region = c.s3Region; keyID = c.s3KeyID
            refresh()
        }
    }

    private func refresh() { saved = (try? model.config.s3Location()).map { Keychain.exists($0.account) } ?? false }

    private func save() async {
        testing = true; status = ""; failed = false
        defer { testing = false; refresh() }
        do {
            let l = try S3Location(endpoint: endpoint, bucket: bucket, prefix: folder, region: region, keyID: keyID)
            let typed = secret.trimmingCharacters(in: .whitespacesAndNewlines)
            if !typed.isEmpty { try Keychain.save(typed, account: l.account) }
            guard let key = try Keychain.read(l.account) else { throw SealError(tr("Bitte den geheimen Schlüssel eingeben")) }
            var c = model.config
            c.s3Endpoint = l.endpoint; c.s3Bucket = l.bucket; c.s3Prefix = l.prefix; c.s3Region = l.region; c.s3KeyID = l.keyID
            model.config = c; model.saveConfig()
            endpoint = l.endpoint; bucket = l.bucket; folder = l.prefix; region = l.region; keyID = l.keyID; secret = ""
            let client = S3Client(l, secret: key)
            defer { client.close() }
            try await client.check()
            status = Keychain.exists(Keychain.publishAccount) ? tr("Schreiben, Auflisten und Löschen in Ordnung") : tr("Verbindung in Ordnung. Es fehlt noch das Passwort unter „Verschlüsselung“")
        } catch { status = "\(error)"; failed = true }
    }

    private func remove() {
        do { try Keychain.delete(try model.config.s3Location().account) } catch { model.lastError = "\(error)" }
        model.config.s3Endpoint = nil; model.config.s3Bucket = ""; model.config.s3Prefix = ""; model.config.s3Region = "auto"; model.config.s3KeyID = ""; model.saveConfig()
        endpoint = ""; bucket = ""; folder = ""; region = "auto"; keyID = ""; secret = ""; status = tr("Entfernt"); failed = false
        refresh()
    }
}

struct DuplicatesView: View {
    @EnvironmentObject var model: IndexerModel
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(summary).font(.headline)
                    Text(tr("Byte-identische Dateien in den Quellordnern (Stand: letzter Lauf). Es wird nichts verändert."))
                        .font(.caption).foregroundStyle(.secondary)
                    if let n = model.duplicates?.outdated.count, n > 0 {
                        Text(tr("\(n) Dateien seither geändert oder verschwunden und nicht gewertet – bitte neu indizieren.")).font(.caption).foregroundStyle(.orange)
                    }
                    if let u = model.duplicates?.unreadable, let first = u.first {
                        Text(tr("\(u.count) Dateien nicht prüfbar, z. B. \(first)")).font(.caption).foregroundStyle(.orange)
                    }
                }
                Spacer()
                Button { Task { await model.findDuplicates() } } label: { Label(tr("Aktualisieren"), systemImage: "arrow.clockwise") }
                    .disabled(model.relocating)
            }.padding(12)
            Divider()
            if let groups = model.duplicates?.groups, !groups.isEmpty {
                List(groups) { DuplicateGroupRow(group: $0) }
            } else if model.duplicates != nil {
                ContentUnavailableView(tr("Keine doppelten Dateien"), systemImage: "checkmark.circle").frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .task(id: model.running) { await model.findDuplicates() }
    }

    private var summary: String {
        guard let r = model.duplicates else { return tr("Suche doppelte Dateien …") }
        let size = ByteCountFormatter.string(fromByteCount: r.redundantBytes, countStyle: .file)
        return tr("Gruppen: \(r.groups.count) · Überzählige Dateien: \(r.redundantFiles) · \(size)")
    }
}

struct DuplicateGroupRow: View {
    @EnvironmentObject var model: IndexerModel
    let group: DuplicateGroup
    @State private var image: NSImage?
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Group {
                if let image { Image(nsImage: image).resizable().scaledToFit() } else { Color.secondary.opacity(0.15) }
            }
            .frame(width: 96, height: 64).clipShape(RoundedRectangle(cornerRadius: 6))
            VStack(alignment: .leading, spacing: 6) {
                Text(tr("\(group.files.count) identische Dateien · je \(ByteCountFormatter.string(fromByteCount: group.byteSize, countStyle: .file))")).bold()
                ForEach(group.files) { f in
                    HStack(alignment: .firstTextBaseline) {
                        VStack(alignment: .leading, spacing: 1) {
                            Text((f.path as NSString).lastPathComponent)
                            Text((f.path as NSString).deletingLastPathComponent).font(.caption).foregroundStyle(.secondary)
                        }
                        .fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                        Spacer()
                        Button { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: f.path)]) } label: { Image(systemName: "folder") }
                            .buttonStyle(.borderless).help(tr("Im Finder zeigen"))
                    }
                }
            }
        }
        .padding(.vertical, 6)
        .task(id: group.imageID) { image = await model.thumbnail(group.imageID) }
    }
}

struct ErrorsView: View {
    @EnvironmentObject var model: IndexerModel
    @State private var selection = Set<IndexStore.Problem.ID>()
    private var rows: [IndexStore.Problem] { model.showAccepted ? model.acceptedErrors : model.errors }
    private var chosen: [IndexStore.Problem] { rows.filter { selection.contains($0.id) } }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Picker(tr("Fehler"), selection: $model.showAccepted) {
                    Text(tr("Offen (\(model.errors.count))")).tag(false)
                    Text(tr("Akzeptiert (\(model.acceptedErrors.count))")).tag(true)
                }.pickerStyle(.segmented).labelsHidden().fixedSize()
                Spacer()
                if model.showAccepted {
                    Button(tr("Auswahl wieder öffnen")) { set(false, chosen) }.disabled(chosen.isEmpty || model.relocating).help(tr("Führt die markierten Einträge wieder als offene Fehler"))
                    Button(tr("Alle wieder öffnen")) { set(false, rows) }.disabled(rows.isEmpty || model.relocating)
                } else {
                    Button(tr("Auswahl akzeptieren")) { set(true, chosen) }.disabled(chosen.isEmpty || model.relocating).help(tr("Mehrere Zeilen markierst du mit gedrückter ⌘- oder Umschalttaste"))
                    Button(tr("Alle akzeptieren")) { set(true, rows) }.disabled(rows.isEmpty || model.relocating)
                    Button { model.start(catchUp: true) } label: { Label(tr("Erneut versuchen"), systemImage: "arrow.clockwise") }
                        .help(tr("Holt fehlgeschlagene und fehlende Ergebnisse nach")).disabled(rows.isEmpty || model.running || model.relocating)
                }
            }.padding([.horizontal, .top], 12)
            Text(model.showAccepted ? tr("Diese Probleme hast du geprüft und akzeptiert. sti versucht sie nicht erneut und zählt sie nicht mehr als fehlend.")
                 : tr("Bleibt ein Fehler dauerhaft, etwa bei winzigen Bildern, kannst du ihn akzeptieren. Das lässt sich jederzeit rückgängig machen."))
                .font(.caption).foregroundStyle(.secondary).padding(.horizontal, 12)
            if rows.isEmpty {
                Group {
                    if model.showAccepted { ContentUnavailableView(tr("Nichts akzeptiert"), systemImage: "tray") }
                    else { ContentUnavailableView(tr("Keine Fehler"), systemImage: "checkmark.circle", description: Text(model.acceptedErrors.isEmpty ? tr("Alle verarbeiteten Bilder sind fehlerfrei.") : tr("Es gibt nur noch Probleme, die du akzeptiert hast."))) }
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                Table(rows, selection: $selection) {
                    TableColumn(tr("Datei")) { e in Text(e.path).lineLimit(3).truncationMode(.middle).help(e.path) }
                    TableColumn(tr("Stufe"), value: \.stage).width(70)
                    TableColumn(tr("Fehler")) { e in Text(e.error).lineLimit(3).help(e.error) }
                }
            }
        }
        .onChange(of: model.showAccepted) { selection = [] }
        .task { await model.refresh() }
    }
    private func set(_ accepted: Bool, _ p: [IndexStore.Problem]) { selection = []; Task { await model.setAccepted(accepted, p) } }
}

struct ViewerTab: View {
    @EnvironmentObject var model: IndexerModel
    var body: some View {
        ViewerWebView(databaseURL: model.viewerDB, displayName: tr("Arbeits-Datenbank (Snapshot)"), reloadToken: model.viewerToken,
                      originalsPath: Config.supportDir + "/originals.json")
            .toolbar {
                Button { Task { await model.refreshViewer() } } label: { Label(tr("Snapshot aktualisieren"), systemImage: "arrow.clockwise") }
            }
            .task { if model.viewerDB == nil { await model.refreshViewer() } }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var model: IndexerModel { .shared }

    /// Läuft noch ein Auftrag, wird er geordnet abgebrochen; das gerade bearbeitete Bild kommt beim nächsten Mal erneut dran.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard model.running else { return .terminateNow }
        Task { await model.stopForQuit(seconds: 15); sender.reply(toApplicationShouldTerminate: true) }
        return .terminateLater
    }
    func applicationDidFinishLaunching(_ notification: Notification) {
        model.startScheduler()
        NotificationCenter.default.addObserver(self, selector: #selector(windowClosed), name: NSWindow.willCloseNotification, object: nil)
        // Vom System bei der Anmeldung gestartet: ohne Fenster in der Menüleiste bleiben.
        let event = NSAppleEventManager.shared().currentAppleEvent
        let atLogin = event?.eventID == AEEventID(kAEOpenApplication) && event?.paramDescriptor(forKeyword: AEKeyword(keyAEPropData))?.enumCodeValue == OSType(keyAELaunchedAsLogInItem)
        if model.config.keepInBackground, atLogin || CommandLine.arguments.contains("--hintergrund") {
            NSApp.setActivationPolicy(.accessory)
            Task { for w in NSApp.windows where Self.isMain(w) { w.close() } }
        } else {
            NSApp.setActivationPolicy(.regular)
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    private static func isMain(_ w: NSWindow) -> Bool { w.identifier?.rawValue.hasPrefix(STIApp.mainWindow) == true }

    /// Ohne Fenster kein Dock-Symbol, sti ist dann nur in der Menüleiste.
    @objc private func windowClosed(_ n: Notification) {
        if let w = n.object as? NSWindow, Self.isMain(w), model.config.keepInBackground { NSApp.setActivationPolicy(.accessory) }
    }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        NSApp.setActivationPolicy(.regular)
        return true
    }
    func applicationWillTerminate(_ notification: Notification) {
        try? FileManager.default.removeItem(at: IndexerModel.viewerSnapshot)   // fehlt, wenn der Viewer nie offen war
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { !model.config.keepInBackground }
}

/// Nur, ob das Menüleisten-Symbol sichtbar ist. Die App-Struktur beobachtet bewusst nicht das ganze Modell: `isInserted` schreibt bei jeder
/// Aktualisierung zurück, ein ungefilterter Schreibzugriff löst sonst eine Endlosschleife aus.
@MainActor
final class MenuBarState: ObservableObject {
    @Published private(set) var visible: Bool
    private var link: AnyCancellable?
    init(_ model: IndexerModel) {
        visible = model.config.keepInBackground
        link = model.$config.map(\.keepInBackground).removeDuplicates().sink { [weak self] v in if self?.visible != v { self?.visible = v } }
    }
    /// Der Nutzer kann das Symbol auch direkt aus der Menüleiste ziehen.
    func userSet(_ v: Bool) {
        let model = IndexerModel.shared
        guard model.config.keepInBackground != v else { return }
        model.config.keepInBackground = v
        model.saveConfig()
        if !v, !NSApp.windows.contains(where: \.isVisible) { NSApp.setActivationPolicy(.regular) }   // sonst wäre sti unsichtbar
    }
}

struct MenuBarIcon: View {
    @ObservedObject var model: IndexerModel
    var body: some View {
        Image(systemName: model.running ? "arrow.triangle.2.circlepath" : model.autoProblem != nil || model.uploadFailed ? "exclamationmark.triangle" : "photo.stack")
            .accessibilityLabel("screentool indexer")
    }
}

/// Mit dem Argument „mcp“ ist dasselbe Programm der Zugang für KI-Programme (ADR 0010): ohne Fenster, ohne Symbol im Dock.
@main
enum Launcher {
    @MainActor static func main() {
        if CommandLine.arguments.dropFirst().first == "mcp" { MCPServer(version: Indexer.appVersion) { try Config.load() }.run() } else { STIApp.main() }
    }
}

struct STIApp: App {
    static let mainWindow = "main"
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate
    @StateObject private var menuBar = MenuBarState(.shared)
    private let model = IndexerModel.shared
    var body: some Scene {
        Window("screentool indexer", id: Self.mainWindow) {
            RootView().environmentObject(model)
        }
        .defaultSize(width: 1100, height: 760)
        .commands { HelpCommands() }
        MenuBarExtra(isInserted: Binding(get: { menuBar.visible }, set: menuBar.userSet)) {
            MenuBarContent(model: model)
        } label: { MenuBarIcon(model: model) }
    }
}
