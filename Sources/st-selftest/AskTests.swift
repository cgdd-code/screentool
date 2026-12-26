import Foundation
@testable import STCore

/// Suche hinter den KI-Abfragen, soweit sie ohne Modell auskommt (ADR 0011).
func askTests(base: URL) async throws {
    print("16) Suche für KI-Abfragen")
    // MARK: Begriffe
    let t = QueryTerms(question: "Ich habe schwarze Sneaker gekauft - ich glaube im Jahr 2019. Wann war das?", thing: ["Sneaker", "Kaufdatum"], traits: ["schwarz", "black"],
                       synonyms: ["Sportschuhe", "sneaker", "running shoes"], broader: ["Schuhe"], wanted: ["Kaufdatum"])
    check(t.thing == ["Sneaker"] && t.synonyms == ["Sportschuhe", "running shoes"], "Doppeltes und die gesuchte Angabe zählen nicht als Sache")
    check(t.question == ["schwarze", "sneaker"], "Allerweltswörter und Jahreszahlen fallen weg: \(t.question)")
    check(QueryTerms(question: "Wann war das?", thing: []).thing.isEmpty && !QueryTerms(question: "Was kostet der Kauf 2019?", thing: ["Preis"]).thing.isEmpty, "Frage nur aus Allerweltswörtern")
    check(["schwarze", "schwarzer", "schwarzes", "schwarzen"].allSatisfy { QueryTerms.stem($0) == "schwarz" } && QueryTerms.stem("Schuhe") == "Schuh" && QueryTerms.stem("Haus") == "Haus" && QueryTerms.stem("GH006s") == "GH006s", "Endungen")
    check(QueryTerms.expression("TV") == "(\"TV\")" && QueryTerms.expression("car insurance") == "(\"car\" AND \"insuranc\"*)" && QueryTerms.expression("\"*(") == nil, "kurze Wörter nur ganz, Sonderzeichen ohne Wirkung")
    var more = t; check(more.add(["Laufschuh", "SNEAKER", "Datum", "Kaufdatum"]) == ["Laufschuh"] && more.synonyms.last == "Laufschuh", "nur neue Wörter kommen dazu")
    check(QueryTerms.fuse([([1, 2, 3], 1), ([3, 2], 1), ([9], 0.1)], limit: 3) == [3, 2, 1] && QueryTerms.fuse([], limit: 3).isEmpty, "Ranglisten vereinen")
    check(AnswerCheck.asksWhen("Wann war das?") && AnswerCheck.asksWhen("What date did I buy it?") && AnswerCheck.asksWhen("In welchem Jahr?") && !AnswerCheck.asksWhen("Was kostet die Wanne, Gewann?"), "Frage nach einem Zeitpunkt")

    let page = "Hotel Halekulani\nBooking confirmation HX-55821\nCheck-in 03 Mar 2026"
    check(AnswerCheck.passage("Buchungsbestätigung HX-55821", answer: "Nummer HX-55821", in: page) == "Booking confirmation HX-55821", "umformulierter Beleg: es zählt die echte Zeile")
    check(AnswerCheck.passage("Buchung HX-55821", answer: "Sie steht dort", in: page) == nil && AnswerCheck.passage("Anreise 2026", answer: "2026", in: page) == nil && AnswerCheck.passage("Nummer HX-99999", answer: "HX-99999", in: page) == nil,
          "erfundener Beleg bleibt ungültig, eine bloße Zahl genügt nicht")
    check(AnswerCheck.hasWord("Bestellt am 14.03.2020") && !AnswerCheck.hasWord("14.03.2020  45,44 EUR"), "Beleg nur aus Zahlen erkannt")

    let times = ["Am 14.03.2020", "2020-03-14", "06/2026", "im Juni 2026", "um 19:30", "8 Uhr", "at 7 pm", "on Tuesday", "immer mittwochs", "3. März", "03 Mar 2026", "seit 2019"]
    check(times.allSatisfy(AnswerCheck.namesTime) && !["alle 3 Monate für Entwurmung", "5 Jahre", "45,44 EUR", "The market", "every 3 months"].contains(where: AnswerCheck.namesTime), "Zeitpunkt in der Antwort: \(times.filter { !AnswerCheck.namesTime($0) })")

    // MARK: Kandidaten
    let path = base.appendingPathComponent("ask.sqlite").path
    let store = try IndexStore(path: path); await store.close()
    let db = try Database(path: path)
    // (Tag, Beschreibung, Text)
    let images = [("2020-03-14", "Bestellbestätigung für Sportschuhe in Schwarz", "Runner X Bestellt am 14.03.2020"), ("2019-06-21", "Kauf einer schwarzen Lederjacke", "Lederjacke 2019"),
                  ("2019-05-09", "Bestellung brauner Wanderstiefel", "Stiefel"), ("2019-02-03", "Übersichtsseite", "schwarz schwarz kaufen Datum 2019"),
                  ("2023-07-04", "Gebührenbescheid einer Kindertagesstätte", "Beitrag 215 EUR"), ("2018-10-02", "Kassenbon für schwarze Sportschuhe", "Court"), ("2019-01-01", "TVöD Tabelle", "Entgelt")]
    for (n, i) in images.enumerated() {
        let id = n + 1, day = i.0 + "T09:00:00Z"
        try db.run("INSERT INTO image(id, sha256, byte_size, captured_at, first_indexed_at, updated_at) VALUES(?, ?, 1, ?, ?, 't')", id, String(format: "%064x", id), day, day)
        try db.run("INSERT INTO file_location(image_id, source_root, rel_path, abs_path, filename, first_seen_at, last_seen_at) VALUES(?, '/q', 'a', ?, 'a.png', 't', 't')", id, id == 6 ? "/q/privat/a.png" : "/q/\(id)/a.png")
        try db.run("INSERT INTO search_fts(rowid, filename, paths, ocr, short_desc, long_desc, tags, category) VALUES(?, 'a.png', '/q', ?, ?, '', '', '')", id, i.2, i.1)
    }
    db.close()
    var c = Config(); c.workDatabase = path
    let local = try Archive(local: c)
    let free = try local.candidates(t, limit: 6), year = try local.candidates(t, from: "2019-01-01", to: "2019-12-31", unsure: true, limit: 6)
    check(Set(free.prefix(2)) == [1, 6], "Synonym samt Eigenschaft vor allem Übrigen: \(free)")
    check(Set(year.prefix(2)) == [1, 6] && year.contains(2), "ein falsches Jahr verdrängt den richtigen Screenshot nicht: \(year)")
    let sure = try local.candidates(QueryTerms(question: "schwarz", thing: ["schwarz"]), from: "2019", to: "2019", limit: 6)
    check(sure.first.map { [2, 4].contains($0) } == true && sure.contains(1), "ein sicherer Zeitraum hat Vorrang, schließt aber nichts aus: \(sure)")
    check(try local.candidates(t, from: "Unsinn", to: "2019-99-99", limit: 6) == free, "unbrauchbarer Zeitraum stört nicht")
    check(try local.candidates(QueryTerms(question: "Was kostet der Kindergarten?", thing: ["Kindergarten"]), limit: 3).first == 5, "Wortanfang findet verwandte Zusammensetzungen")
    check(try local.candidates(QueryTerms(question: "Fernseher", thing: ["TV"]), limit: 3).isEmpty, "„TV“ findet nicht „TVöD“")
    check(try local.candidates(QueryTerms(question: "\" OR * NEAR( {ocr} : x", thing: ["'; DROP", "\0"]), limit: 3).count <= 3, "Sonderzeichen stören die Suche nicht")
    c.mcpEnabled = true; c.mcpExcludedFolders = ["/q/privat"]
    check(try Archive(config: c).candidates(t, limit: 9).contains(6) == false, "ausgeschlossene Ordner bleiben auch hier unsichtbar")
}
