import SwiftUI
import STCore

/// Bereich „Duplikate & Gelöschtes“ mit zwei Registerkarten.
struct CleanupView: View {
    @EnvironmentObject var model: IndexerModel
    @State private var showDeleted = false
    var body: some View {
        VStack(spacing: 0) {
            Picker(tr("Duplikate & Gelöschtes"), selection: $showDeleted) {
                Text(tr("Duplikate")).tag(false)
                Text(model.deleted.map { tr("Gelöscht (\($0.images.count))") } ?? tr("Gelöscht")).tag(true)
            }.pickerStyle(.segmented).labelsHidden().fixedSize().padding(.top, 12)
            if showDeleted { DeletedView() } else { DuplicatesView() }
        }
        .task(id: model.running) { await model.findDeleted() }
    }
}

private struct DeletedView: View {
    @EnvironmentObject var model: IndexerModel
    @State private var selection = Set<Int64>()
    @State private var asking: [Int64]?
    @State private var shown: Shown?
    private struct Shown: Identifiable { let id: Int }   // Position in der Liste
    private var images: [DeletedImage] { model.deleted?.images ?? [] }
    private var chosen: [Int64] { images.map(\.id).filter(selection.contains) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(model.deleted == nil ? tr("Suche gelöschte Screenshots …") : tr("Screenshots ohne Datei: \(images.count)")).font(.headline)
                    Text(tr("Diese Bilder liegen in keinem Quellordner mehr (Stand: letzter Lauf). In der Datenbank sind sie noch und bleiben durchsuchbar, bis du sie hier löschst."))
                        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    if let n = model.deleted?.returned, n > 0 {
                        Text(tr("\(n) weitere nicht aufgeführt, weil dort wieder eine Datei liegt – bitte neu indizieren.")).font(.caption).foregroundStyle(.orange)
                    }
                    if let n = model.deleted?.unreadable, n > 0 { Text(tr("\(n) weitere nicht prüfbar und deshalb nicht aufgeführt.")).font(.caption).foregroundStyle(.orange) }
                    if !model.canDelete { Text(tr("Löschen geht erst, wenn der laufende Vorgang fertig ist.")).font(.caption).foregroundStyle(.orange) }
                }
                Spacer()
                Button(tr("Auswahl löschen …"), role: .destructive) { asking = chosen }.disabled(chosen.isEmpty || !model.canDelete)
                    .help(tr("Mehrere Zeilen markierst du mit gedrückter ⌘- oder Umschalttaste"))
                Button(tr("Alle löschen …"), role: .destructive) { asking = images.map(\.id) }.disabled(images.isEmpty || !model.canDelete)
                Button { Task { await model.findDeleted() } } label: { Label(tr("Aktualisieren"), systemImage: "arrow.clockwise") }.disabled(model.relocating)
            }.padding(12)
            Divider()
            if model.deleted == nil {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if images.isEmpty {
                ContentUnavailableView(tr("Nichts Gelöschtes"), systemImage: "checkmark.circle", description: Text(tr("Zu jedem Screenshot in der Datenbank gibt es noch eine Datei."))).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                Table(images, selection: $selection) {
                    TableColumn(tr("Vorschau")) { i in StoredImage(id: Int(i.id), full: false).frame(width: 72, height: 48).clipShape(RoundedRectangle(cornerRadius: 5)) }.width(80)
                    TableColumn(tr("Datei")) { i in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(i.filename).lineLimit(1).truncationMode(.middle)
                            Text(i.folder).font(.caption).foregroundStyle(.secondary).lineLimit(2).truncationMode(.middle)
                        }.help(i.path)
                    }
                    TableColumn(tr("Verschwunden seit")) { i in Text(i.goneAt.flatMap { ISOTime.parse($0) }.map { fmtDate($0) } ?? "") }.width(min: 120, ideal: 150)
                    TableColumn("") { i in
                        Button { show(i.id) } label: { Image(systemName: "eye") }.buttonStyle(.borderless).help(tr("Details zeigen")).accessibilityLabel(tr("Details zeigen"))
                    }.width(28)
                }
                .contextMenu(forSelectionType: Int64.self) { ids in
                    if let id = ids.first, ids.count == 1 { Button(tr("Details zeigen")) { show(id) } }
                    if !ids.isEmpty { Button(tr("Auswahl löschen …"), role: .destructive) { asking = Array(ids) }.disabled(!model.canDelete) }
                } primaryAction: { ids in if ids.count == 1, let id = ids.first { show(id) } }   // Doppelklick
                .onDeleteCommand { if model.canDelete, !chosen.isEmpty { asking = chosen } }
            }
        }
        .confirmDeletion($asking) { ids in Task { if await model.deleteEntries(ids) { selection.subtract(ids) } } }
        .sheet(item: $shown) { s in
            HitDetail(items: images.map { .init(id: Int($0.id), reason: nil, matched: []) }, index: s.id, delete: { await model.deleteEntries([$0]) })
        }
    }
    private func show(_ id: Int64) { if let i = images.firstIndex(where: { $0.id == id }) { shown = Shown(id: i) } }
}

extension View {
    /// Sicherheitsabfrage vor dem endgültigen Löschen; erscheint, sobald `ids` gesetzt ist.
    func confirmDeletion(_ ids: Binding<[Int64]?>, _ action: @escaping ([Int64]) -> Void) -> some View {
        alert((ids.wrappedValue?.count ?? 0) == 1 ? tr("Diesen Eintrag endgültig löschen?") : tr("\(ids.wrappedValue?.count ?? 0) Einträge endgültig löschen?"),
              isPresented: Binding(get: { ids.wrappedValue != nil }, set: { if !$0 { ids.wrappedValue = nil } }), presenting: ids.wrappedValue) { chosen in
            Button(tr("Endgültig löschen"), role: .destructive) { action(chosen) }
            Button(tr("Abbrechen"), role: .cancel) {}.keyboardShortcut(.defaultAction)   // Eingabetaste bricht ab
        } message: { _ in
            Text(tr("Erkannter Text, Beschreibungen und Vorschaubilder werden aus der Datenbank entfernt. Die Originaldatei fehlt bereits, das lässt sich also nicht rückgängig machen.\n\nVorhandene Backups behalten die Daten. Veröffentlichte Kopien ändern sich erst beim nächsten Veröffentlichen."))
        }
    }
}
