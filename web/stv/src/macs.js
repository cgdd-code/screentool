// Mehrere Macs zusammen durchsuchen (ADR 0012). Jede Datenbank bleibt für sich; gemischt wird erst hier.
// Gegenstück zu macs.json: Sources/STCore/MacRegistry.swift – synchron halten.
"use strict";

const STVMacs = (() => {
  const FILE = "macs.json", LIMIT = 32, STEP = 2 ** 40;   // Bildnummer über alle Datenbanken: Platz * STEP + id; Platz 0 behält seine Nummern
  const isID = (s) => typeof s === "string" && /^[0-9a-f]{16}$/.test(s);
  const area = (id) => "macs/" + id;
  const gid = (n, id) => n * STEP + Number(id);
  const split = (g) => [Math.floor(Number(g) / STEP), Number(g) % STEP];

  /** @returns {{root: string, macs: string[]}} Mac im Hauptbereich (leer = unbekannt) und weitere Macs. Der Inhalt ist nicht vertrauenswürdig: alles Unerwartete ist ein Fehler. */
  function parse(bytes) {
    const bad = () => new Error(T`Die Liste der Macs („${FILE}“) ist nicht lesbar.`);
    if (bytes.length > 16384) throw bad();
    let r; try { r = JSON.parse(new TextDecoder().decode(bytes)); } catch { throw bad(); }
    if (r?.v !== 1 || !Array.isArray(r.macs) || r.macs.length > LIMIT || !r.macs.every(isID) || (r.root != null && !isID(r.root))) throw bad();
    return { root: r.root || "", macs: [...new Set(r.macs)].filter((x) => x !== r.root) };
  }

  const lower = (s) => String(s ?? "").replace(/[A-Z]/g, (c) => c.toLowerCase());   // wie NOCASE in SQLite
  const DATE = "coalesce(v.captured_at, v.first_indexed_at)";
  /** Sortierwerte passend zu STVSearch.SORTS: [Ausdruck, Richtung]. */
  const KEYS = {
    date_desc: [[DATE, -1]], date_asc: [[DATE, 1]], name_asc: [["v.filename", 1]], name_desc: [["v.filename", -1]],
    size_desc: [["v.byte_size", -1]], size_asc: [["v.byte_size", 1]], indexed_desc: [["v.first_indexed_at", -1]], category_asc: [["v.category_key", 1], [DATE, -1]],
  };

  /**
   * Treffer aller Datenbanken in einer Reihenfolge; dasselbe Bild (gleicher Inhalt) erscheint einmal.
   * `places`: Plätze, in denen gesucht wird. @returns {number[]} Bildnummern
   */
  function search(filters, q, places) {
    let keys = KEYS[filters.sort] || KEYS.date_desc, extra = [];
    // Die Bewertung hängt von der jeweiligen Datenbank ab, der Vergleich über mehrere ist also nur ungefähr.
    if (q.orderParams.length) { keys = [[q.order.slice(0, q.order.indexOf(" ASC, ")), 1], [DATE, -1]]; extra = q.orderParams; }
    const text = filters.sort.startsWith("name"), all = [];
    for (const n of places) {
      for (const r of STVDB.rows(`SELECT v.id AS id, v.sha256 AS sha, v.is_present AS here, ${keys.map(([k], i) => `${k} AS k${i}`).join(", ")} FROM v_image v ${q.where}`, [...extra, ...q.params], n)) {
        if (text) r.k0 = lower(r.k0);
        r.g = gid(n, r.id); all.push(r);
      }
    }
    const compare = (a, b) => {
      for (let i = 0; i < keys.length; i++) {
        const x = a["k" + i], y = b["k" + i];
        if (x === y) continue;
        if (x == null || y == null) return (x == null ? -1 : 1) * keys[i][1];   // NULL ist in SQLite am kleinsten
        return (x < y ? -1 : 1) * keys[i][1];
      }
      return filters.sort === "date_desc" ? b.g - a.g : a.g - b.g;
    };
    const seen = new Map(), out = [];
    for (const r of all.sort(compare)) {
      const at = seen.get(r.sha);
      if (at === undefined) { seen.set(r.sha, out.length); out.push(r); }
      else if (r.here && !out[at].here) out[at] = r;   // lieber die Fassung, deren Datei noch da ist
    }
    return out.map((r) => r.g);
  }

  /** Alle Fassungen der Bilder: sha256 → [{n, id, here}] */
  function copies(shas) {
    const out = new Map(shas.map((s) => [s, []])), marks = shas.map(() => "?").join(",");
    for (let n = 0; n < STVDB.count(); n++) {
      for (const r of STVDB.rows(`SELECT v.id, v.sha256, v.is_present, v.abs_path FROM v_image v WHERE v.sha256 IN (${marks})`, shas, n)) out.get(r.sha256).push({ n, id: r.id, here: !!r.is_present, path: r.abs_path });
    }
    return out;
  }
  return { FILE, isID, area, gid, split, parse, search, copies };
})();
