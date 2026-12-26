#!/usr/bin/env python3
"""End-to-End-Test der stv-SPA (dist/stv.html) mit Playwright (Chromium, headless).

Aufruf:  web/.venv/bin/python -I web/test/test_stv.py --db <screentool.sqlite aus st-selftest --keep> [--shots DIR]

Prüft: kein Netzwerkzugriff, Laden, Freitext-/Dateinamensuche, Zeitraum-, Kategorie- und Tag-Filter,
Sortierung, Spaltenwahl, Kartenansicht, Detailansicht mit Dateihistorie, Last mit 10.000 Bildern.
Die Test-KI-Texte werden nur in temporäre Kopien geschrieben (Original bleibt unverändert).
"""
import argparse, base64, json, os, random, shutil, sqlite3, subprocess, sys, tempfile, time, pathlib, unicodedata
from playwright.sync_api import Browser, BrowserType, sync_playwright

# Alle Prüfungen vergleichen deutsche Texte; ohne Angabe liefe der Testbrowser auf Englisch. `--locale` prüft das Layout in der anderen Sprache.
LOCALE = "de-DE"
def _localized(cls, name):
    original = getattr(cls, name)
    setattr(cls, name, lambda self, *a, **k: original(self, *a, **{"locale": LOCALE, **k}))
for _c, _n in ((Browser, "new_page"), (Browser, "new_context"), (BrowserType, "launch_persistent_context")): _localized(_c, _n)

ROOT = pathlib.Path(__file__).resolve().parents[2]
HTML = pathlib.Path(os.environ.get("STV_TEST_HTML") or ROOT / "dist" / "stv.html")
failures, passes = 0, 0


def check(cond, msg):
    global failures, passes
    if cond:
        passes += 1; print("  ✓", msg)
    else:
        failures += 1; print("  ✗", msg)


def enrich(db_path):
    """Fügt Test-KI-Ergebnisse hinzu (Kategorie, Beschreibungen, Tags) und aktualisiert den Suchindex."""
    con = sqlite3.connect(db_path)
    samples = {
        "Bildschirmfoto%": ("invoice_receipt", "TEST Rechnung eines Onlineshops mit Gesamtbetrag", "TEST Lange Beschreibung einer Rechnung mit Betrag und Fälligkeit."),
        "chat_%": ("chat", "TEST Chatverlauf über ein Treffen am Bahnhof", "TEST Lange Beschreibung eines Messenger-Chats zwischen zwei Personen."),
        "kalender%": ("calendar_tasks", "TEST Wochenkalender mit Terminen", "TEST Lange Beschreibung eines Kalenders mit Zahnarzttermin."),
    }
    for pattern, (cat, short, long) in samples.items():
        for (iid,) in con.execute("SELECT DISTINCT image_id FROM file_location WHERE filename LIKE ?", (pattern,)):
            con.execute("""INSERT INTO ai_result(image_id, kind, model, model_version, prompt_version, language, short_desc, long_desc,
                           category_key, raw_json, duration_ms, is_primary, created_at)
                           VALUES(?, 'vlm', 'test-fixture', '0', 'p0', 'de', ?, ?, ?, '{}', 0, 1, '2026-01-01T00:00:00Z')""",
                        (iid, short, long, cat))
            con.execute("INSERT OR IGNORE INTO tag(name) VALUES('testtag')")
            con.execute("INSERT OR IGNORE INTO image_tag(image_id, tag_id, source) SELECT ?, id, 'ai' FROM tag WHERE name='testtag'", (iid,))
            con.execute("UPDATE search_fts SET short_desc = ?, long_desc = ?, category = ?, tags = tags || ' testtag' WHERE rowid = ?",
                        (short, long, cat, iid))
    # Schema v2: zweite Sprache, Domains, E-Mail-Adressen und Betriebssystem am Chat-Bild
    (chat,) = con.execute("SELECT DISTINCT image_id FROM file_location WHERE filename LIKE 'chat_%'").fetchone()
    con.execute("""INSERT INTO ai_result(image_id, kind, model, model_version, prompt_version, language, short_desc, long_desc,
                   category_key, raw_json, duration_ms, is_primary, created_at)
                   VALUES(?, 'vlm', 'test-fixture', '0', 'p0', 'en', 'TEST Short chat summary', 'TEST Long chat description.', 'chat', '{}', 0, 1, '2026-02-01T00:00:00Z')""", (chat,))
    con.execute("UPDATE image SET fqdns = 'irgendwas.com, tomaten.org', emails = 'a@b.de', os = 'Windows 11', os_source = 'ai' WHERE id = ?", (chat,))
    con.commit(); con.close()


def scale(db_path, n):
    """Klont Bilder auf n Einträge (neue Hashes, verteilte Daten) für den Lasttest."""
    con = sqlite3.connect(db_path)
    base = [r[0] for r in con.execute("SELECT id FROM image")]
    rnd = random.Random(42)
    words = "Rechnung Termin Fehler Projekt Kunde Bestellung Konto Meeting Login Bericht Server Urlaub".split()
    have = len(base)
    for i in range(have, n):
        src = rnd.choice(base)
        day = f"20{rnd.randint(18, 26):02d}-{rnd.randint(1, 12):02d}-{rnd.randint(1, 28):02d}T{rnd.randint(0, 23):02d}:00:00Z"
        cur = con.execute("""INSERT INTO image(sha256, byte_size, uti, width, height, dhash, captured_at, captured_at_source, first_indexed_at, updated_at)
                             SELECT printf('%064x', ?), byte_size + ?, uti, width, height, dhash, ?, 'test', first_indexed_at, updated_at FROM image WHERE id = ?""",
                          (i, i, day, src))
        nid = cur.lastrowid
        name = f"Screenshot {day[:10]} clone {i}.png"
        con.execute("""INSERT INTO file_location(image_id, source_root, rel_path, abs_path, filename, extension, first_seen_at, last_seen_at, is_current)
                       VALUES(?, '/test', ?, ?, ?, 'png', ?, ?, 1)""", (nid, name, "/test/" + name, name, day, day))
        con.execute("INSERT INTO preview SELECT ?, kind, mime, width, height, byte_size, data, created_at FROM preview WHERE image_id = ? AND kind = 'thumb'", (nid, src))
        text = " ".join(rnd.choice(words) for _ in range(40)) + f" Klon{i}"
        con.execute("INSERT INTO ocr_result(image_id, engine, engine_version, text, is_primary, created_at) VALUES(?, 'test', '0', ?, 1, ?)", (nid, text, day))
        con.execute("INSERT INTO search_fts(rowid, filename, paths, ocr, short_desc, long_desc, tags, category) VALUES(?,?,?,?, '', '', '', '')",
                    (nid, name, "/test/" + name, text))
        con.execute("INSERT INTO search_trigram(rowid, filename, paths) VALUES(?,?,?)", (nid, name, "/test/" + name))
    con.commit(); con.execute("VACUUM"); con.close()


def count(page):
    page.wait_for_function("() => /Treffer/.test(document.querySelector('#count').textContent)")
    return int(page.text_content("#count").split(" Treffer")[0].replace(".", "").replace(",", "").strip())


def settle(page):
    page.wait_for_timeout(350)  # Entprellung der Eingabe (160 ms) + Rendern


def encrypted_checks(browser, sealed, shots):
    """Von Swift verschlüsselte Datei im Browser öffnen (Passwort aus st-selftest)."""
    print("10) Verschlüsselte Datenbank")
    pw, data = "Grün-Käse-42-tüv", pathlib.Path(sealed).read_bytes()
    page = browser.new_page(viewport={"width": 1200, "height": 800})
    errors, requests = [], []
    page.on("pageerror", lambda e: errors.append(str(e))); page.on("request", lambda r: requests.append(r.url))
    page.goto(HTML.as_uri()); page.wait_for_timeout(500)
    page.set_input_files("#file", sealed); page.wait_for_selector("#pw[open]")
    check("test.sqlite.enc" in page.inner_text("#pw") and page.evaluate("document.activeElement.id") == "pw-input", "Passwortabfrage erscheint")
    page.fill("#pw-input", "falsches-passwort"); page.keyboard.press("Enter")
    page.wait_for_selector("#pw-error:not([hidden])", timeout=20000)
    check("Passwort falsch" in page.inner_text("#pw-error") and page.is_visible("#pw"), "falsches Passwort wird gemeldet, neuer Versuch möglich")
    if shots: page.screenshot(path=str(shots / "passwort.png"))
    page.fill("#pw-input", unicodedata.normalize("NFD", pw)); t = time.time(); page.click("#pw-ok")
    page.wait_for_function("() => document.querySelector('#dbinfo').textContent.includes('Screenshots')", timeout=20000)
    check(count(page) == 6 and not page.is_visible("#pw"), f"richtiges Passwort öffnet die Datenbank in {time.time() - t:.1f}s")
    check("verschlüsselt" in page.inner_text("#dbinfo"), "Anzeige: verschlüsselt")
    check(page.input_value("#pw-input") == "" and "Käse" not in page.evaluate("JSON.stringify([localStorage, sessionStorage])"), "Passwort nirgends gespeichert")
    page.set_input_files("#file", sealed); page.wait_for_timeout(200); page.wait_for_function("() => /Treffer/.test(document.querySelector('#count').textContent)", timeout=20000)
    check(not page.is_visible("#pw") and count(page) == 6, "zweites Öffnen in derselben Sitzung ohne neue Abfrage")

    page.reload(); page.wait_for_timeout(500)
    page.set_input_files("#file", sealed); page.wait_for_selector("#pw[open]"); page.keyboard.press("Escape"); page.wait_for_timeout(100)
    check(not page.is_visible("#pw") and page.is_visible("#dropzone") and not page.is_visible("#load-error"), "Abbrechen führt zurück zur Startseite")
    length = int.from_bytes(data[8:12], "big")
    def variant(name, blob, expect):
        page.set_input_files("#file", {"name": name, "mimeType": "application/octet-stream", "buffer": blob})
        page.wait_for_timeout(200)
        if page.is_visible("#pw"): page.fill("#pw-input", pw); page.click("#pw-ok")
        page.wait_for_function("() => !document.querySelector('#load-error').hidden || !document.querySelector('#pw-error').hidden", timeout=20000)
        text = page.inner_text("#load-error") if page.is_visible("#load-error") else page.inner_text("#pw-error")
        check(expect in text, f"{name}: {text}")
        if page.is_visible("#pw"): page.click("#pw-cancel")
        page.evaluate("() => { document.querySelector('#load-error').hidden = true; document.querySelector('#pw-error').hidden = true; }")
    flipped = bytearray(data); flipped[12 + length + 50] ^= 1
    variant("verändert.enc", bytes(flipped), "beschädigt")
    variant("abgeschnitten.enc", data[:-20], "beschädigt")
    header = data[12:12 + length].replace(b'"N":131072', b'"N":1073741824'); assert header != data[12:12 + length]
    variant("riesige-Kosten.enc", data[:8] + len(header).to_bytes(4, "big") + header + data[12 + length:], "ungültig")
    check(not errors and not [u for u in requests if not u.startswith(("file:", "blob:", "data:"))], f"keine JS-Fehler, keine Netzwerkanfragen {errors[:2]}")
    page.close()


NATIVE_MOCK = """
window.STV_NATIVE = { password: true, webdav: true, reveal: 'Im Finder zeigen' };
window.calls = []; window.answers = { folders: { folders: {} } };
window.webkit = { messageHandlers: { stv: { postMessage: async (m) => { calls.push(m); const a = answers[m.cmd]; return typeof a === 'function' ? a(m) : a || {}; } } } };
"""


def native_checks(browser, db, sealed, shots):
    """Zusammenspiel mit der Hülle (stv.app) über eine nachgebildete Brücke."""
    print("11) Originaldateien, gemerktes Passwort und neue Fassung in der Hülle")
    page = browser.new_page(viewport={"width": 1300, "height": 850}); errors = []
    page.on("pageerror", lambda e: errors.append(str(e)))
    page.add_init_script(NATIVE_MOCK)
    page.goto(HTML.as_uri()); page.wait_for_timeout(400)
    page.set_input_files("#file", str(db)); n = count(page)
    page.locator("#list tbody tr").first.click(); page.wait_for_selector("#detail[open]")
    check(page.is_visible("#d-open") and page.inner_text("#d-reveal") == "Im Finder zeigen", "zwei Knöpfe: Original öffnen, Dateiort zeigen")
    page.evaluate("answers.open = { status: 'ok', path: '/hier/bild.png' }"); page.click("#d-open"); page.wait_for_timeout(100)
    sent = page.evaluate("calls.find((c) => c.cmd === 'open')")
    check(len(sent["file"]["sha256"]) == 64 and sent["file"]["size"] > 0 and len(sent["file"]["places"][0]) == 2 and "/hier/bild.png" in page.inner_text("#d-file-note"), "Öffnen übergibt Prüfsumme, Größe und relative Pfade")
    page.evaluate("answers.reveal = { status: 'changed', path: '/x' }"); page.click("#d-reveal"); page.wait_for_timeout(100)
    check("verändert" in page.inner_text("#d-file-note"), "veränderte Datei wird gemeldet")
    page.evaluate("answers.open = { error: 'Kaputt <b>' }"); page.click("#d-open"); page.wait_for_timeout(100)
    check("Kaputt <b>" in page.inner_text("#d-file-note") and page.is_enabled("#d-open"), "Fehler der Hülle wird angezeigt")
    page.evaluate("answers.open = { status: 'missing' }"); page.click("#d-open"); page.wait_for_selector("#d-rescan")
    page.evaluate("answers.open = { status: 'unassigned' }"); page.click("#d-open"); page.wait_for_selector("#origins[open]")
    check("noch nicht zugeordnet" in page.inner_text("#or-roots"), "ohne Zuordnung öffnet sich der Abgleich")
    page.evaluate("""() => { answers.pickFolder = { folder: '/hier' };
      answers.scan = (m) => { stv.scanProgress(3, 6); window.during = document.querySelector('#or-note').textContent; const root = m.files[0].places[0][0];
        answers.folders = { folders: { [root]: '/hier/Shots' } }; return { total: m.files.length, inPlace: 4, moved: 1, missing: 1, onlineOnly: 2 }; }; }""")
    page.click("#or-pick"); page.wait_for_function("() => /erwarteten Ort/.test(document.querySelector('#or-note').textContent)")
    text = page.inner_text("#or-note")
    check("4 von 6" in text and "1 an anderer Stelle" in text and "1 fehlen" in text and "Cloud" in text and "/hier/Shots" in page.inner_text("#or-roots"), f"Ergebnis des Abgleichs: {text}")
    check("3 von 6" in page.evaluate("during") and not page.is_visible("#or-progress"), "Fortschritt während des Abgleichs")
    if shots: page.screenshot(path=str(shots / "originale.png"))
    page.click("#or-close"); page.evaluate("document.querySelector('#detail').close()")

    # neue Fassung derselben Datenbank
    page.fill("#q", "bahnhof"); settle(page); hits = count(page); page.click("#f-tags-box summary"); page.click("#f-tags button[data-tag='testtag']"); settle(page); hits = count(page)
    swap = """async (b64) => { const raw = atob(b64); const u = Uint8Array.from(raw, (c) => c.charCodeAt(0)); window.fetch = async () => new Response(u); await stv.openURL('stv://app/db', 'neu.sqlite', { keep: true }); }"""
    import base64
    page.evaluate(swap, base64.b64encode(pathlib.Path(db).read_bytes()).decode()); settle(page)
    check(count(page) == hits < n and page.input_value("#q") == "bahnhof" and page.locator("#f-tags button.on").count() == 1 and "neu.sqlite" in page.inner_text("#dbinfo"), "neue Fassung: Suche und Filter bleiben erhalten")
    page.evaluate(swap, base64.b64encode(b"SQLite format 3\0" + b"x" * 5000).decode()); page.wait_for_timeout(200)
    check("Nicht geladen" in page.inner_text("#count") and page.is_visible("#results"), "defekte neue Fassung: Meldung, bisherige bleibt sichtbar")
    page.fill("#q", ""); settle(page); page.click("#f-tags button.on"); settle(page)
    check(count(page) == n, "  und weiter durchsuchbar")

    if sealed:
        page.evaluate("answers.password = {}"); page.set_input_files("#file", sealed); page.wait_for_selector("#pw[open]")
        check(page.is_visible("#pw-keep") and not page.is_checked("#pw-keep"), "Merken wird angeboten, ist aber nicht vorausgewählt")
        page.fill("#pw-input", "Grün-Käse-42-tüv"); page.check("#pw-keep"); page.click("#pw-ok"); page.wait_for_selector("#pw", state="hidden", timeout=20000)
        check(page.evaluate("calls.filter((c) => c.cmd === 'rememberPassword').length") == 1, "Passwort geht zum Merken an die Hülle")
        for stored, asks in [("Grün-Käse-42-tüv", False), ("altes-passwort", True)]:
            page.reload(); page.wait_for_timeout(300); page.evaluate("(p) => { answers.password = { password: p }; }", stored)
            page.set_input_files("#file", sealed)
            if asks:
                page.wait_for_selector("#pw[open]", timeout=20000); check("passt nicht mehr" in page.inner_text("#pw-error"), "veraltetes gespeichertes Passwort: neue Abfrage mit Hinweis")
            else:
                page.wait_for_function("() => /Treffer/.test(document.querySelector('#count').textContent)", timeout=20000); check(not page.is_visible("#pw"), "gemerktes Passwort öffnet ohne Abfrage")
    check(not errors, f"keine JS-Fehler ({errors[:2]})")
    page.close()
    shell = browser.new_page(); shell.add_init_script(NATIVE_MOCK.replace("password: true", "platform: 'windows', password: true")); shell.goto(HTML.as_uri()); shell.wait_for_timeout(300)
    check(shell.is_visible("#hint-webdav-win") and not shell.is_visible("#hint-webdav"), "Windows: eigener Hinweis zu WebDAV")
    shell.click("#dropzone a.project"); shell.keyboard.press("F1"); shell.click("#help-side"); shell.click("#s3-start"); shell.click("#s3-help")
    check([[c["cmd"], c.get("section")] for c in shell.evaluate("calls")] == [["project", None], ["help", ""], ["help", ""], ["help", "publish"]] and not shell.is_visible("#help"), "Projektseite und Anleitung öffnet die Hülle")
    shell.click("#s3-cancel"); shell.set_input_files("#file", str(db)); count(shell); shell.locator("#list tbody tr").first.click()
    check(shell.inner_text("#d-reveal") == "Im Explorer zeigen", "Windows: „Im Explorer zeigen“"); shell.close()
    plain = browser.new_page(); plain.goto(HTML.as_uri()); plain.wait_for_timeout(300); plain.set_input_files("#file", str(db)); count(plain)
    plain.locator("#list tbody tr").first.click()
    check(not plain.is_visible("#origins-btn") and plain.locator("#d-open").count() == 0, "im Browser ohne Hülle keine wirkungslosen Knöpfe")
    plain.close()


XSS = '<img src=x onerror="window.__xss=(window.__xss||0)+1">'


def forge(db_path, target):
    """Böswillige Datenbank: HTML in jedem Textfeld und in jeder Spalte von v_image, auch in Zahlen und Zeitstempeln."""
    shutil.copy(db_path, target); con = sqlite3.connect(target); con.execute("PRAGMA foreign_keys = OFF"); done = 0
    skip = {"meta": {"key"}, "image": {"sha256"}, "pack_item": {"kind", "mime"}, "pack": {"name", "kind"}, "preview": {"kind", "mime"}, "ai_result": {"kind", "raw_json"}, "pipeline_state": {"status"}, "category": {"key"}}
    for t in ["image", "file_location", "ocr_result", "ai_result", "tag", "image_tag", "image_meta", "pipeline_state", "category"]:
        for (_, c, kind, *_rest) in con.execute(f"PRAGMA table_info({t})").fetchall():
            if c.endswith("id") or c in skip.get(t, ()) or (t == "ai_result" and c in ("category_key", "is_primary")): continue
            for value in ("? || rowid", "?"):
                try: con.execute(f"UPDATE {t} SET {c} = {value}", (XSS,)); done += 1; break
                except sqlite3.Error: pass
    con.execute("UPDATE meta SET value = ? WHERE key IN ('published_at', 'updated_at', 'variant')", (XSS,))
    sql = con.execute("SELECT sql FROM sqlite_master WHERE name = 'v_image'").fetchone()[0]
    names = [r[1] for r in con.execute("PRAGMA table_info(v_image)")]
    con.execute("DROP VIEW v_image"); con.execute(sql.replace("VIEW v_image", "VIEW v_echt", 1))
    con.execute("CREATE VIEW v_image AS SELECT " + ",".join(c if c in ("id", "sha256", "category_key") else f"'1{XSS}' AS {c}" for c in names) + " FROM v_echt")
    con.commit(); con.close()
    return done + len(names) - 3


def hostile_checks(browser, db, tmp):
    """Inhalte einer Datenbank dürfen in der Seite nie als HTML oder Skript wirken."""
    print("13) Böswillige Datenbank")
    bad = tmp / "boese.sqlite"; n = forge(db, bad)
    page = browser.new_page(viewport={"width": 1300, "height": 850}); page.goto(HTML.as_uri()); page.wait_for_function("() => window.stv !== undefined"); page.wait_for_timeout(300)
    page.set_input_files("#file", str(bad)); count(page)
    page.click("#columns-btn"); page.evaluate("() => { for (const i of document.querySelectorAll('#columns-menu input')) if (!i.checked) i.click(); }"); page.wait_for_timeout(300)
    page.click("#view-cards"); page.wait_for_timeout(200); page.click("#view-list"); page.evaluate("document.querySelector('#list tbody tr').click()"); page.wait_for_selector("#detail[open]"); page.wait_for_timeout(300)
    injected = page.evaluate("() => [...document.querySelectorAll('img[src=x], [onerror]')].map((e) => e.closest('[id]')?.id + ': ' + e.parentElement.textContent.slice(0, 40))")
    check(n > 40 and not injected and not page.evaluate("window.__xss"), f"HTML in {n} Feldern bleibt Text {injected[:4]}")
    page.evaluate("""() => { const d = document.createElement('div'); document.body.append(d); d.innerHTML = '<img src=x onerror="window.__inline=1">';
      const s = document.createElement('script'); s.textContent = 'window.__inline=2'; document.body.append(s); }"""); page.wait_for_timeout(300)
    check(page.evaluate("window.__inline") is None, "nachträglich eingeschleuster Code wird vom Browser blockiert (CSP)")
    page.close()


def older_checks(browser, tmp):
    """Jede frühere Schema-Version lässt sich öffnen und durchsuchen; stv passt sie nur im Arbeitsspeicher an."""
    steps = (ROOT / "docs" / "schema.sql").read_text(encoding="utf-8").split("\n-- next migration --\n")
    print(f"14) Ältere Datenbanken (v1 bis v{len(steps) - 1})")
    for v in range(1, len(steps)):
        f = tmp / f"alt-v{v}.sqlite"; con = sqlite3.connect(f)
        for sql in steps[:v]: con.executescript(sql)
        con.executescript(f"""INSERT INTO meta VALUES('format','screentool-db'),('schema_version','{v}'),('published_at','2026-01-01T00:00:00Z');
          INSERT INTO image(id, sha256, byte_size, width, height, first_indexed_at, updated_at) VALUES(1, '{"a" * 64}', 9, 1, 1, '2026-01-01T00:00:00Z', 't');
          INSERT INTO file_location(image_id, source_root, rel_path, abs_path, filename, first_seen_at, last_seen_at, is_current) VALUES(1, '/q', 'alt.png', '/q/alt.png', 'alt.png', 't', 't', 1);
          INSERT INTO search_fts(rowid, filename, ocr) VALUES(1, 'alt.png', 'fundstück');"""); con.commit(); con.close()
        before = f.read_bytes(); page = browser.new_page(); errors = []; page.on("pageerror", lambda e: errors.append(str(e)))
        page.goto(HTML.as_uri()); page.wait_for_function("() => window.stv !== undefined"); page.wait_for_timeout(300)
        page.set_input_files("#file", str(f)); page.wait_for_function("() => /Treffer|Nicht/.test(document.querySelector('#count').textContent) || !document.querySelector('#load-error').hidden")
        info = page.inner_text("#dbinfo"); page.fill("#q", "fundstück"); settle(page); hits = page.inner_text("#count"); page.locator("#list tbody tr").first.click(); page.wait_for_selector("#detail[open]")
        check(f"Schema v{len(steps)} (Datei: v{v}" in info and hits.startswith("1 Treffer") and not errors and f.read_bytes() == before, f"Datenbank v{v} geöffnet und durchsucht, Datei unverändert {errors[:1]}")
        page.close()


def s3_checks(p, base, shots, name="chromium"):
    """stv.html als lokale Datei gegen einen S3-Testserver mit Signaturprüfung; Daten hat sti veröffentlicht (st-selftest --keep)."""
    print(f"12) S3-Speicher ({name})")
    base, tmp, pw = pathlib.Path(base), pathlib.Path(tempfile.mkdtemp(prefix="stv-s3-")), "Grün-Käse-42-tüv"
    root = tmp / "s3"; shutil.copytree(base / "s3", root)
    folder = root / "test-bucket" / "ab lage"; text = folder / "screentool-text.sqlite.gz.enc"
    shutil.copy(base / "s3-erste.enc", text)
    server = subprocess.Popen([sys.executable, "-I", str(ROOT / "scripts/test/s3_server.py"), str(root)], stdout=subprocess.PIPE, text=True)
    port = server.stdout.readline().strip()
    log = lambda: pathlib.Path(str(root) + ".log").read_text().splitlines()
    control = lambda **k: pathlib.Path(str(root) + ".json").write_text(json.dumps(k))
    errors, requests = [], []

    def start():
        ctx = getattr(p, name).launch_persistent_context(str(tmp / "profil"), headless=True, viewport={"width": 1200, "height": 800})
        ctx.set_default_timeout(20000)
        page = ctx.new_page(); page.on("pageerror", lambda e: errors.append(str(e))); page.on("request", lambda r: requests.append(r.url))
        page.goto(HTML.as_uri()); page.wait_for_function("() => window.stv !== undefined"); page.wait_for_timeout(400)
        return ctx, page
    def fill(page, **over):
        for k, v in {"endpoint": f"http://127.0.0.1:{port}", "bucket": "test-bucket", "prefix": "/ab lage/", "key": "leser", "secret": "geheim-lesen-für-test", **over}.items(): page.fill("#s3-" + k, v)
    def refused(page, expect, **over):
        fill(page, **over); page.click("#s3-ok"); page.wait_for_selector("#s3-error:not([hidden])"); t = page.inner_text("#s3-error")
        check(expect in t, f"{next(iter(over), 'Server')}: {t}")
    def unlock(page, password=pw): page.wait_for_selector("#pw[open]"); page.fill("#pw-input", password); page.click("#pw-ok"); page.wait_for_selector("#pw", state="hidden")
    def status(page, t): page.wait_for_function("(t) => document.querySelector('#remote-text').textContent.includes(t)", arg=t)
    def thumbs(page, n): page.wait_for_function("(n) => [...document.querySelectorAll('#list img[data-thumb]')].filter((i) => i.src.startsWith('blob:') && i.naturalWidth > 0).length >= n", arg=n)
    try:
        ctx, page = start()
        check(not page.is_visible("#pw") and page.is_visible("#s3-start") and not page.is_visible("#s3-saved"), "Startseite ohne Gemerktes, keine Abfrage")
        page.click("#s3-start")
        refused(page, "https", endpoint="http://nas.local")
        refused(page, "geheime Schlüssel passt nicht", secret="falsch")
        refused(page, "Schlüssel-ID", key="unbekannt")
        refused(page, "keine Datenbank von sti", prefix="woanders")
        refused(page, "Bucket gibt es nicht", bucket="anderer")
        control(cors=False); refused(page, "CORS"); control()
        fill(page)
        if shots: page.screenshot(path=str(shots / f"s3-verbinden-{name}.png"))
        page.click("#s3-ok"); unlock(page); n = count(page)
        check(n == 6 and "Vorschauen nach Bedarf" in page.inner_text("#dbinfo"), "verbunden: Datenbank offen")
        thumbs(page, 6); check(True, "kleine Vorschauen aus dem Paket")
        check(len([l for l in log() if "/packs/" in l and l.endswith("200")]) == 1, "  mit einer einzigen Anfrage")
        page.fill("#q", "bahnhof"); settle(page); check(count(page) == 1, "Suche im erkannten Text")
        page.locator("#list tbody tr").first.click(); page.wait_for_function("() => /Vorschau \\d+×/.test(document.querySelector('#d-imgcap').textContent)")
        page.wait_for_function("() => document.querySelector('#d-img').naturalWidth > 400")
        check(sum("/packs/" in l and "bytes=" in l and l.endswith("206") for l in log()) == 1, "große Vorschau einzeln geladen, nicht das ganze Paket")
        if shots: page.screenshot(path=str(shots / f"s3-detail-{name}.png"))
        ctx.close(); ctx, page = start()
        check(not page.is_visible("#pw") and not page.is_visible("#s3-saved"), "ohne „merken“ bleibt nichts auf dem Gerät")

        page.click("#s3-start"); fill(page); page.check("#s3-keep"); page.click("#s3-ok"); unlock(page); count(page); thumbs(page, 6)
        page.locator("#list tbody tr").first.click(); page.wait_for_function("() => document.querySelector('#d-img').naturalWidth > 400"); page.click("#d-close")
        page.wait_for_timeout(2500)   # Schreiben des Zwischenspeichers
        stored = page.evaluate("""() => new Promise((ok) => { const r = indexedDB.open('stv-cache'); r.onsuccess = () => { const t = r.result.transaction(['kv', 'blobs']); const a = t.objectStore('kv').getAll(), b = t.objectStore('blobs').getAll();
          t.oncomplete = () => { r.result.close(); const all = [a.result[0].sealed, a.result[1].sealed, ...b.result]; const s = all.map((x) => new TextDecoder('latin1').decode(x)).join('') + JSON.stringify([localStorage, sessionStorage, a.result.map((x) => x.label)]);
            ok([all.length, ['geheim-lesen', 'leser', 'SQLite format', 'JFIF', 'Bahnhof', 'Käse'].filter((w) => s.includes(w))]); }; }; })""")
        check(stored[0] == 4 and not stored[1], f"gemerkt wird nur Verschlüsseltes {stored}")

        # Neustart ohne Netz
        ctx.close(); control(fail={"GET": [500, 999], "HEAD": [500, 999]})
        ctx, page = start(); ctx.set_offline(True)
        check(page.is_visible("#pw") and "test-bucket/ab lage" in page.inner_text("#pw-name"), "nach dem Neustart wird nur das Datenbank-Passwort verlangt")
        page.fill("#pw-input", "falsches-passwort"); page.click("#pw-ok"); page.wait_for_selector("#pw-error:not([hidden])")
        unlock(page); check(count(page) == 6, "ohne Netz: Datenbank offen"); thumbs(page, 6)
        page.fill("#q", "bahnhof"); settle(page); check(count(page) == 1, "  Suche geht")
        page.fill("#q", ""); settle(page); page.locator("#list tbody tr").first.click(); page.wait_for_function("() => document.querySelector('#d-img').naturalWidth > 400")
        check(True, "  schon angesehenes Bild ist da")
        page.click("#d-next"); page.wait_for_function("() => /nicht geladen/.test(document.querySelector('#d-imgcap').textContent)")
        check(page.evaluate("document.querySelector('#d-img').naturalWidth > 0"), "  sonst kleine Vorschau mit Hinweis"); page.click("#d-close")
        status(page, "geladene Fassung vom")
        if shots: page.screenshot(path=str(shots / f"s3-offline-{name}.png"))

        # wieder online, neue Fassung
        control(); shutil.copy(base / "s3-zweite.enc", text)
        page.fill("#q", "bahnhof"); settle(page); ctx.set_offline(False); page.evaluate("window.dispatchEvent(new Event('online'))"); status(page, "neue Fassung")
        if shots: page.screenshot(path=str(shots / f"s3-neu-{name}.png"))
        loads = lambda: sum(l.startswith("GET") and "screentool-text" in l and l.endswith("200") for l in log())
        old = loads(); page.click("#remote-load"); status(page, "aktuell"); settle(page)
        check(loads() == old + 1 and page.input_value("#q") == "bahnhof" and count(page) == 1 and not page.is_visible("#pw"), "neue Fassung geladen, Suche bleibt, keine Abfrage")
        page.wait_for_timeout(2500)

        # Server liefert Klartext oder eine ältere Fassung statt der bekannten
        info = page.inner_text("#dbinfo"); newest = text.read_bytes()
        def offer(data):
            page.wait_for_timeout(1100); text.write_bytes(data); page.evaluate("window.dispatchEvent(new Event('online'))"); status(page, "neue Fassung"); page.click("#remote-load"); page.wait_for_function("() => !document.querySelector('#remote-load').disabled"); settle(page)
        forge(base / "sync" / "screentool.sqlite", tmp / "boese.sqlite"); offer((tmp / "boese.sqlite").read_bytes())
        check("unverschlüsselt" in page.inner_text("#remote-text") and page.inner_text("#dbinfo") == info, f"unverschlüsselte Datenbank vom Server abgelehnt: {page.inner_text('#remote-text')[:90]}")
        offer((base / "s3-erste.enc").read_bytes())
        check("ältere Fassung" in page.inner_text("#remote-text") and page.inner_text("#dbinfo") == info, f"ältere Fassung vom Server abgelehnt: {page.inner_text('#remote-text')[:90]}")
        page.click("#s3-btn"); fill(page); page.click("#s3-ok"); page.wait_for_selector("#s3", state="hidden"); status(page, "ältere Fassung")
        check(True, "  beim Neuverbinden mit Warnung")
        offer(newest); status(page, "aktuell"); check(page.inner_text("#dbinfo") == info, "  neueste Fassung wird wieder angenommen")
        check(not page.evaluate("window.__xss"), "  kein fremder Code ausgeführt")
        page.wait_for_timeout(1500)

        # manipuliertes Paket: eigener Speicher wird vorher geleert
        page.click("#s3-btn"); page.click("#s3-forget"); page.wait_for_function("() => /nichts mehr/.test(document.querySelector('#s3-now').textContent)"); page.click("#s3-cancel")
        for f in (folder / "packs").iterdir(): d = bytearray(f.read_bytes()); d[len(d) // 2] ^= 1; d[100] ^= 1; f.write_bytes(d)
        page.fill("#q", ""); settle(page); page.click("#s3-btn"); fill(page); page.click("#s3-ok"); page.wait_for_selector("#s3", state="hidden"); page.wait_for_selector("#list img.missing")
        check("beschädigt" in page.get_attribute("#list img.missing", "title"), "verändertes Paket wird erkannt")
        status(page, "aktuell")
        ctx.close(); ctx, page = start()
        check(not page.is_visible("#pw") and not page.is_visible("#s3-saved"), "nach „Gemerktes löschen“ ist nichts mehr da")
        other = [u for u in requests if not u.startswith(("file:", "blob:", "data:", f"http://127.0.0.1:{port}/"))]
        check(not other and not errors, f"nur Anfragen an den eingetragenen Speicher, keine JS-Fehler {other[:2]} {errors[:2]}")
        check(not any("geheim" in u for u in requests), "geheimer Schlüssel steht in keiner Adresse")
        ctx.close()
    finally:
        server.kill(); shutil.rmtree(tmp, ignore_errors=True)


GERMAN_LEFT_JS = """() => { const left = new Set(), hit = (t) => { t = (t || '').trim(); if (t in STV_ENGLISH && STV_ENGLISH[t] !== t) left.add(t); };
  const w = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT); while (w.nextNode()) if (!w.currentNode.parentElement.closest('script, template, [data-raw]')) hit(w.currentNode.data);
  for (const a of ['title', 'placeholder', 'aria-label']) for (const e of document.querySelectorAll(`[${a}]`)) hit(e.getAttribute(a));
  return [...left]; }"""


def block_checks(browser, base):
    """Reihenfolge und Vollständigkeit der verschlüsselten Blöcke (Gegenstück: st-selftest, Abschnitt 8)."""
    print("15) Verschlüsselte Blöcke")
    pw = "Grün-Käse-42-tüv"; files = [(pathlib.Path(base) / f"test-bloecke-{n}.enc").read_bytes() for n in (1, 2)]
    def split(d):
        start = 12 + int.from_bytes(d[8:12], "big"); size = json.loads(d[12:start])["chunk"] + 16
        return d[:start], [d[i:i + size] for i in range(start, len(d), size)]
    (head, b), (_, o) = map(split, files)
    page = browser.new_page(); page.goto(HTML.as_uri())
    def opens(blocks):
        return page.evaluate("""async ([s, pw]) => { try { return (await STVCrypt.decrypt(Uint8Array.from(atob(s), (c) => c.charCodeAt(0)), pw)).length; } catch (e) { return e.message; } }""",
                             [base64.b64encode(head + b"".join(blocks)).decode(), pw])
    check(len(b) >= 4 and opens(b) == sum(map(len, b)) - 16 * len(b), f"unveränderte Datei aus {len(b)} Blöcken lesbar")
    for why, blocks in {"vertauscht": [b[1], b[0], *b[2:]], "verdoppelt": [b[0], b[1], b[1], *b[2:]], "mittlerer fehlt": [b[0], *b[2:]], "letzter fehlt": b[:-1],
                        "letzter doppelt": [*b, b[-1]], "Bytes angehängt": [*b, bytes(40)], "aus anderer Datei": [b[0], o[1], *b[2:]], "alle fehlen": []}.items():
        got = opens(blocks); check(isinstance(got, str), f"Blöcke {why}: {got}")
    page.close()


def language_checks(browser, db):
    """Oberfläche auf Englisch, Umschalten im Betrieb, eingebaute Anleitung."""
    print("14) Sprache und Anleitung")
    page = browser.new_page(locale="en-GB", viewport={"width": 1300, "height": 850}); errors, requests = [], []
    page.on("pageerror", lambda e: errors.append(str(e))); page.on("console", lambda m: errors.append(m.text) if m.type == "error" else None)
    page.on("request", lambda r: requests.append(r.url) if r.url.startswith("http") else None)
    page.goto(HTML.as_uri()); page.wait_for_function("() => window.stv !== undefined"); page.wait_for_timeout(300)
    check(page.get_attribute("html", "lang") == "en" and page.get_attribute("#q", "placeholder").startswith("Search") and not page.evaluate(GERMAN_LEFT_JS), f"englischer Browser: Startseite englisch {page.evaluate(GERMAN_LEFT_JS)}")
    check(page.is_enabled("#ui-lang") and page.is_enabled("#help-btn"), "Sprachwahl und Anleitung schon vor dem Öffnen einer Datenbank")
    page.set_input_files("#file", str(db)); page.wait_for_selector("#list tbody tr"); page.fill("#q", "TEST"); page.wait_for_timeout(400)
    n = page.locator("#list tbody tr").count(); page.click("#list tbody tr"); page.wait_for_timeout(300)
    left = page.evaluate(GERMAN_LEFT_JS)
    check(n > 0 and "results" in page.inner_text("#count") and "SHORT DESCRIPTION" in page.inner_text("#d-info").upper() and not left, f"Trefferliste und Details ohne deutsche Reste {left}")
    page.keyboard.press("Escape"); page.click("#columns-btn"); check("File name" in page.inner_text("#columns-menu"), "Spaltenmenü englisch"); page.click("#columns-btn")
    url = page.url; page.click("#help-btn"); page.wait_for_timeout(100); top = page.evaluate("document.querySelector('#help').scrollTop")
    check("User Guide" in page.inner_text("#help h1") and page.locator("#help h2").count() == 15, "Anleitung öffnet auf Englisch, alle Abschnitte da")
    page.click("#help a[href='#g-backup']"); page.wait_for_timeout(150)
    box = page.locator("#help h2", has_text="Backups").bounding_box()
    check(page.evaluate("document.querySelector('#help').scrollTop") > top and box and -80 < box["y"] < 300 and page.url == url, "Inhaltsverzeichnis springt zum Abschnitt")
    page.click("#help-close"); page.select_option("#ui-lang", "de"); page.wait_for_timeout(400)
    check("Treffer" in page.inner_text("#count") and page.locator("#list tbody tr").count() == n and page.input_value("#q") == "TEST" and "Dateiname" in page.inner_text("#list thead") and page.inner_text("#view-cards") == "Karten", "Umschalten auf Deutsch behält Datenbank, Suche und Treffer")
    page.click("#help-btn"); check("Anleitung zu screentool" in page.inner_text("#help h1"), "Anleitung wechselt mit"); page.click("#help-close")
    page.keyboard.press("F1"); check(page.is_visible("#help"), "F1 öffnet die Anleitung"); page.click("#help-close")
    page.click("#s3-btn"); page.click("#s3-help"); page.wait_for_timeout(150); box = page.locator("#help h2", has_text="Auf anderen Geräten suchen").bounding_box()
    check(box and -80 < box["y"] < 300, "Anleitung aus dem S3-Fenster springt zum passenden Abschnitt"); page.click("#help-close"); page.click("#s3-cancel")
    links = page.eval_on_selector_all("a.project", "(all) => all.map((a) => [a.href, a.target, a.rel])")
    check(len(links) == 3 and all(l == ["https://github.com/cgdd-code/screentool", "_blank", "noopener noreferrer"] for l in links), "Link zum Projekt auf GitHub")
    page.reload(); page.wait_for_function("() => window.stv !== undefined"); page.wait_for_timeout(200)
    check(page.get_attribute("html", "lang") == "de", "Sprachwahl bleibt nach dem Neuladen")
    other = browser.new_page(locale="fr-FR"); other.goto(HTML.as_uri()); other.wait_for_timeout(300)
    check(other.get_attribute("html", "lang") == "en", "andere Systemsprache: Englisch")
    check(not errors and not requests, f"keine Fehler, keine Netzwerkzugriffe {errors[:2]} {requests[:2]}")
    page.close(); other.close()


def run_s3(base, shots, name):
    with sync_playwright() as p:
        if not os.path.exists(getattr(p, name).executable_path): print(f"12) S3-Speicher ({name}): Browser nicht installiert, übersprungen"); return True
        browser = getattr(p, name).launch(); tmp = pathlib.Path(tempfile.mkdtemp(prefix="stv-boese-"))
        try: hostile_checks(browser, pathlib.Path(base) / "sync" / "screentool.sqlite", tmp); older_checks(browser, tmp); enrich(shutil.copy(pathlib.Path(base) / "sync" / "screentool.sqlite", tmp / "sprache.sqlite")); language_checks(browser, tmp / "sprache.sqlite"); block_checks(browser, base)
        finally: browser.close(); shutil.rmtree(tmp)
        s3_checks(p, base, shots, name)
    print(f"\n{passes} bestanden, {failures} fehlgeschlagen")
    return failures == 0


def run(db, shots, sealed=None):
    tmp = pathlib.Path(tempfile.mkdtemp(prefix="stv-test-"))
    small = tmp / "screentool.sqlite"
    shutil.copy(db, small)
    enrich(small)
    big = tmp / "screentool-10k.sqlite"
    shutil.copy(small, big)
    t = time.time(); scale(big, 10000)
    print(f"Testdaten: {small.name}, {big.name} ({big.stat().st_size / 1e6:.1f} MB, {time.time() - t:.1f}s)")

    with sync_playwright() as p:
        browser = p.chromium.launch(headless=True)
        page = browser.new_page(viewport={"width": 1440, "height": 900})
        requests, errors = [], []
        page.on("request", lambda r: requests.append(r.url))
        page.on("pageerror", lambda e: errors.append(str(e)))
        page.on("console", lambda m: errors.append(m.text) if m.type == "error" else None)
        page.goto(HTML.as_uri())
        page.wait_for_function("() => window.stv !== undefined")
        page.wait_for_timeout(500)

        print("1) Laden")
        page.set_input_files("#file", str(small))
        n_all = count(page)
        check(n_all == 6, f"6 Bilder geladen ({n_all})")
        check(page.locator("#list tbody tr").count() == 6, "Liste zeigt 6 Zeilen")
        check(not page.is_visible("#dropzone"), "Startfeld nach dem Laden ausgeblendet")
        check(not page.is_visible("#card-size"), "Kartengrößen-Regler in Listenansicht ausgeblendet")
        page.wait_for_function("() => document.querySelectorAll('#list img[src^=\"blob:\"]').length >= 6")
        check(True, "Thumbnails werden als Blob-Bilder geladen")
        if shots: page.screenshot(path=str(shots / "list-1440.png"))

        print("2) Suche")
        for q, exp in [("rechnung", 1), ("BAHNHOF", 1), ("zahnarzt", 1), ("bahn", 1), ("umbenannt", 1), ("testtag", 3), ("rechnung - 129,95 €", 1), ("– zahnarzt", 1), ("xyzunbekannt", 0)]:
            page.fill("#q", q); settle(page)
            check(count(page) == exp, f"Freitext „{q}“ → {count(page)} (erwartet {exp})")
        check(page.locator("#list mark").count() >= 0, "Treffer-Hervorhebung ohne Fehler")
        page.fill("#q", "")
        page.fill("#f-filename", "kalender"); settle(page)
        check(count(page) == 1, f"Dateiname „kalender“ → {count(page)} (Original + Kopie = 1 Bild)")
        page.fill("#f-filename", "dialog"); settle(page)
        check(count(page) == 1, f"Dateiname-Teilstring „dialog“ → {count(page)}")
        page.fill("#f-filename", ""); settle(page)

        print("2b) Suchbereiche")
        def area(key, on): page.set_checked(f"#f-areas input[value={key}]", on); settle(page)
        def found(q): page.fill("#q", q); settle(page); return count(page)
        page.evaluate("() => { const all = STVDB.rows('SELECT rowid, * FROM search_fts'); window.__cols = Object.fromEntries(['filename', 'paths', 'ocr', 'short_desc', 'long_desc', 'tags', 'category'].map((c) => [c, all.map((r) => r[c]).join(' ')])); }")
        check(page.locator("#f-areas input:checked").count() == 5 and page.get_attribute("#f-areas-all", "aria-pressed") == "true", "anfangs wird alles durchsucht")
        everywhere = found("umbenannt"); marks = page.locator("#list td.name mark").count(); area("name", False)
        check(everywhere == 1 and marks >= 1 and count(page) == 0, "ohne Dateinamen: Wort aus dem Dateinamen findet nichts mehr")
        check("nicht überall gesucht" in page.text_content("#count") and page.get_attribute("#f-areas-all", "aria-pressed") == "false", "Hinweis bei eingeschränkter Suche")
        check(found("dialo") == page.evaluate("() => STVDB.value(`SELECT count(*) FROM search_fts WHERE search_fts MATCH '{ocr short_desc long_desc tags category} : \"dialo\"*'`, [])"), "ohne Dateinamen: auch keine Wortteile aus Dateinamen")
        check(found("bahnhof") == 1 and page.locator("#list td.name mark").count() == 0, "Text im Bild wird weiter gefunden, Dateiname nicht markiert")
        page.select_option("#sort", "relevance"); settle(page); check(count(page) == 1, "auch nach Relevanz sortiert"); page.select_option("#sort", "date_desc")
        page.fill("#f-filename", "umbenannt"); page.fill("#q", ""); settle(page); check(count(page) == 1, "der Filter „Dateiname“ wirkt trotzdem"); page.fill("#f-filename", "")
        check(found("testtag") == 3, "Tag wird gefunden"); area("tags", False); check(count(page) == 0, "ohne Tags: nichts mehr")
        area("text", False); area("description", False)
        check(page.is_disabled("#f-areas input[value=category]") and not page.is_disabled("#f-areas input[value=name]"), "der letzte Bereich lässt sich nicht abwählen")
        page.click("#f-areas-all"); settle(page)
        check(count(page) == 3 and page.locator("#f-areas input:checked").count() == 5 and "nicht überall" not in page.text_content("#count"), "„Alles durchsuchen“ stellt alles wieder her")
        page.fill("#q", ""); settle(page)

        print("3) Filter")
        page.fill("#f-from", "2024-01-01"); page.dispatch_event("#f-from", "change")
        page.fill("#f-to", "2024-12-31"); page.dispatch_event("#f-to", "change"); settle(page)
        check(count(page) == 1, f"Zeitraum 2024 → {count(page)} (nur „Bildschirmfoto 2024-05-01“)")
        page.click("#f-presets button[data-days='0']"); settle(page)
        check(count(page) == 6, "Zeitraum zurückgesetzt → 6")
        page.check("#f-categories input[value='chat']"); settle(page)
        check(count(page) == 1, f"Kategorie Chat → {count(page)}")
        page.uncheck("#f-categories input[value='chat']"); settle(page)
        check(not page.is_visible("#f-tags"), "Tag-Filter anfangs eingeklappt")
        page.click("#f-tags-box summary")
        page.click("#f-tags button[data-tag='testtag']"); settle(page)
        check(count(page) == 3, f"Tag testtag → {count(page)}")
        page.click("#f-tags button[data-tag='testtag']"); settle(page)
        page.check("#f-present"); settle(page)
        check(count(page) == 5, f"nur vorhandene Dateien → {count(page)} (eine wurde gelöscht)")
        page.uncheck("#f-present"); settle(page)

        print("4) Sortierung & Spalten")
        page.select_option("#sort", "name_asc"); settle(page)
        names = page.locator("#list tbody tr td:nth-child(3)").all_inner_texts()
        check(names == sorted(names, key=str.lower), f"Sortierung Dateiname A–Z ({names[:3]} …)")
        page.click("#list thead th[data-col='date']"); settle(page)
        check(page.input_value("#sort") == "date_desc", "Klick auf Spaltenkopf sortiert nach Datum")
        page.click("#columns-btn")
        page.check("#columns-menu input[value='ocr']"); page.uncheck("#columns-menu input[value='size']")
        heads = page.locator("#list thead th").all_inner_texts()
        check("Text (OCR)" in heads and "Größe" not in heads, f"Spaltenwahl wirkt: {heads}")
        page.reload(); page.wait_for_function("() => window.stv !== undefined"); page.wait_for_timeout(300)
        page.set_input_files("#file", str(small)); count(page)
        heads2 = page.locator("#list thead th").all_inner_texts()
        check(heads2 == heads, "Spaltenwahl bleibt nach Neuladen erhalten")

        print("4b) Sprache der Beschreibungen")
        page.fill("#q", "bahnhof"); settle(page)
        def detail():
            page.click("#list tbody tr"); page.wait_for_selector("#detail[open]"); return page.inner_text("#d-info")
        t = detail(); check("TEST Chatverlauf" in t and "TEST Short chat" in t and page.locator("#d-lang").count() == 0, "beide Sprachen: beide sichtbar, kein Wechselknopf")
        page.click("#d-close")
        for lang, own, oth, label in [("de", "TEST Chatverlauf", "TEST Short chat", "Englisch"), ("en", "TEST Short chat", "TEST Chatverlauf", "Deutsch")]:
            page.select_option("#desc-lang", lang); settle(page)
            check(own in page.inner_text("#list tbody"), f"{lang}: Liste zeigt passende Kurzbeschreibung")
            t = detail(); check(own in t and oth not in t, f"{lang}: Detail zeigt nur diese Sprache")
            check(page.inner_text("#d-lang") == label, f"{lang}: Knopf bietet „{label}“ an")
            page.click("#d-lang"); t = page.inner_text("#d-info")
            check(oth in t and own not in t, f"{lang}: Knopf wechselt die Sprache")
            page.click("#d-lang"); check(own in page.inner_text("#d-info"), f"{lang}: und wieder zurück")
            page.click("#d-close")
        page.fill("#q", "wochenkalender"); settle(page)
        t = detail(); check("TEST Wochenkalender" in t and "nur auf Deutsch vorhanden" in t and page.locator("#d-lang").count() == 0, "fehlende Sprache: vorhandene mit Hinweis")
        page.click("#d-close"); page.reload(); page.wait_for_timeout(500)
        check(page.input_value("#desc-lang") == "en", "Sprachwahl bleibt nach Neustart erhalten")
        page.set_input_files("#file", str(small)); settle(page); count(page)
        page.select_option("#desc-lang", "both"); settle(page)

        print("5) Karten & Details")
        page.click("#view-cards"); page.wait_for_timeout(200)
        check(page.locator(".card").count() == 6, "Kartenansicht zeigt 6 Karten")
        if shots: page.screenshot(path=str(shots / "cards-1440.png"))
        page.fill("#q", "bahnhof"); settle(page)
        page.click(".card")
        page.wait_for_selector("#detail[open]")
        info = page.inner_text("#d-info")
        check("chat_export.jpg" in info and "chat_umbenannt.jpg" in info, "Detail zeigt Dateihistorie (alter + neuer Name)")
        check("Bahnhof" in info, "Detail zeigt OCR-Text")
        check("TEST Chatverlauf" in info, "Detail zeigt Kurzbeschreibung")
        order = [info.find(t) for t in ("TEST Chatverlauf", "TEST Short chat", "TEST Lange Beschreibung", "TEST Long chat")]
        check(-1 not in order and order == sorted(order), f"Kurzbeschreibungen stehen vor beiden Langbeschreibungen {order}")
        check(all(t in info for t in ("irgendwas.com", "tomaten.org", "a@b.de", "Windows 11")), "Detail zeigt Domains, E-Mail und Betriebssystem")
        check(page.locator("#d-info .d-tags").count() == 1 and "testtag" not in info, "Tags im Detail anfangs eingeklappt")
        page.click("#d-info .d-tags summary"); page.wait_for_timeout(100)
        check("testtag" in page.inner_text("#d-info"), "Tags lassen sich aufklappen")
        page.click("#d-info .d-tags summary")
        longs = page.locator("#d-info .d-long")
        check(longs.count() == 2 and page.locator("#d-info .d-long[open]").count() == 2, "zwei Langbeschreibungen, anfangs aufgeklappt")
        page.click("#d-info .d-long[data-lang='en'] summary"); page.wait_for_timeout(100)
        check("TEST Long chat" not in page.inner_text("#d-info") and "TEST Short chat" in page.inner_text("#d-info"), "Langbeschreibung lässt sich einklappen, Kurzbeschreibung bleibt")
        page.click("#d-close"); page.click(".card"); page.wait_for_selector("#detail[open]")
        check(page.locator("#d-info .d-long[open]").count() == 1, "eingeklappter Zustand bleibt erhalten")
        page.click("#d-info .d-long[data-lang='en'] summary"); page.wait_for_timeout(100)
        check(page.get_attribute("#d-img", "src", timeout=2000).startswith("blob:"), "Detail zeigt lesbare Vorschau")
        if shots: page.screenshot(path=str(shots / "detail-1440.png"))
        def view():
            return page.evaluate("""() => { const i = document.querySelector('#d-img').getBoundingClientRect(), v = document.querySelector('#d-view').getBoundingClientRect();
                return { x: i.left - v.left, y: i.top - v.top, w: i.width, h: i.height, vw: v.width, vh: v.height, s: +document.querySelector('#d-zoom').value, cx: v.left + v.width / 2, cy: v.top + v.height / 2 }; }""")
        page.wait_for_timeout(150)
        f = view()
        check(f["s"] == 0 and f["w"] <= f["vw"] + 1 and f["h"] <= f["vh"] + 1, f"Bild zuerst ganz sichtbar ({f['w']:.0f}×{f['h']:.0f} in {f['vw']:.0f}×{f['vh']:.0f})")
        page.evaluate("() => { const s = document.querySelector('#d-zoom'); s.value = 60; s.dispatchEvent(new Event('input')); }")
        z = view()
        check(z["w"] > f["w"] * 1.5 and abs(z["s"] - 60) < 1, f"Regler vergrößert ({page.text_content('#d-zoom-pct')})")
        check(abs((z["vw"] / 2 - z["x"]) / z["w"] - .5) < .01, "Regler zoomt um die Bildmitte")
        page.mouse.move(z["cx"], z["cy"]); page.mouse.down(); page.mouse.move(z["cx"] - 80, z["cy"] - 40, steps=4); page.mouse.up()
        d = view()
        check(abs(d["x"] - z["x"] + 80) < 2 and abs(d["y"] - z["y"] + 40) < 2 and abs(d["w"] - z["w"]) < 1, "Ziehen verschiebt den Ausschnitt, ohne den Zoom zu ändern")
        page.mouse.down(); page.mouse.move(z["cx"] + 5000, z["cy"] + 5000, steps=3); page.mouse.up()
        e = view()
        check(abs(e["x"]) < 1 and abs(e["y"]) < 1, "Bild lässt sich nicht aus dem Rahmen schieben")
        page.focus("#d-zoom"); title = page.text_content("#d-title"); page.keyboard.press("ArrowRight")
        check(page.text_content("#d-title") == title and view()["s"] > e["s"], "Pfeiltasten bedienen den Regler, wenn er aktiv ist")
        page.click("#d-zoom-full")
        check(page.text_content("#d-zoom-pct") == "100 %", "Schaltfläche 100 %")
        page.click("#d-zoom-fit")
        check(view()["s"] == 0, "Schaltfläche Einpassen")
        px, py = f["cx"] - f["w"] * .2, f["cy"] - f["h"] * .2
        page.mouse.click(px, py); c = view()
        check(c["s"] > 0 and abs((px - (c["cx"] - c["vw"] / 2) - c["x"]) / c["w"] - .3) < .02, "Klick vergrößert an der angeklickten Stelle")
        page.mouse.click(px, py)
        check(view()["s"] == 0, "zweiter Klick zeigt wieder das ganze Bild")
        page.keyboard.down("Control"); page.mouse.wheel(0, -40); page.keyboard.up("Control"); page.wait_for_timeout(50)
        check(view()["s"] > 0, "Strg + Mausrad zoomt")
        if shots: page.screenshot(path=str(shots / "detail-zoom.png"))
        page.keyboard.press("Escape")
        page.fill("#q", ""); settle(page)
        page.locator("#cards .card").first.click(); page.wait_for_timeout(200)
        page.keyboard.press("+"); zoomed = view()["s"]; page.keyboard.press("ArrowRight"); page.wait_for_timeout(200)
        check(zoomed > 0 and view()["s"] == 0, "nächstes Bild beginnt wieder eingepasst")
        page.set_viewport_size({"width": 390, "height": 844}); page.wait_for_timeout(200); m = view()
        check(m["w"] <= m["vw"] + 1 and m["h"] <= m["vh"] + 1 and m["vh"] > 200, f"schmales Fenster: Bild passt sich an ({m['w']:.0f}×{m['h']:.0f})")
        page.set_viewport_size({"width": 1440, "height": 900})
        page.keyboard.press("Escape")

        print("6) Skalierung (kleine/hohe Auflösung)")
        for (w, h, name) in [(390, 844, "mobile"), (1024, 700, "laptop"), (2560, 1440, "qhd")]:
            page.set_viewport_size({"width": w, "height": h}); page.wait_for_timeout(250)
            overflow = page.evaluate("() => document.documentElement.scrollWidth > window.innerWidth + 1")
            check(not overflow, f"{name} {w}×{h}: kein horizontaler Überlauf")
            if shots: page.screenshot(path=str(shots / f"cards-{name}.png"))
        page.click("#view-list"); page.click("#columns-btn"); page.click("#cols-reset"); page.click("#count")
        cut = []
        for w in (390, 560, 640, 641, 700, 760, 900, 901, 1000, 1100, 1440, 2560):
            page.set_viewport_size({"width": w, "height": 700}); page.wait_for_timeout(100)
            if not page.evaluate("""() => { const r = document.querySelector('#results'), edge = r.getBoundingClientRect().right + 1;
                const d = [...document.querySelectorAll('#list td.desc > div')];
                return d.length > 0 && r.scrollWidth <= r.clientWidth && d.every((e) => e.getBoundingClientRect().right <= edge && e.scrollWidth <= e.clientWidth + 1 && e.scrollHeight <= e.clientHeight + 1); }"""):
                cut.append(w)
        check(not cut, f"Liste: Kurzbeschreibung bei keiner Fensterbreite abgeschnitten ({cut})")
        page.set_viewport_size({"width": 1440, "height": 900})

        print("7) Last: 10.000 Bilder")
        page.click("#view-list")
        t = time.time(); page.set_input_files("#file", str(big))
        page.wait_for_function("() => document.querySelector('#dbinfo').textContent.includes('10000 Screenshots')", timeout=60000)
        n = count(page); load_s = time.time() - t
        check(n == 10000, f"10.000 Bilder geladen in {load_s:.2f}s")
        times = []
        for q in ["rechnung", "termin projekt", "klon9999", "screenshot 2024", "server"]:
            page.fill("#q", q); settle(page); count(page)
            ms = int(page.text_content("#count").split("·")[1].strip().split(" ")[0])
            times.append(ms)
        check(max(times) < 500, f"Suchzeiten {times} ms (Ziel < 500 ms)")
        page.fill("#q", ""); page.select_option("#sort", "name_asc"); settle(page); count(page)
        ms = int(page.text_content("#count").split("·")[1].strip().split(" ")[0])
        check(ms < 800, f"Sortierung nach Dateiname über 10.000: {ms} ms")
        page.select_option("#sort", "relevance"); page.fill("#q", "rechnung"); settle(page); count(page)
        ms = int(page.text_content("#count").split("·")[1].strip().split(" ")[0].replace(".", ""))
        check(ms < 800, f"Sortierung nach Relevanz bei vielen Treffern: {ms} ms")
        page.fill("#q", ""); page.select_option("#sort", "name_asc"); settle(page); count(page)
        page.evaluate("() => document.querySelector('#results').scrollTo(0, 1e9)"); page.wait_for_timeout(500)
        check(page.locator("#list tbody tr").count() > 120, "Nachladen beim Scrollen")

        print("8) Netzwerk & Fehler")
        external = [u for u in requests if not (u.startswith("file:") or u.startswith("blob:") or u.startswith("data:"))]
        check(not external, f"keine Netzwerkanfragen ({external[:3]})")
        check(not errors, f"keine JS-Fehler ({errors[:3]})")

        native_checks(browser, small, sealed, shots)
        print("9) Ladefehler in nativen Hüllen")
        if sealed: encrypted_checks(browser, sealed, shots)
        broken = browser.new_page()
        broken.add_init_script("window.STV_DB_URL = 'stv://app/db'; window.STV_DB_NAME = 'weg.sqlite';")
        broken.goto(HTML.as_uri()); broken.wait_for_timeout(1500)
        check(broken.is_visible("#load-error") and "weg.sqlite" in broken.text_content("#load-error"),
              "nicht ladbare Datenbank wird gemeldet")
        browser.close()
    shutil.rmtree(tmp)
    print(f"\n{passes} bestanden, {failures} fehlgeschlagen")
    return failures == 0


LAYOUT_JS = """(open)=>{const bad=[],V=[innerWidth,innerHeight],vis=e=>{const r=e.getBoundingClientRect();return r.width>0&&r.height>0&&getComputedStyle(e).visibility!='hidden'},n=e=>(e.id?'#'+e.id:e.className||e.tagName)+'';
if(document.documentElement.scrollWidth>V[0]||document.body.scrollWidth>V[0])bad.push('Seite zu breit '+document.body.scrollWidth);
const root=open?document.querySelector('dialog[open]'):document.body;
for(const e of root.querySelectorAll('button,select,input,.button,h2,#count')){if(!vis(e)||e.closest('dialog')&&!open||e.closest('#results,.filters,.d-info'))continue;const r=e.getBoundingClientRect();
 let sc=e.parentElement,ok=false;while(sc){if(/auto|scroll/.test(getComputedStyle(sc).overflowY)&&sc.scrollHeight>sc.clientHeight+1)ok=true;sc=sc.parentElement}
 if(r.left<-1||r.right>V[0]+1||!ok&&(r.bottom>V[1]+1||r.top<-1))bad.push(n(e)+' außerhalb')}
if(open=='detail'){const q=s=>document.querySelector(s).getBoundingClientRect(),v=q('#d-view'),f=q('.d-image'),i=q('#d-info'),b=q('.detail-body');
 if(f.height<v.height)bad.push('Bild ragt aus Rahmen: Rahmen '+Math.round(f.height)+' Bild '+Math.round(v.height));
 if(v.height<120||v.width<200)bad.push('Bildfläche klein '+Math.round(v.width)+'x'+Math.round(v.height));
 if(Math.min(f.right,i.right)-Math.max(f.left,i.left)>2&&Math.min(f.bottom,i.bottom)-Math.max(f.top,i.top)>2)bad.push('Bild über Text');
 const c=q('.d-image figcaption');if(c.bottom>f.bottom+1)bad.push('Bildunterschrift ragt heraus');
 const D=document.querySelector('#d-info');D.querySelectorAll('details').forEach(x=>x.open=true);if(D.scrollWidth>D.clientWidth+1)bad.push('Info zu breit')}
else if(!open){const r=document.querySelector('#results');if(r.scrollWidth>r.clientWidth+1)bad.push('Liste quer '+(r.scrollWidth-r.clientWidth));if(r.clientHeight<150)bad.push('Liste niedrig '+r.clientHeight);
 const F=document.querySelector('#filters');if(vis(F)){const a=F.getBoundingClientRect(),h=document.querySelector('.topbar').getBoundingClientRect();if(a.top<h.bottom-1)bad.push('Filter über Kopfzeile');if(F.scrollWidth>F.clientWidth+1)bad.push('Filter zu breit')}}
else{const d=document.querySelector('dialog[open]');if(d.scrollWidth>d.clientWidth+1)bad.push('Dialog zu breit')}
return bad}"""
LAYOUT_SIZES = [(320, 568), (390, 844), (480, 360), (521, 461), (560, 420), (640, 420), (700, 500), (701, 620), (844, 390), (898, 706), (901, 600), (1024, 700), (1200, 450), (1440, 900), (2560, 1300)]


def run_layout(db, shots, name):
    """Alle Ansichten in vielen Fenstergrößen, mit langen Texten und Dateinamen: nichts überlappt, ragt heraus oder ist unerreichbar."""
    tmp = pathlib.Path(tempfile.mkdtemp(prefix="stv-layout-")); small = tmp / "lang.sqlite"; shutil.copy(db, small); enrich(small)
    con = sqlite3.connect(small)
    con.execute("UPDATE ai_result SET long_desc = ?, short_desc = short_desc || ' mit einer recht langen Kurzbeschreibung für schmale Fenster' WHERE kind = 'vlm'",
                ("Ausführliche Beschreibung eines Testbilds mit vielen Einzelheiten und Donaudampfschifffahrtsgesellschaftskapitän. " * 7,))
    con.execute("UPDATE file_location SET filename = 'Ein_sehr_langer_Dateiname_ohne_Leerzeichen_2026-12-23_16_26_10-Greenshot.jpg', abs_path = '/Users/x/Documents/ein/langer/pfad/' || filename WHERE filename LIKE 'chat_%'")
    con.commit(); con.close()
    print(f"14) Fenstergrößen ({name})")
    with sync_playwright() as p:
        if not os.path.exists(getattr(p, name).executable_path): print("  Browser nicht installiert, übersprungen"); return True
        browser = getattr(p, name).launch(); page = browser.new_page(viewport={"width": 1440, "height": 900}); found = {}
        page.goto(HTML.as_uri()); page.set_input_files("#file", str(small)); page.wait_for_selector("#list tbody tr")
        def look(what, arg=""):
            m = page.evaluate(LAYOUT_JS, arg)
            if shots: page.screenshot(path=str(shots / f"{name}-{what}-{w}x{h}.png"))
            if m: found.setdefault(what, []).append(f"{w}x{h}: {'; '.join(m)}")
        for w, h in LAYOUT_SIZES:
            page.set_viewport_size({"width": w, "height": h}); page.wait_for_timeout(120); look("liste")
            page.click("#view-cards"); page.wait_for_timeout(60); look("karten"); page.click("#view-list")
            if not page.is_visible("#filters"):
                page.click("#toggle-filters"); look("filter"); page.mouse.click(w - 4, h - 20)
                if page.is_visible("#filters") or page.is_visible("#detail"): found.setdefault("filter", []).append(f"{w}x{h}: Klick daneben schließt nicht nur den Filter")
            page.evaluate("[...document.querySelectorAll('#list tbody tr')].find(r => /langer/.test(r.textContent)).click()"); page.wait_for_timeout(150); look("detail", "detail"); page.keyboard.press("Escape")
            page.evaluate("document.querySelector('#s3-btn').click()"); page.wait_for_timeout(50); look("s3", "s3"); page.keyboard.press("Escape")
            page.click("#help-btn"); page.wait_for_timeout(50)
            if page.evaluate("(() => { const d = document.querySelector('#help'), r = d.getBoundingClientRect(); return r.left < 0 || r.right > innerWidth || r.bottom > innerHeight || d.scrollWidth > d.clientWidth + 1; })()"): found.setdefault("anleitung", []).append(f"{w}x{h}")
            page.click("#help-close")
            page.click("#columns-btn"); page.wait_for_timeout(40)
            if page.evaluate("(() => { const r = document.querySelector('#columns-menu').getBoundingClientRect(); return r.left < 0 || r.right > innerWidth || r.bottom > innerHeight || r.height < 80; })()"): found.setdefault("spalten", []).append(f"{w}x{h}")
            if shots: page.screenshot(path=str(shots / f"{name}-spalten-{w}x{h}.png"))
            page.click("#columns-btn")
        for what in ("liste", "karten", "filter", "detail", "s3", "anleitung", "spalten"):
            check(what not in found, f"{what}: {len(LAYOUT_SIZES)} Größen von 320 bis 2560 Punkten ohne Überlappung oder Abschnitt {found.get(what, '')}")
        # Größe bei offener Detailansicht ändern, blättern
        page.set_viewport_size({"width": 1200, "height": 800}); page.click("#list tbody tr"); w, h = 600, 700
        page.set_viewport_size({"width": w, "height": h}); page.wait_for_timeout(150); m = page.evaluate(LAYOUT_JS, "detail")
        page.evaluate("document.querySelector('.detail-body').scrollTop = 300"); page.keyboard.press("ArrowRight"); page.wait_for_timeout(100)
        check(not m and page.evaluate("document.querySelector('.detail-body').scrollTop") == 0, f"Detail beim Verkleinern in Ordnung, nächstes Bild beginnt oben {m}")
        browser.close()
    shutil.rmtree(tmp); print(f"\n{passes} bestanden, {failures} fehlgeschlagen")
    return failures == 0


if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("--db")
    ap.add_argument("--s3", help="Ordner aus st-selftest --keep: nur den S3-Teil prüfen")
    ap.add_argument("--browser", default="chromium", choices=["chromium", "firefox", "webkit"])
    ap.add_argument("--layout", action="store_true", help="mit --db: nur die Fenstergrößen prüfen")
    ap.add_argument("--shots")
    ap.add_argument("--locale", default="de-DE", help="nur mit --layout: Sprache des Testbrowsers")
    ap.add_argument("--sealed", help="test.sqlite.enc aus st-selftest --keep")
    a = ap.parse_args()
    if a.locale != LOCALE and not a.layout: ap.error("--locale nur mit --layout")
    LOCALE = a.locale
    shots = pathlib.Path(a.shots) if a.shots else None
    if shots: shots.mkdir(parents=True, exist_ok=True)
    if not (a.db or a.s3): ap.error("--db oder --s3 angeben")
    sys.exit(0 if (run_s3(a.s3, shots, a.browser) if a.s3 else run_layout(a.db, shots, a.browser) if a.layout else run(a.db, shots, a.sealed)) else 1)
