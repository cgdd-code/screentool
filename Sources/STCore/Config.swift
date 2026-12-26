import Foundation

/// Sprachmodus für Beschreibungen (OCR läuft immer DE+EN).
public enum LanguageMode: Int, Codable, Sendable {
    case german = 1        // Standard
    case english = 2
    case both = 3

    public var descriptionLanguages: [String] {
        switch self { case .german: ["de"]; case .english: ["en"]; case .both: ["de", "en"] }
    }
}

/// Konfiguration von sti. Ablage: ~/Library/Application Support/screentool/config.json
public struct Config: Codable, Sendable {
    /// Quellordner mit Screenshots (werden nur gelesen, nie verändert).
    public var sources: [String] = []
    /// Lokale Arbeits-DB (nicht im Sync-Ordner!). Verschieben/Wechseln über `WorkDatabase`.
    public var workDatabase: String = Config.supportDir + "/work.sqlite"
    /// Zielordner für veröffentlichte Snapshots (darf im Sync-Ordner liegen).
    public var publishDirectory: String?
    /// Snapshots im Publish-Ordner verschlüsseln (ADR 0004). Das Passwort liegt im Schlüsselbund.
    public var publishEncrypt: Bool = false
    /// WebDAV-Ordner, in den zusätzlich veröffentlicht wird (https); leer = aus.
    public var webdavURL: String?
    public var webdavUser: String = ""
    /// Snapshots auf dem WebDAV-Server verschlüsseln; standardmäßig an.
    public var webdavEncrypt: Bool = true
    /// S3-kompatibler Speicher, in den zusätzlich veröffentlicht wird (immer verschlüsselt, ADR 0006); leer = aus.
    public var s3Endpoint: String?
    public var s3Bucket: String = ""
    public var s3Prefix: String = ""
    public var s3Region: String = "auto"
    public var s3KeyID: String = ""
    /// Ordner für komprimierte Backups.
    public var backupDirectory: String?
    public var keepBackups: Int = 10
    /// Backups über Tage und Wochen verteilen statt nur die neuesten zu behalten; wirkt erst ab `smartBackupsMinimum`.
    public var smartBackups: Bool = false
    public var backupAfterRun: Bool = true
    public var publishAfterRun: Bool = true
    /// Automatisch indizieren und danach veröffentlichen, alle n Minuten (0 = aus). Nur solange sti läuft.
    public var autoIndexMinutes: Int = 0
    /// Nach dem Schließen des Fensters in der Menüleiste weiterlaufen.
    public var keepInBackground: Bool = false
    public var languageMode: LanguageMode = .german
    /// Online-only-Platzhalter von Sync-Diensten lesen (löst Download aus) statt überspringen.
    public var readPlaceholders: Bool = false
    public var readablePreviewMaxPixel: Int = 1280
    public var readablePreviewQuality: Double = 0.5
    public var thumbMaxPixel: Int = 320
    public var thumbQuality: Double = 0.6
    /// Parallele Worker für Hash/Vorschau/OCR (0 = automatisch).
    public var workers: Int = 0
    /// Lokales VLM-Modell (Hugging-Face-ID oder Ordnerpfad).
    public var vlmModel: String = "mlx-community/Qwen3-VL-4B-Instruct-4bit"
    /// Ordner, in dem der Modellordner liegt; nil = `standardModelFolder`.
    public var modelDirectory: String?
    /// Höchstzahl KI-Beschreibungen pro Lauf (0 = alle); der Rest folgt beim nächsten Lauf.
    public var vlmLimitPerRun: Int = 0
    /// Zugang für KI-Programme über MCP (ADR 0010), nur lesend; aus, bis der Nutzer ihn einschaltet. Danach ist alles freigegeben, was hier nicht eingeschränkt ist.
    public var mcpEnabled: Bool = false
    public var mcpText: Bool = true
    public var mcpImages: Bool = true
    public var mcpPaths: Bool = true
    public var mcpExcludedFolders: [String] = []
    public var mcpExcludedCategories: [String] = []
    /// Kennung und Name dieses Macs am Veröffentlichungsziel (ADR 0012). `loadIdentified` vergibt sie; ohne Kennung gilt das Ziel als allein genutzt (Tests).
    public var macID: String = ""
    public var macName: String = ""
    var macHardware: String = ""
    public var fileExtensions: [String] = ["png", "jpg", "jpeg", "heic", "heif", "tif", "tiff", "gif", "bmp", "webp"]

    public init() {}

    public var mac: MacIdentity? { MacIdentity(id: macID, name: macName) }

    /// Wie `load`, dazu mit gültiger Kennung für diesen Mac. Kopierte Einstellungen (Umzug, Sicherung) bekommen auf anderer Hardware eine neue.
    public static func loadIdentified(path: String = defaultPath) throws -> Config {
        var c = try load(path: path)
        if c.identify(), FileManager.default.fileExists(atPath: path) { try c.save(path: path) }
        return c
    }
    /// Liefert true, wenn etwas neu vergeben wurde.
    @discardableResult public mutating func identify(hardware: (String) -> String = MacIdentity.hardware, name: String = MacIdentity.computerName) -> Bool {
        if mac != nil { let h = hardware(macID); if h.isEmpty || h == macHardware { return false } }
        let moved = mac != nil
        macID = MacIdentity.newID(); macHardware = hardware(macID)
        if moved || macName.isEmpty { macName = name }
        return true
    }

    public static let smartBackupsMinimum = 3
    public var smartBackupsActive: Bool { smartBackups && keepBackups >= Config.smartBackupsMinimum }
    public var webdavActive: Bool { !(webdavURL ?? "").isEmpty }
    public var s3Active: Bool { !(s3Endpoint ?? "").isEmpty }
    public func s3Location() throws -> S3Location { try S3Location(endpoint: s3Endpoint ?? "", bucket: s3Bucket, prefix: s3Prefix, region: s3Region, keyID: s3KeyID) }
    public var hasPublishTarget: Bool { publishDirectory != nil || webdavActive || s3Active }
    public var needsPublishPassword: Bool { (publishDirectory != nil && publishEncrypt) || (webdavActive && webdavEncrypt) || s3Active }
    /// Schlüsselbund-Eintrag je Server und Benutzer: Nach einem Wechsel der Adresse geht nie das alte Passwort an den neuen Server.
    public var webdavAccount: String? {
        guard webdavActive, let u = try? WebDAVClient.validate(webdavURL!) else { return nil }
        return "webdav:\(webdavUser)@\(u.host ?? ""):\(u.port ?? 443)"
    }

    public static let supportDir: String = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!.path
        return base + "/screentool"
    }()
    /// Standardpfad; für Tests über die Umgebungsvariable STI_CONFIG überschreibbar.
    public static var defaultPath: String { ProcessInfo.processInfo.environment["STI_CONFIG"] ?? supportDir + "/config.json" }

    /// Lokaler Modellordner: `vlmModel` als Pfad (/… oder ~…) oder als Hugging-Face-ID unter `modelDirectory`.
    public var vlmModelDirectory: String {
        if vlmModel.hasPrefix("/") || vlmModel.hasPrefix("~") { return (vlmModel as NSString).expandingTildeInPath }
        return (modelDirectory ?? Config.standardModelFolder) + "/" + (vlmModel as NSString).lastPathComponent
    }
    public static let standardModelFolder = supportDir + "/models"
    /// nil, wenn ein eigenes Modell eingetragen ist: Das lädt und prüft sti nicht.
    public var modelInstaller: ModelInstaller? {
        vlmModel == ModelPackage.standard.id ? ModelInstaller(directory: vlmModelDirectory) : nil
    }
    /// Wählt den Ordner für das Modell. Wer direkt den Modellordner angibt, meint dessen übergeordneten Ordner.
    public mutating func setModelFolder(_ path: String) {
        let p = URL(fileURLWithPath: (path as NSString).expandingTildeInPath).standardizedFileURL
        let folder = (p.lastPathComponent == (vlmModel as NSString).lastPathComponent ? p.deletingLastPathComponent() : p).path
        modelDirectory = folder == Config.standardModelFolder ? nil : folder
    }

    public var effectiveWorkers: Int {
        workers > 0 ? workers : max(1, ProcessInfo.processInfo.activeProcessorCount - 1)
    }

    public static func load(path: String = defaultPath) throws -> Config {
        guard FileManager.default.fileExists(atPath: path) else {
            var c = Config()   // Neueinrichtung: Beschreibungen in der Sprache der Oberfläche; vorhandene Konfigurationen bleiben, wie sie sind
            if UILanguage.current == .en { c.languageMode = .english }
            return c
        }
        let data = try Data(contentsOf: URL(fileURLWithPath: path))
        // Fehlende Schlüssel erhalten Standardwerte (vorwärtskompatibel).
        let decoder = JSONDecoder()
        var base = try JSONSerialization.jsonObject(with: JSONEncoder().encode(Config())) as! [String: Any]
        let user = try JSONSerialization.jsonObject(with: data) as? [String: Any] ?? [:]
        base.merge(user) { _, new in new }
        return try decoder.decode(Config.self, from: JSONSerialization.data(withJSONObject: base))
    }

    public func save(path: String = defaultPath) throws {
        try FileManager.default.createDirectory(atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try enc.encode(self).write(to: URL(fileURLWithPath: path), options: .atomic)
    }
}
