#!/usr/bin/env python3
"""Baut die Projektseite für GitHub Pages nach dist/site: Englisch unter /, Deutsch unter /de/, dazu screentool-viewer (stv) als stv.html und als Web-App unter /app/.

Aufruf: web/build.sh && python3 -I site/build.py
Beide Sprachen stehen nebeneinander in template.html: [[Deutsch||English]]. Bilder kommen aus docs/bilder, nur künstliche Daten.
"""
import pathlib, re, shutil

ROOT = pathlib.Path(__file__).resolve().parents[1]
SITE, OUT = ROOT / "site", ROOT / "dist" / "site"
REPO, BASE = "https://github.com/cgdd-code/screentool", "https://cgdd-code.github.io/screentool/"
PAIR = re.compile(r"\[\[((?:(?!\[\[|\]\]).)*?)\|\|((?:(?!\[\[|\]\]).)*?)\]\]", re.S)

version = re.search(r'appVersion = "(.*?)"', (ROOT / "Sources/STIndexer/Indexer.swift").read_text(encoding="utf-8"))[1]
template = (SITE / "template.html").read_text(encoding="utf-8")
if OUT.exists(): shutil.rmtree(OUT)
(OUT / "img").mkdir(parents=True); (OUT / "de").mkdir()

for lang, group, folder, root in (("de", 1, "de/", "../"), ("en", 2, "", "./")):
    page = PAIR.sub(lambda m: m[group], template)
    for k, v in {"@BASE@": BASE, "@REPO@": REPO, "@ROOT@": root, "@VERSION@": version}.items(): page = page.replace(k, v)
    assert not re.search(r"\[\[|\]\]|\|\||@[A-Z]+@", page), f"{lang}: Platzhalter übrig"
    for f in set(re.findall(r'img/([\w-]+\.png)', page)): shutil.copy(ROOT / "docs/bilder" / f, OUT / "img" / f)   # fehlt ein Bild, bricht der Bau ab
    (OUT / folder / "index.html").write_text(page, encoding="utf-8")

for f in ("sti.svg", "stv.svg"): shutil.copy(ROOT / "assets/icons" / f, OUT / "img" / f)
shutil.copy(SITE / "style.css", OUT); shutil.copy(ROOT / "dist/stv.html", OUT); shutil.copytree(ROOT / "dist/webapp", OUT / "app")
links = "".join(f'<xhtml:link rel="alternate" hreflang="{l}" href="{BASE}{p}"/>' for l, p in (("en", ""), ("de", "de/"), ("x-default", "")))
(OUT / "sitemap.xml").write_text('<?xml version="1.0" encoding="UTF-8"?>\n<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9" xmlns:xhtml="http://www.w3.org/1999/xhtml">'
    + "".join(f"<url><loc>{BASE}{p}</loc>{links}</url>" for p in ("", "de/")) + "</urlset>\n", encoding="utf-8")
print(f"{OUT} (Version {version})")
