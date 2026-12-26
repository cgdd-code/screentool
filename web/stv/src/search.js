// Suchlogik von stv. Spiegel von Sources/STCore/Search.swift – bei Änderungen beide pflegen.
// Erzeugt ausschließlich SELECT-Statements mit Parametern (keine String-Verkettung von Nutzereingaben).
"use strict";

const STVSearch = (() => {
  const SORTS = {
    date_desc: "coalesce(v.captured_at, v.first_indexed_at) DESC, v.id DESC",
    date_asc: "coalesce(v.captured_at, v.first_indexed_at) ASC, v.id ASC",
    name_asc: "v.filename COLLATE NOCASE ASC",
    name_desc: "v.filename COLLATE NOCASE DESC",
    size_desc: "v.byte_size DESC",
    size_asc: "v.byte_size ASC",
    indexed_desc: "v.first_indexed_at DESC",
    category_asc: "v.category_key ASC, coalesce(v.captured_at, v.first_indexed_at) DESC",
    relevance: null, // Sonderfall: bm25
  };

  /** Bereiche, die sich abwählen lassen → Spalten in search_fts. Pfade enthalten den Dateinamen, deshalb gehören beide zusammen. */
  const AREAS = { name: ["filename", "paths"], text: ["ocr"], description: ["short_desc", "long_desc"], tags: ["tags"], category: ["category"] };

  /** Schränkt einen FTS-Ausdruck auf die übrigen Spalten ein; nur feste Spaltennamen, nie Eingaben. */
  function within(fts, without) {
    const keep = Object.keys(AREAS).filter((k) => !without.includes(k));
    if (!fts || keep.length === Object.keys(AREAS).length || !keep.length) return fts;
    return `{${keep.flatMap((k) => AREAS[k]).join(" ")}} : (${fts})`;
  }

  function tokens(q) {
    return (q || "").split(/\s+/).map((t) => t.replace(/"/g, "")).filter(Boolean);
  }
  function ftsExpression(q) {
    // Reine Satz-/Währungszeichen kennt der FTS-Tokenizer nicht; mit UND verknüpft ergäben sie immer 0 Treffer.
    const t = tokens(q).filter((x) => /[\p{L}\p{N}\p{Co}]/u.test(x));
    return t.length ? t.map((x) => `"${x}"*`).join(" AND ") : null;
  }
  function trigramExpression(q) {
    const t = tokens(q).filter((x) => [...x].length >= 3);
    return t.length ? t.map((x) => `"${x}"`).join(" AND ") : null;
  }

  /**
   * @param {object} f Filter: text, without[] (abgewählte Bereiche, siehe AREAS), filename, from (YYYY-MM-DD), to, categories[], tags[], presentOnly, sort
   * @returns {{where: string, params: any[], order: string, orderParams: any[]}}
   */
  function build(f) {
    const where = [];
    const params = [];
    const without = f.without || [];
    const fts = within(ftsExpression(f.text), without);
    const tri = without.includes("name") ? null : trigramExpression(f.text);
    if (fts || tri) {
      const parts = [];
      if (fts) { parts.push("SELECT rowid FROM search_fts WHERE search_fts MATCH ?"); params.push(fts); }
      if (tri) { parts.push("SELECT rowid FROM search_trigram WHERE search_trigram MATCH ?"); params.push(tri); }
      where.push(`v.id IN (${parts.join(" UNION ")})`);
    }
    // Dateinamensuche: Teilstring (Trigramm ab 3 Zeichen, sonst LIKE), in aktuellen und historischen Namen.
    for (const t of tokens(f.filename)) {
      if ([...t].length >= 3) {
        where.push("v.id IN (SELECT rowid FROM search_trigram WHERE filename MATCH ?)");
        params.push(`"${t}"`);
      } else {
        where.push("EXISTS (SELECT 1 FROM file_location fl WHERE fl.image_id = v.id AND fl.filename LIKE ? ESCAPE '\\')");
        params.push(`%${t.replace(/[\\%_]/g, (c) => "\\" + c)}%`);
      }
    }
    const dateExpr = "coalesce(v.captured_at, v.first_indexed_at)";
    if (f.from) { where.push(`${dateExpr} >= ?`); params.push(localDayStartUTC(f.from)); }
    if (f.to) { where.push(`${dateExpr} < ?`); params.push(localDayStartUTC(f.to, 1)); }
    if (f.categories && f.categories.length) {
      where.push(`coalesce(v.category_key, '') IN (${f.categories.map(() => "?").join(",")})`);
      params.push(...f.categories);
    }
    for (const tag of f.tags || []) {
      where.push("EXISTS (SELECT 1 FROM image_tag it JOIN tag t ON t.id = it.tag_id WHERE it.image_id = v.id AND t.name = ?)");
      params.push(tag);
    }
    if (f.presentOnly) where.push("v.is_present = 1");

    let order = SORTS[f.sort] || SORTS.date_desc;
    const orderParams = [];
    if (f.sort === "relevance") {
      if (fts) {
        // MATERIALIZED: einmal bewerten statt für jeden Treffer neu (sonst Sekunden bei vielen Treffern)
        order = "coalesce((WITH s AS MATERIALIZED (SELECT rowid AS r, bm25(search_fts, 2.0, 1.0, 1.0, 3.0, 1.5, 2.0, 2.0) AS score FROM search_fts WHERE search_fts MATCH ?) SELECT score FROM s WHERE r = v.id), 0) ASC, "
          + SORTS.date_desc;
        orderParams.push(fts);
      } else {
        order = SORTS.date_desc;
      }
    }
    return { where: where.length ? "WHERE " + where.join(" AND ") : "", params, order, orderParams };
  }

  /** Lokales Datum (YYYY-MM-DD) → ISO-UTC-Zeitstempel am Tagesbeginn (+offsetDays). */
  function localDayStartUTC(day, offsetDays = 0) {
    const [y, m, d] = day.split("-").map(Number);
    const dt = new Date(y, m - 1, d + offsetDays, 0, 0, 0);
    return dt.toISOString().replace(/\.\d{3}Z$/, "Z");
  }

  return { tokens, ftsExpression, trigramExpression, within, AREAS, build, SORTS, localDayStartUTC };
})();

if (typeof module !== "undefined") module.exports = STVSearch;
