#!/usr/bin/env python3
"""Baut die Projektseite für GitHub Pages nach dist/site: Englisch unter /, Deutsch unter /de/, die häufigen Fragen je unter faq/, dazu screentool-viewer (stv) als stv.html und als Web-App unter /app/.

Aufruf: web/build.sh && python3 -I site/build.py
Beide Sprachen stehen nebeneinander in template.html und faq.html: [[Deutsch||English]]. faq.html übernimmt Kopf und Fuß aus template.html. Bilder kommen aus docs/bilder, nur künstliche Daten.
"""
import html, json, pathlib, re, shutil

ROOT = pathlib.Path(__file__).resolve().parents[1]
SITE, OUT = ROOT / "site", ROOT / "dist" / "site"
REPO, BASE = "https://github.com/cgdd-code/screentool", "https://cgdd-code.github.io/screentool/"
PAIR = re.compile(r"\[\[((?:(?!\[\[|\]\]).)*?)\|\|((?:(?!\[\[|\]\]).)*?)\]\]", re.S)

version = re.search(r'appVersion = "(.*?)"', (ROOT / "Sources/STIndexer/Indexer.swift").read_text(encoding="utf-8"))[1]
template, faq = ((SITE / f).read_text(encoding="utf-8") for f in ("template.html", "faq.html"))
QA = re.compile(r'<article class="qa" id="([\w-]+)"><h2>(.*?)</h2>(.*?)</article>', re.S)
if OUT.exists(): shutil.rmtree(OUT)
(OUT / "img").mkdir(parents=True); (OUT / "de/faq").mkdir(parents=True); (OUT / "faq").mkdir()

def schema(lang, url, home, questions):
    """Fragen und Antworten für Suchmaschinen, wörtlich aus der Seite; Links dort absolut."""
    answer = lambda t: re.sub(r"\s+", " ", t).replace("@ROOT@", BASE).replace("@REPO@", REPO).strip()
    data = [{"@context": "https://schema.org", "@type": "FAQPage", "url": url, "inLanguage": lang,
             "mainEntity": [{"@type": "Question", "name": html.unescape(q), "url": f"{url}#{i}", "acceptedAnswer": {"@type": "Answer", "text": answer(a)}} for i, q, a in questions]},
            {"@context": "https://schema.org", "@type": "BreadcrumbList", "itemListElement": [
                {"@type": "ListItem", "position": 1, "name": "screentool", "item": home},
                {"@type": "ListItem", "position": 2, "name": "FAQ" if lang == "en" else "Häufige Fragen", "item": url}]}]
    return '<script type="application/ld+json">\n' + json.dumps(data, ensure_ascii=False).replace("</", "<\\/") + "\n</script>"


for lang, group, folder, up in (("de", 1, "de/", "../"), ("en", 2, "", "./")):
    start, answers = (PAIR.sub(lambda m: m[group], t) for t in (template, faq))
    questions = QA.findall(answers)
    assert len(questions) == answers.count('class="qa"') == len({i for i, _, _ in questions}) >= 10, f"{lang}: Fragen unvollständig oder doppelt"
    toc = lambda prefix: "<ol>" + "".join(f'<li><a href="{prefix}#{i}">{q}</a></li>' for i, q, _ in questions) + "</ol>"
    header = re.search(r'<a class="skip".*?</header>', start, re.S)[0].replace('href="#', f'href="@ROOT@{folder}#').replace(f'href="@ROOT@{folder}#main"', 'href="#main"')
    header = header.replace(f'<a href="@ROOT@{folder}faq/">', f'<a href="@ROOT@{folder}faq/" aria-current="page">')
    footer = re.search(r"<footer>.*?</footer>", start, re.S)[0]
    for sub, root, page, own in (("", up, start, {"@QUESTIONS@": toc("faq/")}),
                                 ("faq/", "../" if lang == "en" else "../../", answers,
                                  {"@SCHEMA@": schema(lang, BASE + folder + "faq/", BASE + folder, questions), "@HEADER@": header, "@FOOTER@": footer, "@QUESTIONS@": toc("")})):
        for k, v in {**own, "@BASE@": BASE, "@REPO@": REPO, "@ROOT@": root, "@PAGE@": sub, "@VERSION@": version}.items(): page = page.replace(k, v)
        assert not re.search(r"\[\[|\]\]|\|\||@[A-Z]+@", page), f"{lang}/{sub}: Platzhalter übrig"
        for f in set(re.findall(r'img/([\w-]+\.png)', page)): shutil.copy(ROOT / "docs/bilder" / f, OUT / "img" / f)   # fehlt ein Bild, bricht der Bau ab
        (OUT / folder / sub / "index.html").write_text(page, encoding="utf-8")

for f in ("index.html", "de/index.html"):   # Bing prüft den Nachweis immer wieder, er muss in jeder Fassung im Kopf stehen
    assert '<meta name="msvalidate.01" content="FAEB2E672D676FDFBBD193542A453BAC">' in (OUT / f).read_text(encoding="utf-8").split("</head>")[0], f"{f}: Nachweis für Bing fehlt"
for f in ("sti.svg", "stv.svg"): shutil.copy(ROOT / "assets/icons" / f, OUT / "img" / f)
shutil.copy(SITE / "style.css", OUT); shutil.copy(ROOT / "dist/stv.html", OUT); shutil.copytree(ROOT / "dist/webapp", OUT / "app")
links = lambda sub: "".join(f'<xhtml:link rel="alternate" hreflang="{l}" href="{BASE}{p}{sub}"/>' for l, p in (("en", ""), ("de", "de/"), ("x-default", "")))
(OUT / "sitemap.xml").write_text('<?xml version="1.0" encoding="UTF-8"?>\n<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9" xmlns:xhtml="http://www.w3.org/1999/xhtml">'
    + "".join(f"<url><loc>{BASE}{p}{sub}</loc>{links(sub)}</url>" for sub in ("", "faq/") for p in ("", "de/")) + "</urlset>\n", encoding="utf-8")
print(f"{OUT} (Version {version})")
