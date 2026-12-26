// Datenzugriff von stv: SQLite-WASM, Datenbank strikt nur lesend im Speicher.
"use strict";

const STVDB = (() => {
  /** Dieselben Migrationen wie in sti (docs/schema.sql, beim Bauen eingebettet). Ältere Datenbanken passt stv damit im Arbeitsspeicher an. */
  const MIGRATIONS = /*@@MIGRATIONS@@*/;
  const SUPPORTED_SCHEMA = MIGRATIONS.length;
  const FREEONCLOSE = 1, RESIZEABLE = 2, READONLY = 4;
  let sqlite3 = null;
  let db = null;
  let others = [];   // Datenbanken weiterer Macs, Platz 1, 2, …

  /** Initialisiert SQLite-WASM ohne Netzwerk: das WASM-Binary liegt base64-kodiert in der Seite. */
  async function init() {
    if (sqlite3) return sqlite3;
    const b64 = document.getElementById("sqlite-wasm").textContent.trim();
    const bin = Uint8Array.from(atob(b64), (c) => c.charCodeAt(0));
    sqlite3 = await sqlite3InitModule({
      print: () => {},
      printErr: (...a) => console.warn("sqlite3:", ...a),
      instantiateWasm(imports, onSuccess) {
        WebAssembly.instantiate(bin, imports).then((r) => onSuccess(r.instance, r.module));
        return {};
      },
    });
    return sqlite3;
  }

  function load(s, bytes, flags) {
    const p = s.wasm.allocFromTypedArray(bytes);
    const d = new s.oo1.DB();
    const rc = s.capi.sqlite3_deserialize(d.pointer, "main", p, bytes.byteLength, bytes.byteLength, FREEONCLOSE | flags);
    if (rc) { d.close(); throw new Error(T`Datenbank konnte nicht geladen werden (Code ${rc}).`); }
    return d;
  }

  /** Hebt die Kopie im Arbeitsspeicher auf den aktuellen Stand; die Datei selbst bleibt unverändert. */
  function upgrade(d, from) {
    try {
      d.exec("PRAGMA foreign_keys = OFF; BEGIN");
      for (const sql of MIGRATIONS.slice(from)) d.exec(sql);
      d.exec({ sql: "UPDATE meta SET value = ? WHERE key = 'schema_version'", bind: [String(SUPPORTED_SCHEMA)] });
      d.exec("COMMIT");
    } catch (e) { throw new Error(T`Diese ältere Datenbank (Schema v${from}) lässt sich nicht anpassen: ${e.message}`); }
  }

  /**
   * Öffnet eine Datenbank aus Bytes, nur lesend (SQLITE_DESERIALIZE_READONLY + PRAGMA query_only).
   * `accept(meta)` darf werfen, dann bleibt die bisherige Datenbank offen.
   */
  async function open(bytes, accept = () => {}) {
    await init();
    // Bisherige Datenbank erst nach Erfolg schließen; bei sehr großen vorher, sonst reicht der Speicher nicht für beide.
    if (bytes.byteLength > 400e6) close();
    const [d, meta] = read(bytes, accept);
    db?.close();
    db = d;
    return meta;
  }
  /** Weitere Datenbank zum gemeinsamen Durchsuchen; `replace`: Platz einer vorhandenen. @returns {[number, object]} Platz und Metadaten */
  async function add(bytes, accept = () => {}, replace = 0) {
    await init();
    const [d, meta] = read(bytes, accept);
    if (replace) { others[replace - 1].close(); others[replace - 1] = d; return [replace, meta]; }
    return [others.push(d), meta];
  }
  function dropOthers() { for (const d of others) d.close(); others = []; }

  function read(bytes, accept) {
    const s = sqlite3;
    const header = new TextDecoder().decode(bytes.subarray(0, 15));
    if (header !== "SQLite format 3") throw new Error(T`Keine SQLite-Datei.`);
    // Byte 18/19 = 2 bedeutet WAL – im Speicher nicht nutzbar; auf Rollback-Journal umstellen (nur Kopie im RAM).
    if (bytes[18] === 2 || bytes[19] === 2) { bytes = bytes.slice(); bytes[18] = 1; bytes[19] = 1; }
    let d = load(s, bytes, READONLY);
    const readMeta = () => Object.fromEntries(query(d, "SELECT key, value FROM meta").map((r) => [r.key, r.value]));
    try {
      d.exec("PRAGMA query_only = 1");
      let meta = readMeta();
      if (meta.format !== "screentool-db") throw new Error(T`Keine screentool-Datenbank.`);
      const v = Number(meta.schema_version || 0);
      if (v > SUPPORTED_SCHEMA) throw new Error(`Schema v${v} ist neuer als dieser Viewer (v${SUPPORTED_SCHEMA}). Bitte stv aktualisieren.`);
      if (!Number.isInteger(v) || v < 1) throw new Error(T`Die Datenbank nennt keine gültige Schema-Version.`);
      accept(meta);
      if (v < SUPPORTED_SCHEMA) {
        d.close();
        d = load(s, bytes, RESIZEABLE);
        upgrade(d, v);
        d.exec("PRAGMA query_only = 1");
        meta = { ...readMeta(), upgradedFrom: v };
      }
      return [d, meta];
    } catch (e) { d.close(); throw e; }
  }

  function close() { if (db) { db.close(); db = null; } }
  function isOpen() { return !!db; }
  /** Zahl der offenen Datenbanken */
  function count() { return (db ? 1 : 0) + others.length; }

  /** Nur SELECT/WITH/PRAGMA-Lesezugriffe zulassen (zusätzliche Absicherung zu query_only). */
  function guard(sql) {
    if (!/^\s*(SELECT|WITH)\b/i.test(sql)) throw new Error(T`Nur lesende Abfragen erlaubt.`);
  }

  /** `n`: Platz der Datenbank, 0 = die zuerst geöffnete */
  function rows(sql, params = [], n = 0) { return query(n ? others[n - 1] : db, sql, params); }

  function query(d, sql, params = []) {
    guard(sql);
    const out = [];
    d.exec({ sql, bind: params.length ? params : undefined, rowMode: "object", resultRows: out });
    return out;
  }

  function value(sql, params = [], n = 0) {
    const r = rows(sql, params, n);
    if (!r.length) return null;
    return Object.values(r[0])[0];
  }

  return { init, open, add, dropOthers, close, isOpen, count, rows, value };
})();
