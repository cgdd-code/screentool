#!/bin/sh
# Baut dist/stv.html – eine einzelne, offline lauffähige Datei (SQLite-WASM base64-eingebettet).
# Keine externen Werkzeuge außer python3 (macOS-Standard); keine Netzwerkzugriffe.
set -eu
cd "$(dirname "$0")"
VENDOR=vendor/sqlite-wasm-3.55.0
NOBLE=vendor/noble-hashes-2.5.1
( cd "$NOBLE" && shasum -a 256 -c SHA256SUMS >/dev/null ) || { echo "Prüfsumme noble-hashes falsch" >&2; exit 1; }
( cd "$VENDOR" && shasum -a 256 -c SHA256SUMS >/dev/null ) || { echo "Prüfsumme SQLite-WASM falsch" >&2; exit 1; }
python3 -I ../scripts/check-texts.py
mkdir -p ../dist
VERSION=$(sed -n 's/.*appVersion = "\(.*\)".*/\1/p' ../Sources/STIndexer/Indexer.swift)
python3 -I - "$VENDOR" "$NOBLE" "$VERSION" <<'PY'
import base64, hashlib, json, re, sys, pathlib
vendor = pathlib.Path(sys.argv[1])
src = pathlib.Path("stv/src")
# Anleitungen: für die Apps als eigene Seiten mit Bildern, in stv.html ohne Bilder (Dateigröße)
import importlib.util
spec = importlib.util.spec_from_file_location("guide", "guide.py"); guide = importlib.util.module_from_spec(spec); spec.loader.exec_module(guide)
css = (src / "style.css").read_text(encoding="utf-8")
guides = {}
for lang, name in (("de", "anleitung.md"), ("en", "guide.md")):
    md = pathlib.Path("../docs") / name
    pathlib.Path(f"../dist/guide.{lang}.html").write_text(guide.page(md, lang, css), encoding="utf-8")
    guides[lang] = guide.convert(md.read_text(encoding="utf-8"), None)
html = (src / "index.html").read_text(encoding="utf-8")
def safe(js):  # </script> darf im Inline-Skript nicht vorkommen
    return js.replace("</script", "<\\/script")
app = "\n".join((src / f).read_text(encoding="utf-8") for f in ["english.js", "i18n.js", "search.js", "crypt.js", "s3.js", "packs.js", "webapp.js", "unlock.js", "db.js", "macs.js", "app.js"])
# Migrationen aus docs/schema.sql (st-selftest prüft, dass sie Schema.swift entsprechen)
steps = pathlib.Path("../docs/schema.sql").read_text(encoding="utf-8").split("\n-- next migration --\n")
assert app.count("/*@@MIGRATIONS@@*/") == 1
app = app.replace("/*@@MIGRATIONS@@*/", json.dumps(steps, ensure_ascii=False))
parts = {
    "/*@@CSS@@*/": (src / "style.css").read_text(encoding="utf-8"),
    "/*@@VERSION@@*/": sys.argv[3],
    "/*@@GUIDE_DE@@*/": guides["de"],
    "/*@@GUIDE_EN@@*/": guides["en"],
    "/*@@WASM_B64@@*/": base64.b64encode((vendor / "sqlite3.wasm").read_bytes()).decode(),
    "/*@@SQLITE_JS@@*/": safe((vendor / "sqlite3.js").read_text(encoding="utf-8")),
    "/*@@SCRYPT_JS@@*/": safe((pathlib.Path(sys.argv[2]) / "scrypt.js").read_text(encoding="utf-8")),
    "/*@@APP_JS@@*/": safe(app),
}
for k, v in parts.items():
    assert html.count(k) == 1, k
    html = html.replace(k, v)
# CSP: nur genau diese Skripte dürfen laufen
scripts = re.findall(r"<script>(.*?)</script>", html, re.S)
assert len(scripts) == 3 and "\r" not in html and html.count("/*@@SCRIPT_HASHES@@*/") == 1 and not re.search(r"<[^>]*\son\w+=", (src / "index.html").read_text(encoding="utf-8"))
html = html.replace("/*@@SCRIPT_HASHES@@*/", " ".join("'sha256-" + base64.b64encode(hashlib.sha256(x.encode()).digest()).decode() + "'" for x in scripts))
# Installierbare Web-App (ADR 0009): dieselbe Seite mit Manifest und Service Worker; stv.html bleibt eine einzelne Datei ohne beides
import shutil
web = pathlib.Path("../dist/webapp"); shutil.rmtree(web, ignore_errors=True); web.mkdir()
page = html
for a, b in (("<!--@@WEBAPP@@-->", '<link rel="manifest" href="manifest.webmanifest">\n<link rel="icon" type="image/png" href="icon-192.png">\n<link rel="apple-touch-icon" href="apple-touch-icon.png">\n'
                                   '<meta name="mobile-web-app-capable" content="yes">\n<meta name="apple-mobile-web-app-capable" content="yes">\n<meta name="apple-mobile-web-app-title" content="stv">'),
             ("img-src blob: data:;", "img-src 'self' blob: data:; manifest-src 'self'; worker-src 'self';")):
    assert page.count(a) == 1, a
    page = page.replace(a, b)
html = html.replace("<!--@@WEBAPP@@-->\n", "")
(web / "index.html").write_text(page, encoding="utf-8")
shutil.copy(src / "manifest.webmanifest", web)
for f in ("icon-192.png", "icon-512.png", "icon-maskable-512.png", "apple-touch-icon.png"): shutil.copy(pathlib.Path("../assets/icons/webapp") / f, web)
sums = {f.name: hashlib.sha256(f.read_bytes()).hexdigest() for f in sorted(web.iterdir())}
sw = (src / "sw.js").read_text(encoding="utf-8")
for a, b in (("/*@@FILES@@*/{}", json.dumps(sums, indent=1)), ("/*@@BUILD@@*/", hashlib.sha256(json.dumps(sums).encode()).hexdigest()[:16])):
    assert sw.count(a) == 1, a
    sw = sw.replace(a, b)
(web / "sw.js").write_text(sw, encoding="utf-8")
print(f"{web} ({len(sums) + 1} Dateien)")
out = pathlib.Path("../dist/stv.html")
out.write_text(html, encoding="utf-8")
print(f"{out} ({out.stat().st_size/1024/1024:.1f} MB)")
PY
