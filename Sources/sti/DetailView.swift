import SwiftUI
import AppKit
import STCore

/// Einzelansicht der Treffer in KI-Abfragen und der gelöschten Screenshots, aufgebaut wie die Detailansicht in stv: Bild links, Angaben rechts, Blättern mit den Pfeilen.
struct HitDetail: View {
    struct Item: Identifiable { var id: Int; var reason: String?; var matched: [String] }
    @EnvironmentObject var model: IndexerModel
    @Environment(\.dismiss) private var dismiss
    @State var items: [Item]
    @State var index: Int
    /// Gesetzt: Der Eintrag lässt sich nach Rückfrage löschen. Liefert, ob es geklappt hat.
    var delete: ((Int64) async -> Bool)?
    @State private var asking: [Int64]?
    @State private var details: ImageDetails?
    @State private var image: NSImage?
    @State private var loaded = false
    /// Vorhandene Originaldatei; nil, wenn sie an keinem bekannten Ort liegt.
    @State private var original: URL?
    @State private var checked = false
    @StateObject private var zoom = ZoomState()

    private var item: Item { items[index] }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Text(details?.filename ?? "").font(.headline).lineLimit(1).truncationMode(.middle).textSelection(.enabled)
                Spacer()
                Text(tr("\(index + 1) von \(items.count)")).foregroundStyle(.secondary).monospacedDigit()
                Button { move(-1) } label: { Image(systemName: "chevron.left") }.keyboardShortcut(.leftArrow, modifiers: [])
                    .disabled(index == 0).help(tr("Vorheriges Bild (←)")).accessibilityLabel(tr("Vorheriges Bild (←)"))
                Button { move(1) } label: { Image(systemName: "chevron.right") }.keyboardShortcut(.rightArrow, modifiers: [])
                    .disabled(index == items.count - 1).help(tr("Nächstes Bild (→)")).accessibilityLabel(tr("Nächstes Bild (→)"))
                Button { dismiss() } label: { Image(systemName: "xmark") }.keyboardShortcut(.cancelAction).help(tr("Schließen (Esc)")).accessibilityLabel(tr("Schließen (Esc)"))
            }.padding(12)
            HStack(spacing: 8) {
                Group {
                    Button { if let original, !NSWorkspace.shared.open(original) { NSSound.beep() } } label: { Label(tr("Original öffnen"), systemImage: "arrow.up.forward.app") }
                    Button { if let original { NSWorkspace.shared.activateFileViewerSelecting([original]) } } label: { Label(tr("Im Finder zeigen"), systemImage: "folder") }
                }.disabled(original == nil)
                if checked, original == nil { Text(tr("Die Originaldatei liegt nicht mehr am gespeicherten Ort.")).font(.callout).foregroundStyle(.secondary) }
                Spacer()
                if delete != nil {
                    Button(role: .destructive) { asking = [Int64(item.id)] } label: { Label(tr("Eintrag löschen …"), systemImage: "trash") }.disabled(!model.canDelete)
                }
            }.padding(.horizontal, 12).padding(.bottom, 10)
            Divider()
            HStack(spacing: 0) {
                VStack(spacing: 8) {
                    if let image {
                        ZoomableImage(image: image, state: zoom).accessibilityLabel(details?.descriptions.first?.short ?? details?.filename ?? "")
                        HStack {
                            Button { zoom.scale(by: 0.8) } label: { Image(systemName: "minus.magnifyingglass") }.help(tr("Verkleinern")).accessibilityLabel(tr("Verkleinern"))
                            Button { zoom.scale(by: 1.25) } label: { Image(systemName: "plus.magnifyingglass") }.help(tr("Vergrößern")).accessibilityLabel(tr("Vergrößern"))
                            Button(tr("Einpassen")) { zoom.fit() }
                        }.controlSize(.small)
                    } else if loaded {
                        ContentUnavailableView(tr("Keine Vorschau gespeichert"), systemImage: "photo")
                    } else { Color.clear }
                }
                .padding(12).frame(maxWidth: .infinity, maxHeight: .infinity)
                Divider()
                ScrollView {
                    if let details { DetailInfo(d: details, item: item).padding(16).frame(maxWidth: .infinity, alignment: .leading) }
                    else if loaded { Text(tr("Dieses Bild ist nicht mehr in der Datenbank.")).foregroundStyle(.secondary).padding(16) }
                }
                .id(item.id)   // beim Blättern wieder oben beginnen
                .frame(width: 360)
            }
        }
        .frame(minWidth: 820, idealWidth: 1080, minHeight: 520, idealHeight: 720)
        .confirmDeletion($asking) { ids in
            Task {
                guard let delete, let id = ids.first, await delete(id) else { return }
                if items.count == 1 { dismiss(); return }
                let rest = items.filter { $0.id != Int(id) }
                index = min(index, rest.count - 1); items = rest   // weiter mit dem nächsten Bild
            }
        }
        .task(id: item.id) {
            let id = Int64(item.id)
            let d = await model.details(id)
            var picture = await model.thumbnail(id, readable: true)
            if picture == nil { picture = await model.thumbnail(id) }
            guard !Task.isCancelled else { return }   // inzwischen weitergeblättert
            details = d; image = picture; loaded = true; original = nil; checked = false
            // Abseits der Oberfläche prüfen: Ein Netzlaufwerk kann lange nicht antworten.
            let paths = ([d?.path].compactMap { $0 } + (d?.locations.filter(\.isCurrent).map(\.path) ?? [])).filter { !$0.isEmpty }
            let found = await Task.detached { paths.first { FileManager.default.fileExists(atPath: $0) } }.value
            guard !Task.isCancelled else { return }
            original = found.map { URL(fileURLWithPath: $0) }; checked = true
        }
    }
    private func move(_ n: Int) { if items.indices.contains(index + n) { index += n } }
}

private struct DetailInfo: View {
    let d: ImageDetails, item: HitDetail.Item
    private var german: Bool { UILanguage.current == .de }
    /// Beschreibungen in der Sprache der Oberfläche zuerst.
    private var descriptions: [ImageDetails.Description] { d.descriptions.filter { $0.language == UILanguage.current.rawValue } + d.descriptions.filter { $0.language != UILanguage.current.rawValue } }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if item.reason != nil || !item.matched.isEmpty { part(tr("Warum dieses Bild")) { HitReason(reason: item.reason, matched: item.matched) } }
            part(tr("Beschreibung")) {
                if descriptions.isEmpty { Text(tr("Noch keine KI-Beschreibung.")).foregroundStyle(.secondary) }
                ForEach(descriptions, id: \.language) { a in
                    if descriptions.count > 1 { Text(a.language == "de" ? tr("Deutsch") : a.language == "en" ? tr("Englisch") : a.language).font(.caption).foregroundStyle(.secondary) }
                    Text(a.short).bold()
                    if !a.long.isEmpty { Text(a.long) }
                }
                if let c = german ? d.categoryDE : d.categoryEN { Text(tr("Kategorie: \(c) · Modell \(descriptions.first?.model ?? "")")).font(.caption).foregroundStyle(.secondary) }
            }
            if !d.tags.isEmpty { part(tr("Tags")) { Text(d.tags.joined(separator: " · ")) } }
            part(tr("Datei")) {
                row(tr("Aufnahme"), date(d.capturedAt) + (d.capturedAtSource.map { " (\($0))" } ?? ""))
                row(tr("Pfad"), d.path + (d.isPresent ? "" : " " + tr("– nicht mehr vorhanden")), literal: true)
                row(tr("Größe"), "\(ByteCountFormatter.string(fromByteCount: d.byteSize, countStyle: .file)) · \(d.width)×\(d.height)" + (d.uti.isEmpty ? "" : " · \(d.uti)"))
                row(tr("Indiziert"), date(d.firstIndexedAt))
                row("SHA-256", d.sha256, literal: true)
            }
            if d.os != nil || !d.domains.isEmpty || !d.emails.isEmpty {
                part(tr("Erkannt")) {
                    if let os = d.os { row(tr("System"), os + (d.osFromMetadata ? " " + tr("(aus Dateiname/Metadaten)") : "")) }
                    if !d.domains.isEmpty { row(tr("Domains"), d.domains.joined(separator: ", ")) }
                    if !d.emails.isEmpty { row(tr("E-Mail"), d.emails.joined(separator: ", ")) }
                }
            }
            part(tr("Text (OCR)")) {
                if d.text.isEmpty { Text(tr("kein Text erkannt")).foregroundStyle(.secondary) } else {
                    Text(d.text).font(.callout.monospaced()).padding(8).frame(maxWidth: .infinity, alignment: .leading).background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
                    Text(d.textEngine + (d.textConfidence.map { tr(" · Ø Konfidenz \(Int(($0 * 100).rounded())) %") } ?? "")).font(.caption).foregroundStyle(.secondary)
                }
            }
            more(tr("Dateihistorie (\(d.locations.count))"), d.locations.map { .init(name: date($0.firstSeen), value: $0.path + ($0.isCurrent ? "" : " " + tr("(weg seit \(date($0.goneAt)))"))) })
            if !d.labels.isEmpty { more(tr("Bild-Labels (Apple Vision)"), d.labels) }
            more(tr("Metadaten (\(d.metadata.count))"), d.metadata)
            more(tr("Verarbeitungsstatus"), d.stages.map { .init(name: $0.name, value: [$0.status, $0.error ?? "", date($0.updatedAt)].filter { !$0.isEmpty }.joined(separator: " · ")) })
        }
        .textSelection(.enabled)
    }

    private func date(_ s: String?) -> String { s.map { ISOTime.parse($0).map { fmtDate($0) } ?? $0 } ?? tr("unbekannt") }
    private func part<C: View>(_ title: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 5) { Text(title).font(.subheadline.bold()).foregroundStyle(.secondary); content() }
    }
    private func row(_ name: String, _ value: String, literal: Bool = false) -> some View {
        HStack(alignment: .top) {
            Text(name).foregroundStyle(.secondary).frame(width: 84, alignment: .leading)
            if literal { LiteralText(text: value).frame(maxWidth: .infinity, alignment: .leading) } else { Text(value).frame(maxWidth: .infinity, alignment: .leading) }
        }.font(.callout)
    }
    private func more(_ title: String, _ pairs: [ImageDetails.Pair]) -> some View {
        DisclosureGroup(title) {
            VStack(alignment: .leading, spacing: 5) {
                ForEach(Array(pairs.enumerated()), id: \.offset) { _, p in
                    VStack(alignment: .leading, spacing: 1) { Text(p.name).font(.caption).foregroundStyle(.secondary); Text(p.value).font(.callout) }
                }
            }.padding(.top, 4).frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// Satz der KI und darunter der nachprüfbare Teil: Suchwörter, die im Bild wirklich vorkommen.
struct HitReason: View {
    let reason: String?, matched: [String]
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            if let reason { Label(reason, systemImage: "sparkles").font(.callout).fixedSize(horizontal: false, vertical: true) }
            if !matched.isEmpty { Text(tr("Gefundene Suchwörter: \(matched.prefix(6).joined(separator: ", "))")).font(.caption).foregroundStyle(.secondary) }
        }
    }
}

/// Pfade und Prüfsummen: Umbruch ohne Trennstriche, die `Text` sonst einfügt und die wie ein Teil des Namens aussehen.
private struct LiteralText: NSViewRepresentable {
    let text: String
    func makeNSView(context: Context) -> NSTextField {
        let f = NSTextField(wrappingLabelWithString: "")
        f.lineBreakMode = .byCharWrapping; f.isSelectable = true; f.font = .preferredFont(forTextStyle: .callout)
        return f
    }
    func updateNSView(_ f: NSTextField, context: Context) { f.stringValue = text }
    func sizeThatFits(_ p: ProposedViewSize, nsView f: NSTextField, context: Context) -> CGSize? {
        guard let w = p.width, w > 0, w.isFinite else { return nil }
        return CGSize(width: w, height: f.cell?.cellSize(forBounds: NSRect(x: 0, y: 0, width: w, height: 10_000)).height ?? 0)
    }
}

// MARK: - Bild mit Zoom

@MainActor
final class ZoomState: ObservableObject {
    fileprivate weak var view: FittingScrollView?
    func scale(by f: CGFloat) { view?.scale(by: f) }
    func fit() { view?.fit() }
}

/// Ziehen mit der Maus oder zwei Finger verschieben den Ausschnitt, Auf- und Zuziehen zoomt, Doppelklick wechselt zwischen eingepasst und vergrößert.
private struct ZoomableImage: NSViewRepresentable {
    let image: NSImage
    let state: ZoomState
    func makeNSView(context: Context) -> FittingScrollView { let v = FittingScrollView(); state.view = v; v.show(image); return v }
    func updateNSView(_ v: FittingScrollView, context: Context) { if v.picture.image !== image { v.show(image) } }
}

private final class CenteringClip: NSClipView {
    override func constrainBoundsRect(_ r: NSRect) -> NSRect {
        var b = super.constrainBoundsRect(r)
        guard let d = documentView else { return b }
        if b.width > d.frame.width { b.origin.x = (d.frame.width - b.width) / 2 }
        if b.height > d.frame.height { b.origin.y = (d.frame.height - b.height) / 2 }
        return b
    }
}

final class FittingScrollView: NSScrollView {
    fileprivate let picture = DraggableImage()
    private var fitted = true { didSet { documentCursor = fitted ? nil : .openHand } }
    private var grabbed: (mouse: NSPoint, origin: NSPoint)?

    init() {
        super.init(frame: .zero)
        contentView = CenteringClip()
        picture.imageScaling = .scaleAxesIndependently
        documentView = picture
        drawsBackground = false; contentView.drawsBackground = false
        hasVerticalScroller = true; hasHorizontalScroller = true; autohidesScrollers = true
        allowsMagnification = true; minMagnification = 0.01; maxMagnification = 8
        picture.owner = self
        NotificationCenter.default.addObserver(self, selector: #selector(pinched), name: NSScrollView.didEndLiveMagnifyNotification, object: self)
    }
    required init?(coder: NSCoder) { fatalError("nicht verwendet") }

    func show(_ image: NSImage) {
        picture.image = image
        let rep = image.representations.first   // Pixel statt Punkte: sonst hinge die Größe von der dpi-Angabe ab
        picture.frame = NSRect(x: 0, y: 0, width: max(rep?.pixelsWide ?? 0, 1), height: max(rep?.pixelsHigh ?? 0, 1))
        fit()
    }
    private var fitting: CGFloat {
        let s = bounds.size, p = picture.frame.size
        return s.width > 0 && s.height > 0 ? min(s.width / p.width, s.height / p.height, 1) : 1
    }
    func fit() { fitted = true; magnification = fitting }
    func scale(by f: CGFloat) {
        let next = min(max(magnification * f, fitting), maxMagnification)
        fitted = next <= fitting * 1.001
        setMagnification(next, centeredAt: NSPoint(x: documentVisibleRect.midX, y: documentVisibleRect.midY))
    }
    fileprivate func toggle(at p: NSPoint) {
        if fitted { fitted = false; setMagnification(max(1, fitting * 2), centeredAt: p) } else { fit() }
    }
    /// Das Bild folgt der Maus, der Rand hält es fest (`CenteringClip`). Punkte in Fensterkoordinaten.
    fileprivate func grab(_ mouse: NSPoint) { if !fitted { grabbed = (mouse, contentView.bounds.origin); NSCursor.closedHand.set() } }
    fileprivate func drag(_ mouse: NSPoint) {
        guard let grabbed else { return }
        var r = contentView.bounds
        r.origin = NSPoint(x: grabbed.origin.x - (mouse.x - grabbed.mouse.x) / magnification, y: grabbed.origin.y - (mouse.y - grabbed.mouse.y) / magnification)
        contentView.scroll(to: contentView.constrainBoundsRect(r).origin); reflectScrolledClipView(contentView)
    }
    fileprivate func release() { if grabbed != nil { grabbed = nil; NSCursor.openHand.set() } }
    @objc private func pinched() { if magnification <= fitting * 1.001 { fit() } else { fitted = false } }
    override func setFrameSize(_ s: NSSize) { super.setFrameSize(s); if fitted { magnification = fitting } }
}

private final class DraggableImage: NSImageView {
    weak var owner: FittingScrollView?
    override func mouseDown(with e: NSEvent) {
        if e.clickCount == 2 { owner?.toggle(at: convert(e.locationInWindow, from: nil)) } else { owner?.grab(e.locationInWindow) }
    }
    override func mouseDragged(with e: NSEvent) { owner?.drag(e.locationInWindow) }
    override func mouseUp(with e: NSEvent) { owner?.release() }
}
