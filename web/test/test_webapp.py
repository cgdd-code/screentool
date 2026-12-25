#!/usr/bin/env python3
"""Prüft die installierbare Web-App (dist/webapp, ADR 0009) in Handy-Emulation: offline starten, neue Version, S3, Face ID/Fingerabdruck, Bedienung.

Aufruf: web/.venv/bin/python -I web/test/test_webapp.py --s3 ORDNER [--browser chromium|webkit] [--shots ORDNER]     (ORDNER aus st-selftest --keep)
Chromium simuliert den Fingerabdruck mit einem virtuellen Gerät samt „prf“. WebKit kann das nicht, dort antwortet ein nachgestelltes navigator.credentials.
"""
import argparse, functools, http.server, json, os, pathlib, shutil, subprocess, sys, tempfile, threading
from playwright.sync_api import sync_playwright

ROOT = pathlib.Path(__file__).resolve().parents[2]
PW, NEW = "Grün-Käse-42-tüv", "Neues-Passwort-77-äöü"
passes = failures = 0


def check(ok, text):
    global passes, failures
    passes += bool(ok); failures += not ok
    print(("  ✓ " if ok else "  ✗ ") + text)


class Web:
    """Webserver für die Web-App; lässt sich abschalten und auf demselben Port neu starten."""
    def __init__(self, folder): self.folder, self.port, self.log, self.srv = folder, 0, [], None; self.start()
    def start(self):
        log = self.log
        class H(http.server.SimpleHTTPRequestHandler):
            def log_message(self, *a): log.append(self.path)
        self.srv = http.server.ThreadingHTTPServer(("127.0.0.1", self.port), functools.partial(H, directory=str(self.folder)))
        self.port = self.srv.server_port; threading.Thread(target=self.srv.serve_forever, daemon=True).start()
    def stop(self): self.srv.shutdown(); self.srv.server_close()


# Nachgestellte Passkeys für WebKit: derselbe Passkey und dasselbe Salz ergeben immer denselben geheimen Wert.
MOCK = """(() => {
  const st = window.__bio = { cancel: false, prf: true, atCreate: true, uv: true, calls: [], removed: 0 };
  const flags = () => { const a = new Uint8Array(37); a[32] = st.uv ? 5 : 1; return a.buffer; };
  const secret = async (id, salt) => crypto.subtle.digest('SHA-256', new Uint8Array([...new Uint8Array(id), ...new Uint8Array(salt.buffer || salt)]));
  const no = () => { throw new DOMException('nein', 'NotAllowedError'); };
  window.PublicKeyCredential = class { static async isUserVerifyingPlatformAuthenticatorAvailable() { return true; } static async getClientCapabilities() { return {}; } static async signalUnknownCredential() { st.removed++; } };
  Object.defineProperty(navigator, 'credentials', { configurable: true, value: {
    async create({ publicKey: k }) { st.calls.push('create'); if (st.cancel) no(); const id = crypto.getRandomValues(new Uint8Array(16)).buffer, s = await secret(id, k.extensions.prf.eval.first);
      return { rawId: id, response: { getAuthenticatorData: flags }, getClientExtensionResults: () => st.prf ? { prf: { enabled: true, ...(st.atCreate ? { results: { first: s } } : {}) } } : {} }; },
    async get({ publicKey: k }) { st.calls.push('get'); if (st.cancel) no(); const s = await secret(k.allowCredentials[0].id, k.extensions.prf.eval.first);
      return { rawId: k.allowCredentials[0].id, response: { authenticatorData: flags() }, getClientExtensionResults: () => ({ prf: { results: { first: s } } }) }; } } });
})()"""

# Zu kleine Tippflächen, Eingabefelder unter 16 px (iOS vergrößert dann die Seite), Teile außerhalb des Bildschirms
TOUCH_JS = """(sel) => { const bad = [], root = document.querySelector(sel);
  if (document.documentElement.scrollWidth > innerWidth) bad.push('Seite zu breit');
  for (const e of root.querySelectorAll('button, .button, select, input:not([type=checkbox]):not([type=range])')) {
    const r = e.getBoundingClientRect(); if (!r.width || !r.height || e.closest('dialog') && !e.closest('dialog').open) continue;
    const n = e.id || e.textContent.trim().slice(0, 20);
    if (r.height < 35.5) bad.push(`${n} nur ${Math.round(r.height)} hoch`);
    if (r.left < -1 || r.right > innerWidth + 1) bad.push(`${n} ragt hinaus`);
    if (/INPUT|SELECT/.test(e.tagName) && parseFloat(getComputedStyle(e).fontSize) < 16) bad.push(`${n} Schrift unter 16 px`); }
  return bad; }"""


def run(base, name, shots):
    base, tmp = pathlib.Path(base), pathlib.Path(tempfile.mkdtemp(prefix="stv-webapp-"))
    app = tmp / "web" / "app"; shutil.copytree(ROOT / "dist/webapp", app)
    root = tmp / "s3"; shutil.copytree(base / "s3", root)
    text = root / "test-bucket" / "ab lage" / "screentool-text.sqlite.gz.enc"; shutil.copy(base / "s3-erste.enc", text)
    s3 = subprocess.Popen([sys.executable, "-I", str(ROOT / "scripts/test/s3_server.py"), str(root)], stdout=subprocess.PIPE, text=True)
    s3port, web, errors = s3.stdout.readline().strip(), Web(tmp / "web"), []
    try:
        with sync_playwright() as p:
            dev = {k: v for k, v in p.devices["Pixel 7" if name == "chromium" else "iPhone 15"].items() if k != "default_browser_type"}
            ctx = getattr(p, name).launch_persistent_context(str(tmp / "profil"), headless=True, locale="de-DE", **dev)
            ctx.set_default_timeout(12000); page = ctx.new_page(); page.on("pageerror", lambda e: errors.append(str(e)))
            page.on("console", lambda m: errors.append(m.text) if "Content Security Policy" in m.text or "Content-Security-Policy" in m.text else None)
            bio = None
            if name == "chromium":
                cdp = ctx.new_cdp_session(page); cdp.send("WebAuthn.enable")
                bio = cdp.send("WebAuthn.addVirtualAuthenticator", {"options": {"protocol": "ctap2", "ctap2Version": "ctap2_1", "transport": "internal", "hasResidentKey": True, "hasUserVerification": True,
                               "hasPrf": True, "isUserVerified": True, "automaticPresenceSimulation": True}})["authenticatorId"]
                # Das virtuelle Gerät sperrt sich nach einer abgelehnten Prüfung dauerhaft; die Ablehnung kommt deshalb von hier, alles andere ist echt.
                page.add_init_script("""(() => { window.__no = false; for (const f of ['create', 'get']) { const o = navigator.credentials[f].bind(navigator.credentials);
                  navigator.credentials[f] = (x) => window.__no ? Promise.reject(new DOMException('nein', 'NotAllowedError')) : o(x); } })()""")
            else: page.add_init_script(MOCK)

            def allow(ok):
                page.evaluate("(x) => { if (window.__bio) __bio.cancel = !x; else window.__no = !x; }", ok)
            def shot(n):
                if shots: page.wait_for_timeout(200); page.screenshot(path=str(shots / f"webapp-{name}-{n}.png"), scale="css")
            def ready(): page.wait_for_function("() => window.stv !== undefined"); page.wait_for_timeout(300)
            def status(t): page.wait_for_function("(t) => document.querySelector('#remote-text').textContent.includes(t)", arg=t)
            def rows(): page.wait_for_selector("#list tbody tr"); return page.locator("#list tbody tr").count()
            def visible(s): page.wait_for_selector(s, state="visible")
            def hidden(s): page.wait_for_selector(s, state="hidden")
            def password(x): visible("#pw"); page.fill("#pw-input", x); page.tap("#pw-ok")
            def stored(k): return page.evaluate("(k) => STVCache.get(k).then((x) => !!x)", k)
            def tiny(sel, what): m = page.evaluate(TOUCH_JS, sel); check(not m, f"Bedienung mit dem Finger, {what} {m or ''}")

            print(f"1) Installieren und offline starten ({name})")
            page.goto(f"http://localhost:{web.port}/app/"); ready()
            check(visible("#install") is None and page.is_visible("#install-ios" if name == "webkit" else "#install-other"), "Hinweis zum Installieren passt zum Gerät")
            tiny("body", "Startseite"); shot("1-start")
            page.evaluate("() => navigator.serviceWorker.ready.then(() => true)")
            m = page.evaluate("async () => { const l = document.querySelector('link[rel=manifest]').href, m = await (await fetch(l)).json(); const s = await Promise.all([...m.icons.map((i) => i.src), 'apple-touch-icon.png'].map(async (i) => { const b = await createImageBitmap(await (await fetch(i)).blob()); return b.width + 'x' + b.height; })); return [m.display, m.icons.map((i) => i.sizes), s]; }")
            check(m[0] == "standalone" and m[2] == m[1] + ["180x180"], f"Manifest und Icons in den genannten Größen {m[2]}")
            if name == "chromium":
                bad = [x["errorId"] for x in cdp.send("Page.getInstallabilityErrors")["installabilityErrors"]]
                check(set(bad) <= {"in-incognito"}, f"Chromium hält die Seite für installierbar {bad}")
            web.stop(); page.reload(); ready()
            check(page.is_visible("#s3-start"), "startet ohne den Webserver")
            page.goto(f"http://localhost:{web.port}/app/?quelle=startbildschirm"); ready(); check(True, "  auch mit Zusatz in der Adresse"); web.start()

            print("2) S3-Speicher und Fingerabdruck einrichten")
            page.tap("#s3-start"); tiny("#s3", "S3-Fenster"); shot("2-s3")
            check(page.evaluate("document.activeElement.tagName") != "INPUT", "Bildschirmtastatur springt nicht von selbst auf")
            check(page.locator("#s3-ok").evaluate("(e) => e.getBoundingClientRect().bottom <= innerHeight"), "„Verbinden“ ist ohne Scrollen sichtbar")
            for k, v in {"endpoint": f"http://127.0.0.1:{s3port}", "bucket": "test-bucket", "prefix": "ab lage", "key": "leser", "secret": "geheim-lesen-für-test"}.items(): page.fill("#s3-" + k, v)
            page.check("#s3-keep"); page.tap("#s3-ok"); visible("#pw"); tiny("#pw", "Passwortfenster")
            check(not page.is_visible("#pw-bio"), "ohne Einrichtung kein Fingerabdruck-Knopf"); password(PW)
            check(rows() == 6, "verbunden, 6 Bilder"); visible("#unlock-offer"); tiny("body", "Trefferliste"); shot("3-angebot")
            allow(False); page.tap("#unlock-go"); page.wait_for_function("() => /Nicht eingerichtet/.test(document.querySelector('#unlock-text').textContent)")
            check(not stored("unlock"), "abgebrochen: nichts gespeichert, Meldung erscheint"); allow(True)
            page.tap("#unlock-go"); page.wait_for_function("() => /Eingerichtet/.test(document.querySelector('#unlock-text').textContent)"); check(stored("unlock"), "eingerichtet")
            raw = page.evaluate("async () => { const u = await STVCache.get('unlock'); return new TextDecoder('latin1').decode(u.box) + JSON.stringify(Object.keys(u)) + JSON.stringify([localStorage, sessionStorage]); }")
            check("Käse" not in raw and "Grün" not in raw and "secret" not in raw, "Passwort liegt nur verschlüsselt auf dem Gerät")

            print("3) Neustart ohne Internet, Öffnen mit Fingerabdruck")
            page.wait_for_timeout(600); web.stop(); pathlib.Path(str(root) + ".json").write_text(json.dumps({"fail": {"GET": [500, 999], "HEAD": [500, 999]}}))
            page.reload(); ready(); visible("#pw-bio"); tiny("#pw", "Passwortfenster mit Fingerabdruck"); shot("4-entsperren")
            check(page.evaluate("document.activeElement.id") == "pw-bio", "Knopf ist vorgewählt, Tastatur bleibt zu")
            allow(False); page.tap("#pw-bio"); visible("#pw-error")
            check("noch einmal" in page.inner_text("#pw-error") and page.is_visible("#pw-bio") and stored("unlock"), "abgelehnt: neuer Versuch oder Passwort möglich"); page.wait_for_function("() => { const b = document.querySelector('#pw-bio'); return !b.disabled && getComputedStyle(b).opacity === '1'; }"); shot("5-abgelehnt")
            allow(True); page.tap("#pw-bio"); hidden("#pw"); check(rows() == 6, "geöffnet ohne Passwort und ohne Internet"); status("geladene Fassung vom")
            check(not page.is_visible("#unlock-offer"), "Angebot erscheint nicht noch einmal")
            page.reload(); ready(); password(PW); hidden("#pw"); check(rows() == 6 and stored("unlock"), "Passwort geht weiterhin, Einrichtung bleibt")
            web.start(); pathlib.Path(str(root) + ".json").write_text("{}")

            print("4) Passwort der Datenbank ändert sich")
            changed = page.evaluate("""async ([b64, a, b]) => { const u = Uint8Array.from(atob(b64), (c) => c.charCodeAt(0)); const x = await STVCrypt.encrypt(await STVCrypt.decrypt(u, a), b); let s = ''; for (const c of x) s += String.fromCharCode(c); return btoa(s); }""",
                                    [__import__("base64").b64encode((base / "s3-zweite.enc").read_bytes()).decode(), PW, NEW])
            page.wait_for_timeout(1100); text.write_bytes(__import__("base64").b64decode(changed))
            page.evaluate("window.dispatchEvent(new Event('online'))"); status("neue Fassung"); page.tap("#remote-load"); password(NEW); hidden("#pw"); status("aktuell")
            page.wait_for_function("() => STVCache.get('unlock').then((x) => !x)"); check(True, "altes hinterlegtes Passwort wird gelöscht")
            page.wait_for_timeout(1500); page.reload(); ready(); visible("#pw"); check(not page.is_visible("#pw-bio"), "danach zuerst nur das neue Passwort"); password(NEW); hidden("#pw"); visible("#unlock-offer")
            page.tap("#unlock-no"); hidden("#unlock-offer")
            page.evaluate("document.querySelector('#s3-btn').click()"); visible("#s3-unlock"); check("Einrichten" in page.inner_text("#s3-unlock-btn"), "„Nicht jetzt“: später im S3-Fenster möglich")
            page.tap("#s3-unlock-btn"); page.wait_for_function("() => document.querySelector('#s3-unlock-btn').textContent === 'Ausschalten'"); shot("6-s3-eingerichtet"); tiny("#s3", "S3-Fenster nach dem Einrichten"); page.tap("#s3-cancel")
            # Hinterlegtes Passwort passt nicht: z. B. aus einer alten Sicherung des Geräts
            page.evaluate("async ([a, b]) => { await STVUnlock.setup(a); }", ["ganz-falsch", 0]); page.reload(); ready(); visible("#pw-bio"); page.tap("#pw-bio"); visible("#pw-error")
            check("passt nicht mehr" in page.inner_text("#pw-error") and not page.is_visible("#pw-bio") and not stored("unlock"), "falsches hinterlegtes Passwort wird verworfen"); password(NEW); hidden("#pw"); check(rows() == 6, "  mit dem richtigen geht es weiter")

            print("5) Ausschalten und Löschen")
            openS3 = lambda: (page.evaluate("document.querySelector('#s3-btn').click()"), visible("#s3-unlock"))
            openS3(); page.tap("#s3-unlock-btn"); page.wait_for_function("() => document.querySelector('#s3-unlock-btn').textContent === 'Ausschalten'"); page.tap("#s3-unlock-btn")
            page.wait_for_function("() => document.querySelector('#s3-unlock-btn').textContent === 'Einrichten'"); check(not stored("unlock") and stored("database"), "ausgeschaltet, Datenbank bleibt gemerkt")
            if bio: check(len(cdp.send("WebAuthn.getCredentials", {"authenticatorId": bio})["credentials"]) <= 4, "Passkeys verwaltet")
            else:
                page.evaluate("__bio.atCreate = false; __bio.calls = []"); page.tap("#s3-unlock-btn"); page.wait_for_function("() => document.querySelector('#s3-unlock-btn').textContent === 'Ausschalten'")
                check(page.evaluate("__bio.calls.join()") == "create,get", "Gerät liefert den Schlüssel erst beim zweiten Schritt: geht auch"); page.tap("#s3-unlock-btn"); page.wait_for_function("() => document.querySelector('#s3-unlock-btn').textContent === 'Einrichten'")
                for k in ("prf", "uv"):
                    page.evaluate(f"__bio.prf = __bio.uv = true; __bio.{k} = false; __bio.removed = 0"); page.tap("#s3-unlock-btn"); page.wait_for_selector("#s3-unlock-text.error")
                    check("unterstützt" in page.inner_text("#s3-unlock-text") and not stored("unlock") and page.evaluate("__bio.removed") == 1, f"Gerät ohne {k}: verständliche Absage, nichts gespeichert, Passkey aufgeräumt")
                page.evaluate("__bio.prf = __bio.uv = true")
            page.tap("#s3-unlock-btn"); page.wait_for_function("() => document.querySelector('#s3-unlock-btn').textContent === 'Ausschalten'")
            page.tap("#s3-forget"); page.wait_for_function("() => /nichts mehr/.test(document.querySelector('#s3-now').textContent)")
            check(not any(stored(k) for k in ("unlock", "database", "connection")) and not page.is_visible("#s3-unlock"), "„Gemerktes löschen“ entfernt auch das hinterlegte Passwort"); page.tap("#s3-cancel")

            print("6) Bedienung")
            page.tap("#toggle-filters"); visible("#filters"); tiny("#filters", "Filter"); shot("7-filter")
            if name == "chromium":
                cdp.send("Input.dispatchKeyEvent", {"type": "keyDown", "key": "Escape", "code": "Escape", "windowsVirtualKeyCode": 27}); hidden("#filters"); check(True, "Zurück schließt den Filter, nicht die App")
            else: page.tap("#toggle-filters")
            page.tap("#list tbody tr >> nth=0"); visible("#detail"); page.wait_for_function("() => document.querySelector('#d-img').naturalWidth > 0"); tiny("#detail", "Einzelansicht"); shot("8-detail")
            first = page.inner_text("#d-title")
            swipe = """(d) => { const v = document.querySelector('#d-view'), r = v.getBoundingClientRect(), y = r.top + r.height / 2; let x = r.left + r.width / 2; v.setPointerCapture = () => {};
              const f = (t, x) => v.dispatchEvent(new PointerEvent(t, { pointerId: 7, pointerType: 'touch', button: 0, clientX: x, clientY: y, bubbles: true })); f('pointerdown', x); for (let i = 1; i < 6; i++) f('pointermove', x + d * i / 5); f('pointerup', x + d); }"""
            page.evaluate(swipe, -120); second = page.inner_text("#d-title"); page.evaluate(swipe, 120); check(second != first and page.inner_text("#d-title") == first, "Wischen blättert vor und zurück")
            page.tap("#d-zoom-in"); page.evaluate(swipe, -120); check(page.inner_text("#d-title") == first, "  vergrößert verschiebt Wischen das Bild"); page.tap("#d-close")

            size = page.viewport_size
            for w, h in ((320, 568), (375, 667), (430, 932), (667, 375), (932, 430), (820, 1180)):
                page.set_viewport_size({"width": w, "height": h}); page.wait_for_timeout(120); bad = page.evaluate(TOUCH_JS, "body")
                page.evaluate("document.querySelector('#s3-btn').click()"); page.wait_for_timeout(60); bad += page.evaluate(TOUCH_JS, "#s3"); page.tap("#s3-cancel")
                page.tap("#list tbody tr >> nth=0"); page.wait_for_timeout(80); bad += page.evaluate(TOUCH_JS, "#detail"); page.tap("#d-close"); check(not bad, f"{w}x{h}: alles erreichbar und groß genug {bad or ''}")
            page.set_viewport_size(size)

            print("7) Neue Version")
            check(not page.is_visible("#app-update"), "ohne neue Version kein Hinweis")
            build(app, "stv-zweite", broken=True); page.evaluate("() => navigator.serviceWorker.getRegistration().then((r) => r.update()).catch(() => {})"); page.wait_for_timeout(1200)
            check(not page.is_visible("#app-update"), "halb veröffentlichte Fassung (Prüfsumme falsch) wird nicht übernommen")
            build(app, "stv-dritte"); page.evaluate("() => navigator.serviceWorker.getRegistration().then((r) => r.update())"); visible("#app-update"); shot("9-neue-version")
            check(page.title() != "stv-dritte" and page.locator("#list tbody tr").count() == 6, "Hinweis erscheint, die offene Datenbank bleibt")
            page.tap("#app-update-go"); page.wait_for_function("() => document.title === 'stv-dritte'"); ready(); check(True, "„Neu starten“ lädt die neue Version")
            page.wait_for_function("() => caches.keys().then((k) => k.filter((x) => x.startsWith('stv-app-')).length === 1)"); check(True, "alte Fassung aufgeräumt")
            web.stop(); page.reload(); ready(); check(page.title() == "stv-dritte", "neue Version startet offline"); web.start()
            keys = page.evaluate("async () => { const r = []; for (const k of await caches.keys()) for (const q of await (await caches.open(k)).keys()) r.push(q.url); return r; }")
            check(keys and all(f":{web.port}/app/" in k for k in keys), "im Programmspeicher liegen nur Programmdateien, keine S3-Daten")
            check(not errors, f"keine Fehler, keine CSP-Verstöße {errors[:3]}")
            ctx.close()

            print("8) stv.html bleibt eigenständig")
            b = getattr(p, name).launch(); g = b.new_page(); g.goto((ROOT / "dist/stv.html").as_uri()); g.wait_for_function("() => window.stv !== undefined"); g.wait_for_timeout(300)
            html = (ROOT / "dist/stv.html").read_text(encoding="utf-8")
            check('rel="manifest"' not in html.split("<body>")[0] and "worker-src" not in html.split("<body>")[0] and "@@" not in html.split("<body>")[0] and not g.is_visible("#install"), "kein Manifest, kein Service Worker, kein Installationshinweis")
            check(not g.evaluate("STVUnlock.possible()"), "kein Fingerabdruck außerhalb der Web-App"); b.close()
    finally:
        s3.kill(); web.stop(); shutil.rmtree(tmp, ignore_errors=True)
    print(f"\n{passes} bestanden, {failures} fehlgeschlagen")
    return failures == 0


def build(app, title, broken=False):
    """Andere Programmfassung veröffentlichen: neuer Titel, neue Prüfsumme (oder absichtlich die alte)."""
    import hashlib, re
    page = re.sub(r"<title>.*?</title>", f"<title>{title}</title>", (app / "index.html").read_text(encoding="utf-8"), count=1)
    old = hashlib.sha256((app / "index.html").read_bytes()).hexdigest(); (app / "index.html").write_text(page, encoding="utf-8"); new = hashlib.sha256((app / "index.html").read_bytes()).hexdigest()
    sw = (app / "sw.js").read_text(encoding="utf-8"); sw = re.sub(r'("index.html": ")[0-9a-f]{64}', lambda m: m[1] + ("0" * 64 if broken else new), sw)
    (app / "sw.js").write_text(re.sub(r'(PREFIX \+ ")[^"]+', lambda m: m[1] + title, sw), encoding="utf-8")


if __name__ == "__main__":
    ap = argparse.ArgumentParser(); ap.add_argument("--s3", required=True); ap.add_argument("--browser", default="chromium", choices=["chromium", "webkit"]); ap.add_argument("--shots")
    a = ap.parse_args(); shots = pathlib.Path(a.shots) if a.shots else None
    if shots: shots.mkdir(parents=True, exist_ok=True)
    sys.exit(0 if run(a.s3, a.browser, shots) else 1)
