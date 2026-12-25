#!/usr/bin/env python3
"""Bedient das fertige stv.exe unter Windows: Oberfläche über die Fernsteuerung von WebView2, Fenster und Dialoge über die Bedienungshilfen.
Aufruf: python e2e.py ORDNER_MIT_STV_EXE   (gebaut mit -p:DefineConstants=E2E; Pakete: playwright pywinauto cryptography pillow psutil; läuft im Workflow „Windows“)"""
import base64, io, json, os, pathlib, shutil, subprocess, sys, tempfile, time, traceback
sys.path.insert(0, str(pathlib.Path(__file__).parent))
import fixture, psutil
from playwright.sync_api import sync_playwright
from pywinauto import Desktop, keyboard
from PIL import ImageGrab

sys.stdout.reconfigure(encoding="utf-8", line_buffering=True)
EXE = pathlib.Path(sys.argv[1]).resolve() / "stv.exe"; ROOT = fixture.ROOT
passed = failed = 0


def check(ok, what):
    global passed, failed
    if ok: passed += 1; print("  ✓", what)
    else: failed += 1; print("  ✗", what); shot("Fehler")


def shot(name):
    """Bildschirmfoto ins Protokoll (nur künstliche Daten); so braucht der Lauf keinen Speicher für Artefakte."""
    img = ImageGrab.grab().convert("RGB"); img.thumbnail((1100, 800)); b = io.BytesIO(); img.save(b, "JPEG", quality=55); print(f"BILD {name} {base64.b64encode(b.getvalue()).decode()}")


last_error = None
pause = time.sleep   # mit offener Seite: über Playwright warten, sonst kommen keine Ereignisse an


def until(f, seconds=20):
    """Wartet, bis `f` etwas liefert; Fehler zählen als „noch nicht“ und stehen in `last_error`."""
    global last_error
    end = time.time() + seconds; last_error = None
    while time.time() < end:
        try:
            if r := f(): return r
        except Exception as e: last_error = e
        pause(.2)
    return None


tmp = pathlib.Path(tempfile.mkdtemp(prefix="stv-e2e-")).resolve(); support = tmp / "support"; support.mkdir()
plain = fixture.build(tmp / "daten"); database = tmp / "daten" / "Bilder" / "voll.sqlite"; shutil.move(plain, database)
(support / "settings.json").write_text(json.dumps({"Language": "de"}), encoding="utf-8")
def serve(script, folder):
    p = subprocess.Popen([sys.executable, "-I", str(ROOT / "scripts/test" / script), str(folder)], stdout=subprocess.PIPE, text=True); return p, p.stdout.readline().strip()
s3, s3_port = serve("s3_server.py", tmp / "daten" / "s3"); dav, dav_port = serve("webdav_server.py", tmp / "daten" / "dav")
desktop = Desktop(backend="uia")
windows = lambda title: [w for w in desktop.windows() if title in w.window_text()]


class App:
    def __init__(self, pw, *args):
        env = {**os.environ, "STV_SUPPORT": str(support)}
        self.process = subprocess.Popen([str(EXE), *map(str, args)], env=env)
        global pause
        pause = time.sleep
        def connect():
            b = pw.chromium.connect_over_cdp("http://127.0.0.1:9333")
            if any(p.url.startswith("stv://app/index") for c in b.contexts for p in c.pages): return b
            b.close()
        self.browser = until(connect, 60)
        if not self.browser:
            for p in psutil.process_iter(["name", "cmdline"]):
                if p.info["name"] == "msedgewebview2.exe" and "--type=" not in " ".join(p.info["cmdline"] or []): print("  ", " ".join(p.info["cmdline"])[:1500])
            raise RuntimeError(f"keine Fernsteuerung (stv.exe beendet: {self.process.poll()}): {last_error}")
        self.page = next(p for c in self.browser.contexts for p in c.pages if p.url.startswith("stv://app/index")); self.page.set_default_timeout(20000); pause = lambda sec: self.page.wait_for_timeout(sec * 1000)
        self.errors = []; self.page.on("pageerror", lambda e: self.errors.append(str(e)))
        self.page.wait_for_function("() => window.stv !== undefined"); self.window = until(lambda: desktop.window(process=self.process.pid, title_re=".*screentool viewer"))
        self.window.set_focus()
    def text(self, s): return self.page.inner_text(s)
    def hits(self, n): return until(lambda: self.text("#count").startswith(f"{n} Treffer"))
    def unlock(self, keep=False):
        self.page.wait_for_selector("#pw[open]"); self.page.fill("#pw-input", fixture.PASSWORD)
        if keep: self.page.check("#pw-keep")
        self.page.click("#pw-ok"); self.page.wait_for_selector("#pw", state="hidden")
    def thumbs(self, n): return until(lambda: self.page.evaluate("[...document.querySelectorAll('#list img[data-thumb]')].filter((i) => i.naturalWidth > 0).length") == n)
    def menu(self, *path):
        for name in path: item = until(lambda: next(i for i in self.window.descendants(control_type="MenuItem") if i.window_text() == name)); item.click_input(); time.sleep(.4)
    def close(self):
        global pause
        pause = time.sleep; self.window.close()
        try: self.process.wait(15)
        except subprocess.TimeoutExpired: self.process.kill(); check(False, "Fenster schließt")
        until(lambda: not any(p.info["name"] == "msedgewebview2.exe" and str(support) in " ".join(p.info["cmdline"] or []) for p in psutil.process_iter(["name", "cmdline"])), 15)


def guide(app): return next((p for c in app.browser.contexts for p in c.pages if "guide.de.html" in p.url), None)


def files(pw):
    print("1) Datei öffnen, Icon, Originale")
    app = App(pw, database); page = app.page
    check(app.hits(3) and app.thumbs(3), f"Datenbank offen, Vorschauen sichtbar: {app.text('#count')}")
    import ctypes
    big = ctypes.windll.user32.SendMessageW(app.window.handle, 0x7F, 1, 0); check(big != 0, "Fenster hat ein Icon"); shot("Start")
    page.fill("#q", "bahnhof"); check(app.hits(1), "Suche"); page.fill("#q", ""); app.hits(3)
    page.locator("#list tbody tr").first.click(); page.wait_for_selector("#detail[open]")
    check(app.text("#d-reveal") == "Im Explorer zeigen", "Knopf heißt „Im Explorer zeigen“")
    page.click("#d-reveal"); note = until(lambda: "Shots" in app.text("#d-file-note") and app.text("#d-file-note")); check(note and note.endswith("Bild 3 Übersicht.png"), f"Original gefunden: {note}")
    explorer = until(lambda: windows("2025")); check(explorer, "Explorer zeigt den Ordner"); [w.close() for w in explorer or []]
    original = tmp / "daten/Bilder/Shots/2025/Bild 3 Übersicht.png"; keep = original.read_bytes(); original.write_bytes(keep[:-1] + b"x")
    page.click("#d-open"); check(until(lambda: "verändert" in app.text("#d-file-note")), "veränderte Datei wird nicht geöffnet"); original.write_bytes(keep); page.click("#d-close")
    page.click("#origins-btn"); page.wait_for_selector("#origins[open]"); page.click("#or-pick")
    dialog = until(lambda: app.window.child_window(title_re="Ordner mit den Original.*", control_type="Window").wrapper_object()); check(dialog, "Ordnerauswahl öffnet sich")
    dialog.set_focus(); keyboard.send_keys("{ESC}"); pause(1); page.click("#or-close")
    page.evaluate("location.href = 'https://example.com/'"); pause(1); check(page.url.startswith("stv://app/"), "fremde Webseiten bleiben gesperrt")

    app.close()


def keys(pw):
    print("2) Tastatur, Hilfe, Projektseite")
    app = App(pw, database); page = app.page; app.hits(3)
    app.window.set_focus(); page.focus("#q"); keyboard.send_keys("^o"); pause(2)
    dialogs = [w for w in app.window.descendants(control_type="Window") if "Datenbank öffnen" in w.window_text()]; check(len(dialogs) == 1, f"Strg+O aus der Suche öffnet genau einen Dialog ({len(dialogs)})"); keyboard.send_keys("{ESC}"); pause(1)
    page.click("#help-btn"); check(until(lambda: windows("Anleitung")) and until(lambda: guide(app)), "„?“ öffnet die Anleitung"); shot("Hilfe")
    for w in windows("Anleitung"): w.close()
    pause(1); app.window.set_focus(); page.focus("#q"); keyboard.send_keys("{F1}"); pause(3); check(len(windows("Anleitung")) == 1, "F1 öffnet sie ebenfalls, genau einmal"); [w.close() for w in windows("Anleitung")]
    pause(1); app.window.set_focus(); app.menu("Hilfe", "Anleitung"); check(until(lambda: windows("Anleitung")), "Menü Hilfe > Anleitung"); [w.close() for w in windows("Anleitung")]
    opened = lambda: any("github.com/cgdd-code/screentool" in " ".join(p.info["cmdline"] or []) for p in psutil.process_iter(["cmdline"]))
    page.locator("#filters a.project").click(); check(until(opened, 30) and page.url.startswith("stv://app/"), "Link zum Projekt öffnet den Standardbrowser")

    app.close()


def storage(pw):
    print("3) S3-Speicher")
    app = App(pw, database); page = app.page; app.hits(3)
    app.window.set_focus(); page.click("#s3-btn"); page.click("#s3-help"); check(until(lambda: windows("Anleitung")) and until(lambda: guide(app).url.endswith("#g-publish")), "Hilfe aus dem S3-Fenster springt zum Abschnitt"); [w.close() for w in windows("Anleitung")]
    for k, v in {"endpoint": f"http://127.0.0.1:{s3_port}", "bucket": "test-bucket", "prefix": "ab lage", "key": "leser", "secret": "falsch"}.items(): page.fill("#s3-" + k, v)
    page.click("#s3-ok"); check(until(lambda: "geheime Schlüssel passt nicht" in app.text("#s3-error")), "falscher Schlüssel wird gemeldet")
    page.fill("#s3-secret", "geheim-lesen-für-test"); page.check("#s3-keep"); page.click("#s3-ok"); app.unlock()
    check(app.hits(3) and "Vorschauen nach Bedarf" in app.text("#dbinfo") and app.thumbs(3), f"verbunden, Vorschauen aus dem Paket: {app.text('#remote-text')}"); shot("S3")
    page.locator("#list tbody tr").first.click(); check(until(lambda: page.evaluate("document.querySelector('#d-img').naturalWidth") == 800), "große Vorschau"); page.click("#d-close"); pause(2.5)
    check(not app.errors, f"keine Fehler auf der Seite {app.errors[:2]}"); app.close()
    s3.kill(); app = App(pw); page = app.page
    page.click("#s3-saved"); app.unlock(); check(app.hits(3) and app.thumbs(3), "nach Neustart ohne Netz: gemerkte Datenbank durchsuchbar")

    app.close()


def webdav(pw):
    print("4) WebDAV")
    app = App(pw); page = app.page
    def connect(password):
        app.window.set_focus(); page.focus("#q") if page.is_enabled("#q") else None; keyboard.send_keys("^+k")
        d = until(lambda: app.window.child_window(title="Datenbank vom WebDAV-Server", control_type="Window").wrapper_object())
        edits = {e.element_info.automation_id: e for e in d.descendants(control_type="Edit")}
        edits["url"].set_edit_text(f"http://127.0.0.1:{dav_port}/ordner"); edits["user"].set_edit_text("tester"); edits["password"].set_focus(); keyboard.send_keys(password, with_spaces=True)
        next(b for b in d.descendants(control_type="Button") if b.window_text() == "Verbinden").click_input(); return d
    d = connect("falsch"); check(until(lambda: any("Anmeldung abgelehnt" in t.window_text() for t in d.descendants(control_type="Text"))), "falsches Passwort wird gemeldet"); shot("WebDAV-Dialog")
    next(b for b in d.descendants(control_type="Button") if b.window_text() == "Abbrechen").click_input(); pause(.5)
    connect("geheim-für-test"); page.wait_for_function("() => window.STV_DB_NAME === 'screentool.sqlite.enc'"); app.unlock(keep=True)
    check(app.hits(3) and app.thumbs(3), "Datenbank vom Server offen"); shot("WebDAV")
    app.close(); app = App(pw); page = app.page
    check(app.hits(3) and not page.is_visible("#pw"), "nach Neustart: gleiche Datenbank, Passwort gemerkt")
    page.fill("#q", "Übersicht"); app.hits(3); (tmp / "daten/dav/ordner/screentool.sqlite.enc").write_bytes((tmp / "daten/neu.enc").read_bytes())
    button = lambda name: next(b for b in app.window.descendants(control_type="Button") if b.window_text() == name)
    until(lambda: button("Jetzt nachsehen")).click_input(); show = until(lambda: button("Jetzt anzeigen")); check(show and app.hits(3), "neue Fassung wird nur gemeldet")
    show.click_input(); check(app.hits(4) and page.input_value("#q") == "Übersicht", "nach Klick angezeigt, Suche bleibt")
    stored = "".join(p.read_text(encoding="utf-8", errors="ignore") for p in support.glob("*.json")); check("geheim" not in stored and fixture.PASSWORD not in stored, "keine Passwörter in Dateien")
    app.menu("Sprache / Language", "English"); check(until(lambda: page.get_attribute("html", "lang") == "en" and "results" in app.text("#count") and "no category" in app.text("#f-categories")), "Umschalten auf Englisch"); shot("Englisch")
    app.menu("File", "WebDAV Connection …"); until(lambda: next(b for b in app.window.descendants(control_type="Button") if b.window_text() == "Disconnect")).click_input()
    check(until(lambda: page.is_visible("#dropzone")) and not list((support / "webdav").glob("*")), "Trennen entfernt die lokale Kopie")
    left = subprocess.run(["cmdkey", "/list"], capture_output=True, text=True, errors="ignore").stdout; check("screentool-viewer" not in left, "  und die Passwörter")
    app.close()


with sync_playwright() as pw:
    for section in (files, keys, storage, webdav):
        try: section(pw)
        except Exception: failed += 1; print("  ✗ Abbruch", traceback.format_exc()[-900:], "zuletzt:", last_error); shot("Abbruch")
        subprocess.run(["taskkill", "/f", "/t", "/im", "stv.exe"], capture_output=True); time.sleep(2)
s3.kill(); dav.kill()
print(f"\n{passed} bestanden, {failed} fehlgeschlagen"); sys.exit(failed > 0)
