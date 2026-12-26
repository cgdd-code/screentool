// Vorschaubilder aus verschlüsselten Paketen auf S3 (ADR 0006, Format in docs/DATABASE.md) und Zwischenspeicher im Browser.
// Gegenstück: Sources/STCore/PreviewPacks.swift – synchron halten. Gespeichert wird nur Verschlüsseltes.
"use strict";

/** Zwischenspeicher (IndexedDB). Fehlt er oder ist er voll, arbeitet stv ohne ihn weiter. */
const STVCache = (() => {
  const LIMIT = 300e6;
  let opening = null;
  const wrap = (r) => new Promise((ok, no) => { r.onsuccess = () => ok(r.result); r.onerror = () => no(r.error); });

  function db() {
    opening ??= new Promise((ok, no) => {
      const r = indexedDB.open("stv-cache", 1);
      r.onupgradeneeded = () => { r.result.createObjectStore("kv"); r.result.createObjectStore("blobs"); r.result.createObjectStore("info").createIndex("used", "used"); };
      r.onsuccess = () => { r.result.onversionchange = () => { r.result.close(); opening = null; }; ok(r.result); };
      r.onerror = () => no(r.error); r.onblocked = () => no(new Error("blockiert"));
    }).catch((e) => { opening = null; throw e; });
    return opening;
  }
  /** Führt `f` in einer Transaktion aus und wartet, bis sie wirklich geschrieben ist. */
  async function tx(stores, mode, f) {
    const t = (await db()).transaction(stores, mode);
    const done = new Promise((ok, no) => { t.oncomplete = ok; t.onabort = t.onerror = () => no(t.error || new Error(T`Speichern fehlgeschlagen`)); });
    done.catch(() => {});
    const v = await f(...stores.map((s) => t.objectStore(s)));
    await done;
    return v;
  }

  const get = (key) => tx(["kv"], "readonly", (s) => wrap(s.get(key)));
  const set = (values) => tx(["kv"], "readwrite", (s) => { for (const [k, v] of Object.entries(values)) s.put(v, k); });
  const drop = (key) => tx(["kv"], "readwrite", (s) => { s.delete(key); });
  const clear = () => tx(["kv", "blobs", "info"], "readwrite", (...s) => { s.forEach((x) => x.clear()); });

  async function blob(key) {
    try {
      return await tx(["blobs", "info"], "readwrite", async (b, i) => {
        const data = await wrap(b.get(key));
        if (data) i.put({ size: data.byteLength, used: Date.now() }, key);
        return data || null;
      });
    } catch { return null; }
  }
  async function keep(key, data) {
    try {
      await tx(["blobs", "info"], "readwrite", (b, i) => { b.put(data, key); i.put({ size: data.byteLength, used: Date.now() }, key); });
      await prune();
    } catch { /* voll oder gesperrt: ohne Zwischenspeicher weiter */ }
  }
  async function prune(limit = LIMIT) {
    await tx(["blobs", "info"], "readwrite", async (b, i) => {
      const [keys, infos] = [await wrap(i.getAllKeys()), await wrap(i.getAll())];
      let sum = infos.reduce((n, x) => n + x.size, 0);
      const oldest = keys.map((k, n) => [k, infos[n]]).sort((x, y) => x[1].used - y[1].used);
      for (const [k, x] of oldest) { if (sum <= limit) break; b.delete(k); i.delete(k); sum -= x.size; }
    });
  }
  return { get, set, drop, clear, blob, keep, prune };
})();

const STVPacks = (() => {
  const MEMORY = 12;   // so viele Pakete kleiner Vorschauen bleiben im Arbeitsspeicher
  let connection = null, cached = false, pausedUntil = 0;
  const memory = new Map(), flying = new Map();

  /** `keep`: geladene Pakete auf diesem Gerät zwischenspeichern. */
  function use(c, keep = false) { connection = c; cached = keep; pausedUntil = 0; memory.clear(); }
  function resume() { pausedUntil = 0; }

  /** `area`: Bereich eines weiteren Macs unterhalb des eingetragenen Ordners */
  async function part(name, range, area) {
    const key = name + (range ? "#" + range[0] : "");
    const hit = memory.get(key);
    if (hit) { memory.delete(key); memory.set(key, hit); return hit; }
    if (flying.has(key)) return flying.get(key);
    const job = (async () => {
      let data = await STVCache.blob(key);
      if (!data) {
        // Nach einem Netzfehler kurz warten, statt für jedes Bild der Liste erneut anzufragen.
        if (!connection || Date.now() < pausedUntil) throw Object.assign(new Error(T`Vorschau nicht geladen (keine Verbindung).`), { offline: true });
        const c = connection, at = area ? { ...c, prefix: (c.prefix ? c.prefix + "/" : "") + area } : c;
        try { data = (await STVS3.get(at, name, { range })).bytes; } catch (e) { if (e.offline && c === connection) pausedUntil = Date.now() + 10_000; throw e; }
        if (range) data = data.slice();
        if (cached && c === connection) await STVCache.keep(key, data);
      }
      if (!range) { memory.set(key, data); if (memory.size > MEMORY) memory.delete(memory.keys().next().value); }
      return data;
    })().finally(() => flying.delete(key));
    flying.set(key, job);
    return job;
  }

  /** Kleine Vorschauen paketweise (die Nachbarn folgen meist gleich), große einzeln. */
  async function load(row, area = "") {
    const whole = row.kind === "thumb", at = [Number(row.offset), Number(row.length)];
    const data = await part(row.name, whole ? null : at, area);
    const sealed = whole ? data.subarray(at[0], at[0] + at[1]) : data;
    const iv = new Uint8Array(12); new DataView(iv.buffer).setUint32(8, Number(row.position));
    const key = await crypto.subtle.importKey("raw", row.key, "AES-GCM", false, ["decrypt"]);
    try {
      const plain = await crypto.subtle.decrypt({ name: "AES-GCM", iv, additionalData: new TextEncoder().encode(`STVPACK1|${row.sha256}|${row.kind}`) }, key, sealed);
      return new Blob([plain], { type: row.mime });
    } catch { throw new Error(T`Vorschau beschädigt.`); }
  }
  return { use, resume, load };
})();
