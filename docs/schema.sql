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
-- next migration --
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
-- next migration --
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
