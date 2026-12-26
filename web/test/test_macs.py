#!/usr/bin/env python3
"""stv mit mehreren Macs (ADR 0012): gemeinsame Suche, Herkunft, S3 über macs.json, fehlende und falsche Datenbanken.
Aufruf: test_macs.py --data ORDNER [--browser firefox] [--shots ORDNER]; ORDNER/macs-web stammt aus st-selftest --keep."""
import argparse, json, pathlib, shutil, sqlite3, subprocess, sys, tempfile

from playwright.sync_api import sync_playwright

ROOT = pathlib.Path(__file__).resolve().parents[2]; HTML = ROOT / "dist" / "stv.html"
PW, PW_C = "Grün-Käse-42-tüv", "anderes-Passwort-für-C"
A, B, C = "a" * 16, "b" * 16, "c" * 16
passes = failures = 0


def check(ok, msg):
    global passes, failures
    if ok: passes += 1
    else: failures += 1
    print(("  ✓ " if ok else "  ✗ ") + msg)


def count(page):
    page.wait_for_function("() => /Treffer/.test(document.querySelector('#count').textContent)")
    return int(page.text_content("#count").split(" Treffer")[0].replace(".", ""))


def settle(page): page.wait_for_timeout(350)
def opened(page): page.goto(HTML.as_uri()); page.wait_for_function("() => window.stv !== undefined"); page.wait_for_timeout(400)
def boxes(page): return page.locator("#f-macs label").count()


def reference(files, order):
    """Erwartete Reihenfolge, unabhängig von stv berechnet: alle Zeilen, sortiert, gleiches Bild einmal."""
    rows = []
    for f in files:
        con = sqlite3.connect(f); rows += con.execute("SELECT sha256, filename, byte_size, coalesce(captured_at, first_indexed_at) FROM v_image").fetchall(); con.close()
    key, back = {"name_asc": (1, False), "size_desc": (2, True), "date_asc": (3, False)}[order]
    rows.sort(key=lambda r: r[key].lower() if key == 1 else r[key], reverse=back)
    seen, out = set(), []
    for r in rows:
        if r[0] not in seen: seen.add(r[0]); out.append(r[key])
    return out


def files_checks(browser, data, tmp, shots):
    print("1) Zwei Dateien zusammen öffnen")
    one, two = data / "ordner/screentool.sqlite", data / f"ordner/macs/{B}/screentool.sqlite"
    page = browser.new_page(locale="de-DE", viewport={"width": 1300, "height": 850}); errors = []; page.on("pageerror", lambda e: errors.append(str(e)))
    opened(page); page.set_input_files("#file", str(one))
    check(count(page) == 6 and not page.is_visible("#f-macs-box") and page.locator("th[data-col=mac]").count() == 0, "eine Datenbank: kein Filter und keine Spalte „Mac“")
    page.set_input_files("#file", [str(one), str(two)]); page.wait_for_selector("#f-macs-box:not([hidden])")
    check(count(page) == 9, f"6 + 6 Bilder, 3 gleiche: 9 Treffer ({count(page)})")
    check("9 Screenshots" in page.inner_text("#dbinfo") and "Mac im Büro" in page.inner_text("#dbinfo"), "Info nennt Summe und Macs")
    check(page.locator("th[data-col=mac]").count() == 1 and "<img src=x" in page.inner_text("#f-macs") and not page.evaluate("window.__xss"), "Spalte „Mac“; HTML im Namen bleibt Text")
    page.wait_for_function("() => document.querySelectorAll('#list img[src^=\"blob:\"]').length >= 9"); check(True, "Vorschaubilder beider Datenbanken")
    for order in ("name_asc", "size_desc", "date_asc"):
        page.select_option("#sort", order); settle(page)
        want = reference([one, two], order)
        if order == "name_asc": got = [t.strip() for t in page.locator("#list tbody td.name").all_inner_texts()]; check(got == want, f"Sortierung {order}")
        else: got = page.locator("#list tbody tr").count(); check(got == len(want), f"Sortierung {order}: alle Zeilen da")
    if shots: page.screenshot(path=str(shots / "macs-liste.png"))
    for n, want in ((0, 6), (1, 6)):
        page.locator("#f-macs input").nth(n).check(); settle(page); check(count(page) == want, f"Filter Mac {n + 1}: {want} Treffer"); page.locator("#f-macs input").nth(n).uncheck(); settle(page)
    page.fill("#q", "bahnhof"); settle(page); one_hit = count(page); page.select_option("#sort", "relevance"); settle(page)
    check(one_hit in (1, 2) and count(page) == one_hit, f"Suche über beide, auch nach Relevanz ({one_hit})")
    page.uncheck("#f-areas input[value=text]"); page.uncheck("#f-areas input[value=description]"); page.uncheck("#f-areas input[value=name]"); page.uncheck("#f-areas input[value=tags]"); settle(page)
    check(count(page) == 0, "Suchbereiche gelten für beide Macs"); page.click("#f-areas-all"); settle(page); check(count(page) == one_hit, "wieder alles durchsucht")
    page.fill("#q", ""); page.select_option("#sort", "date_desc"); settle(page)
    # Herkunft in der Einzelansicht
    seen = {"beide": 0, "weg": 0, "nur": 0}
    page.locator("#list tbody tr").first.click(); page.wait_for_selector("#detail[open]")
    for i in range(9):
        info = page.inner_text("#d-info"); both = "Mac im Büro liegt dort" in info and "Laptop" in info
        seen["beide" if "Mac im Büro" in info and "Laptop" in info else "nur"] += 1; seen["weg"] += "dort nicht mehr vorhanden" in info
        if shots and both: page.screenshot(path=str(shots / "macs-detail.png"))
        if i < 8: page.keyboard.press("ArrowRight"); page.wait_for_timeout(60)
    check(seen["beide"] == 3 and seen["nur"] == 6 and seen["weg"] >= 1, f"Einzelansicht nennt die Macs {seen}")
    page.keyboard.press("Escape"); page.click("#view-cards"); settle(page)
    check(page.locator(".card .chip.mac").count() == 9 and not page.evaluate("window.__xss"), "Karten nennen den Mac")
    if shots: page.screenshot(path=str(shots / "macs-karten.png"))
    page.click("#view-list"); page.click("#columns-btn"); page.locator("#columns-menu input[value=mac]").uncheck(); check(page.locator("th[data-col=mac]").count() == 0, "Spalte lässt sich ausblenden"); page.locator("#columns-menu input[value=mac]").check()
    page.set_input_files("#file", [str(one), str(one)]); page.wait_for_selector("#macs-note:not([hidden])")
    check("schon geöffnet" in page.inner_text("#macs-note") and count(page) == 6, "dieselbe Datenbank zweimal: Hinweis, einmal offen")
    broken = tmp / "kaputt.sqlite"; broken.write_bytes(b"x" * 5000)
    page.set_input_files("#file", [str(one), str(broken), str(two)]); page.wait_for_selector("#f-macs-box:not([hidden])"); settle(page)
    check("kaputt.sqlite" in page.inner_text("#macs-note") and count(page) == 9, "kaputte Datei: Hinweis, die übrigen bleiben nutzbar")
    check(not errors, f"keine JS-Fehler {errors[:2]}"); page.close()

    print("2) Viele Bilder: Blättern ohne Lücken und Doppelte")
    big = []
    for f, tag in ((one, "x"), (two, "y")):
        t = tmp / f"gross-{tag}.sqlite"; shutil.copy(f, t); con = sqlite3.connect(t); con.execute("DELETE FROM file_location"); con.execute("DELETE FROM image")
        for i in range(1, 401):
            sha = f"{i:064x}" if i <= 100 else f"{i:063x}{tag}".replace("x", "a").replace("y", "b")
            con.execute("INSERT INTO image(id, sha256, byte_size, width, height, first_indexed_at, updated_at, captured_at) VALUES(?,?,?,1,1,'t','t',?)", (i, sha, i, f"2026-01-{i % 28 + 1:02d}T00:00:{i % 60:02d}Z"))
            con.execute("INSERT INTO file_location(image_id, source_root, rel_path, abs_path, filename, first_seen_at, last_seen_at, is_current) VALUES(?,'/q',?,?,?,'t','t',1)", (i, f"{i}.png", f"/{tag}/{i}.png", f"{'Ab'[i % 2]}{i:04d}{tag if i > 100 else ''}.png"))
        con.commit(); con.close(); big.append(t)
    page = browser.new_page(locale="de-DE", viewport={"width": 1300, "height": 850}); opened(page); page.set_input_files("#file", [str(x) for x in big]); page.wait_for_selector("#f-macs-box:not([hidden])")
    page.select_option("#sort", "name_asc"); settle(page)
    while page.is_visible("#more"): page.evaluate("document.querySelector('#more').click()"); page.wait_for_timeout(30)
    got = [t.strip() for t in page.locator("#list tbody td.name").all_inner_texts()]
    check(count(page) == 700 and got == reference(big, "name_asc"), f"700 Bilder in richtiger Reihenfolge ({len(got)})"); page.close()


def s3_checks(p, data, shots, name):
    print("3) S3 mit mehreren Macs")
    tmp = pathlib.Path(tempfile.mkdtemp(prefix="stv-macs-")); root = tmp / "s3"; shutil.copytree(data / "s3", root)
    folder = root / "test-bucket" / "ab lage"; reg = folder / "macs.json"; good = reg.read_bytes(); file_b = folder / "macs" / B / "screentool-text.sqlite.gz.enc"
    server = subprocess.Popen([sys.executable, "-I", str(ROOT / "scripts/test/s3_server.py"), str(root)], stdout=subprocess.PIPE, text=True); port = server.stdout.readline().strip()
    errors, requests = [], []

    def start():
        ctx = getattr(p, name).launch_persistent_context(str(tmp / "profil"), headless=True, locale="de-DE", viewport={"width": 1200, "height": 800}); ctx.set_default_timeout(20000)
        page = ctx.new_page(); page.on("pageerror", lambda e: errors.append(str(e))); page.on("request", lambda r: requests.append(r.url)); opened(page); return ctx, page
    def connect(page, keep=False):
        page.click("#s3-btn" if page.is_visible("#s3-btn") and page.is_enabled("#s3-btn") else "#s3-start")
        for k, v in {"endpoint": f"http://127.0.0.1:{port}", "bucket": "test-bucket", "prefix": "ab lage", "key": "leser", "secret": "geheim-lesen-für-test"}.items(): page.fill("#s3-" + k, v)
        page.set_checked("#s3-keep", keep); page.click("#s3-ok")
    def password(page, pw): page.wait_for_selector("#pw[open]"); page.wait_for_function("() => !document.querySelector('#pw-ok').disabled"); page.fill("#pw-input", pw); page.click("#pw-ok")
    def macs(page, n): page.wait_for_function("(n) => document.querySelectorAll('#f-macs label').length === n", arg=n)
    def note(page, t): page.wait_for_function("(t) => document.querySelector('#macs-note').textContent.includes(t)", arg=t)
    def online(page): page.evaluate("window.dispatchEvent(new Event('online'))")
    try:
        ctx, page = start(); connect(page, keep=True); password(page, PW)
        page.wait_for_function("() => document.querySelector('#pw').open && /weiteren Macs/.test(document.querySelector('#pw-name').textContent)")
        check(True, "anderes Passwort bei Mac C: stv fragt eigens danach")
        password(page, PW_C); macs(page, 3); settle(page)
        check(count(page) == 10, f"drei Macs, 10 verschiedene Bilder ({count(page)})")
        page.wait_for_function("() => [...document.querySelectorAll('#list img[data-thumb]')].filter((i) => i.naturalWidth > 0).length >= 10"); check(True, "Vorschauen aus den Paketen aller Macs")
        page.locator("#list tbody tr").first.click(); page.wait_for_function("() => document.querySelector('#d-img').naturalWidth > 400"); page.click("#d-close")
        if shots: page.screenshot(path=str(shots / f"macs-s3-{name}.png"))
        page.wait_for_timeout(2500)
        raw = page.evaluate("""() => new Promise((ok) => { const r = indexedDB.open('stv-cache'); r.onsuccess = () => { const q = r.result.transaction('kv').objectStore('kv').get('others');
          q.onsuccess = () => { r.result.close(); ok([q.result.length, q.result.some((x) => new TextDecoder('latin1').decode(x.sealed).includes('SQLite format')), JSON.stringify(q.result.map((x) => ({ ...x, sealed: 0 })))]); }; }; })""")
        check(raw[0] == 2 and not raw[1] and "Dritter" not in raw[2] and "Passwort" not in raw[2], "gemerkt: beide weiteren Macs, nur verschlüsselt")
        ctx.close()

        ctx, page = start(); pathlib.Path(str(root) + ".json").write_text(json.dumps({"fail": {"GET": [500, 999], "HEAD": [500, 999]}})); ctx.set_offline(True)
        password(page, PW); page.wait_for_function("() => document.querySelector('#pw').open && /weiteren Macs/.test(document.querySelector('#pw-name').textContent)"); page.click("#pw-cancel"); macs(page, 2); settle(page)
        check(count(page) == 9, "ohne Netz: gemerkte Macs durchsuchbar"); note(page, "Passwort nicht eingegeben"); check(True, "abgebrochenes Passwort: nur dieser Mac fehlt, mit Hinweis")
        ctx.set_offline(False); pathlib.Path(str(root) + ".json").write_text("{}")

        # Neue Fassung eines weiteren Macs, dann untergeschobene
        page.wait_for_timeout(1100); newer = file_b.read_bytes(); file_b.write_bytes(newer); online(page)
        page.wait_for_selector("#remote-load:not([hidden])"); check(count(page) == 9, "neue Fassung eines weiteren Macs wird gemeldet, Treffer springen nicht")
        shutil.copy(folder / "screentool-text.sqlite.gz.enc", file_b); page.click("#remote-load")
        page.wait_for_function("() => document.querySelector('#pw').open"); page.click("#pw-cancel"); note(page, "anderen Mac")
        check(boxes(page) == 2 and count(page) == 9, "vertauschte Datenbank wird abgelehnt, bisherige bleibt")
        page.wait_for_timeout(1100); shutil.copy(data / f"ordner/macs/{B}/screentool.sqlite", file_b); online(page); page.wait_for_selector("#remote-load:not([hidden])"); page.click("#remote-load")
        page.wait_for_function("() => document.querySelector('#pw').open"); page.click("#pw-cancel"); note(page, "unverschlüsselt"); check(boxes(page) == 2, "unverschlüsselte Datenbank wird abgelehnt")
        file_b.write_bytes(newer); page.wait_for_function("() => !document.querySelector('#remote-load').disabled")
        reg.write_text('{"v":1,"root":"%s","macs":[]}' % A); online(page); note(page, "Nicht mehr in der Liste"); check(boxes(page) == 2, "verschwundener Mac: Warnung, geladene Fassung bleibt")
        ctx.close(); shutil.rmtree(tmp / "profil")

        reg.write_text('{"v":1,"macs":["../../x"]}'); ctx, page = start(); connect(page); password(page, PW); note(page, "nicht lesbar")
        check(count(page) == 6 and not any("../" in u or "%2E%2E" in u.upper() for u in requests), "manipulierte Liste: Hinweis, keine fremden Pfade, erster Mac nutzbar"); ctx.close()
        reg.write_text('{"v":1,"root":"%s","macs":["%s"]}' % (C, B)); ctx, page = start(); connect(page); password(page, PW); note(page, "gehört zu einem anderen Mac")
        check(True, "Hauptdatenbank passt nicht zur Liste: Warnung"); ctx.close()
        reg.write_bytes(good); shutil.rmtree(folder / "macs" / C); ctx, page = start(); connect(page); password(page, PW); macs(page, 2); note(page, "entfernt"); check(count(page) == 9, "fehlende Datenbank: Hinweis, übrige nutzbar"); ctx.close()
        reg.unlink(); ctx, page = start(); connect(page); password(page, PW); page.wait_for_function("() => /aktuell/.test(document.querySelector('#remote-text').textContent)"); page.wait_for_timeout(600)
        check(count(page) == 6 and not page.is_visible("#macs-note") and not page.is_visible("#f-macs-box"), "ohne macs.json: alles wie bisher"); ctx.close()
        check(not errors and not [u for u in requests if not u.startswith(("file:", "blob:", "data:", f"http://127.0.0.1:{port}/"))], f"keine JS-Fehler, nur Anfragen an den Speicher {errors[:2]}")
    finally: server.kill(); shutil.rmtree(tmp, ignore_errors=True)


def shell_checks(browser, data, shots):
    """Wie stv.app und stv.exe die Datenbanken weiterer Macs übergeben: /db, /db/macs, /db/<Kennung>."""
    print("4) Native Hülle")
    host, one, two = "http://127.0.0.1:8799", (data / "ordner/screentool.sqlite").read_bytes(), (data / f"ordner/macs/{B}/screentool.sqlite").read_bytes()
    state = {"list": {"root": A, "macs": [B, C, "../x"], "notes": ["Hinweis der Hülle"]}, "b": two}
    def answer(route):
        path = route.request.url[len(host):]; asked.append(path); cors = {"Access-Control-Allow-Origin": "*"}
        body = {"/db": one, "/db/macs": json.dumps(state["list"]).encode() if state["list"] else None, f"/db/{B}": state["b"]}.get(path)
        route.fulfill(status=200 if body is not None else 404, body=body or b"", headers=cors)
    asked = []; ctx = browser.new_context(locale="de-DE", viewport={"width": 1200, "height": 800}); page = ctx.new_page(); page.route(host + "/**", answer)
    page.add_init_script("""window.STV_NATIVE = { password: false, webdav: true, remote: true, reveal: 'x' }; window.calls = [];
      window.webkit = { messageHandlers: { stv: { postMessage: async (m) => { calls.push(m); return m.cmd === 'folders' ? { folders: {} } : { status: 'ok' }; } } } };""")
    opened(page); go = lambda keep=False: page.evaluate("([u, k]) => window.stv.openURL(u, 'screentool.sqlite', { keep: k })", [host + "/db", keep])
    go(); settle(page); note = page.inner_text("#macs-note")
    check(count(page) == 9 and boxes(page) == 2 and "Hinweis der Hülle" in note and "Status 404" in note, "weitere Macs geladen, fehlender genannt")
    check(not any(".." in p for p in asked), "ungültige Kennung wird nicht abgefragt")
    page.fill("#q", "bahnhof"); settle(page); n = count(page); page.locator("#f-macs input").nth(1).check(); settle(page); go(True); settle(page)
    check(page.input_value("#q") == "bahnhof" and page.locator("#f-macs input").nth(1).is_checked() and boxes(page) == 2 and n >= count(page) >= 1, "neue Fassung: Suche und Filter „Mac“ bleiben")
    page.fill("#q", ""); page.locator("#f-macs input").nth(1).uncheck(); settle(page)
    # Originale: gleicher Quellordner auf zwei Macs wird getrennt zugeordnet
    page.click("#origins-btn"); page.wait_for_selector("#origins[open]"); page.wait_for_timeout(200); check(page.locator("#or-roots tr").count() >= 2, "Originalordner beider Macs"); page.click("#or-close")
    page.select_option("#sort", "size_desc"); settle(page); page.locator("#list tbody tr").first.click(); page.wait_for_selector("#detail[open]"); page.click("#d-open"); page.wait_for_timeout(100)
    sent = page.evaluate("calls.filter((c) => c.cmd === 'open').pop()"); roots = {p[0] if isinstance(p, list) else p["root"] for p in sent["file"]["places"]}
    check(len(roots) == 2 and "/Users/zwei" in roots, f"Original wird an den Orten beider Macs gesucht ({len(roots)})"); page.click("#d-close")
    con_dir = pathlib.Path(tempfile.mkdtemp(prefix="stv-macs-")); old = con_dir / "alt.sqlite"; old.write_bytes(two); con = sqlite3.connect(old); con.execute("UPDATE meta SET value = '2020-01-01T00:00:00Z' WHERE key = 'published_at'")
    con.execute("UPDATE meta SET value = (SELECT 'zweite-uuid') WHERE key = 'db_uuid'"); con.commit(); con.close(); b = sqlite3.connect(old); b.execute("UPDATE meta SET value = '2027-01-01T00:00:00Z' WHERE key = 'published_at'"); b.commit(); b.close(); state["b"] = old.read_bytes(); go(True); settle(page)
    b = sqlite3.connect(old); b.execute("UPDATE meta SET value = '2020-01-01T00:00:00Z' WHERE key = 'published_at'"); b.commit(); b.close(); state["b"] = old.read_bytes(); go(True); settle(page)
    check("ältere Fassung" in page.inner_text("#macs-note"), "ältere Fassung eines weiteren Macs: Warnung"); shutil.rmtree(con_dir)
    state["list"] = None; go(); settle(page); check(count(page) == 6 and not page.is_visible("#f-macs-box") and not page.is_visible("#macs-note"), "Hülle ohne weitere Macs: alles wie bisher"); ctx.close()


if __name__ == "__main__":
    ap = argparse.ArgumentParser(); ap.add_argument("--data", required=True); ap.add_argument("--browser", default="chromium", choices=["chromium", "firefox", "webkit"]); ap.add_argument("--shots"); a = ap.parse_args()
    data = pathlib.Path(a.data) / "macs-web"; shots = pathlib.Path(a.shots) if a.shots else None
    if shots: shots.mkdir(parents=True, exist_ok=True)
    print(f"Mehrere Macs ({a.browser})")
    with sync_playwright() as p:
        tmp = pathlib.Path(tempfile.mkdtemp(prefix="stv-macs-")); browser = getattr(p, a.browser).launch()
        try: files_checks(browser, data, tmp, shots); shell_checks(browser, data, shots)
        finally: browser.close(); shutil.rmtree(tmp)
        s3_checks(p, data, shots, a.browser)
    print(f"\n{passes} bestanden, {failures} fehlgeschlagen"); sys.exit(1 if failures else 0)
