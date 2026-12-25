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
            guard (try? await Task.sleep(for: .seconds(300))) != nil, !asking, !IndexerModel.shared.running, let e = cached?.engine else { return }
            cached = nil
            await e.unload()
        }
    }

    func ask() {
        let q = question.trimmingCharacters(in: .whitespacesAndNewlines), model = IndexerModel.shared
        guard !q.isEmpty, !asking, !model.relocating, model.databaseReady() else { return }
        asking = true; asked = q; answer = nil; problem = nil
        let config = model.config
        task = Task {
            do {
                let query = ArchiveQuestion(engine: try engine(config), config: config)
                let a = try await query.ask(q)
                try Task.checkCancellation()
                answer = a
            } catch is CancellationError { asked = "" } catch { problem = "\(error)" }
            asking = false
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
            VStack(spacing: 10) {
                ProgressView()
                Text(model.running ? tr("sti sucht. Das dauert länger, weil gerade Bilder verarbeitet werden.") : tr("sti sucht und liest die passenden Bilder. Die erste Frage dauert etwas länger.")).foregroundStyle(.secondary)
            }
        } else if let p = queries.problem {
            ContentUnavailableView { Label(tr("Das hat nicht geklappt"), systemImage: "exclamationmark.triangle") } description: { Text(p).textSelection(.enabled) }
        } else if let a = queries.answer {
            QueryResult(question: queries.asked, answer: a)
        } else {
            ContentUnavailableView(tr("Stelle eine Frage"), systemImage: "text.bubble",
                                   description: Text(tr("Gut geht: etwas finden und kurze Auskünfte aus einem Bild. Nicht geeignet sind Summen, Vergleiche und Zusammenfassungen vieler Bilder.")))
        }
    }
}

private struct QueryResult: View {
    let question: String, answer: ArchiveQuestion.Answer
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
                        StoredImage(id: source.id, full: true).frame(maxWidth: 640, maxHeight: 380, alignment: .leading)
                            .accessibilityLabel(source.description.isEmpty ? source.filename : source.description)
                        HitCaption(hit: source)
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
                            StoredImage(id: h.id, full: false).frame(width: 96, height: 64).clipShape(RoundedRectangle(cornerRadius: 6)).accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 3) {
                                if !h.description.isEmpty { Text(h.description).fixedSize(horizontal: false, vertical: true) }
                                HitCaption(hit: h)
                            }
                        }
                    }
                }
            }
            .padding(16).frame(maxWidth: .infinity, alignment: .leading)
        }
        .id(question)
    }
}

private struct HitCaption: View {
    let hit: ArchiveQuestion.Hit
    var body: some View {
        HStack {
            Text([hit.filename, (try? Date(hit.date, strategy: .iso8601)).map { fmtDate($0) } ?? ""].filter { !$0.isEmpty }.joined(separator: " · "))
                .font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle).textSelection(.enabled)
            Spacer()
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
