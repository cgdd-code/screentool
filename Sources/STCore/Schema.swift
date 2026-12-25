import Foundation

/// Datenbankschema von screentool. Jede Änderung = neue Migration am Ende anhängen (mit Satz in `changes`), nie bestehende ändern.
/// Vorhandene Datenbanken hebt `DatabaseUpgrade` an, nach Rückfrage und mit Sicherungskopie. Ablauf für Änderungen: docs/adr/0007.
/// Die Spezifikation für Menschen und Agenten steht in docs/DATABASE.md – bei Schemaänderungen mitpflegen.
public enum Schema {
    public static let formatName = "screentool-db"

    /// Aktuelle Schemaversion = Anzahl Migrationen.
    public static var currentVersion: Int { migrations.count }

    public static let migrations: [String] = [
        // ---- v1 ----
        """
        CREATE TABLE meta (
            key   TEXT PRIMARY KEY,
            value TEXT NOT NULL
        );

        CREATE TABLE image (
            id                 INTEGER PRIMARY KEY,
            sha256             TEXT NOT NULL UNIQUE,
            byte_size          INTEGER NOT NULL,
            uti                TEXT,
            width              INTEGER,
            height             INTEGER,
            dhash              TEXT,
            captured_at        TEXT,
            captured_at_source TEXT,
            first_indexed_at   TEXT NOT NULL,
            updated_at         TEXT NOT NULL,
            extra_json         TEXT
        );
        CREATE INDEX idx_image_captured_at ON image(captured_at);
        CREATE INDEX idx_image_dhash ON image(dhash);

        CREATE TABLE file_location (
            id             INTEGER PRIMARY KEY,
            image_id       INTEGER NOT NULL REFERENCES image(id) ON DELETE CASCADE,
            source_root    TEXT NOT NULL,
            rel_path       TEXT NOT NULL,
            abs_path       TEXT NOT NULL,
            filename       TEXT NOT NULL,
            extension      TEXT,
            fs_created_at  TEXT,
            fs_modified_at TEXT,
            fs_size        INTEGER,
            fs_file_id     INTEGER,
            first_seen_at  TEXT NOT NULL,
            last_seen_at   TEXT NOT NULL,
            is_current     INTEGER NOT NULL DEFAULT 1,
            gone_at        TEXT,
            extra_json     TEXT,
            UNIQUE(image_id, abs_path)
        );
        CREATE INDEX idx_location_image ON file_location(image_id);
        CREATE INDEX idx_location_abs_path ON file_location(abs_path);
        CREATE INDEX idx_location_root_current ON file_location(source_root, is_current);

        CREATE TABLE image_meta (
            image_id  INTEGER NOT NULL REFERENCES image(id) ON DELETE CASCADE,
            namespace TEXT NOT NULL,
            key       TEXT NOT NULL,
            value     TEXT,
            PRIMARY KEY (image_id, namespace, key)
        );

        CREATE TABLE preview (
            image_id   INTEGER NOT NULL REFERENCES image(id) ON DELETE CASCADE,
            kind       TEXT NOT NULL CHECK (kind IN ('thumb','readable')),
            mime       TEXT NOT NULL,
            width      INTEGER NOT NULL,
            height     INTEGER NOT NULL,
            byte_size  INTEGER NOT NULL,
            data       BLOB NOT NULL,
            created_at TEXT NOT NULL,
            PRIMARY KEY (image_id, kind)
        );

        CREATE TABLE ocr_result (
            id              INTEGER PRIMARY KEY,
            image_id        INTEGER NOT NULL REFERENCES image(id) ON DELETE CASCADE,
            engine          TEXT NOT NULL,
            engine_version  TEXT NOT NULL,
            languages       TEXT,
            text            TEXT NOT NULL,
            mean_confidence REAL,
            blocks_json     TEXT,
            duration_ms     INTEGER,
            is_primary      INTEGER NOT NULL DEFAULT 0,
            created_at      TEXT NOT NULL,
            UNIQUE(image_id, engine, engine_version)
        );
        CREATE INDEX idx_ocr_image ON ocr_result(image_id);

        CREATE TABLE category (
            key         TEXT PRIMARY KEY,
            label_de    TEXT NOT NULL,
            label_en    TEXT NOT NULL,
            description TEXT,
            sort_order  INTEGER NOT NULL DEFAULT 0
        );

        CREATE TABLE ai_result (
            id             INTEGER PRIMARY KEY,
            image_id       INTEGER NOT NULL REFERENCES image(id) ON DELETE CASCADE,
            kind           TEXT NOT NULL CHECK (kind IN ('vlm','labels')),
            model          TEXT NOT NULL,
            model_version  TEXT NOT NULL,
            prompt_version TEXT,
            language       TEXT,
            short_desc     TEXT,
            long_desc      TEXT,
            category_key   TEXT REFERENCES category(key),
            raw_json       TEXT,
            duration_ms    INTEGER,
            is_primary     INTEGER NOT NULL DEFAULT 0,
            created_at     TEXT NOT NULL
        );
        CREATE INDEX idx_ai_image ON ai_result(image_id, kind);

        CREATE TABLE tag (
            id   INTEGER PRIMARY KEY,
            name TEXT NOT NULL UNIQUE COLLATE NOCASE
        );

        CREATE TABLE image_tag (
            image_id   INTEGER NOT NULL REFERENCES image(id) ON DELETE CASCADE,
            tag_id     INTEGER NOT NULL REFERENCES tag(id) ON DELETE CASCADE,
            source     TEXT NOT NULL,
            confidence REAL,
            PRIMARY KEY (image_id, tag_id, source)
        );
        CREATE INDEX idx_image_tag_tag ON image_tag(tag_id);

        CREATE TABLE pipeline_state (
            image_id       INTEGER NOT NULL REFERENCES image(id) ON DELETE CASCADE,
            stage          TEXT NOT NULL,
            status         TEXT NOT NULL CHECK (status IN ('pending','done','error','skipped')),
            attempts       INTEGER NOT NULL DEFAULT 0,
            last_error     TEXT,
            engine_version TEXT,
            updated_at     TEXT NOT NULL,
            PRIMARY KEY (image_id, stage)
        );
        CREATE INDEX idx_pipeline_stage_status ON pipeline_state(stage, status);

        CREATE TABLE index_run (
            id           INTEGER PRIMARY KEY,
            started_at   TEXT NOT NULL,
            finished_at  TEXT,
            source_root  TEXT,
            host         TEXT,
            app_version  TEXT,
            files_seen   INTEGER DEFAULT 0,
            files_new    INTEGER DEFAULT 0,
            files_moved  INTEGER DEFAULT 0,
            files_gone   INTEGER DEFAULT 0,
            files_error  INTEGER DEFAULT 0,
            status       TEXT,
            notes        TEXT
        );

        -- Volltextsuche (Wortsuche, akzent-/umlautunabhängig). rowid = image.id
        CREATE VIRTUAL TABLE search_fts USING fts5(
            filename, paths, ocr, short_desc, long_desc, tags, category,
            tokenize = 'unicode61 remove_diacritics 2'
        );
        -- Teilstring-Suche (>= 3 Zeichen) in Dateinamen und Pfaden. rowid = image.id
        CREATE VIRTUAL TABLE search_trigram USING fts5(
            filename, paths,
            tokenize = 'trigram'
        );

        -- Bequeme, stabile Sicht für Viewer und Agenten: eine Zeile pro Bild.
        CREATE VIEW v_image AS
        SELECT
            i.id, i.sha256, i.byte_size, i.uti, i.width, i.height, i.captured_at, i.first_indexed_at,
            (SELECT fl.filename FROM file_location fl WHERE fl.image_id = i.id
               ORDER BY fl.is_current DESC, fl.last_seen_at DESC LIMIT 1) AS filename,
            (SELECT fl.abs_path FROM file_location fl WHERE fl.image_id = i.id
               ORDER BY fl.is_current DESC, fl.last_seen_at DESC LIMIT 1) AS abs_path,
            (SELECT fl.fs_modified_at FROM file_location fl WHERE fl.image_id = i.id
               ORDER BY fl.is_current DESC, fl.last_seen_at DESC LIMIT 1) AS fs_modified_at,
            EXISTS (SELECT 1 FROM file_location fl WHERE fl.image_id = i.id AND fl.is_current = 1) AS is_present,
            (SELECT COUNT(*) FROM file_location fl WHERE fl.image_id = i.id) AS location_count,
            (SELECT o.text FROM ocr_result o WHERE o.image_id = i.id ORDER BY o.is_primary DESC, o.created_at DESC LIMIT 1) AS ocr_text,
            (SELECT a.short_desc FROM ai_result a WHERE a.image_id = i.id AND a.kind = 'vlm' ORDER BY a.is_primary DESC, a.created_at DESC LIMIT 1) AS short_desc,
            (SELECT a.long_desc FROM ai_result a WHERE a.image_id = i.id AND a.kind = 'vlm' ORDER BY a.is_primary DESC, a.created_at DESC LIMIT 1) AS long_desc,
            (SELECT a.category_key FROM ai_result a WHERE a.image_id = i.id AND a.kind = 'vlm' ORDER BY a.is_primary DESC, a.created_at DESC LIMIT 1) AS category_key,
            (SELECT group_concat(t.name, ', ') FROM image_tag it JOIN tag t ON t.id = it.tag_id WHERE it.image_id = i.id) AS tags
        FROM image i;
        """,
        // ---- v2: Domains, E-Mail-Adressen und Betriebssystem ----
        """
        ALTER TABLE image ADD COLUMN fqdns TEXT;
        ALTER TABLE image ADD COLUMN emails TEXT;
        ALTER TABLE image ADD COLUMN os TEXT;
        ALTER TABLE image ADD COLUMN os_source TEXT;
        INSERT INTO pipeline_state(image_id, stage, status, updated_at)
            SELECT id, 'os', 'pending', strftime('%Y-%m-%dT%H:%M:%SZ', 'now') FROM image;
        DROP VIEW v_image;
        CREATE VIEW v_image AS
        SELECT
            i.id, i.sha256, i.byte_size, i.uti, i.width, i.height, i.captured_at, i.first_indexed_at,
            i.fqdns, i.emails, i.os, i.os_source,
            (SELECT fl.filename FROM file_location fl WHERE fl.image_id = i.id
               ORDER BY fl.is_current DESC, fl.last_seen_at DESC LIMIT 1) AS filename,
            (SELECT fl.abs_path FROM file_location fl WHERE fl.image_id = i.id
               ORDER BY fl.is_current DESC, fl.last_seen_at DESC LIMIT 1) AS abs_path,
            (SELECT fl.fs_modified_at FROM file_location fl WHERE fl.image_id = i.id
               ORDER BY fl.is_current DESC, fl.last_seen_at DESC LIMIT 1) AS fs_modified_at,
            EXISTS (SELECT 1 FROM file_location fl WHERE fl.image_id = i.id AND fl.is_current = 1) AS is_present,
            (SELECT COUNT(*) FROM file_location fl WHERE fl.image_id = i.id) AS location_count,
            (SELECT o.text FROM ocr_result o WHERE o.image_id = i.id ORDER BY o.is_primary DESC, o.created_at DESC LIMIT 1) AS ocr_text,
            (SELECT a.short_desc FROM ai_result a WHERE a.image_id = i.id AND a.kind = 'vlm' ORDER BY a.is_primary DESC, a.language = 'de' DESC, a.created_at DESC LIMIT 1) AS short_desc,
            (SELECT a.long_desc FROM ai_result a WHERE a.image_id = i.id AND a.kind = 'vlm' ORDER BY a.is_primary DESC, a.language = 'de' DESC, a.created_at DESC LIMIT 1) AS long_desc,
            (SELECT a.category_key FROM ai_result a WHERE a.image_id = i.id AND a.kind = 'vlm' ORDER BY a.is_primary DESC, a.language = 'de' DESC, a.created_at DESC LIMIT 1) AS category_key,
            (SELECT group_concat(t.name, ', ') FROM image_tag it JOIN tag t ON t.id = it.tag_id WHERE it.image_id = i.id) AS tags
        FROM image i;
        """,
        // ---- v3 ---- Vorschaupakete für S3 (ADR 0006). In anderen Snapshots bleiben die Tabellen leer.
        """
        CREATE TABLE pack (
            id         INTEGER PRIMARY KEY,
            name       TEXT NOT NULL UNIQUE,
            kind       TEXT NOT NULL CHECK (kind IN ('thumb','readable')),
            byte_size  INTEGER NOT NULL,
            sha256     TEXT NOT NULL,
            key        BLOB NOT NULL,
            is_full    INTEGER NOT NULL DEFAULT 0,
            created_at TEXT NOT NULL,
            retired_at TEXT
        );
        CREATE TABLE pack_item (
            image_id           INTEGER NOT NULL REFERENCES image(id) ON DELETE CASCADE,
            kind               TEXT NOT NULL,
            pack_id            INTEGER NOT NULL REFERENCES pack(id) ON DELETE CASCADE,
            position           INTEGER NOT NULL,
            offset             INTEGER NOT NULL,
            length             INTEGER NOT NULL,
            mime               TEXT NOT NULL,
            width              INTEGER NOT NULL,
            height             INTEGER NOT NULL,
            preview_created_at TEXT NOT NULL,
            PRIMARY KEY (image_id, kind)
        );
        CREATE INDEX idx_pack_item_pack ON pack_item(pack_id);
        CREATE TABLE pack_upload (
            target      TEXT NOT NULL,
            pack_id     INTEGER NOT NULL REFERENCES pack(id) ON DELETE CASCADE,
            uploaded_at TEXT,
            PRIMARY KEY (target, pack_id)
        );
        CREATE INDEX idx_pack_upload_pack ON pack_upload(pack_id);
        """,
    ]

    /// Standard-Taxonomie (editierbar über die Tabelle `category`).
    public static let defaultCategories: [(key: String, de: String, en: String)] = [
        ("chat", "Chat / Messenger", "Chat / messenger"),
        ("email", "E-Mail", "Email"),
        ("social_media", "Soziale Medien", "Social media"),
        ("website", "Webseite / Artikel", "Website / article"),
        ("code", "Programmcode / IDE", "Source code / IDE"),
        ("terminal", "Terminal / Konsole", "Terminal / console"),
        ("document", "Dokument / Text", "Document / text"),
        ("spreadsheet_chart", "Tabelle / Diagramm", "Spreadsheet / chart"),
        ("presentation", "Präsentation", "Presentation"),
        ("invoice_receipt", "Rechnung / Beleg / Banking", "Invoice / receipt / banking"),
        ("shopping", "Shopping / Produkt", "Shopping / product"),
        ("map_navigation", "Karte / Navigation", "Map / navigation"),
        ("calendar_tasks", "Kalender / Aufgaben", "Calendar / tasks"),
        ("error_dialog", "Fehlermeldung / Dialog", "Error / dialog"),
        ("settings", "Einstellungen / System", "Settings / system"),
        ("design_ui", "Design / UI-Entwurf", "Design / UI mockup"),
        ("photo_image", "Foto / Bild", "Photo / picture"),
        ("video_media", "Video / Medien", "Video / media"),
        ("game", "Spiel", "Game"),
        ("ticket_travel", "Ticket / Reise / Buchung", "Ticket / travel / booking"),
        ("other", "Sonstiges", "Other"),
    ]

    /// Je Migration ein Satz für die Rückfrage vor dem Upgrade (gleiche Reihenfolge wie `migrations`).
    public static var changes: [String] { [
        tr("Erste Fassung"),
        tr("Domains, E-Mail-Adressen und Betriebssystem je Bild. Das Betriebssystem ermittelt sti beim nächsten Lauf."),
        tr("Vorschaupakete für die Veröffentlichung auf S3"),
    ] }

    /// Schema-Version; 0 = leere Datei. Wirft bei fremden Dateien und bei Datenbanken aus neueren Versionen.
    static func version(_ db: Database, newest: Int = currentVersion) throws -> Int {
        guard try db.scalar("SELECT count(*) FROM sqlite_master WHERE type='table' AND name='meta'").int ?? 0 > 0 else {
            guard try db.scalar("SELECT count(*) FROM sqlite_master").int == 0 else { throw DatabaseError(code: -1, message: tr("Keine screentool-Datenbank"), sql: nil) }
            return 0
        }
        let format = try db.scalar("SELECT value FROM meta WHERE key='format'").text
        guard format == formatName else { throw DatabaseError(code: -1, message: tr("Keine screentool-Datenbank (format=\(format ?? "nil"))"), sql: nil) }
        guard let v = Int(try db.scalar("SELECT value FROM meta WHERE key='schema_version'").text ?? ""), v > 0 else { throw DatabaseError(code: -1, message: tr("Die Datenbank nennt keine gültige Schema-Version"), sql: nil) }
        guard v <= newest else { throw DatabaseError(code: -1, message: tr("Datenbank-Schema v\(v) ist neuer als diese App (v\(newest)). Bitte screentool aktualisieren"), sql: nil) }
        return v
    }

    /// Legt in einer leeren Datei das Schema an. Eine ältere Datenbank ändert sich nicht: Dann folgt `UpgradeRequired` (siehe `DatabaseUpgrade`).
    public static func prepare(_ db: Database, path: String) throws {
        let v = try version(db)
        if v == 0 { try apply(db, from: 0) }
        else if v < currentVersion { throw UpgradeRequired(path: path, from: v, to: currentVersion, changes: Array(changes[v...])) }
    }

    /// Führt die Migrationen ab `from` in einer einzigen Transaktion aus und prüft das Ergebnis vor dem Abschluss.
    static func apply(_ db: Database, from version: Int, migrations: [String] = migrations) throws {
        // Migrationen dürfen Tabellen neu aufbauen; deshalb Fremdschlüssel erst am Ende prüfen. Der Schalter wirkt nur außerhalb einer Transaktion.
        let keys = try db.scalar("PRAGMA foreign_keys").int ?? 0
        try db.execute("PRAGMA foreign_keys = OFF")
        defer { try? db.execute("PRAGMA foreign_keys = \(keys)") }
        try db.transaction {
            let before = try DatabaseUpgrade.counts(db)
            for sql in migrations[version...] { try db.execute(sql) }
            if version == 0 {
                try db.run("INSERT INTO meta(key,value) VALUES('format',?)", formatName)
                try db.run("INSERT INTO meta(key,value) VALUES('created_at',?)", ISOTime.now())
                try db.run("INSERT INTO meta(key,value) VALUES('db_uuid',?)", UUID().uuidString)
                for (i, c) in defaultCategories.enumerated() {
                    try db.run("INSERT INTO category(key,label_de,label_en,sort_order) VALUES(?,?,?,?)", c.key, c.de, c.en, i)
                }
            }
            for (k, v) in [("schema_version", String(migrations.count)), ("updated_at", ISOTime.now())] {
                try db.run("INSERT INTO meta(key,value) VALUES(?,?) ON CONFLICT(key) DO UPDATE SET value=excluded.value", k, v)
            }
            let after = try DatabaseUpgrade.counts(db)
            for (t, n) in before where (after[t] ?? 0) < n { throw DatabaseError(code: -1, message: tr("Tabelle \(t) hätte Einträge verloren (\(n) → \(after[t] ?? 0))"), sql: nil) }
            guard try db.query("PRAGMA foreign_key_check").isEmpty else { throw DatabaseError(code: -1, message: tr("Verweise zwischen Tabellen passen nicht mehr"), sql: nil) }
        }
    }
}

/// Zeitstempel: ISO-8601 in UTC mit Sekunden, z. B. 2026-12-22T14:17:05Z – lexikografisch sortierbar.
public enum ISOTime {
    nonisolated(unsafe) private static let formatter: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        f.timeZone = TimeZone(identifier: "UTC")
        return f
    }()
    private static let lock = NSLock()
    public static func string(_ d: Date) -> String { lock.lock(); defer { lock.unlock() }; return formatter.string(from: d) }
    public static func now() -> String { string(Date()) }
    public static func parse(_ s: String) -> Date? { lock.lock(); defer { lock.unlock() }; return formatter.date(from: s) }
}
