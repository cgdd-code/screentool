// Installierbare Web-App (ADR 0009): Service Worker, Hinweis auf neue Versionen, Hilfe beim Installieren.
// Nur dist/webapp/index.html verweist auf ein Manifest; in stv.html und in den Hüllen bleibt all das aus.
"use strict";

const STVWebApp = (() => {
  const active = !!document.querySelector('link[rel="manifest"]') && !window.STV_NATIVE;
  const ios = /iPhone|iPad|iPod/.test(navigator.userAgent) || (navigator.platform === "MacIntel" && navigator.maxTouchPoints > 1);
  const installed = () => matchMedia("(display-mode: standalone)").matches || navigator.standalone === true;
  const $ = (s) => document.querySelector(s);

  function updates() {
    if (!navigator.serviceWorker) return;
    let restart = false, asked = Date.now();
    navigator.serviceWorker.addEventListener("controllerchange", () => { if (restart) location.reload(); });
    navigator.serviceWorker.register("sw.js", { scope: "./", updateViaCache: "none" }).then((reg) => {
      // Nur melden, wenn schon eine ältere Fassung läuft; der erste Start ist keine neue Version.
      const offer = () => { if (reg.waiting && navigator.serviceWorker.controller) $("#app-update").hidden = false; };
      const follow = (w) => w?.addEventListener("statechange", offer);
      offer(); follow(reg.installing);
      reg.addEventListener("updatefound", () => follow(reg.installing));
      $("#app-update-go").onclick = () => { restart = true; if (reg.waiting) reg.waiting.postMessage("activate"); else location.reload(); };
      document.addEventListener("visibilitychange", () => { if (!document.hidden && Date.now() - asked > 3_600_000) { asked = Date.now(); reg.update().catch(() => {}); } });
    }).catch((e) => { $("#app-offline").textContent = T`Ohne Internet startet stv auf diesem Gerät nicht (${e.message}).`; $("#app-offline").hidden = false; });
  }

  function install() {
    if (installed()) return;
    $("#install").hidden = false;
    $("#install-ios").hidden = !ios; $("#install-other").hidden = ios;
    let prompt = null;
    window.addEventListener("beforeinstallprompt", (e) => { e.preventDefault(); prompt = e; $("#install-go").hidden = false; $("#install-other").hidden = true; });
    window.addEventListener("appinstalled", () => { $("#install").hidden = true; });
    $("#install-go").onclick = async () => { if (!prompt) return; const p = prompt; prompt = null; $("#install-go").hidden = true; await p.prompt(); };
  }

  if (active) { updates(); install(); }
  // iOS graut sonst Dateien mit unbekannter Endung wie .enc aus.
  if (ios) $("#file").removeAttribute("accept");
  return { active, installed };
})();
