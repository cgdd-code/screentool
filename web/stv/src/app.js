// stv – Oberfläche. Nur lesend; alle Daten bleiben im Browser bzw. in der nativen Hülle. Netz nur für den eingetragenen S3-Speicher.
"use strict";

(() => {
  const $ = (s) => document.querySelector(s);
  const PAGE = 120;
  const LS = "stv.settings.v1";

  // ---------- Spalten der Listenansicht ----------
  const COLUMNS = [
    { key: "thumb", label: "Vorschau", cls: "thumb", fixed: false, render: (r) => `<img data-thumb="${esc(r.id)}" alt="">` },
    { key: "date", label: "Datum", cls: "wrap", sort: ["date_desc", "date_asc"], render: (r) => esc(fmtDate(r.captured_at || r.first_indexed_at)) },
    { key: "filename", label: "Dateiname", cls: "name", sort: ["name_asc", "name_desc"], render: (r) => `<span class="${r.is_present ? "" : "gone"}" title="${r.is_present ? "" : T`Datei nicht mehr am letzten Ort`}">${hl(r.filename, "name")}</span>` },
    { key: "mac", label: "Mac", cls: "wrap", render: (r) => macNames(r) },
    { key: "category", label: "Kategorie", cls: "wrap", sort: ["category_asc"], render: (r) => esc(catLabel(r.category_key)) },
    { key: "short", label: "Kurzbeschreibung", cls: "desc", render: (r) => hl(shortDesc(r), "description") },
    { key: "tags", label: "Tags", cls: "clip", render: (r) => esc(r.tags || "") },
    { key: "ocr", label: "Text (OCR)", cls: "clip", render: (r) => hl(snippet(r.ocr_text), "text") },
    { key: "os", label: "System", cls: "nowrap", render: (r) => hl(r.os || "", "category") },
    { key: "fqdns", label: "Domains", cls: "clip", render: (r) => hl(r.fqdns || "", "text") },
    { key: "emails", label: "E-Mail", cls: "clip", render: (r) => hl(r.emails || "", "text") },
    { key: "size", label: "Größe", cls: "nowrap", sort: ["size_desc", "size_asc"], render: (r) => fmtBytes(r.byte_size) },
    { key: "dims", label: "Pixel", cls: "nowrap", render: (r) => (r.width ? esc(`${r.width}×${r.height}`) : "") },
    { key: "path", label: "Pfad", cls: "path", render: (r) => esc(r.abs_path || "") },
    { key: "indexed", label: "Indiziert", cls: "wrap", sort: ["indexed_desc"], render: (r) => esc(fmtDate(r.first_indexed_at)) },
    { key: "locations", label: "Orte", cls: "nowrap", render: (r) => esc(r.location_count) },
  ];
  const DEFAULT_COLS = ["thumb", "date", "filename", "category", "short", "size"];

  const settings = Object.assign({ view: "list", cols: DEFAULT_COLS, sort: "date_desc", card: 220, filtersHidden: false, longClosed: [], lang: "both", tagsOpen: false, filterTagsOpen: false },
    safeJSON(localStorage.getItem(LS)));
  const filters = { text: "", without: [], filename: "", from: "", to: "", categories: [], tags: [], macs: [], presentOnly: false, sort: settings.sort };
  let categories = {};
  let meta = {};
  let macs = [];      // je offener Datenbank { id, name, meta, area, version }; mehr als eine nur bei mehreren Macs
  let merged = null;  // Treffer über alle Macs als Bildnummern
  let results = [];
  let total = 0;
  let detailIndex = -1;
  let swapLang = false;   // im Detail vorübergehend die andere Sprache zeigen
  const LANGS = { de: () => T`Deutsch`, en: () => T`Englisch` };
  const langName = (l) => LANGS[l]?.() || l || T`unbekannt`;

  function safeJSON(s) { try { return JSON.parse(s) || {}; } catch { return {}; } }
  function save() { try { localStorage.setItem(LS, JSON.stringify(settings)); } catch { /* privater Modus */ } }

  STVText.apply();

  // ---------- Formatierung ----------
  function esc(s) { return String(s ?? "").replace(/[&<>"']/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }[c])); }
  function fmtDate(iso) {
    if (!iso) return "";
    const d = new Date(iso);
    return isNaN(d) ? iso : d.toLocaleString(STVText.locale, { year: "numeric", month: "2-digit", day: "2-digit", hour: "2-digit", minute: "2-digit" });
  }
  function fmtBytes(n) {
    if (n == null) return "";
    const u = ["B", "KB", "MB", "GB"]; let i = 0; let v = Number(n);
    while (v >= 1024 && i < u.length - 1) { v /= 1024; i++; }
    return `${v.toFixed(i ? 1 : 0)} ${u[i]}`;
  }
  function catLabel(k) { if (!k) return ""; const c = categories[k]; return c ? (STVText.lang === "de" ? c.label_de : c.label_en) : k; }
  function snippet(t) {
    if (!t) return "";
    const flat = t.replace(/\s+/g, " ");
    const tok = STVSearch.tokens(filters.text)[0];
    if (tok && !filters.without.includes("text")) {
      const i = flat.toLowerCase().indexOf(tok.toLowerCase());
      if (i > 40) return "… " + flat.slice(i - 30, i + 160);
    }
    return flat.slice(0, 190);
  }
  /** HTML-escape + Suchwörter markieren, außer in abgewählten Suchbereichen. */
  function hl(s, area) {
    const text = esc(s);
    if (filters.without.includes(area)) return text;
    const toks = STVSearch.tokens(filters.text).filter((t) => t.length >= 2).map((t) => esc(t).replace(/[.*+?^${}()|[\]\\]/g, "\\$&"));
    if (!toks.length) return text;
    return text.replace(new RegExp(`(${toks.join("|")})`, "gi"), "<mark>$1</mark>");
  }

  // ---------- Bilder (Blob-URLs, LRU-begrenzt) ----------
  const urlCache = new Map();
  function previewURL(id, kind) {
    const key = id + ":" + kind;
    if (urlCache.has(key)) { const u = urlCache.get(key); urlCache.delete(key); urlCache.set(key, u); return u; }
    const [n, own] = STVMacs.split(id), r = STVDB.rows("SELECT mime, data FROM preview WHERE image_id = ? AND kind = ?", [own, kind], n)[0];
    if (!r) return null;
    return keepURL(key, new Blob([r.data], { type: r.mime }));
  }
  function keepURL(key, blob) {
    const url = URL.createObjectURL(blob);
    urlCache.set(key, url);
    if (urlCache.size > 1500) { const [k, u] = urlCache.entries().next().value; URL.revokeObjectURL(u); urlCache.delete(k); }
    return url;
  }
  /** Vorschau aus den Paketen auf S3. @returns {Promise<string|null>} null = gibt es nicht */
  async function packURL(id, kind) {
    const [n, own] = STVMacs.split(id), mac = macs[n];
    if (mac?.meta.variant !== "text") return null;
    const row = STVDB.rows("SELECT i.kind, i.position, i.offset, i.length, i.mime, p.name, p.key, b.sha256 FROM pack_item i JOIN pack p ON p.id = i.pack_id JOIN image b ON b.id = i.image_id WHERE i.image_id = ? AND i.kind = ?", [own, kind], n)[0];
    if (!row) return null;
    const from = meta, blob = await STVPacks.load(row, mac.area), key = id + ":" + kind;
    if (from !== meta || macs[n]?.meta !== mac.meta) return null;   // inzwischen ist eine andere Datenbank offen
    return urlCache.get(key) || keepURL(key, blob);
  }
  const io = new IntersectionObserver((entries) => {
    for (const e of entries) {
      if (!e.isIntersecting) continue;
      const img = e.target; io.unobserve(img);
      const u = previewURL(Number(img.dataset.thumb), "thumb");
      if (u) { img.src = u; continue; }
      packURL(Number(img.dataset.thumb), "thumb").then((p) => { if (p) { img.src = p; img.classList.remove("missing"); img.title = ""; } }, (x) => { img.classList.add("missing"); img.title = x.message; });
    }
  }, { rootMargin: "600px" });

  // ---------- Native Hülle (stv.app, sti.app, stv.exe) ----------
  const NATIVE = window.STV_NATIVE && window.webkit?.messageHandlers?.stv ? window.STV_NATIVE : null;
  const TOUCH = matchMedia("(pointer: coarse)").matches;
  const WINDOWS = NATIVE?.platform === "windows";
  const revealLabel = () => (WINDOWS ? T`Im Explorer zeigen` : T`Im Finder zeigen`);
  /** Befehl an die Hülle; Fehler der Hülle werden geworfen. */
  async function native(cmd, args = {}) {
    const r = await window.webkit.messageHandlers.stv.postMessage({ cmd, ...args });
    if (r?.error) throw new Error(r.error);
    return r || {};
  }
  /** Quellordner, wie ihn die Hülle zugeordnet speichert. Haben zwei Macs denselben Pfad, bekommt der weitere den Namen seines Macs dazu. */
  function rootNames() {
    const seen = new Set();
    return macs.map((m, n) => new Map(STVDB.rows("SELECT DISTINCT source_root AS root FROM file_location", [], n).map(({ root }) => {
      const label = seen.has(root) ? `${root} (${m.name})` : root;
      seen.add(root); return [root, label];
    })));
  }
  /** Ohne `id` alle Bilder; dasselbe Bild von mehreren Macs einmal mit allen Orten. */
  function filesFor(id = null) {
    const byId = new Map(), names = rootNames(), one = id === null ? null : STVDB.rows("SELECT sha256 FROM image WHERE id = ?", [STVMacs.split(id)[1]], STVMacs.split(id)[0])[0].sha256;
    const where = one ? "WHERE i.sha256 = ?" : "", params = one ? [one] : [];
    for (let n = 0; n < macs.length; n++) for (const r of STVDB.rows(`SELECT i.id, i.sha256, i.byte_size, f.source_root, f.rel_path FROM image i JOIN file_location f ON f.image_id = i.id ${where} ORDER BY i.id, f.is_current DESC, f.last_seen_at DESC`, params, n)) {
      if (!byId.has(r.sha256)) byId.set(r.sha256, { sha256: r.sha256, size: Number(r.byte_size), places: [] });
      byId.get(r.sha256).places.push([names[n].get(r.source_root), r.rel_path]);
    }
    return [...byId.values()];
  }

  /** Original im Standardprogramm öffnen (`open`) oder im Finder zeigen (`reveal`). */
  async function openOriginal(id, cmd) {
    const note = $("#d-file-note"), buttons = document.querySelectorAll(".d-file button");
    const say = (text, error = false) => { note.textContent = text; note.className = error ? "error" : "muted"; };
    buttons.forEach((b) => (b.disabled = true)); say(T`Suche Original …`);
    try {
      const r = await native(cmd, { file: filesFor(id)[0] });
      if (r.status === "ok") say(r.path);
      else if (r.status === "changed") say(T`Die Datei wurde seit der Indizierung verändert${cmd === "open" ? T` und wird nicht geöffnet. „${revealLabel()}“ geht weiterhin` : ""}: ${r.path}`, true);
      else if (r.status === "missing") { say(T`Am zugeordneten Ort nicht gefunden. Ein erneuter Abgleich findet auch verschobene Dateien.`, true); note.insertAdjacentHTML("beforeend", ` <button id="d-rescan">${T`Abgleichen …`}</button>`); $("#d-rescan").onclick = () => origins.show(); }
      else { say(""); origins.show(T`Noch ist nicht bekannt, wo die Originale auf diesem Gerät liegen.`); }
    } catch (e) { say(e.message, true); } finally { buttons.forEach((b) => (b.disabled = false)); }
  }

  const origins = (() => {
    let running = false;
    const note = (text, error = false) => { $("#or-note").textContent = text; $("#or-note").className = error ? "error" : ""; };
    async function roots() {
      const { folders } = await native("folders");
      const names = rootNames(), list = macs.flatMap((_, i) => STVDB.rows("SELECT source_root AS root, count(DISTINCT image_id) AS n FROM file_location GROUP BY 1", [], i).map((r) => ({ root: names[i].get(r.root), n: r.n }))).sort((a, b) => b.n - a.n);
      $("#or-roots").innerHTML = `<tr><th>${T`Laut Datenbank`}</th><th>${T`Auf diesem Gerät`}</th></tr>` + list.map((r) => `<tr><td>${esc(r.root)} <span class="muted">(${r.n})</span></td><td>${folders[r.root] ? esc(folders[r.root]) : `<span class="muted">${T`noch nicht zugeordnet`}</span>`}</td></tr>`).join("");
    }
    function busy(on) {
      running = on;
      $("#or-progress").hidden = !on; $("#or-progress").removeAttribute("value");
      $("#or-cancel").hidden = !on; $("#or-pick").disabled = on; $("#or-close").disabled = on;
    }
    async function pick() {
      try {
        const p = await native("pickFolder");
        if (!p.folder) return;
        busy(true); note(T`Lese den Ordner …`);
        const r = await native("scan", { folder: p.folder, files: filesFor() });
        if (r.cancelled) return note(T`Angehalten, nichts geändert.`);
        const n = (x) => x.toLocaleString(STVText.locale);
        const parts = [T`${n(r.inPlace)} von ${n(r.total)} Bildern am erwarteten Ort`, T`${n(r.moved)} an anderer Stelle gefunden`, T`${n(r.missing)} fehlen`];
        if (r.onlineOnly) parts.push(T`${n(r.onlineOnly)} davon nur in der Cloud, werden erst beim Öffnen geladen`);
        note((r.inPlace + r.moved ? "" : T`In diesem Ordner liegt keines der Bilder. `) + parts.join(" · "), !(r.inPlace + r.moved));
        await roots();
      } catch (e) { note(e.message, true); } finally { busy(false); }
    }
    $("#or-pick").onclick = pick;
    $("#or-cancel").onclick = () => native("cancelScan");
    $("#or-close").onclick = () => $("#origins").close();
    $("#origins").addEventListener("cancel", (e) => { if (running) e.preventDefault(); });
    $("#origins-btn").onclick = () => origins.show();
    return {
      async show(text = "") { note(text); if (!$("#origins").open) $("#origins").showModal(); try { await roots(); } catch (e) { note(e.message, true); } },
      progress(done, all) { if (!running) return; if (all) { $("#or-progress").max = all; $("#or-progress").value = done; note(T`Vergleiche ${done.toLocaleString(STVText.locale)} von ${all.toLocaleString(STVText.locale)} …`); } else note(T`Lese den Ordner … ${done.toLocaleString(STVText.locale)} Dateien`); },
    };
  })();

  // ---------- Laden ----------
  let encrypted = false;
  let sessionPassword = null;   // nur im Speicher, damit voll/lite nacheinander ohne erneute Eingabe aufgehen
  let unlockRun = 0;
  const macPasswords = new Map();

  /** Fragt das Passwort ab, bis es passt. Liefert die entschlüsselten Bytes oder null bei Abbruch. */
  async function unlock(bytes, name, shell = true, saved = false, mac = null) {
    const run = ++unlockRun;
    // Weitere Macs: Ein anderes Passwort gilt nur für deren Datenbank.
    const accept = (p) => { if (mac) macPasswords.set(mac, p); else sessionPassword = p; };
    if (macPasswords.has(mac)) { try { return await STVCrypt.decrypt(bytes, macPasswords.get(mac)); } catch (e) { if (!e.wrongPassword) throw e; } }
    if (sessionPassword) { try { return await STVCrypt.decrypt(bytes, sessionPassword); } catch (e) { if (!e.wrongPassword) throw e; } }
    const dlg = $("#pw"), input = $("#pw-input"), err = $("#pw-error"), bar = $("#pw-progress"), keep = $("#pw-keep");
    let hint = "";
    const vault = shell && NATIVE?.password;   // der Schlüsselbund-Eintrag der Hülle gilt nur für deren eigene Datenbank
    if (vault) {
        const { password } = await native("password").catch((e) => { hint = e.message; return {}; });
        if (password) {
          try { const plain = await STVCrypt.decrypt(bytes, password); accept(password); return plain; } catch (e) { if (!e.wrongPassword) throw e; hint = T`Das gespeicherte Passwort passt nicht mehr.`; }
        }
    }
    const bio = saved && !!await STVUnlock.stored();   // Face ID/Fingerabdruck gilt nur für die gemerkte Datenbank
    if (run !== unlockRun) return null;
    $("#pw-bio-row").hidden = !bio;
    $("#pw-keep-row").hidden = !vault; keep.checked = !!hint; keep.disabled = false;
    $("#pw-name").textContent = name;
    input.value = ""; err.textContent = hint; err.hidden = !hint; bar.hidden = true;
    for (const id of ["#pw-input", "#pw-ok", "#pw-cancel", "#pw-show", "#pw-bio"]) $(id).disabled = false;
    if (!dlg.open) dlg.showModal();
    (bio ? $("#pw-bio") : input).focus();
    return new Promise((resolve, reject) => {
      let busy = false;
      const finish = (f, v) => { dlg.close(); input.value = ""; f(v); };
      $("#pw-cancel").onclick = () => finish(resolve, null);
      dlg.oncancel = (e) => { e.preventDefault(); if (!busy) finish(resolve, null); };
      const attempt = async (byDevice) => {
        if (busy || run !== unlockRun) return;
        busy = true; err.hidden = true; bar.hidden = false; bar.value = 0;
        for (const id of ["#pw-input", "#pw-ok", "#pw-cancel", "#pw-bio"]) $(id).disabled = true;
        let typeIt = !byDevice;
        try {
          const password = byDevice ? await STVUnlock.open() : input.value;
          typeIt = true;
          const plain = await STVCrypt.decrypt(bytes, password, (x) => { bar.value = x; });
          accept(password);
          if (vault && keep.checked) await native("rememberPassword", { password }).catch((e) => { $("#load-error").textContent = e.message; $("#load-error").hidden = false; });
          finish(resolve, plain);
        } catch (x) {
          if (!x.wrongPassword && typeIt) return finish(reject, x);
          if (byDevice && (x.wrongPassword || x.stale)) { $("#pw-bio-row").hidden = true; await STVUnlock.forget().catch(() => {}); typeIt = true; }
          err.textContent = byDevice && x.wrongPassword ? T`Das hinterlegte Passwort passt nicht mehr. Bitte das neue eingeben.` : x.message; err.hidden = false;
        } finally {
          busy = false; bar.hidden = true;
          for (const id of ["#pw-input", "#pw-ok", "#pw-cancel", "#pw-bio"]) $(id).disabled = false;
          if (dlg.open) { if (typeIt) { input.focus(); input.select(); } else $("#pw-bio").focus(); }
        }
      };
      $("#pw-form").onsubmit = (e) => { e.preventDefault(); attempt(false); };
      $("#pw-bio").onclick = () => attempt(true);
    });
  }

  /** `keep`: neue Fassung derselben Datenbank, Suche und Filter bleiben stehen. `source`: Verbindung zu S3, sonst null. @returns {Promise<boolean>} geöffnet? */
  async function loadBytes(bytes, name, { keep = false, source = null, newerThan = null, shell = false, saved = false } = {}) {
    const err = $("#load-error"); err.hidden = true;
    const before = $("#count").textContent;
    keep = keep && STVDB.isOpen();
    $("#count").textContent = T`Lade Datenbank …`;
    let sealed = false;
    loadProblem = "";
    try {
      // sti legt auf S3 nie Klartext ab. Eine unverschlüsselte Datei stammt also nicht von sti und könnte untergeschoben sein.
      if (source && !STVCrypt.isEncrypted(bytes)) throw new Error(T`Der Speicher liefert eine unverschlüsselte Datenbank. Sie stammt nicht von sti und wird nicht geöffnet.`);
      if (STVCrypt.isEncrypted(bytes)) {
        bytes = await unlock(bytes, name, !source, saved);
        if (!bytes) { $("#count").textContent = before; return false; }
        sealed = true;
      }
      bytes = await STVCrypt.unzip(bytes);
      meta = await STVDB.open(bytes, (m) => {
        if (isOlder(m, newerThan)) throw new Error(T`Der Speicher liefert eine ältere Fassung (${fmtDate(m.published_at)}) als die schon bekannte (${fmtDate(newerThan.at)}).`);
      });
    } catch (e) {
      loadProblem = e.message;
      err.textContent = e.message; err.hidden = false;
      // Ist noch eine Datenbank offen, bleibt sie sichtbar; die Meldung erscheint dann in der Trefferzeile.
      $("#count").textContent = STVDB.isOpen() ? T`Nicht geladen: ${e.message}` : "";
      if (!STVDB.isOpen()) { $("#dropzone").hidden = false; $("#results").hidden = true; }
      return false;
    }
    if (!source) remote.leave();
    if (!keep) { STVDB.dropOthers(); macs = []; noteMacs([]); }
    macs[0] = { ...macs[0], id: meta.mac_id || "", name: macName(meta, name), meta, area: "" };
    encrypted = sealed;
    if ($("#detail").open) $("#detail").close();
    detailIndex = -1;
    const kept = { categories: filters.categories, tags: filters.tags, macs: filters.macs };
    for (const u of urlCache.values()) URL.revokeObjectURL(u);
    urlCache.clear();
    readCategories();
    filters.categories = []; filters.tags = []; filters.macs = [];
    if (keep) Object.assign(filters, kept);
    document.querySelectorAll("input, select, button").forEach((el) => (el.disabled = false)); showAreas();
    $("#origins-row").hidden = !NATIVE;
    $("#dropzone").hidden = true; $("#results").hidden = false;
    buildMacFilter(); buildCategoryFilter(); buildTagFilter(); dbInfo(name, bytes.byteLength);
    document.title = `stv – ${name}`;
    search();
    if (shell && NATIVE?.remote) checkSeen();
    return true;
  }

  // ---------- Weitere Macs ----------
  const macName = (m, fallback) => m.mac_name || fallback || T`ohne Namen`;
  function readCategories() {
    const all = macs.length ? macs.flatMap((_, n) => STVDB.rows("SELECT key, label_de, label_en FROM category ORDER BY sort_order", [], n)) : [];
    categories = Object.fromEntries(all.reverse().map((c) => [c.key, c]));
  }
  function noteMacs(notes) { $("#macs-note").textContent = notes.join(" "); $("#macs-note").hidden = !notes.length; }

  /**
   * Öffnet die Datenbank eines weiteren Macs neben der schon offenen. Fehler werden geworfen, das Vorhandene bleibt.
   * `id`: erwartete Kennung (aus macs.json), leer bei selbst gewählten Dateien. @returns {Promise<boolean>} false = Passwort nicht eingegeben
   */
  async function addMac(bytes, { id = "", name = "", source = null, area = "", version = null, newerThan = null } = {}) {
    if (source && !STVCrypt.isEncrypted(bytes)) throw new Error(T`Der Speicher liefert eine unverschlüsselte Datenbank. Sie stammt nicht von sti und wird nicht geöffnet.`);
    const from = meta;
    if (STVCrypt.isEncrypted(bytes)) { bytes = await unlock(bytes, name || T`Datenbank eines weiteren Macs`, false, false, id || name); if (!bytes) return false; }
    bytes = await STVCrypt.unzip(bytes);
    if (from !== meta) return false;   // inzwischen ist eine andere Datenbank offen
    const at = id ? macs.findIndex((m, n) => n && m.id === id) : -1;
    const [n, m] = await STVDB.add(bytes, (m) => {
      if (id && m.mac_id !== id) throw new Error(T`Die Datenbank gehört zu einem anderen Mac als angegeben.`);
      if (macs.some((x, k) => k !== at && (m.mac_id ? x.id === m.mac_id : x.meta.db_uuid === m.db_uuid))) throw new Error(T`Diese Datenbank ist schon geöffnet.`);
      if (isOlder(m, newerThan)) throw new Error(T`Der Speicher liefert eine ältere Fassung (${fmtDate(m.published_at)}) als die schon bekannte (${fmtDate(newerThan.at)}).`);
    }, Math.max(at, 0));
    macs[n] = { id: m.mac_id || "", name: macName(m, name), meta: m, area, version };
    for (const [k, u] of urlCache) if (STVMacs.split(k.split(":")[0])[0] === n) { URL.revokeObjectURL(u); urlCache.delete(k); }
    return true;
  }
  /** Nach dem Öffnen weiterer Datenbanken Filter und Treffer neu aufbauen; eine offene Einzelansicht wird dabei nicht gestört. */
  function macsChanged() {
    const go = () => { readCategories(); buildMacFilter(); buildCategoryFilter(); buildTagFilter(); dbInfo(...infoArgs); search(); };
    if ($("#detail").open) $("#detail").addEventListener("close", go, { once: true }); else go();
  }

  /** Mehrere selbst gewählte Dateien */
  async function openFiles(files) {
    files = [...files]; if (!files.length) return;
    if (!await loadBytes(new Uint8Array(await files[0].arrayBuffer()), files[0].name)) return;
    const notes = [];
    for (const f of files.slice(1)) {
      try { if (!await addMac(new Uint8Array(await f.arrayBuffer()), { name: f.name })) notes.push(T`Nicht geöffnet: ${f.name}.`); }
      catch (e) { notes.push(T`Nicht geöffnet: ${f.name} (${e.message})`); }
    }
    if (files.length > 1) macsChanged();
    noteMacs(notes);
  }

  /** Weitere Macs aus der nativen Hülle; sie hat deren Datenbanken schon neben der ersten gefunden. */
  async function openShellMacs(url) {
    let list;
    try { const r = await fetch(url + "/macs"); if (!r.ok) return; list = await r.json(); } catch { return; }   // ältere Hülle oder nur ein Mac
    const from = meta, notes = [...(list.notes || [])];
    if (list.root && list.root !== meta.mac_id) notes.push(T`Achtung: Die Hauptdatenbank gehört zu einem anderen Mac als in der Liste der Macs angegeben.`);
    let any = false;
    for (const id of (list.macs || []).filter(STVMacs.isID)) {
      try {
        const r = await fetch(url + "/" + id);
        if (!r.ok) throw new Error("Status " + r.status);
        const bytes = new Uint8Array(await r.arrayBuffer());
        if (from !== meta) return;
        if (await addMac(bytes, { id })) { any = true; if (NATIVE?.remote) checkSeen(macs.find((m, n) => n && m.id === id).meta, (t) => notes.push(t)); } else throw new Error(T`Passwort nicht eingegeben.`);
      } catch (e) { notes.push(T`Ein weiterer Mac fehlt in der Suche: ${e.message}`); }
    }
    if (from !== meta) return;
    if (any) macsChanged();
    noteMacs(notes);
  }

  // ---------- Untergeschobene ältere Fassungen erkennen ----------
  let loadProblem = "";
  /** Kennung und Zeitpunkt der offenen veröffentlichten Datenbank. */
  const edition = (m = meta) => m.published_at && m.db_uuid ? { uuid: m.db_uuid, at: m.published_at } : null;
  /** Zeitstempel sind ISO-8601 in UTC, also als Text vergleichbar. */
  function isOlder(m, seen) { return !!seen && m.db_uuid === seen.uuid && String(m.published_at) < seen.at; }
  /** Nur für die Kopie vom WebDAV-Server in stv.app: gemerkt werden Kennung und Zeitpunkt, keine Inhalte. */
  function checkSeen(m = meta, warn = remote.warn) {
    const KEY = "stv.seen.v1", all = safeJSON(localStorage.getItem(KEY)), now = edition(m);
    if (!now) return;
    const at = all[now.uuid];
    if (isOlder(m, at && { uuid: now.uuid, at })) return warn(T`Achtung: Der Server liefert eine ältere Fassung (${fmtDate(now.at)}) als die zuletzt gesehene (${fmtDate(at)}).`);
    try { localStorage.setItem(KEY, JSON.stringify({ ...all, [now.uuid]: now.at })); } catch { /* ohne Speicher keine Warnung über Neustarts hinweg */ }
  }

  // ---------- S3-Speicher ----------
  const remote = (() => {
    const FILE = "screentool-text.sqlite.gz.enc", EVERY = 300_000;
    let conn = null, version = null, kept = false, asked = 0, blocked = false, busy = false, saved = null, keptWith = null;   // keptWith: Passwort, mit dem die gemerkte Fassung verschlüsselt ist
    const field = (n) => $("#s3-" + n), FIELDS = { endpoint: "endpoint", bucket: "bucket", prefix: "prefix", region: "region", keyId: "key", secret: "secret" };
    const label = (c) => c.bucket + (c.prefix ? "/" + c.prefix : "");

    function say(text, { fresh = false } = {}) {
      $("#remote").hidden = false; $("#remote").classList.toggle("new", fresh);
      $("#remote-text").textContent = text; $("#remote-load").hidden = !fresh;
    }
    /** Eine andere Datenbank wurde geöffnet. */
    function leave() { conn = version = null; rest = []; skipped.clear(); STVPacks.use(null); $("#remote").hidden = true; $("#unlock-offer").hidden = true; }

    function enter(c, v, k) {
      conn = c; version = v; kept = k; blocked = false; asked = Date.now();
      STVPacks.use(c, k);
      say(T`S3: ${label(c)} · aktuell`);
    }

    /** Hinweis ohne S3-Verbindung, z. B. zur Kopie vom WebDAV-Server. */
    function warn(text) { say(text); }

    let rest = [];   // Fassungen der weiteren Macs: { id, sealed (nur wenn gemerkt), version, seen }
    const skipped = new Map();   // Kennung → { version, note }: nicht geöffnet, erst bei neuer Fassung oder neuem Verbinden wieder versuchen
    const inside = (c, id) => ({ ...c, prefix: (c.prefix ? c.prefix + "/" : "") + STVMacs.area(id) });
    const keepRest = () => rest.filter((x) => x.sealed);

    /**
     * Lädt die Datenbanken der weiteren Macs, soweit neu. Was nicht geht, steht als Hinweis da; der Rest bleibt nutzbar.
     * `peek`: nur nachsehen und auf Neues hinweisen, damit die Trefferliste nicht von selbst springt.
     */
    async function loadOthers(c, peek = false) {
      const notes = [], from = meta;
      let list = { root: "", macs: [] }, changed = false, fresh = false;
      try { list = STVMacs.parse((await STVS3.get(c, STVMacs.FILE)).bytes); }
      catch (x) { if (![403, 404].includes(x.status)) notes.push(x.offline ? T`Weitere Macs konnten nicht geprüft werden (keine Verbindung).` : x.message); }   // 403: S3 meldet Fehlendes ohne Recht zum Auflisten so
      if (list.root && list.root !== meta.mac_id) notes.push(T`Achtung: Die Hauptdatenbank gehört zu einem anderen Mac als in der Liste der Macs angegeben.`);
      for (const id of list.macs.filter((x) => x !== macs[0]?.id)) {
        const n = macs.findIndex((m, k) => k && m.id === id), at = inside(c, id);
        let v = null;
        try {
          const h = await STVS3.head(at, FILE);
          if (!h) { notes.push(T`Ein weiterer Mac hat noch nichts veröffentlicht oder wurde entfernt.`); continue; }
          v = h.version;
          if (n > 0 && macs[n].version === v) continue;
          if (peek) { if (skipped.get(id)?.version === v) notes.push(skipped.get(id).note); else fresh = true; continue; }
          const r = await STVS3.get(at, FILE), known = rest.find((x) => x.id === id);
          if (from !== meta || c !== conn) return;
          if (!await addMac(r.bytes, { id, source: at, area: STVMacs.area(id), version: r.version, newerThan: known?.seen })) throw new Error(T`Passwort nicht eingegeben.`);
          const m = macs.find((x, k) => k && x.id === id).meta;
          rest = rest.filter((x) => x.id !== id).concat({ id, sealed: kept ? r.bytes : null, version: r.version, seen: { uuid: m.db_uuid, at: m.published_at } });
          skipped.delete(id); changed = true;
        } catch (x) {
          const note = T`Ein weiterer Mac fehlt in der Suche oder ist nicht aktuell: ${x.message}`;
          notes.push(note); if (v) skipped.set(id, { version: v, note });
        }
      }
      if (from !== meta || c !== conn) return;
      const gone = macs.slice(1).filter((m) => m.id && !list.macs.includes(m.id));
      if (gone.length && !notes.length) notes.push(T`Nicht mehr in der Liste der Macs: ${gone.map((m) => m.name).join(", ")}. Angezeigt wird die letzte geladene Fassung.`);
      if (fresh) say(T`Im S3-Speicher liegt eine neue Fassung. Suche und Filter bleiben erhalten.`, { fresh: true });
      if (changed) { macsChanged(); if (kept) await STVCache.set({ others: keepRest() }).catch((x) => notes.push(T`Weitere Macs konnten nicht gemerkt werden (${x.message || x.name}).`)); }
      noteMacs(notes);
    }
    /** Gemerkte Fassungen der weiteren Macs öffnen, auch ohne Netz. */
    async function openRest() {
      rest = await STVCache.get("others").catch(() => null) || [];
      const notes = [];
      for (const x of rest) {
        try { if (!await addMac(x.sealed, { id: x.id, source: true, area: STVMacs.area(x.id), version: x.version })) throw new Error(T`Passwort nicht eingegeben.`); }
        catch (e) { notes.push(T`Ein weiterer Mac fehlt in der Suche: ${e.message}`); }
      }
      if (macs.length > 1) macsChanged();
      noteMacs(notes);
    }

    async function remember(c, sealed, v) {
      const secret = await STVCrypt.encrypt(new TextEncoder().encode(JSON.stringify(c)), sessionPassword);
      await STVCache.set({ connection: { sealed: secret, label: label(c) }, database: { sealed, version: v, seen: edition() }, others: keepRest() });
      if (keptWith !== sessionPassword) await STVUnlock.forget().catch(() => {});   // hinterlegt wäre ein altes Passwort
      keptWith = sessionPassword;
      navigator.storage?.persist?.().catch(() => {});
    }

    async function download(c, bar) {
      bar.hidden = false; bar.value = 0;
      try { return await STVS3.get(c, FILE, { progress: (x) => { bar.value = x; } }); }
      catch (e) { throw e.status === 404 && e.code !== "NoSuchBucket" ? new Error(T`In diesem Ordner liegt keine Datenbank von sti. Bitte Bucket und Ordner prüfen.`) : e; }
      finally { bar.hidden = true; }
    }

    async function connect(e) {
      e.preventDefault();
      if (busy) return;
      const err = $("#s3-error"); err.hidden = true;
      busy = true; $("#s3-ok").disabled = true;
      try {
        const c = STVS3.normalize(Object.fromEntries(Object.entries(FIELDS).map(([k, id]) => [k, field(id).value])));
        const r = await download(c, $("#s3-progress")), keep = $("#s3-keep").checked;
        $("#s3").close();
        let known = conn && label(conn) === label(c) ? edition() : null;
        if (!known && saved?.label === label(c)) known = (await STVCache.get("database").catch(() => null))?.seen || null;
        // Weitere Macs nur vom selben Ziel übernehmen; ihre bekannte Fassung schützt vor untergeschobenen älteren.
        const others = conn && label(conn) === label(c) ? rest : saved?.label === label(c) ? await STVCache.get("others").catch(() => null) || [] : [];
        if (!await loadBytes(r.bytes, label(c), { source: c })) return;
        rest = others; skipped.clear();
        enter(c, r.version, keep);
        const old = isOlder(meta, known);
        if (old) say(T`S3: Achtung, der Speicher liefert eine ältere Fassung (${fmtDate(meta.published_at)}) als die schon bekannte (${fmtDate(known.at)}).`);
        field("secret").value = "";
        if (keep && !old) {   // die neuere gemerkte Fassung nicht überschreiben
          try { await remember(c, r.bytes, r.version); saved = { label: label(c) }; offerUnlock(); }
          catch (x) { kept = false; STVPacks.use(c); say(T`S3: ${label(c)} · konnte nicht gemerkt werden (${x.message || x.name})`); }
        }
        await loadOthers(c);
      } catch (x) { err.textContent = x.message; err.hidden = false; } finally { busy = false; $("#s3-ok").disabled = false; }
    }

    /** Gemerkte Datenbank öffnen: sofort durchsuchbar, auch ohne Netz; danach nach einer neuen Fassung sehen. */
    async function openSaved() {
      if (busy) return;
      busy = true;
      try {
        const [d, c] = [await STVCache.get("database"), await STVCache.get("connection")];
        if (!d || !c) return;
        if (!await loadBytes(d.sealed, c.label, { source: c, saved: true })) return;
        leave(); version = d.version; say(T`S3: ${c.label} · gespeicherte Fassung`);
        STVPacks.use(null, true);
        const plain = JSON.parse(new TextDecoder().decode(await STVCrypt.decrypt(c.sealed, sessionPassword)));
        enter(STVS3.normalize(plain), d.version, true);
        keptWith = sessionPassword; offerUnlock();
        retryImages();
        await openRest();
        say(T`S3: ${c.label} · gespeicherte Fassung, suche nach einer neuen …`);
      } catch (x) { say(T`S3: Zugang nicht lesbar (${x.message}). Bitte neu verbinden.`); return; } finally { busy = false; }
      await check(true);
    }

    async function check(now = false) {
      if (!conn || busy || blocked && !now || !now && Date.now() - asked < 60_000) return;
      asked = Date.now();
      const c = conn;
      try {
        const h = await STVS3.head(c, FILE);
        if (c !== conn || busy) return;
        STVPacks.resume(); retryImages();
        if (!h) say(T`S3: ${label(c)} · dort liegt keine Datenbank mehr, angezeigt wird die geladene Fassung`);
        else if (h.version !== version) say(T`Im S3-Speicher liegt eine neue Fassung. Suche und Filter bleiben erhalten.`, { fresh: true });
        else { say(T`S3: ${label(c)} · aktuell`); busy = true; try { await loadOthers(c, true); } finally { busy = false; } }
      } catch (x) {
        if (c !== conn) return;
        if (x.status === 403) blocked = true;   // nicht weiter anklopfen; „S3-Speicher …“ verbindet neu
        say(T`S3: ${x.message} Angezeigt wird die geladene Fassung vom ${fmtDate(meta.published_at)}.`);
      }
    }

    async function update() {
      if (!conn || busy) return;
      busy = true; $("#remote-load").disabled = true;
      const c = conn;
      try {
        const r = await download(c, $("#remote-progress"));
        if (c !== conn) return;
        if (!await loadBytes(r.bytes, label(c), { keep: true, source: c, newerThan: edition() })) {
          if (loadProblem) say(T`S3: ${loadProblem} Angezeigt wird die bisherige Fassung.`, { fresh: true });
          return;
        }
        enter(c, r.version, kept);
        // Zugang mitschreiben: Das Datenbank-Passwort kann sich geändert haben.
        if (kept) await remember(c, r.bytes, r.version).catch((x) => say(T`S3: ${label(c)} · aktuell, aber nicht gespeichert (${x.message || x.name})`));
        await loadOthers(c);
      } catch (x) { say(T`S3: ${x.message} Angezeigt wird die bisherige Fassung.`, { fresh: true }); } finally { busy = false; $("#remote-load").disabled = false; }
    }

    function retryImages() { document.querySelectorAll("img[data-thumb]:not([src])").forEach((i) => { io.unobserve(i); io.observe(i); }); }

    // ---------- Face ID oder Fingerabdruck (nur Web-App, ADR 0009) ----------
    const NO = "stv.unlock.no";
    const declined = () => { try { return !!localStorage.getItem(NO); } catch { return false; } };
    async function offerUnlock() {
      if (declined() || !await STVUnlock.possible() || await STVUnlock.stored() || !kept) return;
      $("#unlock-text").textContent = T`Beim nächsten Mal mit Face ID oder Fingerabdruck öffnen?`;
      $("#unlock-go").hidden = false; $("#unlock-offer").hidden = false;
    }
    async function setupUnlock(note, button) {
      button.disabled = true;
      try { await STVUnlock.setup(keptWith); note.textContent = T`Eingerichtet. Das Passwort gilt weiterhin, bitte gut aufbewahren.`; note.classList.remove("error"); return true; }
      catch (x) { note.textContent = x.message; note.classList.toggle("error", !x.again); return false; }
      finally { button.disabled = false; }
    }
    $("#unlock-go").onclick = async () => { if (await setupUnlock($("#unlock-text"), $("#unlock-go"))) { $("#unlock-go").hidden = true; setTimeout(() => { $("#unlock-offer").hidden = true; }, 6000); } };
    $("#unlock-no").onclick = () => { $("#unlock-offer").hidden = true; try { localStorage.setItem(NO, "1"); } catch { /* fragt dann wieder */ } };
    async function showUnlock(note = null) {
      const box = $("#s3-unlock"), text = $("#s3-unlock-text"), b = $("#s3-unlock-btn"), on = !!saved && !!await STVUnlock.stored();
      box.hidden = !on && !(kept && keptWith && await STVUnlock.possible());
      if (note === null) { text.classList.remove("error"); text.textContent = on ? T`Eingerichtet. Beim Öffnen genügt Face ID, Fingerabdruck oder der Gerätecode.` : T`Öffnet die gemerkte Datenbank ohne Passwort. Das Passwort liegt dann verschlüsselt auf diesem Gerät, den Schlüssel dazu gibt nur dein Gerät frei.`; }
      b.textContent = on ? T`Ausschalten` : T`Einrichten`;
      b.onclick = async () => {
        if (on) { try { await STVUnlock.forget(); } catch (x) { text.textContent = T`Löschen fehlgeschlagen: ${x.message || x.name}`; return; } return showUnlock(); }
        if (await setupUnlock(text, b)) $("#unlock-offer").hidden = true;
        await showUnlock(text.textContent);
      };
    }

    function show() {
      const c = conn;
      showUnlock();
      if (c) for (const [k, id] of Object.entries(FIELDS)) field(id).value = c[k];
      $("#s3-now").hidden = !(c || saved); $("#s3-now").textContent = c ? T`Verbunden mit ${label(c)}.` : saved ? T`Auf diesem Gerät gemerkt: ${saved.label}` : "";
      $("#s3-forget").hidden = !saved; $("#s3-keep").checked = !!saved && kept; $("#s3-error").hidden = true;
      $("#s3").showModal();
      if (TOUCH) $("#s3-title").focus();   // sonst verdeckt die Bildschirmtastatur sofort das halbe Formular
    }
    async function forget() {
      try { await STVUnlock.forget(); await STVCache.clear(); saved = null; kept = false; keptWith = null; $("#s3-unlock").hidden = $("#unlock-offer").hidden = true; if (conn) STVPacks.use(conn); $("#s3-saved").hidden = true; $("#s3-forget").hidden = true; $("#s3-keep").checked = false; $("#s3-now").hidden = false; $("#s3-now").textContent = T`Auf diesem Gerät ist nichts mehr gespeichert.`; }
      catch (x) { $("#s3-error").textContent = T`Löschen fehlgeschlagen: ${x.message || x.name}`; $("#s3-error").hidden = false; }
    }

    $("#s3-form").onsubmit = connect;
    $("#s3-cancel").onclick = () => { if (!busy) $("#s3").close(); };
    $("#s3").oncancel = (e) => { if (busy) e.preventDefault(); };
    $("#s3").addEventListener("close", () => { if (!busy) field("secret").value = ""; });
    $("#s3-forget").onclick = forget; $("#s3-btn").onclick = show; $("#s3-start").onclick = show; $("#s3-saved").onclick = openSaved;
    $("#remote-load").onclick = update;
    setInterval(check, EVERY);
    window.addEventListener("online", () => check(true)); window.addEventListener("focus", () => check());
    document.addEventListener("visibilitychange", () => { if (!document.hidden) check(); });

    /** Beim Start: Ist etwas gemerkt, gleich nach dem Passwort fragen. */
    async function start(ask) {
      try { saved = await STVCache.get("connection") || null; } catch { $("#s3-keep").disabled = true; $("#s3-keep").parentElement.title = T`Dieser Browser erlaubt hier keinen Speicher`; return; }
      $("#s3-saved").hidden = !saved;
      if (saved && ask) await openSaved();
    }
    return { leave, start, check, warn };
  })();

  let infoArgs = null;
  function dbInfo(name, size) {
    infoArgs = [name, size];
    const n = macs.length > 1 ? new Set(macs.flatMap((_, i) => STVDB.rows("SELECT sha256 FROM image", [], i).map((r) => r.sha256))).size : STVDB.value("SELECT count(*) FROM image");
    const lite = meta.variant === "lite";
    $("#dbinfo").innerHTML = `<b>${esc(name)}</b><br>${T`${n} Screenshots`} · ${fmtBytes(size)}${lite ? T` · lite (nur Thumbnails)` : ""}${meta.variant === "text" ? T` · Vorschauen nach Bedarf` : ""}${encrypted ? T` · verschlüsselt` : ""}<br>
      Schema v${esc(meta.schema_version)}${meta.upgradedFrom ? T` (Datei: v${esc(meta.upgradedFrom)}, zur Anzeige angepasst)` : ""} · ${T`veröffentlicht ${esc(fmtDate(meta.published_at || meta.updated_at))}`}`
      + (macs.length > 1 ? macs.map((m, i) => `<br><b>${esc(m.name)}</b>: ${T`${STVDB.value("SELECT count(*) FROM image", [], i)} Screenshots`} · ${esc(fmtDate(m.meta.published_at || m.meta.updated_at))}`).join("") : "");
  }

  function buildMacFilter() {
    const box = $("#f-macs");
    $("#f-macs-box").hidden = macs.length < 2;
    box.innerHTML = macs.length < 2 ? "" : macs.map((m, n) => `<label><input type="checkbox" value="${n}"> ${esc(m.name)}<span class="n">${STVDB.value("SELECT count(*) FROM image", [], n)}</span></label>`).join("");
    filters.macs = filters.macs.filter((n) => n < macs.length);
    box.querySelectorAll("input").forEach((i) => (i.checked = filters.macs.includes(Number(i.value))));
    box.onchange = () => { filters.macs = [...box.querySelectorAll("input:checked")].map((i) => Number(i.value)); search(); };
  }

  /** Bilder je Kategorie; dasselbe Bild auf mehreren Macs zählt je Kategorie einmal. */
  function categoryCounts() {
    if (macs.length < 2) return STVDB.rows("SELECT coalesce(category_key, '') AS k, count(*) AS n FROM v_image GROUP BY 1 ORDER BY n DESC");
    const by = new Map();
    macs.forEach((_, n) => { for (const r of STVDB.rows("SELECT coalesce(category_key, '') AS k, sha256 FROM v_image", [], n)) { if (!by.has(r.k)) by.set(r.k, new Set()); by.get(r.k).add(r.sha256); } });
    return [...by].map(([k, s]) => ({ k, n: s.size })).sort((a, b) => b.n - a.n);
  }

  function buildCategoryFilter() {
    const counts = categoryCounts();
    const box = $("#f-categories");
    box.innerHTML = counts.map((c) => `<label><input type="checkbox" value="${esc(c.k)}"> ${esc(c.k ? catLabel(c.k) : T`ohne Kategorie`)}<span class="n">${c.n}</span></label>`).join("")
      || `<span class="muted">${T`keine`}</span>`;
    const there = [...box.querySelectorAll("input")];
    filters.categories = filters.categories.filter((k) => there.some((i) => i.value === k));
    there.forEach((i) => (i.checked = filters.categories.includes(i.value)));
    box.onchange = () => { filters.categories = [...box.querySelectorAll("input:checked")].map((i) => i.value); search(); };
  }

  function buildTagFilter() {
    const sums = new Map();
    macs.forEach((_, n) => { for (const t of STVDB.rows("SELECT t.name, count(*) AS n FROM image_tag it JOIN tag t ON t.id = it.tag_id GROUP BY t.id ORDER BY n DESC LIMIT 400", [], n)) sums.set(t.name, (sums.get(t.name) || 0) + t.n); });
    const tags = [...sums].map(([name, n]) => ({ name, n })).sort((a, b) => b.n - a.n).slice(0, 400);
    const box = $("#f-tags");
    filters.tags = filters.tags.filter((n) => tags.some((t) => t.name === n));
    const render = () => {
      $("#f-tags-active").textContent = filters.tags.length ? T`${filters.tags.length} gewählt` : "";
      const q = $("#f-tag-filter").value.toLowerCase();
      box.innerHTML = tags.filter((t) => !q || t.name.includes(q)).slice(0, 120)
        .map((t) => `<button data-tag="${esc(t.name)}" class="${filters.tags.includes(t.name) ? "on" : ""}" title="${t.n}">${esc(t.name)}</button>`).join("")
        || `<span class="muted">${T`keine`}</span>`;
    };
    $("#f-tag-filter").oninput = render;
    box.onclick = (e) => {
      const t = e.target.dataset.tag; if (!t) return;
      filters.tags = filters.tags.includes(t) ? filters.tags.filter((x) => x !== t) : [...filters.tags, t];
      render(); search();
    };
    render();
  }

  // ---------- Suche ----------
  /** Suchbereiche anzeigen. Der letzte lässt sich nicht abwählen, sonst gäbe es nie Treffer. */
  function showAreas() {
    const boxes = [...document.querySelectorAll("#f-areas input")], open = STVDB.isOpen(), all = !filters.without.length;
    for (const b of boxes) { b.checked = !filters.without.includes(b.value); b.disabled = !open || (b.checked && filters.without.length === boxes.length - 1); }
    $("#f-areas-all").classList.toggle("on", all); $("#f-areas-all").setAttribute("aria-pressed", all);
  }
  let timer = 0;
  function debounced() { clearTimeout(timer); timer = setTimeout(search, 160); }

  function search() {
    if (!STVDB.isOpen()) return;
    const t0 = performance.now();
    const q = STVSearch.build(filters);
    try {
      merged = macs.length > 1 ? STVMacs.search(filters, q, macs.map((_, n) => n).filter((n) => !filters.macs.length || filters.macs.includes(n))) : null;
      total = merged ? merged.length : STVDB.value(`SELECT count(*) FROM v_image v ${q.where}`, q.params);
      results = [];
      fetchPage(q);
    } catch (e) {
      // Ungültige FTS-Syntax o. Ä. – nicht verschlucken, sondern anzeigen.
      $("#count").textContent = T`Suchfehler: ${e.message}`;
      return;
    }
    render(true);
    $("#count").textContent = T`${total.toLocaleString(STVText.locale)} Treffer · ${Math.round(performance.now() - t0)} ms`;
    if (filters.without.length && filters.text.trim()) $("#count").textContent += " · " + T`nicht überall gesucht`;
  }

  /** Seite aus den gemischten Treffern: Zeilen je Datenbank holen, dann in die gemeinsame Reihenfolge bringen. */
  function fetchMerged() {
    const want = merged.slice(results.length, results.length + PAGE), rows = new Map();
    macs.forEach((_, n) => {
      const ids = want.filter((g) => STVMacs.split(g)[0] === n).map((g) => STVMacs.split(g)[1]), marks = ids.map(() => "?").join(",");
      if (!ids.length) return;
      for (const r of STVDB.rows(`SELECT * FROM v_image WHERE id IN (${marks})`, ids, n)) { r.id = STVMacs.gid(n, r.id); rows.set(r.id, r); }
      if (settings.lang === "en") for (const a of STVDB.rows(`SELECT image_id, short_desc FROM ai_result WHERE kind = 'vlm' AND is_primary = 1 AND language = 'en' AND image_id IN (${marks})`, ids, n)) rows.get(STVMacs.gid(n, a.image_id)).short_en = a.short_desc;
    });
    const page = want.map((g) => rows.get(g)), copies = page.length ? STVMacs.copies(page.map((r) => r.sha256)) : null;
    for (const r of page) {
      r.copies = copies.get(r.sha256);
      const here = r.copies.find((c) => c.here);
      if (here && !r.is_present) { r.is_present = 1; r.abs_path = here.path; }
    }
    results.push(...page);
    return page;
  }

  /** Auf welchen Macs das Bild liegt bzw. gefunden wurde */
  function macNames(r) {
    return (r.copies || []).map((c) => `<span class="${c.here ? "" : "gone"}" title="${c.here ? T`liegt dort` : T`Datei dort nicht mehr vorhanden`}">${esc(macs[c.n]?.name)}</span>`).join(", ");
  }

  function fetchPage(q = STVSearch.build(filters)) {
    if (merged) return fetchMerged();
    const ids = STVDB.rows(`SELECT v.id FROM v_image v ${q.where} ORDER BY ${q.order} LIMIT ? OFFSET ?`,
      [...q.params, ...q.orderParams, PAGE, results.length]).map((r) => r.id);
    if (!ids.length) return [];
    const rows = STVDB.rows(`SELECT * FROM v_image WHERE id IN (${ids.map(() => "?").join(",")})`, ids);
    const byId = new Map(rows.map((r) => [r.id, r]));
    const page = ids.map((id) => byId.get(id));
    // v_image liefert die deutsche Fassung; bei „Englisch“ die englische einsetzen, falls vorhanden.
    if (settings.lang === "en") {
      for (const a of STVDB.rows(`SELECT image_id, short_desc FROM ai_result WHERE kind = 'vlm' AND is_primary = 1 AND language = 'en' AND image_id IN (${ids.map(() => "?").join(",")})`, ids)) byId.get(a.image_id).short_en = a.short_desc;
    }
    results.push(...page);
    return page;
  }

  function shortDesc(r) { return r.short_en || r.short_desc || ""; }

  // ---------- Darstellung ----------
  function render(reset) {
    const list = settings.view === "list";
    $("#list").hidden = !list; $("#cards").hidden = list;
    $("#view-list").classList.toggle("active", list); $("#view-cards").classList.toggle("active", !list);
    document.documentElement.style.setProperty("--card", settings.card + "px");
    $(".zoom").hidden = list; $(".colmenu").hidden = !list;
    if (list) renderList(reset); else renderCards(reset);
    $("#more").hidden = results.length >= total;
    $("#more").textContent = T`Weitere laden (${(total - results.length).toLocaleString(STVText.locale)} übrig)`;
  }

  // Die Spalte „Mac“ gibt es nur bei mehreren Macs, dann aber von selbst.
  const colShown = (k) => (k === "mac" ? macs.length > 1 && !settings.macOff : settings.cols.includes(k));
  function visibleCols() { return COLUMNS.filter((c) => colShown(c.key)); }

  function renderList(reset, from = 0) {
    const cols = visibleCols();
    if (reset) {
      $("#list thead tr").innerHTML = cols.map((c) => {
        const sorted = c.sort && c.sort.includes(filters.sort);
        const asc = sorted && /_asc$/.test(filters.sort);
        return `<th data-col="${c.key}" class="${sorted ? "sorted" : ""} ${asc ? "asc" : ""}" title="${c.sort ? T`Klicken zum Sortieren` : ""}">${T(c.label)}</th>`;
      }).join("");
      $("#list tbody").innerHTML = "";
      from = 0;
    }
    const html = results.slice(from).map((r, i) => `<tr data-i="${from + i}">${cols.map((c) => `<td class="${c.cls || ""}"><div>${c.render(r)}</div></td>`).join("")}</tr>`).join("");
    $("#list tbody").insertAdjacentHTML("beforeend", html);
    observeThumbs($("#list tbody"));
  }

  function renderCards(reset, from = 0) {
    if (reset) { $("#cards").innerHTML = ""; from = 0; }
    const html = results.slice(from).map((r, i) => `
      <article class="card" data-i="${from + i}" tabindex="0">
        <div class="img"><img data-thumb="${esc(r.id)}" alt=""></div>
        <div class="body">
          <div class="name ${r.is_present ? "" : "gone"}" title="${esc(r.filename)}">${hl(r.filename, "name")}</div>
          <div class="meta">${esc(fmtDate(r.captured_at || r.first_indexed_at))}${r.category_key ? ` <span class="chip">${esc(catLabel(r.category_key))}</span>` : ""}${r.copies ? ` <span class="chip mac">${macNames(r)}</span>` : ""}</div>
          ${shortDesc(r) ? `<div class="desc">${hl(shortDesc(r), "description")}</div>` : r.ocr_text ? `<div class="desc muted">${hl(snippet(r.ocr_text), "text")}</div>` : ""}
        </div>
      </article>`).join("");
    $("#cards").insertAdjacentHTML("beforeend", html);
    observeThumbs($("#cards"));
  }

  function observeThumbs(root) { root.querySelectorAll("img[data-thumb]:not([src])").forEach((img) => io.observe(img)); }

  function loadMore() {
    const from = results.length;
    fetchPage();
    if (settings.view === "list") renderList(false, from); else renderCards(false, from);
    $("#more").hidden = results.length >= total;
    $("#more").textContent = T`Weitere laden (${(total - results.length).toLocaleString(STVText.locale)} übrig)`;
  }

  function buildColumnMenu() {
    $("#columns-menu").innerHTML = COLUMNS.filter((c) => c.key !== "mac" || macs.length > 1).map((c) => `<label><input type="checkbox" value="${c.key}" ${colShown(c.key) ? "checked" : ""}> ${T(c.label)}</label>`).join("")
      + `<div style="margin-top:.4em"><button id="cols-reset">${T`Standard`}</button></div>`;
  }

  // ---------- Bild zoomen und verschieben ----------
  const zoomer = (() => {
    const view = $("#d-view"), img = $("#d-img"), slider = $("#d-zoom");
    let scale = 1, x = 0, y = 0, fitted = true;   // scale: Bildschirm- je Vorschau-Pixel; x/y: linke obere Bildecke
    const nat = () => ({ w: img.naturalWidth || 1, h: img.naturalHeight || 1 });
    const minScale = () => { const n = nat(); return Math.min(view.clientWidth / n.w, view.clientHeight / n.h, 1) || 1; };
    const maxScale = () => Math.max(4, minScale() * 4);
    // Kleinere Bilder zentrieren, größere nicht über den Rand hinaus schieben.
    const clamp = (p, size, room) => (size <= room ? (room - size) / 2 : Math.min(0, Math.max(room - size, p)));

    function draw() {
      const n = nat(), lo = minScale(), hi = maxScale();
      x = clamp(x, n.w * scale, view.clientWidth); y = clamp(y, n.h * scale, view.clientHeight);
      img.style.width = n.w * scale + "px"; img.style.height = n.h * scale + "px";
      img.style.transform = `translate(${x}px, ${y}px)`;
      view.classList.toggle("zoomed", !fitted);
      slider.value = 100 * Math.log(scale / lo) / Math.log(hi / lo);   // logarithmisch: gleichmäßiges Zoomgefühl
      $("#d-zoom-pct").textContent = Math.round(scale * 100) + " %";
      $("#d-zoom-out").disabled = fitted; $("#d-zoom-in").disabled = scale >= hi * 0.999;
    }
    /** Zoomt so, dass der Bildpunkt unter (px, py) stehen bleibt; ohne Angabe die Mitte des Ausschnitts. */
    function zoomTo(s, px = view.clientWidth / 2, py = view.clientHeight / 2) {
      const lo = minScale(), next = Math.min(maxScale(), Math.max(lo, s));
      x = px - (px - x) * next / scale; y = py - (py - y) * next / scale;
      scale = next; fitted = next <= lo * 1.001;
      draw();
    }
    function fit() { scale = minScale(); fitted = true; draw(); }
    const at = (e) => { const r = view.getBoundingClientRect(); return [e.clientX - r.left, e.clientY - r.top]; };

    slider.addEventListener("input", () => { const lo = minScale(); zoomTo(lo * Math.pow(maxScale() / lo, slider.value / 100)); });
    $("#d-zoom-in").onclick = () => zoomTo(scale * 1.25);
    $("#d-zoom-out").onclick = () => zoomTo(scale / 1.25);
    $("#d-zoom-fit").onclick = fit;
    $("#d-zoom-full").onclick = () => zoomTo(1);
    img.addEventListener("load", fit);
    new ResizeObserver(() => { if (fitted) fit(); else zoomTo(scale); }).observe(view);

    // Ziehen verschiebt, zwei Finger zoomen, kurzer Klick wechselt zwischen eingepasst und vergrößert.
    const pointers = new Map();
    let moved = false, pinch = 0, from = null;   // from: Startpunkt eines einzelnen Fingers
    const spread = () => { const [a, b] = [...pointers.values()]; return Math.hypot(a[0] - b[0], a[1] - b[1]); };
    view.addEventListener("pointerdown", (e) => {
      if (e.button !== 0) return;
      if (!pointers.size) moved = false;
      from = !pointers.size && e.pointerType === "touch" ? [e.clientX, e.clientY] : null;
      pointers.set(e.pointerId, at(e)); view.setPointerCapture(e.pointerId);
      if (pointers.size === 2) { pinch = spread(); moved = true; }
    });
    view.addEventListener("pointermove", (e) => {
      const last = pointers.get(e.pointerId); if (!last) return;
      const now = at(e);
      if (pointers.size === 2) {
        pointers.set(e.pointerId, now);
        const [a, b] = [...pointers.values()], d = spread();
        if (pinch > 0) zoomTo(scale * d / pinch, (a[0] + b[0]) / 2, (a[1] + b[1]) / 2);
        pinch = d;
        return;
      }
      if (!moved && Math.hypot(now[0] - last[0], now[1] - last[1]) < 4) return;
      moved = true; view.classList.add("dragging");
      x += now[0] - last[0]; y += now[1] - last[1];
      pointers.set(e.pointerId, now); draw();
    });
    const release = (e) => {
      if (!pointers.delete(e.pointerId)) return;
      if (pointers.size) return;
      view.classList.remove("dragging");
      // Wischen über das eingepasste Bild blättert
      if (from && e.type === "pointerup" && fitted) {
        const dx = e.clientX - from[0], dy = e.clientY - from[1];
        if (Math.abs(dx) > 50 && Math.abs(dx) > 2 * Math.abs(dy)) { openDetail(detailIndex + (dx < 0 ? 1 : -1)); return; }
      }
      if (e.type === "pointerup" && !moved) { if (fitted) zoomTo(Math.max(1, scale * 2), ...at(e)); else fit(); }
    };
    view.addEventListener("pointerup", release);
    view.addEventListener("pointercancel", release);

    // Trackpad/Mausrad: mit Strg/⌘ (auch Zwei-Finger-Zoom in Chromium) zoomen, sonst Ausschnitt verschieben.
    view.addEventListener("wheel", (e) => {
      const unit = e.deltaMode === 1 ? 16 : 1;
      if (e.ctrlKey || e.metaKey) { e.preventDefault(); zoomTo(scale * Math.exp(-Math.max(-50, Math.min(50, e.deltaY * unit)) * 0.01), ...at(e)); }
      else if (!fitted) { e.preventDefault(); x -= e.deltaX * unit; y -= e.deltaY * unit; draw(); }
    }, { passive: false });
    // Zwei-Finger-Zoom in Safari/WKWebView
    let base = 1;
    view.addEventListener("gesturestart", (e) => { e.preventDefault(); base = scale; });
    view.addEventListener("gesturechange", (e) => { e.preventDefault(); zoomTo(base * e.scale, ...at(e)); });

    return {
      fit,
      show(url) { if (url) img.src = url; else img.removeAttribute("src"); fit(); },
      key(k) {
        if (k === "+" || k === "=") zoomTo(scale * 1.25); else if (k === "-") zoomTo(scale / 1.25);
        else if (k === "0") fit(); else if (k === "1") zoomTo(1); else return false;
        return true;
      },
    };
  })();

  // ---------- Detailansicht ----------
  function openDetail(i) {
    if (i < 0) return;
    if (i >= results.length) { if (results.length < total) loadMore(); if (i >= results.length) return; }
    const same = detailIndex === i && $("#detail").open;
    detailIndex = i;
    const r = results[i];
    const [place, own] = STVMacs.split(r.id), rows = (sql) => STVDB.rows(sql, [own], place);
    $("#d-title").textContent = r.filename || `#${r.id}`;
    const readable = previewURL(r.id, "readable");
    const url = readable || previewURL(r.id, "thumb");
    if (!same) zoomer.show(url);
    const text = macs[place].meta.variant === "text";
    const pv = rows(text ? "SELECT kind, width, height, length - 16 AS byte_size FROM pack_item WHERE image_id = ? ORDER BY kind = 'readable' DESC LIMIT 1"
      : "SELECT kind, width, height, byte_size FROM preview WHERE image_id = ? ORDER BY kind = 'readable' DESC LIMIT 1")[0];
    const caption = (note) => { $("#d-imgcap").textContent = `${note} · ${T`Original`} ${r.width}×${r.height}`; }, size = pv && T`Vorschau ${pv.width}×${pv.height}, ${fmtBytes(pv.byte_size)}`;
    if (text) {
      const here = () => $("#detail").open && results[detailIndex]?.id === r.id;
      if (readable) caption(size);
      else {
        caption(pv ? T`Vorschau wird geladen …` : T`Keine Vorschau veröffentlicht`);
        if (pv) (async () => {
          if (!url) { const t = await packURL(r.id, "thumb").catch(() => null); if (t && here() && !urlCache.has(r.id + ":readable")) zoomer.show(t); }
        })();
        if (pv) packURL(r.id, "readable").then((u) => { if (u && here()) { zoomer.show(u); caption(size); } }, (x) => { if (here()) caption(x.offline ? T`Große Vorschau nicht geladen (keine Verbindung)` : x.message); });
      }
    } else $("#d-imgcap").textContent = pv ? `${T`Vorschau ${pv.width}×${pv.height}, ${fmtBytes(pv.byte_size)}`}${readable ? "" : T` (lite-Datenbank: nur Thumbnail)`} · ${T`Original`} ${r.width}×${r.height}` : "";

    const locs = (r.copies || [{ n: place, id: own }]).flatMap((c) => STVDB.rows("SELECT abs_path, filename, first_seen_at, last_seen_at, is_current, gone_at FROM file_location WHERE image_id = ? ORDER BY first_seen_at, id", [c.id], c.n).map((l) => ({ ...l, mac: r.copies ? macs[c.n].name : "" })))
      .sort((a, b) => (a.first_seen_at < b.first_seen_at ? -1 : a.first_seen_at > b.first_seen_at ? 1 : 0));
    const ocr = rows("SELECT engine, engine_version, text, mean_confidence FROM ocr_result WHERE image_id = ? ORDER BY is_primary DESC");
    const ai = rows("SELECT kind, model, language, short_desc, long_desc, category_key, raw_json, created_at FROM ai_result WHERE image_id = ? ORDER BY kind, is_primary DESC, language");
    const tags = rows("SELECT t.name, it.source, it.confidence FROM image_tag it JOIN tag t ON t.id = it.tag_id WHERE it.image_id = ? ORDER BY it.source, it.confidence DESC");
    const md = rows("SELECT namespace, key, value FROM image_meta WHERE image_id = ? ORDER BY namespace, key");
    const img2 = rows("SELECT captured_at_source, dhash, uti FROM image WHERE id = ?")[0] || {};
    const stages = rows("SELECT stage, status, last_error, updated_at FROM pipeline_state WHERE image_id = ? ORDER BY stage");

    const all = ai.filter((a) => a.kind === "vlm").sort((a, b) => (b.language === "de") - (a.language === "de"));
    // Eine Sprache gewählt: nur diese zeigen; fehlt sie, die vorhandene. Der Knopf wechselt zur jeweils anderen.
    let vlm = all, other = null;
    if (settings.lang !== "both") {
      const want = swapLang ? (settings.lang === "de" ? "en" : "de") : settings.lang;
      const hit = all.find((a) => a.language === want) || all[0];
      vlm = hit ? [hit] : [];
      other = all.find((a) => hit && a.language !== hit.language) || null;
    }
    const labels = ai.find((a) => a.kind === "labels");
    let h = "";
    if (vlm.length) {
      const lang = (a) => langName(a.language);
      const missing = settings.lang !== "both" && !other && vlm[0].language !== settings.lang;
      h += `<h4>${T`Kurzbeschreibung`}${other ? ` <button id="d-lang" title="${T`Beschreibung auf ${esc(lang(other))} zeigen`}">${esc(lang(other))}</button>` : missing ? ` <span class="d-note">${T`nur auf ${esc(lang(vlm[0]))} vorhanden`}</span>` : ""}</h4>${vlm.map((a) => `<p class="d-short">${vlm.length > 1 ? `<span class="muted">${esc(lang(a))}:</span> ` : ""}<b>${hl(a.short_desc, "description")}</b></p>`).join("")}`;
      h += vlm.filter((a) => a.long_desc).map((a) => `<details class="d-long" data-lang="${esc(a.language)}" ${settings.longClosed.includes(a.language) ? "" : "open"}>
        <summary>${T`Langbeschreibung`}${vlm.length > 1 ? ` (${esc(lang(a))})` : ""}</summary><p>${hl(a.long_desc, "description")}</p></details>`).join("");
      h += `<p class="muted">${T`Kategorie: ${esc(catLabel(vlm[0].category_key))} · Modell ${esc(vlm[0].model)}`}</p>`;
    } else {
      h += `<h4>${T`Beschreibung`}</h4><p class="muted">${T`Noch keine KI-Beschreibung.`}</p>`;
    }
    if (tags.length) h += `<details class="d-tags" ${settings.tagsOpen ? "open" : ""}><summary>Tags (${tags.length})</summary><div class="chips">${tags.map((t) => `<span class="chip" title="${esc(t.source)}${t.confidence ? " " + Math.round(t.confidence * 100) + " %" : ""}">${esc(t.name)}</span>`).join("")}</div></details>`;
    h += `<h4>${T`Datei`}</h4><table>
      <tr><td>${T`Aufnahme`}</td><td>${esc(fmtDate(r.captured_at))} <span class="muted">(${esc(img2.captured_at_source || T`unbekannt`)})</span></td></tr>
      <tr><td>${T`Pfad`}</td><td>${esc(r.abs_path)} ${r.is_present ? "" : `<span class="error">${T`– nicht mehr vorhanden`}</span>`} <button id="d-copy">${T`kopieren`}</button>${NATIVE ? `<div class="d-file"><button id="d-open">${T`Original öffnen`}</button><button id="d-reveal">${revealLabel()}</button></div><span id="d-file-note" role="status"></span>` : ""}</td></tr>
      ${r.copies ? `<tr><td>Mac</td><td>${r.copies.map((c) => `<b>${esc(macs[c.n].name)}</b> <span class="${c.here ? "muted" : "error"}">${c.here ? T`liegt dort` : T`Datei dort nicht mehr vorhanden`}</span>`).join("<br>")}</td></tr>` : ""}
      <tr><td>${T`Größe`}</td><td>${fmtBytes(r.byte_size)} · ${esc(r.width)}×${esc(r.height)} · ${esc(img2.uti || r.uti || "")}</td></tr>
      <tr><td>${T`Indiziert`}</td><td>${esc(fmtDate(r.first_indexed_at))}</td></tr>
      <tr><td>SHA-256</td><td><code>${esc(r.sha256)}</code></td></tr></table>`;
    if (r.os || r.fqdns || r.emails) {
      const chips = (s) => `<div class="chips">${s.split(", ").map((x) => `<span class="chip">${hl(x, "text")}</span>`).join("")}</div>`;
      h += `<h4>${T`Erkannt`}</h4><table>
        ${r.os ? `<tr><td>${T`System`}</td><td>${hl(r.os, "category")}${r.os_source === "metadata" ? ` <span class="muted">${T`(aus Dateiname/Metadaten)`}</span>` : ""}</td></tr>` : ""}
        ${r.fqdns ? `<tr><td>${T`Domains`}</td><td>${chips(r.fqdns)}</td></tr>` : ""}
        ${r.emails ? `<tr><td>${T`E-Mail`}</td><td>${chips(r.emails)}</td></tr>` : ""}</table>`;
    }
    h += `<h4>${T`Dateihistorie (${locs.length})`}</h4><table>${locs.map((l) => `<tr><td>${esc(fmtDate(l.first_seen_at))}</td><td class="${l.is_current ? "" : "gone"}">${l.mac ? `<b>${esc(l.mac)}</b>: ` : ""}${esc(l.abs_path)}${l.is_current ? "" : ` <span class="muted">${T`(weg seit ${esc(fmtDate(l.gone_at))})`}</span>`}</td></tr>`).join("")}</table>`;
    h += `<h4>${T`Text (OCR)`}</h4>` + (ocr.length && ocr[0].text ? `<pre>${hl(ocr[0].text, "text")}</pre><p class="muted">${esc(ocr[0].engine)} ${esc(ocr[0].engine_version)}${ocr[0].mean_confidence ? T` · Ø Konfidenz ${Math.round(ocr[0].mean_confidence * 100)} %` : ""}</p>` : `<p class="muted">${T`kein Text erkannt`}</p>`);
    if (labels) h += `<details><summary>${T`Bild-Labels (Apple Vision)`}</summary><p>${esc(safeLabels(labels.raw_json))}</p></details>`;
    h += `<details><summary>${T`Metadaten (${md.length})`}</summary><table>${md.map((m) => `<tr><td>${esc(m.namespace)}:${esc(m.key)}</td><td>${esc(m.value)}</td></tr>`).join("")}</table></details>`;
    h += `<details><summary>${T`Verarbeitungsstatus`}</summary><table>${stages.map((s) => `<tr><td>${esc(s.stage)}</td><td>${esc(s.status)} ${s.last_error ? '<span class="error">' + esc(s.last_error) + "</span>" : ""} <span class="muted">${esc(fmtDate(s.updated_at))}</span></td></tr>`).join("")}</table></details>`;
    $("#d-info").innerHTML = h;
    if (!same) { $("#d-info").scrollTop = 0; $(".detail-body").scrollTop = 0; }
    // Zustand merken, damit eingeklappte Texte beim Blättern eingeklappt bleiben.
    document.querySelectorAll("#d-info .d-long").forEach((d) => d.addEventListener("toggle", () => {
      settings.longClosed = settings.longClosed.filter((l) => l !== d.dataset.lang).concat(d.open ? [] : [d.dataset.lang]); save();
    }));
    $("#d-info .d-tags")?.addEventListener("toggle", (e) => { settings.tagsOpen = e.target.open; save(); });
    if ($("#d-lang")) $("#d-lang").onclick = () => { swapLang = !(vlm[0].language !== settings.lang); openDetail(detailIndex); $("#d-lang")?.focus(); };
    $("#d-copy").onclick = () => navigator.clipboard?.writeText(r.abs_path || "");
    if (NATIVE) { $("#d-open").onclick = () => openOriginal(r.id, "open"); $("#d-reveal").onclick = () => openOriginal(r.id, "reveal"); }
    $("#d-prev").disabled = i === 0; $("#d-next").disabled = i >= total - 1;
    if (!$("#detail").open) { $("#detail").showModal(); if (TOUCH) $("#d-title").focus(); zoomer.fit(); }
  }
  function safeLabels(j) { try { return JSON.parse(j).map((l) => `${l.label} (${Math.round(l.confidence * 100)} %)`).join(", "); } catch { return j; } }

  // ---------- Ereignisse ----------
  $("#q").addEventListener("input", (e) => { filters.text = e.target.value; debounced(); });
  $("#f-areas").addEventListener("change", () => { filters.without = [...document.querySelectorAll("#f-areas input:not(:checked)")].map((b) => b.value); showAreas(); search(); });
  $("#f-areas-all").onclick = () => { filters.without = []; showAreas(); search(); };
  $("#f-filename").addEventListener("input", (e) => { filters.filename = e.target.value; debounced(); });
  $("#f-from").addEventListener("change", (e) => { filters.from = e.target.value; search(); });
  $("#f-to").addEventListener("change", (e) => { filters.to = e.target.value; search(); });
  $("#f-present").addEventListener("change", (e) => { filters.presentOnly = e.target.checked; search(); });
  $("#f-presets").addEventListener("click", (e) => {
    const d = e.target.dataset.days; if (d == null) return;
    const iso = (dt) => `${dt.getFullYear()}-${String(dt.getMonth() + 1).padStart(2, "0")}-${String(dt.getDate()).padStart(2, "0")}`;
    if (d === "0") { filters.from = filters.to = ""; } else { const f = new Date(); f.setDate(f.getDate() - Number(d)); filters.from = iso(f); filters.to = iso(new Date()); }
    $("#f-from").value = filters.from; $("#f-to").value = filters.to; search();
  });
  $("#desc-lang").value = settings.lang;
  $("#desc-lang").addEventListener("change", (e) => { settings.lang = e.target.value; save(); search(); });
  $("#f-tags-box").open = settings.filterTagsOpen;
  $("#f-tags-box").addEventListener("toggle", (e) => { settings.filterTagsOpen = e.target.open; save(); });
  $("#detail").addEventListener("close", () => { swapLang = false; });
  $("#sort").value = settings.sort;
  $("#sort").addEventListener("change", (e) => { filters.sort = settings.sort = e.target.value; save(); search(); });
  $("#list thead").addEventListener("click", (e) => {
    const th = e.target.closest("th"); if (!th) return;
    const c = COLUMNS.find((x) => x.key === th.dataset.col); if (!c || !c.sort) return;
    const i = c.sort.indexOf(filters.sort);
    filters.sort = settings.sort = c.sort[(i + 1) % c.sort.length];
    $("#sort").value = filters.sort; save(); search();
  });
  $("#view-list").onclick = () => { settings.view = "list"; save(); render(true); };
  $("#view-cards").onclick = () => { settings.view = "cards"; save(); render(true); };
  $("#card-size").value = settings.card;
  $("#card-size").addEventListener("input", (e) => { settings.card = Number(e.target.value); document.documentElement.style.setProperty("--card", settings.card + "px"); save(); });
  $("#columns-btn").onclick = (e) => { e.stopPropagation(); buildColumnMenu(); const m = $("#columns-menu"); m.hidden = !m.hidden; fitMenu(); };
  // Das Menü darf nie über den unteren Fensterrand ragen, sonst sind die letzten Spalten nicht erreichbar.
  const fitMenu = () => { const m = $("#columns-menu"); if (!m.hidden) m.style.maxHeight = Math.max(innerHeight - m.getBoundingClientRect().top - 8, 80) + "px"; };
  addEventListener("resize", fitMenu);
  $("#columns-menu").addEventListener("click", (e) => e.stopPropagation());
  $("#columns-menu").addEventListener("change", () => {
    settings.cols = [...$("#columns-menu").querySelectorAll("input:checked")].map((i) => i.value);
    if (macs.length > 1) settings.macOff = !settings.cols.includes("mac");
    settings.cols = settings.cols.filter((k) => k !== "mac");
    if (!settings.cols.length) settings.cols = ["filename"];
    save(); render(true);
  });
  $("#columns-menu").addEventListener("click", (e) => { if (e.target.id === "cols-reset") { settings.cols = DEFAULT_COLS; settings.macOff = false; save(); buildColumnMenu(); render(true); } });
  document.addEventListener("click", () => ($("#columns-menu").hidden = true));
  // Android: Die Zurück-Geste schließt den Filter statt der App (bei Dialogen macht das der Browser selbst).
  let backWatch = null;
  function closeWithBack() { if (!window.CloseWatcher) return; backWatch?.destroy(); backWatch = new CloseWatcher(); backWatch.onclose = () => { $("#filters").classList.remove("open"); backWatch = null; }; }
  $("#toggle-filters").onclick = () => {
    const f = $("#filters");
    if (matchMedia("(max-width: 900px)").matches) { if (f.classList.toggle("open")) closeWithBack(); else backWatch?.destroy(); }
    else { settings.filtersHidden = !settings.filtersHidden; f.classList.toggle("hidden", settings.filtersHidden); save(); }
  };
  $("#filters").classList.toggle("hidden", settings.filtersHidden);
  // Schmal liegt der Filter über den Treffern: Klick daneben schließt ihn.
  $("main.content").addEventListener("click", (e) => { const f = $("#filters"); if (f.classList.contains("open") && matchMedia("(max-width: 900px)").matches) { f.classList.remove("open"); backWatch?.destroy(); e.stopPropagation(); } }, true);
  $("#more").onclick = loadMore;
  $("#results").addEventListener("scroll", (e) => {
    const el = e.target;
    if (el.scrollTop + el.clientHeight > el.scrollHeight - 400 && results.length < total) loadMore();
  });
  const openFromEvent = (e) => { const el = e.target.closest("[data-i]"); if (el) openDetail(Number(el.dataset.i)); };
  $("#list tbody").addEventListener("click", openFromEvent);
  $("#cards").addEventListener("click", openFromEvent);
  $("#cards").addEventListener("keydown", (e) => { if (e.key === "Enter") openFromEvent(e); });
  $("#pw-show").onclick = () => {
    const show = $("#pw-input").type === "password";
    $("#pw-input").type = show ? "text" : "password"; $("#pw-show").textContent = show ? T`verbergen` : T`zeigen`; $("#pw-show").setAttribute("aria-pressed", show);
    $("#pw-input").focus();
  };
  $("#d-close").onclick = () => $("#detail").close();
  $("#d-prev").onclick = () => openDetail(detailIndex - 1);
  $("#d-next").onclick = () => openDetail(detailIndex + 1);
  $("#detail").addEventListener("click", (e) => { if (e.target.id === "detail") $("#detail").close(); });
  document.addEventListener("keydown", (e) => {
    if ($("#pw").open || $("#origins").open || $("#s3").open || $("#help").open) return;
    if ($("#detail").open) {
      if (e.target.id === "d-zoom" && /^(Arrow|Page|Home|End)/.test(e.key)) return;   // Regler per Tastatur
      if (!e.metaKey && !e.ctrlKey && !e.altKey && zoomer.key(e.key)) { e.preventDefault(); return; }
      if (e.key === "ArrowLeft") { e.preventDefault(); openDetail(detailIndex - 1); }
      if (e.key === "ArrowRight") { e.preventDefault(); openDetail(detailIndex + 1); }
      return;
    }
    if (e.key === "/" && document.activeElement.tagName !== "INPUT") { e.preventDefault(); $("#q").focus(); }
  });

  // Datei öffnen, Drag & Drop
  $("#file").addEventListener("change", async (e) => {
    await openFiles(e.target.files);
    e.target.value = "";
  });
  for (const ev of ["dragenter", "dragover"]) document.addEventListener(ev, (e) => { e.preventDefault(); $("#dropzone").classList.add("drag"); });
  for (const ev of ["dragleave", "drop"]) document.addEventListener(ev, (e) => { e.preventDefault(); $("#dropzone").classList.remove("drag"); });
  document.addEventListener("drop", async (e) => {
    await openFiles(e.dataTransfer.files);
  });

  // Schnittstelle für native Hüllen (WKWebView/WebView2): Bytes übergeben oder Hüllen-URL (Schema stv:) laden.
  window.stv = {
    openBytes: (u8, name = "screentool.sqlite") => loadBytes(u8 instanceof Uint8Array ? u8 : new Uint8Array(u8), name),
    scanProgress: (done, all) => origins.progress(done, all),
    openURL: async (url, name, options) => {
      const label = name || url.split("/").pop();
      let bytes;
      try {
        const r = await fetch(url);
        if (!r.ok) throw new Error("Status " + r.status);
        bytes = new Uint8Array(await r.arrayBuffer());
      } catch (e) {
        const err = $("#load-error");
        err.textContent = T`Datenbank „${label}“ konnte nicht geladen werden (${e.message}). Bitte erneut öffnen.`;
        err.hidden = false;
        if (STVDB.isOpen()) $("#count").textContent = err.textContent;
        return;
      }
      if (await loadBytes(bytes, label, { ...options, shell: true })) await openShellMacs(url);
    },
  };
  // ---------- Sprache der Oberfläche und Anleitung ----------
  $("#ui-lang-row").hidden = STVText.fixedByShell;
  $("#ui-lang").value = STVText.lang;
  $("#ui-lang").addEventListener("change", (e) => {
    STVText.choose(e.target.value);
    if (!STVDB.isOpen()) return;
    buildMacFilter(); buildCategoryFilter(); buildTagFilter(); buildColumnMenu(); dbInfo(...infoArgs); search();
    remote.check(true);
  });
  /** `section`: Sprungmarke der Anleitung, in beiden Sprachen gleich. */
  function showHelp(section = "") {
    if (NATIVE) { native("help", { section }).catch(shellError); return; }
    $("#help-text").replaceChildren($("#guide-" + STVText.lang).content.cloneNode(true));
    if (!$("#help").open) $("#help").showModal();
    $("#help").scrollTop = 0;
    if (section) document.getElementById("g-" + section)?.scrollIntoView();
  }
  function shellError(e) { $("#load-error").textContent = e.message; $("#load-error").hidden = false; if (STVDB.isOpen()) $("#count").textContent = e.message; }
  $("#help-btn").onclick = $("#help-side").onclick = () => showHelp();
  $("#s3-help").onclick = () => showHelp("publish");
  document.addEventListener("keydown", (e) => { if (e.key === "F1") { e.preventDefault(); showHelp($("#s3").open ? "publish" : ""); } });
  // Die Hüllen öffnen selbst keine Webseiten; den Link zum Projekt übergeben sie dem Standardbrowser.
  if (NATIVE) document.querySelectorAll("a.project").forEach((a) => { a.onclick = (e) => { e.preventDefault(); native("project").catch(shellError); }; });
  $("#help-close").onclick = () => $("#help").close();
  $("#help").addEventListener("click", (e) => { if (e.target.id === "help") $("#help").close(); });
  // Sprungmarken selbst anspringen: So bleibt die Adresse der Seite unverändert.
  $("#help-text").addEventListener("click", (e) => { const a = e.target.closest('a[href^="#"]'); if (a) { e.preventDefault(); document.getElementById(a.getAttribute("href").slice(1))?.scrollIntoView(); } });
  $("#hint-webdav").hidden = !NATIVE?.webdav || WINDOWS; $("#hint-webdav-win").hidden = !NATIVE?.webdav || !WINDOWS;
  $("#pw-keep-mac").hidden = WINDOWS; $("#pw-keep-win").hidden = !WINDOWS;
  $("#q").disabled = true;
  STVDB.init().then(() => {
    document.dispatchEvent(new Event("stv-ready"));
    if (window.STV_DB_URL) window.stv.openURL(window.STV_DB_URL, window.STV_DB_NAME);
    remote.start(!window.STV_DB_URL && !NATIVE);
  }).catch((e) => { $("#load-error").textContent = T`SQLite konnte nicht initialisiert werden: ${e.message}`; $("#load-error").hidden = false; });
  // Vor dem Laden nur die Öffnen-Schaltfläche aktiv lassen.
  document.querySelectorAll("input:not(#file):not(dialog *), select:not(#ui-lang), .toolbar button, #filters button:not(#help-side)").forEach((el) => (el.disabled = true));
})();
