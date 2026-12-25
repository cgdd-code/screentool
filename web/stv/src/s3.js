// Lesender Zugriff auf S3-kompatiblen Speicher (ADR 0006): signierte URLs (SigV4) mit WebCrypto, ohne Authorization-Header,
// denn eine CORS-Freigabe „*“ schließt diesen nicht ein. Gegenstück zum Schreiben: Sources/STCore/S3Client.swift – Adressregeln synchron halten.
"use strict";

const STVS3 = (() => {
  const enc = (s) => new TextEncoder().encode(s);
  const hex = (b) => [...new Uint8Array(b)].map((x) => x.toString(16).padStart(2, "0")).join("");
  const quote = (s) => encodeURIComponent(s).replace(/[!'()*]/g, (c) => "%" + c.charCodeAt(0).toString(16).toUpperCase());

  function fail(message, props = {}) { return Object.assign(new Error(message), props); }

  /** Prüft und vereinheitlicht die Eingaben. Der Bucket steht im Hostnamen, außer bei lokalen Adressen, IP-Adressen, Punkten im Namen oder wenn der Endpunkt auf „/BUCKET“ endet. */
  function normalize(c) {
    let u;
    const text = (c.endpoint || "").trim();
    try { u = new URL(/^[a-z]+:\/\//i.test(text) ? text : "https://" + text); } catch { throw fail(T`Die Adresse ist ungültig, erwartet wird z. B. https://t3.storage.dev`); }
    const local = ["localhost", "127.0.0.1"].includes(u.hostname);
    if (u.protocol !== "https:" && !(u.protocol === "http:" && local)) throw fail(T`Nur https-Adressen sind erlaubt.`);
    if (u.username || u.password || u.search || u.hash) throw fail(T`Die Adresse darf keine Zugangsdaten, kein ? und kein # enthalten.`);
    let bucket = (c.bucket || "").trim(), path = u.pathname.replace(/^\/+|\/+$/g, "");
    if (!/^[a-z0-9][a-z0-9.-]{1,61}[a-z0-9]$/.test(bucket)) throw fail(T`Der Bucket-Name ist ungültig.`);
    if (path && path !== bucket) throw fail(T`Die Adresse darf hinter dem Server nur den Bucket-Namen enthalten.`);
    const prefix = (c.prefix || "").trim().replace(/^\/+|\/+$/g, "");
    if (prefix.split("/").some((p) => p === "." || p === "..")) throw fail(T`Der Ordner ist ungültig.`);
    const keyId = (c.keyId || "").trim(), secret = (c.secret || "").trim();
    if (!keyId || !secret) throw fail(T`Bitte Schlüssel-ID und geheimen Schlüssel eintragen.`);
    return { endpoint: u.origin + (path ? "/" + path : ""), bucket, prefix, region: (c.region || "").trim() || "auto", keyId, secret };
  }

  function address(c, name) {
    const u = new URL(c.endpoint), key = (c.prefix ? c.prefix + "/" : "") + name;
    const inPath = u.pathname !== "/" || ["localhost", "127.0.0.1"].includes(u.hostname) || /^[\d.]+$|^\[/.test(u.hostname) || c.bucket.includes(".");
    const host = inPath || u.host.startsWith(c.bucket + ".") ? u.host : c.bucket + "." + u.host;
    return { origin: u.protocol + "//" + host, host, path: (inPath ? "/" + quote(c.bucket) : "") + "/" + key.split("/").map(quote).join("/") };
  }

  async function hmac(key, text) {
    const k = await crypto.subtle.importKey("raw", key, { name: "HMAC", hash: "SHA-256" }, false, ["sign"]);
    return new Uint8Array(await crypto.subtle.sign("HMAC", k, enc(text)));
  }

  async function signedURL(c, method, name, now = new Date(), expires = 900) {
    const a = address(c, name), stamp = now.toISOString().replace(/[-:]|\.\d{3}/g, ""), day = stamp.slice(0, 8), scope = `${day}/${c.region}/s3/aws4_request`;
    const query = Object.entries({ "X-Amz-Algorithm": "AWS4-HMAC-SHA256", "X-Amz-Credential": `${c.keyId}/${scope}`, "X-Amz-Date": stamp, "X-Amz-Expires": expires, "X-Amz-SignedHeaders": "host" })
      .map(([k, v]) => `${quote(k)}=${quote(String(v))}`).join("&");
    const canonical = [method, a.path, query, `host:${a.host}\n`, "host", "UNSIGNED-PAYLOAD"].join("\n");
    const text = ["AWS4-HMAC-SHA256", stamp, scope, hex(await crypto.subtle.digest("SHA-256", enc(canonical)))].join("\n");
    let k = enc("AWS4" + c.secret);
    for (const part of [day, c.region, "s3", "aws4_request"]) k = await hmac(k, part);
    return `${a.origin}${a.path}?${query}&X-Amz-Signature=${hex(await hmac(k, text))}`;
  }

  async function request(c, method, name, headers = {}) {
    const url = await signedURL(c, method, name);
    try { return await fetch(url, { method, headers, cache: "no-store", credentials: "omit", redirect: "error", referrerPolicy: "no-referrer" }); }
    catch { throw fail(navigator.onLine === false ? T`Keine Internetverbindung.` : T`Der Speicher ist nicht erreichbar. Entweder fehlt die Verbindung, die Adresse stimmt nicht oder der Bucket erlaubt keine Browserzugriffe (CORS).`, { offline: true }); }
  }

  async function problem(c, r, name) {
    let code = "";
    try { const b = r.body && r.status !== 304 && r.bodyUsed === false ? await r.text() : ""; code = /<Code>([^<]+)<\/Code>/.exec(b)?.[1] || ""; } catch { /* Status genügt */ }
    const why = {
      SignatureDoesNotMatch: T`Der geheime Schlüssel passt nicht.`, InvalidAccessKeyId: T`Diese Schlüssel-ID kennt der Server nicht.`,
      RequestTimeTooSkewed: T`Die Uhr dieses Geräts geht falsch.`, NoSuchBucket: T`Diesen Bucket gibt es nicht.`,
    }[code] || (r.status === 404 ? T`Nicht gefunden: ${name}` : r.status === 403 ? T`Kein Zugriff. Bitte Schlüssel, Bucket und Ordner prüfen.` : T`Der Speicher meldet einen Fehler (${r.status}${code ? " " + code : ""}).`);
    return fail(why, { status: r.status, code });
  }

  /** @returns {{version: string, size: number} | null} null = Objekt fehlt */
  async function head(c, name) {
    const r = await request(c, "HEAD", name);
    if (r.ok) {
      const size = Number(r.headers.get("Content-Length") || 0);
      return { size, version: r.headers.get("ETag") || `${r.headers.get("Last-Modified")}/${size}` };
    }
    const g = await request(c, "GET", name, { Range: "bytes=0-0" });   // HEAD-Antworten nennen den Grund nicht
    if (g.ok) { await g.body?.cancel(); throw fail(`Der Speicher meldet einen Fehler (${r.status}).`, { status: r.status }); }
    const e = await problem(c, g, name);
    if (e.status === 404 && e.code !== "NoSuchBucket") return null;
    throw e;
  }

  /** Ganzes Objekt oder Ausschnitt `[offset, length]`. */
  async function get(c, name, { range = null, progress = null } = {}) {
    const r = await request(c, "GET", name, range ? { Range: `bytes=${range[0]}-${range[0] + range[1] - 1}` } : {});
    if (!r.ok) throw await problem(c, r, name);
    const total = Number(r.headers.get("Content-Length") || 0);
    let out;
    if (progress && r.body) {
      const parts = []; let n = 0;
      for (const rd = r.body.getReader(); ;) { const { done, value } = await rd.read(); if (done) break; parts.push(value); n += value.length; progress(total ? Math.min(1, n / total) : 0); }
      out = new Uint8Array(n); let o = 0;
      for (const p of parts) { out.set(p, o); o += p.length; }
    } else out = new Uint8Array(await r.arrayBuffer());
    if (range && r.status === 200) out = out.subarray(range[0], range[0] + range[1]);   // Server ohne Range
    if (range ? out.length !== range[1] : total && !r.headers.get("Content-Encoding") && out.length !== total) throw fail(T`Unvollständig geladen.`, { offline: true });
    return { bytes: out, version: r.headers.get("ETag") || `${r.headers.get("Last-Modified")}/${total}` };
  }

  return { normalize, address, signedURL, head, get };
})();
