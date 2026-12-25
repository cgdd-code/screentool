// Entschlüsselt veröffentlichte Datenbanken (Format STVENC01, docs/DATABASE.md). Gegenstück: Sources/STCore/SealedFile.swift.
// scrypt: @noble/hashes; AES-256-GCM: WebCrypto. Das Passwort verlässt diese Seite nie und wird nicht gespeichert.
"use strict";

const STVCrypt = (() => {
  const MAGIC = "STVENC01";
  const text = (b) => new TextDecoder().decode(b);
  const fromB64 = (s) => Uint8Array.from(atob(s), (c) => c.charCodeAt(0));

  function isEncrypted(bytes) { return bytes.length > 12 && text(bytes.subarray(0, 8)) === MAGIC; }

  function fail(message, wrongPassword = false) { const e = new Error(message); e.wrongPassword = wrongPassword; return e; }

  function parse(bytes) {
    const len = new DataView(bytes.buffer, bytes.byteOffset, bytes.byteLength).getUint32(8);
    if (len < 2 || len > 4096 || 12 + len > bytes.length) throw fail(T`Kopfdaten der verschlüsselten Datei sind ungültig.`);
    const h = JSON.parse(text(bytes.subarray(12, 12 + len)));
    if (h.v !== 1 || h.kdf !== "scrypt" || h.cipher !== "AES-256-GCM") throw fail(T`Neueres Verschlüsselungsformat – bitte stv aktualisieren.`);
    const salt = fromB64(h.salt), prefix = fromB64(h.prefix);
    const int = (n, lo, hi) => Number.isInteger(n) && n >= lo && n <= hi;
    if (!int(h.N, 2, 2 ** 20) || (h.N & (h.N - 1)) || !int(h.r, 1, 16) || !int(h.p, 1, 4) || !int(h.chunk, 1024, 64 * 2 ** 20)
      || prefix.length !== 7 || salt.length < 16) throw fail(T`Kopfdaten der verschlüsselten Datei sind ungültig.`);
    return { ...h, salt, prefix, start: 12 + len };
  }

  /** @param {(share: number) => void} progress Anteil 0–1 */
  async function decrypt(bytes, password, progress = () => {}) {
    if (!globalThis.crypto?.subtle) throw fail(T`Entschlüsseln geht nur in stv.app, über https:// oder als lokal geöffnete stv.html.`);
    const h = parse(bytes);
    const aad = bytes.subarray(0, h.start);
    const raw = await nobleScryptAsync(new TextEncoder().encode(password.normalize("NFC")), h.salt,
      { N: h.N, r: h.r, p: h.p, dkLen: 32, maxmem: 2 ** 31, asyncTick: 50 /* seltene Pausen: WebKit bremst sie in verdeckten Fenstern stark */, onProgress: (x) => progress(x * 0.5) });
    const key = await crypto.subtle.importKey("raw", raw, "AES-GCM", false, ["decrypt"]);
    raw.fill(0);
    const size = h.chunk + 16, total = bytes.length - h.start, count = Math.max(1, Math.ceil(total / size));
    if (total - (count - 1) * size < 16) throw fail(T`Die Datei ist unvollständig.`);
    const out = new Uint8Array(total - count * 16);
    for (let i = 0; i < count; i++) {
      const iv = new Uint8Array(12);
      iv.set(h.prefix); new DataView(iv.buffer).setUint32(7, i); iv[11] = i === count - 1 ? 1 : 0;
      const from = h.start + i * size;
      try {
        const plain = await crypto.subtle.decrypt({ name: "AES-GCM", iv, additionalData: aad }, key, bytes.subarray(from, Math.min(from + size, bytes.length)));
        out.set(new Uint8Array(plain), i * h.chunk);
      } catch { throw i ? fail(T`Die Datei ist beschädigt oder unvollständig.`) : fail(T`Passwort falsch oder Datei beschädigt.`, true); }
      progress(0.5 + 0.5 * (i + 1) / count);
    }
    return out;
  }

  /** Verschlüsselt kleine Daten im selben Format, z. B. den gemerkten S3-Zugang. */
  async function encrypt(bytes, password) {
    const toB64 = (b) => btoa(String.fromCharCode(...b)), rnd = (n) => crypto.getRandomValues(new Uint8Array(n));
    const h = { v: 1, kdf: "scrypt", N: 2 ** 17, r: 8, p: 1, salt: rnd(32), cipher: "AES-256-GCM", chunk: 4 * 2 ** 20, prefix: rnd(7) };
    if (bytes.length >= h.chunk) throw fail(T`Zu groß.`);
    const json = new TextEncoder().encode(JSON.stringify({ ...h, salt: toB64(h.salt), prefix: toB64(h.prefix) }));
    const head = new Uint8Array(12 + json.length);
    head.set(new TextEncoder().encode(MAGIC)); new DataView(head.buffer).setUint32(8, json.length); head.set(json, 12);
    const raw = await nobleScryptAsync(new TextEncoder().encode(password.normalize("NFC")), h.salt, { N: h.N, r: h.r, p: h.p, dkLen: 32, maxmem: 2 ** 31, asyncTick: 50 });
    const key = await crypto.subtle.importKey("raw", raw, "AES-GCM", false, ["encrypt"]);
    raw.fill(0);
    const iv = new Uint8Array(12); iv.set(h.prefix); iv[11] = 1;
    const box = new Uint8Array(await crypto.subtle.encrypt({ name: "AES-GCM", iv, additionalData: head }, key, bytes));
    const out = new Uint8Array(head.length + box.length); out.set(head); out.set(box, head.length);
    return out;
  }

  /** Entpackt gzip-Daten; andere bleiben unverändert. */
  async function unzip(bytes) {
    if (bytes[0] !== 0x1f || bytes[1] !== 0x8b) return bytes;
    if (!globalThis.DecompressionStream) throw fail(T`Dieser Browser ist zu alt, um die Datenbank zu entpacken.`);
    try { return new Uint8Array(await new Response(new Blob([bytes]).stream().pipeThrough(new DecompressionStream("gzip"))).arrayBuffer()); }
    catch { throw fail(T`Die Datenbank ist unvollständig oder beschädigt.`); }
  }

  return { isEncrypted, decrypt, encrypt, unzip };
})();
