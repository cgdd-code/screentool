import SwiftUI
import AppKit
import STCore
import STVLM

/// KI-Abfragen und das geladene Modell (ADR 0011). Indizierung und Abfragen teilen sich ein Modell: zweimal passt es nicht in den Arbeitsspeicher.
@MainActor
final class AIQueries: ObservableObject {
    static let shared = AIQueries()
    @Published var question = ""
    @Published private(set) var asked = ""
    @Published private(set) var answer: ArchiveQuestion.Answer?
    @Published private(set) var problem: String?
    @Published private(set) var asking = false
    /// Ausgeführte Schritte der laufenden oder letzten Abfrage.
    @Published private(set) var steps: [ArchiveQuestion.Step] = []
    /// Begründungen je Bild; sie folgen nach der Antwort, damit diese nicht warten muss.
    @Published private(set) var reasons: [Int: String] = [:]
    @Published private(set) var explaining = false

    private var task: Task<Void, Never>?
    private var cached: (folder: String, engine: MLXDescriber)?
    private var idle: Task<Void, Never>?

    func engine(_ config: Config) throws -> MLXDescriber {
        idle?.cancel()
        if let cached, cached.folder == config.vlmModelDirectory { return cached.engine }
        let e = try MLXDescriber(config: config)
        cached = (config.vlmModelDirectory, e)
        return e
    }

    /// Modell nach fünf Minuten ohne Nutzung aus dem Arbeitsspeicher nehmen.
    func releaseLater() {
        idle?.cancel()
        idle = Task {
            guard (try? await Task.sleep(for: .seconds(300))) != nil, !asking, !explaining, !IndexerModel.shared.running, let e = cached?.engine else { return }
            cached = nil
            await e.unload()
        }
    }

    func ask() {
        let q = question.trimmingCharacters(in: .whitespacesAndNewlines), model = IndexerModel.shared
        guard !q.isEmpty, !asking, !model.relocating, model.databaseReady() else { return }
        let previous = task; previous?.cancel()   // läuft dort noch die Begründung, geht die neue Frage vor
        asking = true; explaining = false; asked = q; answer = nil; problem = nil; steps = []; reasons = [:]
        let config = model.config
        task = Task {
            await previous?.value
            do {
                let query = ArchiveQuestion(engine: try engine(config), config: config)
                let (lines, feed) = AsyncStream.makeStream(of: ArchiveQuestion.Step.self)
                let reader = Task { for await s in lines { if !Task.isCancelled { steps.append(s) } } }
                defer { feed.finish() }
                let a: ArchiveQuestion.Answer
                do { a = try await query.ask(q, progress: { feed.yield($0) }) } catch { reader.cancel(); throw error }
                feed.finish(); await reader.value
                try Task.checkCancellation()
                answer = a; asking = false
                explaining = !a.hits.isEmpty
                // Ohne Begründung bleibt die Antwort vollständig; die gefundenen Suchwörter stehen trotzdem da.
                let r = (try? await query.reasons(q, for: a)) ?? [:]
                guard !Task.isCancelled else { return }
                reasons = r
            } catch is CancellationError { asked = ""; steps = [] } catch { problem = "\(error)" }
            asking = false; explaining = false
            releaseLater()
        }
    }
    func cancel() { task?.cancel() }
}

struct QueryView: View {
    @EnvironmentObject var model: IndexerModel
    @ObservedObject private var queries = AIQueries.shared
    let openSettings: () -> Void
    @FocusState private var focused: Bool

    private var installed: Bool { model.config.modelInstaller?.isInstalled ?? FileManager.default.fileExists(atPath: model.config.vlmModelDirectory + "/config.json") }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    TextField(tr("Frage zu deinen Screenshots"), text: $queries.question, prompt: Text(tr("Zum Beispiel: Wann ist mein Termin beim Zahnarzt?")))
                        .textFieldStyle(.roundedBorder).controlSize(.large).focused($focused).onSubmit(queries.ask)
                    if queries.asking { Button(tr("Abbrechen"), action: queries.cancel).controlSize(.large) }
                    else {
                        Button(tr("Fragen"), action: queries.ask).controlSize(.large).buttonStyle(.borderedProminent)
                            .disabled(queries.question.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || model.relocating)
                    }
                }.disabled(!installed)
                Text(tr("Frage und Bilder bleiben auf diesem Mac. Die KI kann sich irren, vergleiche die Antwort mit dem Bild.")).font(.caption).foregroundStyle(.secondary)
            }.padding(16)
            Divider()
            content.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .onAppear { focused = true }
    }

    @ViewBuilder private var content: some View {
        if !installed {
            ContentUnavailableView {
                Label(tr("Das KI-Modell fehlt noch"), systemImage: "arrow.down.circle")
            } description: { Text(tr("KI-Abfragen brauchen dasselbe Modell wie die Bildbeschreibungen. Du lädst es einmal in den Einstellungen.")) } actions: {
                Button(tr("Zu den Einstellungen"), action: openSettings)
            }
        } else if queries.asking {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text(queries.asked).font(.title3)
                    StepList(steps: queries.steps, running: true)
                    Text(model.running ? tr("Das dauert länger, weil gerade Bilder verarbeitet werden.") : tr("Die erste Frage dauert etwas länger.")).font(.caption).foregroundStyle(.secondary)
                }.padding(16).frame(maxWidth: .infinity, alignment: .leading)
            }
        } else if let p = queries.problem {
            ContentUnavailableView { Label(tr("Das hat nicht geklappt"), systemImage: "exclamationmark.triangle") } description: { Text(p).textSelection(.enabled) }
        } else if let a = queries.answer {
            QueryResult(question: queries.asked, answer: a, steps: queries.steps, reasons: queries.reasons, explaining: queries.explaining)
        } else {
            ContentUnavailableView(tr("Stelle eine Frage"), systemImage: "text.bubble",
                                   description: Text(tr("Gut geht: etwas finden und kurze Auskünfte aus einem Bild. Nicht geeignet sind Summen, Vergleiche und Zusammenfassungen vieler Bilder.")))
        }
    }
}

private struct QueryResult: View {
    let question: String, answer: ArchiveQuestion.Answer, steps: [ArchiveQuestion.Step], reasons: [Int: String], explaining: Bool
    @State private var shown: Shown?
    private struct Shown: Identifiable { let id: Int }
    /// Reihenfolge wie auf dem Bildschirm: erst das Bild zur Antwort, dann die weiteren Treffer.
    private var ordered: [ArchiveQuestion.Hit] { answer.hits.filter { $0.id == answer.source?.id } + others }
    private func show(_ h: ArchiveQuestion.Hit) { shown = ordered.firstIndex { $0.id == h.id }.map(Shown.init) }
    private var others: [ArchiveQuestion.Hit] { answer.hits.filter { $0.id != answer.source?.id } }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text(question).foregroundStyle(.secondary).textSelection(.enabled)
                if let text = answer.text, let source = answer.source {
                    Text(text).font(.title2).textSelection(.enabled)
                    if answer.doubtful {
                        Label(tr("Achtung: Die Zahlen stehen so nicht im Bild. Bitte dort nachsehen."), systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
                    }
                    if answer.unsure {
                        Label(tr("Achtung: Das Bild zeigt vielleicht nur etwas Ähnliches. Bitte prüfe, ob es zu deiner Frage passt."), systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
                    }
                    VStack(alignment: .leading, spacing: 10) {
                        Text(tr("Beleg")).font(.headline)
                        Text(tr("„\(answer.evidence)“")).italic().textSelection(.enabled)
                        Button { show(source) } label: { StoredImage(id: source.id, full: true).frame(maxWidth: 640, maxHeight: 380, alignment: .leading) }
                            .buttonStyle(.plain).accessibilityLabel(source.description.isEmpty ? source.filename : source.description)
                        HitReason(reason: reasons[source.id], matched: source.matched)
                        HitCaption(hit: source) { show(source) }
                    }
                    .padding(14).frame(maxWidth: .infinity, alignment: .leading)
                    .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 10))
                } else {
                    Text(answer.hits.isEmpty ? tr("Dazu gibt es keinen passenden Screenshot.") : tr("Dazu steht nichts Eindeutiges in deinen Screenshots.")).font(.title2)
                }
                if !others.isEmpty {
                    Text(answer.text == nil ? tr("Vielleicht hilft eines dieser Bilder") : tr("Weitere Treffer")).font(.headline)
                    ForEach(others) { h in
                        HStack(alignment: .top, spacing: 12) {
                            Button { show(h) } label: { StoredImage(id: h.id, full: false).frame(width: 96, height: 64).clipShape(RoundedRectangle(cornerRadius: 6)) }
                                .buttonStyle(.plain).accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 3) {
                                if !h.description.isEmpty { Text(h.description).fixedSize(horizontal: false, vertical: true) }
                                HitReason(reason: reasons[h.id], matched: h.matched)
                                HitCaption(hit: h) { show(h) }
                            }
                        }
                    }
                }
                if explaining { HStack(spacing: 8) { ProgressView().controlSize(.small); Text(tr("Die KI begründet noch die Auswahl der Bilder …")).font(.callout).foregroundStyle(.secondary) } }
                else if !reasons.isEmpty { Text(tr("Die Sätze mit dem Funkeln hat die KI im Nachhinein geschrieben. Sie können falsch sein.")).font(.caption).foregroundStyle(.secondary) }
                DisclosureGroup(tr("So hat sti gesucht")) { StepList(steps: steps, running: false).padding(.top, 6).frame(maxWidth: .infinity, alignment: .leading) }
            }
            .padding(16).frame(maxWidth: .infinity, alignment: .leading)
        }
        .id(question)
        .sheet(item: $shown) { s in HitDetail(items: ordered.map { .init(id: $0.id, reason: reasons[$0.id], matched: $0.matched) }, index: s.id) }
    }
}

/// Was sti nacheinander tut; der letzte Schritt läuft noch.
private struct StepList: View {
    let steps: [ArchiveQuestion.Step], running: Bool
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(steps.enumerated()), id: \.offset) { n, step in
                HStack(alignment: .top, spacing: 8) {
                    Group {
                        if running && n == steps.count - 1 { ProgressView().controlSize(.small) } else { Image(systemName: "checkmark.circle.fill").foregroundStyle(.green).accessibilityHidden(true) }
                    }.frame(width: 18, height: 18)
                    VStack(alignment: .leading, spacing: 6) {
                        Text(step.line).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                        if running, case .reading(let hits) = step {
                            HStack { ForEach(hits) { StoredImage(id: $0.id, full: false).frame(width: 84, height: 56).clipShape(RoundedRectangle(cornerRadius: 6)) } }.accessibilityHidden(true)
                        }
                    }
                }
            }
            if steps.isEmpty, running { ProgressView().controlSize(.small) }
        }
    }
}

private struct HitCaption: View {
    let hit: ArchiveQuestion.Hit
    let details: () -> Void
    var body: some View {
        HStack {
            Text([hit.filename, (try? Date(hit.date, strategy: .iso8601)).map { fmtDate($0) } ?? ""].filter { !$0.isEmpty }.joined(separator: " · "))
                .font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle).textSelection(.enabled)
            Spacer()
            Button(action: details) { Image(systemName: "eye") }.buttonStyle(.borderless).help(tr("Details zeigen")).accessibilityLabel(tr("Details zeigen"))
            if let p = hit.path {
                Button { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: p)]) } label: { Image(systemName: "folder") }
                    .buttonStyle(.borderless).help(tr("Im Finder zeigen")).accessibilityLabel(tr("Im Finder zeigen"))
            }
        }
    }
}

/// In der Datenbank gespeicherte Vorschau; das Original wird nicht geöffnet.
private struct StoredImage: View {
    @EnvironmentObject var model: IndexerModel
    let id: Int, full: Bool
    @State private var image: NSImage?
    var body: some View {
        Group { if let image { Image(nsImage: image).resizable().scaledToFit() } else { Color.secondary.opacity(0.15) } }
            .task(id: id) { image = await model.thumbnail(Int64(id), readable: full) }
    }
}
