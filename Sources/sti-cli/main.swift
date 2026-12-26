import Foundation
import STCore
import STIndexer
import STVLM

// sti-cli – Kommandozeile des screentool-Indexers (für Nachtläufe, launchd, Skripte und Agenten).

let usageDE = """
sti-cli \(Indexer.appVersion) – screentool indexer

Befehle:
  init --source DIR [--source DIR …] [--publish DIR] [--backup DIR] [--keep N] [--backup-smart on|off] [--lang 1|2|3]
       [--mac-name NAME]
       [--publish-encrypt on|off] [--webdav https://SERVER/ORDNER|off] [--webdav-user NAME] [--webdav-encrypt on|off]
       [--s3 https://SERVER|off] [--s3-bucket NAME] [--s3-prefix ORDNER] [--s3-region REGION] [--s3-key SCHLÜSSEL-ID]
       [--mcp on|off] [--mcp-text on|off] [--mcp-images on|off] [--mcp-paths on|off]
       [--mcp-exclude ORDNER|none …] [--mcp-exclude-category SCHLÜSSEL|none …]
                       Konfiguration anlegen/ändern (Quellordner werden nur gelesen)
  config               Konfiguration anzeigen
  index [--no-vision] [--no-vlm] [--vlm-limit N] [--retry-errors] [--no-publish] [--no-backup]
                       Scannen, OCR/Labels, KI-Beschreibung, dann Publish + Backup
                       --vlm-limit N: höchstens N Bilder beschreiben, Rest beim nächsten Lauf
                       (Standard: vlmLimitPerRun der Konfiguration)
  resume [--no-vlm] [--vlm-limit N] [--no-publish] [--no-backup]
                       Fehlende und fehlgeschlagene OCR-, Label- und KI-Ergebnisse nachholen, ohne neu zu scannen
                       (Strg-C beendet index/resume geordnet: Fertiges bleibt gespeichert, zweites Strg-C sofort)
  model                Speicherort und Zustand des KI-Modells anzeigen
  model download [--dir ORDNER]
                       KI-Modell einmalig laden (ca. 3,1 GB, fortsetzbar); --dir legt den Speicherort fest
  describe FILE [--lang de|en]
  describe --os-only FILE …     (nur Betriebssystem erkennen)
                       Einzelnes Bild testweise beschreiben (JSON-Ausgabe, ohne Datenbank)
  status               Statistik der Arbeits-Datenbank
  db                   Speicherort der Arbeits-Datenbank anzeigen
  db move ZIEL         Arbeits-Datenbank verschieben (Datei oder Ordner; prüft die Kopie, löscht dann das Original)
  db use DATEI [--create]
                       Andere vorhandene Arbeits-Datenbank verwenden (--create: neue, leere anlegen)
  db upgrade           Datenbank einer älteren Version aktualisieren (legt vorher eine Sicherungskopie daneben)
  publish [DIR] [--join|--replace]
                       Snapshot (voll + lite) an alle konfigurierten Ziele; mit DIR nur dorthin. Liegt dort schon die Datenbank eines
                       anderen Macs: --join veröffentlicht daneben (stv durchsucht beide), --replace ersetzt sie
  password publish|webdav|s3 [--generate [--short]|--delete]
                       Passwort im Schlüsselbund ablegen (Eingabe verdeckt oder über stdin)
  webdav-test          Anmeldung und Zielordner auf dem WebDAV-Server prüfen
  s3-test              Schreiben, Auflisten und Löschen im S3-Speicher prüfen
  decrypt DATEI ZIEL   verschlüsselten Snapshot (*.enc) entschlüsseln
  backup [DIR]         Komprimiertes Backup erzeugen und rotieren
  duplicates [--json]  Byte-identische Dateien in den Quellordnern auflisten (ändert nichts)
  verify               Integritäts- und Konsistenzprüfung
  search [--without BEREICH …] TEXT
                       Testsuche in allen Bereichen; --without lässt einen aus: name, text, description, tags, category
  ask [--json] [--reasons] [--quick] FRAGE …
                       Fragen zu den Screenshots mit dem lokalen KI-Modell beantworten (alles bleibt auf dem Mac)
                       --quick lässt die gründliche Suche weg
  mcp                  MCP-Server für KI-Programme (nur lesend, über stdio; das KI-Programm startet ihn selbst)
  mcp --setup          Angaben zum Einrichten im KI-Programm ausgeben
  reset-stage ocr|labels|os|vlm
                       Stufe für alle Bilder neu einplanen (z. B. nach Modellwechsel)
  schema               Aktuelles Schema-SQL ausgeben

Globale Optionen: --config FILE  --db FILE
Sprache: wie das System; STI_LANGUAGE=de|en geht vor
Projekt: https://github.com/cgdd-code/screentool
"""

let usageEN = """
sti-cli \(Indexer.appVersion) – screentool indexer

Commands:
  init --source DIR [--source DIR …] [--publish DIR] [--backup DIR] [--keep N] [--backup-smart on|off] [--lang 1|2|3]
       [--mac-name NAME]
       [--publish-encrypt on|off] [--webdav https://SERVER/FOLDER|off] [--webdav-user NAME] [--webdav-encrypt on|off]
       [--s3 https://SERVER|off] [--s3-bucket NAME] [--s3-prefix FOLDER] [--s3-region REGION] [--s3-key KEY-ID]
       [--mcp on|off] [--mcp-text on|off] [--mcp-images on|off] [--mcp-paths on|off]
       [--mcp-exclude FOLDER|none …] [--mcp-exclude-category KEY|none …]
                       Create/change settings (source folders are only read)
  config               Show settings
  index [--no-vision] [--no-vlm] [--vlm-limit N] [--retry-errors] [--no-publish] [--no-backup]
                       Scan, OCR/labels, AI description, then publish + backup
                       --vlm-limit N: describe at most N images, the rest in the next run
                       (default: vlmLimitPerRun in the settings)
  resume [--no-vlm] [--vlm-limit N] [--no-publish] [--no-backup]
                       Complete missing and failed OCR, label and AI results without scanning again
                       (Ctrl-C ends index/resume cleanly: finished results are kept, a second Ctrl-C stops at once)
  model                Show location and state of the AI model
  model download [--dir FOLDER]
                       Download the AI model once (about 3.1 GB, resumable); --dir sets the location
  describe FILE [--lang de|en]
  describe --os-only FILE …     (only detect the operating system)
                       Describe a single image as a test (JSON output, no database)
  status               Statistics of the working database
  db                   Show the location of the working database
  db move DESTINATION  Move the working database (file or folder; checks the copy, then deletes the original)
  db use FILE [--create]
                       Use another existing working database (--create: create a new, empty one)
  db upgrade           Upgrade a database from an older version (places a safety copy next to it first)
  publish [DIR] [--join|--replace]
                       Snapshot (full + lite) to all configured destinations; with DIR only to that folder. If another Mac's
                       database is already there: --join publishes next to it (stv searches both), --replace replaces it
  password publish|webdav|s3 [--generate [--short]|--delete]
                       Store a password in the keychain (hidden input or via stdin)
  webdav-test          Check login and destination folder on the WebDAV server
  s3-test              Check writing, listing and deleting in the S3 storage
  decrypt FILE DESTINATION
                       Decrypt an encrypted snapshot (*.enc)
  backup [DIR]         Create a compressed backup and rotate
  duplicates [--json]  List byte-identical files in the source folders (changes nothing)
  verify               Integrity and consistency check
  search [--without AREA …] TEXT
                       Test search in all areas; --without leaves one out: name, text, description, tags, category
  ask [--json] [--reasons] [--quick] QUESTION …
                       Answer questions about the screenshots with the local AI model (everything stays on the Mac)
                       --quick skips the thorough search
  mcp                  MCP server for AI programs (read only, via stdio; the AI program starts it itself)
  mcp --setup          Print the details for setting it up in the AI program
  reset-stage ocr|labels|os|vlm
                       Schedule a step again for all images (e.g. after changing the model)
  schema               Print the current schema SQL

Global options: --config FILE  --db FILE
Language: follows the system; STI_LANGUAGE=de|en overrides it
Project: https://github.com/cgdd-code/screentool
"""
var usage: String { UILanguage.current == .de ? usageDE : usageEN }

struct CLIError: Error, CustomStringConvertible { let description: String }

var args = Array(CommandLine.arguments.dropFirst())
@MainActor func take(_ flag: String) -> String? {
    guard let i = args.firstIndex(of: flag), i + 1 < args.count else { return nil }
    let v = args[i + 1]; args.removeSubrange(i...(i + 1)); return v
}
@MainActor func takeAll(_ flag: String) -> [String] { var out: [String] = []; while let v = take(flag) { out.append(v) }; return out }
@MainActor func has(_ flag: String) -> Bool { if let i = args.firstIndex(of: flag) { args.remove(at: i); return true }; return false }
func absolute(_ p: String) -> String {
    URL(fileURLWithPath: (p as NSString).expandingTildeInPath).standardizedFileURL.path
}

let configPath = take("--config").map(absolute) ?? Config.defaultPath
let dbOverride = take("--db").map(absolute)

func fmtDuration(_ s: Double) -> String {
    let t = Int(s.rounded())
    if t >= 3600 { return String(format: "%dh %02dm", t / 3600, (t % 3600) / 60) }
    if t >= 60 { return String(format: "%dm %02ds", t / 60, t % 60) }
    return "\(t)s"
}
func fmtBytes(_ b: Int64) -> String { ByteCountFormatter.string(fromByteCount: b, countStyle: .file) }

let isTTY = isatty(STDERR_FILENO) != 0
let printProgress: ProgressHandler = { e in
    var line = "[\(e.phase.rawValue)]"
    if e.total > 0 { line += " \(e.done)/\(e.total) (\(Int(Double(e.done) / Double(e.total) * 100)) %)" }
    if let eta = e.etaSeconds { line += tr(" · Rest ca. \(fmtDuration(eta))") }
    if let m = e.message { line += " · \(m)" }
    if isTTY {
        FileHandle.standardError.write(Data("\r\u{1B}[2K\(line)".utf8))
        if e.total > 0 && e.done == e.total { FileHandle.standardError.write(Data("\n".utf8)) }
    } else {
        FileHandle.standardError.write(Data((line + "\n").utf8))
    }
}

@MainActor func loadConfig() throws -> Config {
    var c = try Config.loadIdentified(path: configPath)
    if let dbOverride { c.workDatabase = dbOverride }
    return c
}

func openStore(_ c: Config) throws -> IndexStore {
    let s: IndexStore
    do { s = try WorkDatabase.open(c) } catch let e as UpgradeRequired {
        throw CLIError(description: tr("\(e)\nNeu: ") + e.changes.joined(separator: "\n     ") + tr("\nAktualisieren mit „sti-cli db upgrade“; vorher entsteht eine Sicherungskopie. Bis dahin bleibt die Datenbank unverändert."))
    }
    if let since = s.interruptedJob {
        FileHandle.standardError.write(Data(tr("Hinweis: Der Auftrag vom \(since) wurde unerwartet beendet. Bisherige Ergebnisse sind gespeichert, „sti-cli resume“ holt den Rest nach.\n").utf8))
    }
    return s
}

/// Erstes SIGINT/SIGTERM bricht den Auftrag geordnet ab, das zweite beendet sofort (die Datenbank bleibt auch dann konsistent).
func cancelOnSignal<T: Sendable>(_ work: Task<T, Error>) -> [DispatchSourceSignal] {
    [SIGINT, SIGTERM].map { sig in
        signal(sig, SIG_IGN)
        let src = DispatchSource.makeSignalSource(signal: sig, queue: .global())
        src.setEventHandler {
            if work.isCancelled { exit(130) }
            FileHandle.standardError.write(Data(tr("\nWird abgebrochen …\n").utf8))
            work.cancel()
        }
        src.resume()
        return src
    }
}

func readPassword(_ prompt: String) throws -> String {
    if isatty(STDIN_FILENO) == 0 { return readLine(strippingNewline: true) ?? "" }
    guard let p = getpass(prompt) else { throw CLIError(description: tr("Eingabe abgebrochen")) }
    return String(cString: p)
}

/// Veröffentlicht an alle Ziele; meldet Fehler auf stderr und liefert dann false.
func publishAll(_ store: IndexStore, _ c: Config, _ choice: MacChoice? = nil) async throws -> Bool {
    let r: Publisher.Report
    do { r = try await Publisher.publishAll(store: store, config: c, secrets: try PublishSecrets.load(c), choices: choice.map { x in Dictionary(uniqueKeysWithValues: PublishTarget.allCases.map { ($0, x) }) } ?? [:]) } catch { r = .init(errors: ["\(error)"]) }
    r.messages.forEach { print($0) }
    r.errors.forEach { FileHandle.standardError.write(Data(tr("Nicht vollständig veröffentlicht – \($0)\n").utf8)) }
    if !r.conflicts.isEmpty { FileHandle.standardError.write(Data(tr("Gemeinsam veröffentlichen: sti-cli publish --join (eigener Bereich, stv durchsucht alle Macs zusammen). Die andere Datenbank ersetzen: sti-cli publish --replace\n").utf8)) }
    return r.errors.isEmpty
}

@MainActor func run() async throws {
    guard let cmd = args.first else { print(usage); return }
    args.removeFirst()
    switch cmd {
    case "init":
        var c = try loadConfig()
        let sources = takeAll("--source").map(absolute)
        if !sources.isEmpty { c.sources = Array(Set(c.sources + sources)).sorted() }
        if let p = take("--publish") { c.publishDirectory = absolute(p) }
        if let b = take("--backup") { c.backupDirectory = absolute(b) }
        if let k = take("--keep") { guard let n = Int(k), n > 0 else { throw CLIError(description: tr("--keep erwartet Zahl > 0")) }; c.keepBackups = n }
        if let v = take("--backup-smart") {
            guard ["on", "off"].contains(v) else { throw CLIError(description: tr("--backup-smart erwartet on oder off")) }
            c.smartBackups = v == "on"
        }
        if c.smartBackups && !c.smartBackupsActive { print(tr("Hinweis: --backup-smart wirkt erst ab --keep \(Config.smartBackupsMinimum) (eingestellt: \(c.keepBackups))")) }
        if let l = take("--lang") { guard let n = Int(l), let m = LanguageMode(rawValue: n) else { throw CLIError(description: tr("--lang 1|2|3")) }; c.languageMode = m }
        func onOff(_ name: String) throws -> Bool? {
            guard let v = take(name) else { return nil }
            guard ["on", "off"].contains(v) else { throw CLIError(description: tr("\(name) on|off")) }
            return v == "on"
        }
        if let v = try onOff("--publish-encrypt") { c.publishEncrypt = v }
        if let v = try onOff("--webdav-encrypt") { c.webdavEncrypt = v }
        if let u = take("--webdav") { c.webdavURL = u == "off" ? nil : try WebDAVClient.validate(u).absoluteString }
        if let u = take("--webdav-user") { c.webdavUser = u }
        if let u = take("--s3") { c.s3Endpoint = u == "off" ? nil : u }
        if let v = take("--s3-bucket") { c.s3Bucket = v }
        if let v = take("--s3-prefix") { c.s3Prefix = v }
        if let v = take("--s3-region") { c.s3Region = v }
        if let v = take("--s3-key") { c.s3KeyID = v }
        if c.s3Active { let l = try c.s3Location(); c.s3Endpoint = l.endpoint; c.s3Bucket = l.bucket; c.s3Prefix = l.prefix; c.s3Region = l.region; c.s3KeyID = l.keyID }
        if let v = take("--mac-name") { c.macName = MacIdentity.clean(v) }
        if let db = dbOverride { c.workDatabase = db }
        if let v = try onOff("--mcp") { c.mcpEnabled = v }
        if let v = try onOff("--mcp-text") { c.mcpText = v }
        if let v = try onOff("--mcp-images") { c.mcpImages = v }
        if let v = try onOff("--mcp-paths") { c.mcpPaths = v }
        let folders = takeAll("--mcp-exclude"), categories = takeAll("--mcp-exclude-category")
        if !folders.isEmpty { 
            c.mcpExcludedFolders = folders.filter { $0 != "none" }.map(absolute)
            for f in c.mcpExcludedFolders { try Archive.validateExcluded(f, sources: c.sources) }
        }
        if !categories.isEmpty { c.mcpExcludedCategories = categories.filter { $0 != "none" } }
        for k in c.mcpExcludedCategories where !Schema.defaultCategories.contains(where: { $0.key == k }) { throw CLIError(description: tr("Unbekannte Kategorie: \(k)")) }
        try WorkDatabase.validate(c)
        try FileManager.default.createDirectory(atPath: (c.workDatabase as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        try c.save(path: configPath)
        print(tr("Konfiguration gespeichert: \(configPath)"))
        try printConfig(c)
    case "config":
        try printConfig(try loadConfig())
    case "index", "resume":
        let scan = cmd == "index"
        let c = try loadConfig()
        guard !scan || !c.sources.isEmpty else { throw CLIError(description: tr("Keine Quellordner konfiguriert (sti-cli init --source DIR)")) }
        let noVision = scan && has("--no-vision"), noVLM = has("--no-vlm"), retry = scan && has("--retry-errors")
        var vlmLimit = c.vlmLimitPerRun > 0 ? c.vlmLimitPerRun : Int.max
        if let l = take("--vlm-limit") { guard let n = Int(l), n > 0 else { throw CLIError(description: tr("--vlm-limit erwartet Zahl > 0")) }; vlmLimit = n }
        let noPublish = has("--no-publish"), noBackup = has("--no-backup")
        let store = try openStore(c)
        // Fehlt das Modell, laufen Scan/OCR/Publish trotzdem; der Lauf endet dann mit Exit-Code 3.
        var describer: MLXDescriber?
        var vlmProblem: String?
        if !noVLM { do { describer = try MLXDescriber(config: c) } catch { vlmProblem = "\(error)" } }
        let indexer = Indexer(config: c, store: store, describer: describer, progress: printProgress)
        let t0 = Date()
        let limit = vlmLimit, engine = describer
        let work = Task { () async throws -> String? in
            try await store.beginJob()
            if scan {
                let n = try await indexer.scan()
                print(tr("Scan: gesehen \(n.seen), neu \(n.new), neue Orte (umbenannt/verschoben/Kopie) \(n.moved), unverändert \(n.unchanged), verschwunden \(n.gone), Platzhalter übersprungen \(n.skippedPlaceholders), Fehler \(n.errors)"))
            } else {
                _ = try await indexer.requeueIncomplete()
                print(tr("Es fehlen: \(try await indexer.openWork())"))
            }
            if !noVision {
                let r = try await indexer.runVisionStages(retryErrors: retry)
                print(tr("OCR/Labels: \(r.done) verarbeitet, \(r.errors) Fehler"))
            }
            guard engine != nil else { return nil }
            do {
                let r = try await indexer.runDescriptionStage(limit: limit, retryErrors: retry)
                print(tr("KI-Beschreibungen: \(r.done) verarbeitet, \(r.errors) Fehler"))
                return nil
            } catch let e where !(e is CancellationError) { return "\(e)" }
        }
        let signals = cancelOnSignal(work)
        var cancelled = false
        do { if let p = try await work.value { vlmProblem = p } } catch is CancellationError { cancelled = true }
        signals.forEach { $0.cancel() }
        if cancelled { print(tr("Abgebrochen – bisherige Ergebnisse sind gespeichert, „sti-cli resume“ holt den Rest nach.")) }
        if let vlmProblem { FileHandle.standardError.write(Data(tr("KI-Beschreibungen übersprungen: \(vlmProblem)\n").utf8)) }
        try await store.endJob()
        try await store.checkpoint()
        var published = true
        if !noPublish, c.publishAfterRun { published = try await publishAll(store, c) }
        if !noBackup, !cancelled, c.backupAfterRun, let dir = c.backupDirectory {
            let b = try await Publisher.backup(store: store, to: dir, keep: c.keepBackups, smart: c.smartBackupsActive, mac: c.mac)
            print(tr("Backup: \(b)"))
        }
        if !cancelled { print(tr("Fertig in \(fmtDuration(Date().timeIntervalSince(t0))).")) }
        await store.close()
        if cancelled { exit(130) }
        if !published { exit(4) }
        if vlmProblem != nil { exit(3) }
    case "model":
        var c = try loadConfig()
        let action = args.first; if action != nil { args.removeFirst() }
        guard action == nil || action == "download" else { throw CLIError(description: tr("model [download [--dir ORDNER]]")) }
        if action != nil, let d = take("--dir") {
            c.setModelFolder(absolute(d))
            try WorkDatabase.validate(c)
            try FileManager.default.createDirectory(atPath: (c.vlmModelDirectory as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
            var saved = try Config.load(path: configPath)   // ohne --db-Überschreibung
            saved.modelDirectory = c.modelDirectory
            try saved.save(path: configPath)
        }
        print(tr("KI-Modell: \(c.vlmModel)\nOrdner: \(c.vlmModelDirectory)"))
        guard let m = c.modelInstaller else { print(tr("Eigenes Modell – sti lädt und prüft es nicht")); return }
        if action == "download" {
            let work = Task { try await m.install { p in
                let line = tr("\(p.checking ? tr("Prüfe") : tr("Lade")) \(fmtBytes(p.done)) von \(fmtBytes(p.total)) (\(p.done * 100 / max(1, p.total)) %)")
                if isTTY { FileHandle.standardError.write(Data("\r\u{1B}[2K\(line)".utf8)) }
            } }
            let signals = cancelOnSignal(work)
            defer { signals.forEach { $0.cancel() }; if isTTY { FileHandle.standardError.write(Data("\n".utf8)) } }
            do { try await work.value } catch is CancellationError { print(tr("Abgebrochen – derselbe Befehl setzt fort")); exit(130) }
        }
        print(m.isInstalled ? tr("Vollständig (\(fmtBytes(m.package.totalBytes)))")
              : tr("Nicht vollständig: \(fmtBytes(m.presentBytes)) von \(fmtBytes(m.package.totalBytes)) vorhanden – „sti-cli model download“ lädt den Rest"))
    case "describe":
        let lang = take("--lang") ?? "de"
        guard ["de", "en"].contains(lang) else { throw CLIError(description: tr("--lang de|en")) }
        let osOnly = has("--os-only")
        guard let file = args.first.map(absolute) else { throw CLIError(description: tr("Bilddatei fehlt")) }
        if osOnly {
            let engine = try MLXDescriber(config: try loadConfig())
            for f in args.map(absolute) {
                guard let image = ImageLoader.cgImage(data: try ImageAnalyzer.read(URL(fileURLWithPath: f)), maxPixel: 1280).map(ImageLoader.opaque) else {
                    throw CLIError(description: tr("Bild nicht lesbar: \(f)"))
                }
                print("\(try await engine.detectOS(image: image) ?? tr("nicht erkennbar"))\t\(f)")
            }
            return
        }
        guard let image = ImageLoader.cgImage(data: try ImageAnalyzer.read(URL(fileURLWithPath: file)), maxPixel: 1280).map(ImageLoader.opaque) else {
            throw CLIError(description: tr("Bild nicht lesbar: \(file)"))
        }
        let ocr = try VisionOCR().recognize(image)
        let engine = try MLXDescriber(config: try loadConfig())
        print(tr("System: \(try await engine.detectOS(image: image) ?? tr("nicht erkennbar"))"))
        let r = try await engine.describe(image: image, ocrText: ocr.text, ocrBlocksJSON: ocr.blocksJSON, language: lang, categories: Schema.defaultCategories)
        print(r.rawJSON)
        print(tr("Domains: \(TextEntities.fqdns(in: ocr.text).joined(separator: ", "))\nE-Mail: \(TextEntities.emails(in: ocr.text).joined(separator: ", "))"))
        FileHandle.standardError.write(Data(tr("\(r.model)@\(r.modelVersion), \(r.durationMs) ms\n").utf8))
    case "status":
        let c = try loadConfig()
        let store = try openStore(c)
        let s = try await store.stats()
        print(tr("Arbeits-DB: \(c.workDatabase)"))
        print(tr("Bilder: \(s["images"] ?? 0)  ·  aktuelle Dateiorte: \(s["locations_current"] ?? 0)  ·  Orte gesamt (Historie): \(s["locations_total"] ?? 0)"))
        print(tr("Vorschauen: \(fmtBytes(Int64(s["preview_bytes"] ?? 0)))"))
        for target in Publisher.UploadTarget.allCases {
            let up = try await Publisher.UploadNote.load(store, target)
            guard let t = up.attempt else { continue }
            print(tr("Letzter \(target.title)-Upload: \(t) – \(up.error.map { tr("gescheitert: \($0) (zuletzt erfolgreich: \(up.success ?? tr("nie")))") } ?? "erfolgreich\(up.warning.map { tr(", Warnung: \($0)") } ?? "")")"))
        }
        for st in Stage.allCases {
            let k = try await store.completeness(st, languages: c.languageMode.descriptionLanguages)
            print(tr("  \(st.rawValue.padding(toLength: 7, withPad: " ", startingAt: 0)) vollständig \(k.complete) von \(k.total) · fehlt \(k.open) · Fehler \(k.failed)")
                  + (k.languageMissing > 0 ? tr(" · davon nur in einer Sprache beschrieben: \(k.languageMissing)") : "")
                  + (k.accepted > 0 ? tr(" · akzeptierte Probleme: \(k.accepted)") : ""))
        }
        let runs = try await store.rows("SELECT started_at, finished_at, status, files_seen, files_new, files_moved, files_gone, files_error FROM index_run ORDER BY id DESC LIMIT 5")
        if !runs.isEmpty { print(tr("Letzte Läufe:")) }
        for r in runs {
            print(tr("  \(r["started_at"].text ?? "") \(r["status"].text ?? "") gesehen \(r["files_seen"].int ?? 0) neu \(r["files_new"].int ?? 0) verschoben \(r["files_moved"].int ?? 0) weg \(r["files_gone"].int ?? 0) Fehler \(r["files_error"].int ?? 0)"))
        }
        await store.close()
    case "db":
        guard dbOverride == nil || args.isEmpty else { throw CLIError(description: tr("--db gilt nur für einen Aufruf und ist mit „db move/use“ nicht kombinierbar")) }
        var c = try loadConfig()
        let old = c.workDatabase
        let create = has("--create")
        switch (args.first, args.dropFirst().first) {
        case (nil, _):
            let size = (try? FileManager.default.attributesOfItem(atPath: old)[.size] as? NSNumber)?.int64Value
            print("\(old)  (\(size.map(fmtBytes) ?? tr("noch nicht angelegt")))")
        case ("move", let target?):
            let r = try await WorkDatabase.move(store: try openStore(c), config: c, to: target, configPath: configPath)
            print(tr("Verschoben (\(fmtBytes(r.bytes))): \(old) → \(r.config.workDatabase)"))
            r.leftovers.forEach { print(tr("Hinweis: alte Datei konnte nicht gelöscht werden: \($0)")) }
        case ("upgrade", nil):
            let r = try DatabaseUpgrade.run(path: old)
            print(tr("Aktualisiert von Schema v\(r.from) auf v\(r.to): \(old)\nSicherungskopie des alten Stands: \(r.backup)"))
        case ("use", let target?):
            c = try await WorkDatabase.use(target, config: c, create: create, configPath: configPath)
            print(tr("Arbeits-Datenbank ist jetzt: \(c.workDatabase)\nDie bisherige bleibt liegen: \(old)"))
        default: throw CLIError(description: tr("db | db move ZIEL | db use DATEI [--create] | db upgrade"))
        }
    case "publish":
        let c = try loadConfig()
        let join = has("--join"), replace = has("--replace")
        guard !(join && replace) else { throw CLIError(description: tr("Entweder --join oder --replace")) }
        var t = c
        if let dir = args.first.map(absolute) { t.publishDirectory = dir; t.webdavURL = nil; t.s3Endpoint = nil }
        guard t.hasPublishTarget else { throw CLIError(description: tr("Kein Publish-Ordner und kein WebDAV- oder S3-Ziel angegeben/konfiguriert")) }
        let store = try openStore(c)
        let ok = try await publishAll(store, t, join ? .join : replace ? .replace : nil)
        await store.close()
        if !ok { exit(4) }
    case "password":
        let c = try loadConfig()
        let delete = has("--delete"), generate = has("--generate"), short = has("--short")
        let account: String
        switch args.first {
        case "publish": account = Keychain.publishAccount
        case "webdav":
            guard let a = c.webdavAccount else { throw CLIError(description: tr("Zuerst sti-cli init --webdav https://… --webdav-user NAME")) }
            account = a
        case "s3":
            guard c.s3Active else { throw CLIError(description: tr("Zuerst sti-cli init --s3 https://… --s3-bucket NAME --s3-key SCHLÜSSEL-ID")) }
            account = try c.s3Location().account
        default: throw CLIError(description: tr("password publish|webdav|s3 [--generate [--short]|--delete]"))
        }
        if delete { try Keychain.delete(account); print(tr("Gelöscht: \(account)")); return }
        guard !generate || args.first == "publish" else { throw CLIError(description: tr("--generate gilt nur für publish")) }
        guard generate || !short else { throw CLIError(description: tr("--short gilt nur zusammen mit --generate")) }
        let password = generate ? SealedFile.generatePassword(short: short) : try readPassword(tr("Passwort (\(account)): "))
        if args.first == "publish" { try SealedFile.checkPassword(password) }
        guard !password.isEmpty else { throw CLIError(description: tr("Leeres Passwort")) }
        if args.first == "publish" {
            let s = generate ? SealedFile.generatedStrength(short: short) : PasswordStrength.estimate(password)
            print(s.text)
            if s.level == .weak { print(PasswordStrength.advice) }
        }
        try Keychain.save(password, account: account)
        print(tr("Im Schlüsselbund gespeichert: \(account)") + (generate ? tr("\nPasswort (für den Viewer notieren): \(password)") : ""))
    case "webdav-test":
        let c = try loadConfig()
        guard c.webdavActive else { throw CLIError(description: tr("Kein WebDAV-Ziel konfiguriert")) }
        guard let login = try PublishSecrets.load(c).webdavPassword else { throw CLIError(description: tr("Kein WebDAV-Passwort gesetzt (sti-cli password webdav)")) }
        let client = try WebDAVClient(url: c.webdavURL!, user: c.webdavUser, password: login)
        try await client.prepare()
        print(tr("Verbindung in Ordnung: \(client.base.absoluteString)"))
    case "s3-test":
        let c = try loadConfig()
        guard c.s3Active else { throw CLIError(description: tr("Kein S3-Ziel konfiguriert")) }
        guard let secret = try PublishSecrets.load(c).s3Secret else { throw CLIError(description: tr("Kein geheimer S3-Schlüssel gesetzt (sti-cli password s3)")) }
        let client = S3Client(try c.s3Location(), secret: secret)
        try await client.check()
        print(tr("In Ordnung: Bucket \(c.s3Bucket), Schreiben, Auflisten und Löschen"))
    case "decrypt":
        guard args.count == 2 else { throw CLIError(description: tr("decrypt DATEI ZIEL")) }
        let target = absolute(args[1])
        guard !FileManager.default.fileExists(atPath: target) else { throw CLIError(description: tr("Ziel existiert bereits: \(target)")) }
        try SealedFile.open(absolute(args[0]), to: target, password: try ProcessInfo.processInfo.environment["STI_PUBLISH_PASSWORD"] ?? readPassword(tr("Passwort: ")))
        print(tr("Entschlüsselt: \(target)"))
    case "backup":
        let c = try loadConfig()
        guard let dir = args.first.map(absolute) ?? c.backupDirectory else { throw CLIError(description: tr("Kein Backup-Ordner angegeben/konfiguriert")) }
        let store = try openStore(c)
        print(tr("Backup: \(try await Publisher.backup(store: store, to: dir, keep: c.keepBackups, smart: c.smartBackupsActive, mac: c.mac))"))
        await store.close()
    case "duplicates":
        let json = has("--json")
        let c = try loadConfig()
        let store = try openStore(c)
        let r = try await Duplicates.find(store: store, sources: c.sources)
        await store.close()
        if json {
            let enc = JSONEncoder()
            enc.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
            print(String(decoding: try enc.encode(r), as: UTF8.self))
        } else {
            for g in r.groups {
                print(tr("\(g.files.count) × \(fmtBytes(g.byteSize))  SHA-256 \(g.sha256.prefix(12))…"))
                g.files.forEach { print("    \($0.path)") }
            }
            print(tr("\(r.groups.count) Gruppen, \(r.redundantFiles) überzählige Dateien (\(fmtBytes(r.redundantBytes)))"))
            if !r.outdated.isEmpty { print(tr("\(r.outdated.count) Dateien seit dem letzten Lauf geändert oder verschwunden und nicht gewertet – bitte neu indizieren")) }
            if !r.unreadable.isEmpty { print(tr("\(r.unreadable.count) Dateien nicht prüfbar, z. B. \(r.unreadable[0])")) }
        }
    case "verify":
        let c = try loadConfig()
        let store = try openStore(c)
        let problems = try await Verifier.verify(store: store)
        if problems.isEmpty { print(tr("OK – keine Probleme gefunden.")) } else { problems.forEach { print(tr("PROBLEM: \($0)")) } }
        await store.close()
        if !problems.isEmpty { exit(2) }
    case "search":
        let without = try Set(takeAll("--without").map { key in
            guard let area = SearchQuery.Area(rawValue: key) else { throw CLIError(description: tr("Unbekannter Suchbereich „\(key)“ (möglich: \(SearchQuery.Area.allCases.map(\.rawValue).joined(separator: ", ")))")) }
            return area
        })
        guard without.count < SearchQuery.Area.allCases.count else { throw CLIError(description: tr("Mindestens ein Suchbereich muss übrig bleiben.")) }
        let q = args.joined(separator: " ")
        guard !q.isEmpty else { throw CLIError(description: tr("Suchtext fehlt")) }
        let c = try loadConfig()
        let store = try openStore(c)
        let (sql, params) = SearchQuery.build(q, limit: 50, without: without)
        let rows = try await store.rows(sql, params)
        for r in rows {
            print("#\(r["id"].int ?? 0)  \(r["captured_at"].text ?? "—")  \(r["filename"].text ?? "")  \(r["short_desc"].text ?? "")")
        }
        print(tr("\(rows.count) Treffer"))
        await store.close()
    case "mcp":
        let program = Bundle.main.executablePath ?? CommandLine.arguments[0]
        let options = (configPath == Config.defaultPath ? [] : ["--config", configPath]) + (dbOverride.map { ["--db", $0] } ?? [])
        if has("--setup") {
            print(tr("Claude Code (im Terminal eingeben):") + "\n\n" + MCPServer.setupCommand(program: program, arguments: ["mcp"] + options))
            print("\n" + tr("Claude Desktop und andere (in die Konfigurationsdatei des Programms einfügen):") + "\n\n" + MCPServer.setupJSON(program: program, arguments: ["mcp"] + options))
            if try !loadConfig().mcpEnabled { print("\n" + tr("Hinweis: Der Zugang ist noch ausgeschaltet. Einschalten: sti-cli init --mcp on")) }
            return
        }
        guard args.isEmpty else { throw CLIError(description: tr("Unbekannter Befehl: \(args.joined(separator: " "))\n\n\(usage)")) }
        let (path, db) = (configPath, dbOverride)
        MCPServer(version: Indexer.appVersion) { var c = try Config.load(path: path); if let db { c.workDatabase = db }; return c }.run()
    case "ask":
        let json = has("--json"), withReasons = has("--reasons"), quick = has("--quick"), c = try loadConfig()
        guard !args.isEmpty else { throw CLIError(description: tr("Bitte eine Frage eingeben.")) }
        let q = ArchiveQuestion(engine: try MLXDescriber(config: c), config: c)
        for question in json ? args : [args.joined(separator: " ")] {
            let start = Date(), show: ArchiveQuestion.Progress = { if isTTY, !json { FileHandle.standardError.write(Data("  \($0.line)\n".utf8)) } }
            var a = quick ? try await q.quick(question, progress: show).answer : try await q.ask(question, progress: show)
            let answered = -start.timeIntervalSinceNow
            if !quick { a.alternatives = (try? await q.alternatives(question, for: a)) ?? a.alternatives }
            let reasons = withReasons ? try await q.reasons(question, for: a) : [:]
            if json {
                let v: [String: Any] = ["question": question, "answer": a.text ?? "", "source": a.source?.id ?? 0, "evidence": a.evidence, "doubtful": a.doubtful, "unsure": a.unsure, "captured": a.captured, "outside": a.outside, "alternatives": a.alternatives.map { ["answer": $0.text, "source": $0.id, "evidence": $0.evidence] as [String: Any] }, "keywords": a.keywords, "hits": a.hits.map(\.id), "seconds": answered,
                                        "reasons": Dictionary(uniqueKeysWithValues: reasons.map { ("\($0.key)", $0.value) }), "reason_seconds": -start.timeIntervalSinceNow - answered]
                print(String(decoding: try JSONSerialization.data(withJSONObject: v, options: [.sortedKeys, .withoutEscapingSlashes]), as: UTF8.self)); fflush(stdout)
                continue
            }
            print(a.text ?? tr("Dazu steht nichts Eindeutiges in deinen Screenshots."))
            if a.doubtful { print(tr("Achtung: Die Zahlen stehen so nicht im Bild. Bitte dort nachsehen.")) }
            if a.unsure { print(tr("Achtung: Das Bild zeigt vielleicht nur etwas Ähnliches. Bitte prüfe, ob es zu deiner Frage passt.")) }
            if let s = a.source { print("\n„\(a.evidence)“\n\(s.path ?? s.filename)" + (reasons[s.id].map { "\n" + $0 } ?? "")) }
            if a.captured { print(tr("Das ist der Tag der Aufnahme. Das Ereignis selbst kann an einem anderen Tag gewesen sein.")) }
            if a.outside { print(tr("Der Screenshot stammt nicht aus dem Zeitraum in deiner Frage.")) }
            if !a.alternatives.isEmpty { print("\n" + tr("Auch möglich") + ":"); a.alternatives.forEach { print("  \($0.text)\n    „\($0.evidence)“  \($0.source.path ?? $0.source.filename)") } }
            let used = [a.source?.id].compactMap { $0 } + a.alternatives.map(\.id), rest = a.hits.filter { !used.contains($0.id) }
            if !rest.isEmpty { print("\n" + tr("Weitere Treffer") + ":"); rest.forEach { print("  \($0.date.prefix(10))  \($0.path ?? $0.filename)  \(reasons[$0.id] ?? $0.description)") } }
        }
    case "reset-stage":
        guard let s = args.first, let st = Stage(rawValue: s) else { throw CLIError(description: tr("reset-stage ocr|labels|os|vlm")) }
        let store = try openStore(try loadConfig())
        print(tr("\(try await store.resetStage(st)) Bilder neu eingeplant für \(st.rawValue)"))
        await store.close()
    case "schema":
        print(Schema.migrations.joined(separator: "\n-- next migration --\n"))
    case "help", "--help", "-h":
        print(usage)
    default:
        throw CLIError(description: tr("Unbekannter Befehl: \(cmd)\n\n\(usage)"))
    }
}

func printConfig(_ c: Config) throws {
    let enc = JSONEncoder()
    enc.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
    print(String(decoding: try enc.encode(c), as: UTF8.self))
}

do {
    try await run()
} catch {
    FileHandle.standardError.write(Data(tr("Fehler: \(error)\n").utf8))
    exit(1)
}
