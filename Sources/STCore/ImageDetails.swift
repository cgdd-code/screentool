import Foundation

/// Alles, was die Einzelansicht zu einem Bild zeigt; Umfang wie die Detailansicht in stv (`openDetail` in `web/stv/src/app.js`).
public struct ImageDetails: Sendable {
    public struct Description: Sendable { public var language, short, long, model: String }
    public struct Location: Sendable { public var path, firstSeen: String; public var isCurrent: Bool; public var goneAt: String? }
    public struct Pair: Sendable {
        public var name, value: String
        public init(name: String, value: String) { self.name = name; self.value = value }
    }
    public struct Stage: Sendable { public var name, status, updatedAt: String; public var error: String? }

    public var id: Int64, filename = "", path = "", isPresent = false
    public var sha256 = "", byteSize: Int64 = 0, width: Int64 = 0, height: Int64 = 0, uti = ""
    public var capturedAt: String?, capturedAtSource: String?, firstIndexedAt = ""
    public var os: String?, osFromMetadata = false, domains: [String] = [], emails: [String] = []
    public var categoryDE: String?, categoryEN: String?
    public var descriptions: [Description] = [], tags: [String] = [], locations: [Location] = []
    public var text = "", textEngine = "", textConfidence: Double?
    public var labels: [Pair] = [], metadata: [Pair] = [], stages: [Stage] = []
}

extension IndexStore {
    public func details(imageID id: Int64) throws -> ImageDetails? {
        guard let r = try rows("SELECT v.*, i.captured_at_source FROM v_image v JOIN image i ON i.id = v.id WHERE v.id = ?", [id]).first else { return nil }
        func list(_ s: String?) -> [String] { (s ?? "").components(separatedBy: ", ").filter { !$0.isEmpty } }
        var d = ImageDetails(id: id)
        d.filename = r["filename"].text ?? ""; d.path = r["abs_path"].text ?? ""; d.isPresent = r["is_present"].int == 1
        d.sha256 = r["sha256"].text ?? ""; d.byteSize = r["byte_size"].int ?? 0; d.width = r["width"].int ?? 0; d.height = r["height"].int ?? 0; d.uti = r["uti"].text ?? ""
        d.capturedAt = r["captured_at"].text; d.capturedAtSource = r["captured_at_source"].text; d.firstIndexedAt = r["first_indexed_at"].text ?? ""
        d.os = r["os"].text; d.osFromMetadata = r["os_source"].text == "metadata"; d.domains = list(r["fqdns"].text); d.emails = list(r["emails"].text)
        if let c = r["category_key"].text, let l = try rows("SELECT label_de, label_en FROM category WHERE key = ?", [c]).first { d.categoryDE = l["label_de"].text; d.categoryEN = l["label_en"].text }
        // Je Sprache nur die gültige Beschreibung, ältere Modellstände bleiben außen vor.
        for a in try rows("SELECT language, short_desc, long_desc, model FROM ai_result WHERE image_id = ? AND kind = 'vlm' ORDER BY is_primary DESC, created_at DESC", [id]) {
            let l = a["language"].text ?? ""
            if !d.descriptions.contains(where: { $0.language == l }) { d.descriptions.append(.init(language: l, short: a["short_desc"].text ?? "", long: a["long_desc"].text ?? "", model: a["model"].text ?? "")) }
        }
        d.tags = try rows("SELECT t.name FROM image_tag it JOIN tag t ON t.id = it.tag_id WHERE it.image_id = ? GROUP BY t.id ORDER BY min(it.source), max(it.confidence) DESC, t.name", [id]).compactMap { $0["name"].text }
        d.locations = try rows("SELECT abs_path, first_seen_at, is_current, gone_at FROM file_location WHERE image_id = ? ORDER BY first_seen_at, id", [id])
            .map { .init(path: $0["abs_path"].text ?? "", firstSeen: $0["first_seen_at"].text ?? "", isCurrent: $0["is_current"].int == 1, goneAt: $0["gone_at"].text) }
        if let o = try rows("SELECT text, engine, engine_version, mean_confidence FROM ocr_result WHERE image_id = ? ORDER BY is_primary DESC, created_at DESC LIMIT 1", [id]).first {
            d.text = o["text"].text ?? ""; d.textEngine = [o["engine"].text, o["engine_version"].text].compactMap { $0 }.joined(separator: " "); d.textConfidence = o["mean_confidence"].double
        }
        if let j = try rows("SELECT raw_json FROM ai_result WHERE image_id = ? AND kind = 'labels' LIMIT 1", [id]).first?["raw_json"].text,
           let all = try? JSONSerialization.jsonObject(with: Data(j.utf8)) as? [[String: Any]] {
            d.labels = all.map { .init(name: $0["label"] as? String ?? "", value: "\(Int((($0["confidence"] as? Double ?? 0) * 100).rounded())) %") }
        }
        d.metadata = try rows("SELECT namespace, key, value FROM image_meta WHERE image_id = ? ORDER BY namespace, key", [id]).map { .init(name: "\($0["namespace"].text ?? ""):\($0["key"].text ?? "")", value: $0["value"].text ?? "") }
        d.stages = try rows("SELECT stage, status, last_error, updated_at FROM pipeline_state WHERE image_id = ? ORDER BY stage", [id])
            .map { .init(name: $0["stage"].text ?? "", status: $0["status"].text ?? "", updatedAt: $0["updated_at"].text ?? "", error: $0["last_error"].text) }
        return d
    }
}
