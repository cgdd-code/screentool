// Service Worker der Web-App (ADR 0009): hält nur das Programm selbst bereit, nie Daten des Nutzers.
// Anfragen an den S3-Speicher laufen unberührt am Service Worker vorbei.
"use strict";
const FILES = /*@@FILES@@*/{};   // Pfad → SHA-256, beim Bauen eingesetzt
const PREFIX = "stv-app-", NAME = PREFIX + "/*@@BUILD@@*/";
const url = (f) => new URL(f, self.registration.scope).href;

self.addEventListener("install", (e) => e.waitUntil((async () => {
  // Erst alles laden und prüfen, dann ablegen: Während einer Veröffentlichung kann der Server alte und neue Dateien mischen.
  const got = await Promise.all(Object.entries(FILES).map(async ([f, sum]) => {
    const r = await fetch(url(f), { cache: "no-store", credentials: "same-origin" });
    if (!r.ok) throw new Error(`${f}: Status ${r.status}`);
    const body = await r.arrayBuffer();
    const have = [...new Uint8Array(await crypto.subtle.digest("SHA-256", body))].map((x) => x.toString(16).padStart(2, "0")).join("");
    if (have !== sum) throw new Error(`${f}: Prüfsumme passt nicht`);
    return [f, new Response(body, { headers: { "Content-Type": r.headers.get("Content-Type") || "application/octet-stream" } })];
  }));
  const c = await caches.open(NAME);
  for (const [f, r] of got) await c.put(url(f), r);
})()));

self.addEventListener("activate", (e) => e.waitUntil((async () => {
  // Andere Seiten derselben Adresse können eigene Zwischenspeicher haben: nur die eigenen aufräumen.
  for (const k of await caches.keys()) if (k.startsWith(PREFIX) && k !== NAME) await caches.delete(k);
  await self.clients.claim();
})()));

self.addEventListener("message", (e) => { if (e.data === "activate") self.skipWaiting(); });

self.addEventListener("fetch", (e) => {
  if (e.request.method !== "GET") return;
  const u = new URL(e.request.url); u.search = u.hash = "";
  const file = u.href === self.registration.scope ? url("index.html") : u.href;
  if (!Object.keys(FILES).some((f) => url(f) === file)) return;
  e.respondWith((async () => (await (await caches.open(NAME)).match(file)) || fetch(e.request))());
});
