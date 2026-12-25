import Foundation

/// Leitet aus den OCR-Zeilenpositionen ab, wer in einem Handy-Chat was geschrieben hat (rechts = Gerätebesitzer).
/// Das Beschreibungsmodell ordnet Nachrichten sonst häufig der falschen Person zu (ADR 0003).
public enum ChatTranscript {
    struct Block: Decodable { let t: String; let x: Double; let y: Double; let w: Double }

    /// nil, wenn das Layout keine sichere Zuordnung erlaubt (Querformat mit Seitenleiste, nur eine Seite belegt …).
    public static func make(blocksJSON: String?, width: Int, height: Int, english: Bool = false) -> String? {
        guard height > width, let data = blocksJSON?.data(using: .utf8),
              let blocks = try? JSONDecoder().decode([Block].self, from: data) else { return nil }
        let me = english ? "Device owner" : "Gerätebesitzer", other = english ? "Other side" : "Gegenüber"
        let title = english ? "Title bar" : "Titelzeile"
        var runs: [(who: String, texts: [String])] = []
        var left = 0, right = 0
        for b in blocks.sorted(by: { ($0.y, $0.x) < ($1.y, $1.x) }) {
            let end = b.x + b.w
            // Reine Uhrzeiten/Lesebestätigungen tragen nichts bei und stehen oft auf der „falschen“ Seite.
            if b.t.range(of: #"^\W*\d{1,2}[:.]\d{2}\W*$"#, options: .regularExpression) != nil { continue }
            let who: String
            if b.y < 0.07 { who = title } else if b.x > 0.2 && end > 0.85 { who = me; right += 1 } else if b.x < 0.2 && end < 0.88 { who = other; left += 1 } else { who = "" }
            if who == runs.last?.who { runs[runs.count - 1].texts.append(b.t) } else { runs.append((who, [b.t])) }
        }
        guard left > 0, right > 0 else { return nil }
        // Gruppenchat: jede Nachrichtenfolge links beginnt mit einer Namenszeile, auf die Text folgt.
        let isGroup = runs.filter { $0.who == other }.allSatisfy { $0.texts.count > 1 && isName($0.texts[0]) && !isName($0.texts[1]) }
        // Zweier-Chat: „Gegenüber“ durch den Namen aus der Titelzeile ersetzen, sofern dort genau einer steht.
        let titleNames = runs.filter { $0.who == title }.flatMap(\.texts)
            .map { $0.trimmingCharacters(in: CharacterSet.letters.inverted) }.filter(isName)
        let partner = titleNames.count == 1 ? titleNames[0] : other
        var out: [String] = []
        for run in runs {
            guard isGroup, run.who == other else {
                let who = run.who == other ? partner : run.who
                out.append((who.isEmpty ? "" : who + ": ") + run.texts.joined(separator: " / "))
                continue
            }
            for (i, t) in run.texts.enumerated() {
                if isName(t), i + 1 < run.texts.count, !isName(run.texts[i + 1]) { out.append(t + ":") } else { out[out.count - 1] += " " + t }
            }
        }
        return out.joined(separator: "\n")
    }

    /// Ein bis drei großgeschriebene Wörter ohne Satzzeichen, z. B. „Jonas“ oder „Anna Maria“.
    private static func isName(_ s: String) -> Bool {
        s.count <= 30 && s.range(of: #"^\p{Lu}[\p{L}\-]*( \p{Lu}[\p{L}\-]*){0,2}$"#, options: .regularExpression) != nil
    }
}
