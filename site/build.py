#!/usr/bin/env python3
"""Baut die Projektseite für GitHub Pages nach dist/site: Englisch unter /, Deutsch unter /de/, die häufigen Fragen je unter faq/, die Einrichtungsbeispiele unter setup/, dazu screentool-viewer (stv) als stv.html und als Web-App unter /app/.

Aufruf: web/build.sh && python3 -I site/build.py
Beide Sprachen stehen nebeneinander in template.html, faq.html und setup/*.html: [[Deutsch||English]]. faq.html und setup/ übernehmen Kopf und Fuß aus template.html.
setup/: Jedes Beispiel ist eine Datei in SETUP. Sein Konzeptdiagramm steht zwischen <!--flow--> und <!--/flow--> und erscheint auch in der Übersicht; die Kürzel {{…}} erklärt expand(). Bilder kommen aus docs/bilder, nur künstliche Daten.
"""
import html, json, pathlib, re, shutil, struct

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


SETUP = ("one-mac", "mac-and-windows", "two-macs-iphone", "shared-cloud-folder")   # Reihenfolge = Nummer des Beispiels; Namen sind Adressen, nicht ändern
SHARED = {   # Schritte, die in mehreren Beispielen gleich sind
    "@INSTALL@": """<ol><li>[[Lade auf der <a href="@REPO@/releases/latest">Release-Seite</a> die Datei, die mit <code>screentool-</code> beginnt und mit <code>.dmg</code> endet, und öffne sie.||On the <a href="@REPO@/releases/latest">release page</a>, download the file that starts with <code>screentool-</code> and ends with <code>.dmg</code>, and open it.]]</li>
    <li>[[Ziehe das Symbol „sti“ auf „Programme“ und öffne es dort.||Drag the “sti” icon onto “Programme” (the Applications folder) and open it from there.]]</li>
    <li>[[Beim ersten Mal warnt macOS, weil das Programm nicht bei Apple angemeldet ist. Schließe die Meldung, öffne die Systemeinstellungen, dann „Datenschutz & Sicherheit“, und klicke weiter unten auf „Dennoch öffnen“.||The first time, macOS shows a warning because the program is not registered with Apple. Close the message, open System Settings, then “Privacy & Security”, and click “Open Anyway” further down.]]</li></ol>""",
    "@WINDOWS@": """<ol><li>[[Lade auf der <a href="@REPO@/releases/latest">Release-Seite</a> die Datei, die mit <code>-windows-x64.zip</code> endet.||On the <a href="@REPO@/releases/latest">release page</a>, download the file that ends with <code>-windows-x64.zip</code>.]]</li>
    <li>[[Klicke sie mit der rechten Maustaste an, wähle „Alle extrahieren“ und einen festen Ordner. Alle Dateien müssen zusammenbleiben.||Right-click it, choose “Extract All” and a permanent folder. All files have to stay together.]]</li>
    <li>[[Öffne <code>stv.exe</code>. Warnt Windows vor einem unbekannten Programm, klicke auf „Weitere Informationen“ und „Trotzdem ausführen“. Fehlt „.NET Desktop Runtime“, bietet Windows den Download bei Microsoft an.||Open <code>stv.exe</code>. If Windows warns about an unknown program, click “More info” and “Run anyway”. If “.NET Desktop Runtime” is missing, Windows offers the download from Microsoft.]]</li></ol>""",
    "@AUTO@": """<p>[[Damit du nicht jedes Mal selbst klicken musst, öffne in <b>Quellen & Einstellungen</b> den Abschnitt <b>Zeitplan & Hintergrund</b>:||So that you do not have to click every time, open the section <b>Schedule & background</b> in <b>Sources & Settings</b>:]]</p>
  <ol><li>[[Wähle bei <b>Automatisch indizieren und veröffentlichen</b> zum Beispiel <b>jede Stunde</b>.||Under <b>Index and publish automatically</b>, choose for example <b>every hour</b>.]]</li>
    <li>[[Schalte <b>Im Hintergrund weiterlaufen (Symbol in der Menüleiste)</b> und <b>Bei der Anmeldung im Hintergrund starten</b> ein.||Turn on <b>Keep running in the background (icon in the menu bar)</b> and <b>Start in the background at login</b>.]]</li></ol>
  <p>[[Ab jetzt nimmt sti neue Screenshots von selbst auf, auch bei geschlossenem Fenster. Bearbeitet werden nur neue Bilder, das geht schnell.||From now on sti picks up new screenshots by itself, even with the window closed. It only processes new images, which is quick.]]</p>""",
}


def expand(page, lang):
    """Kürzel der Beispiele: {{shot|Bild|Alternativtext|Unterschrift}}, {{phone|…}} ebenso; Diagramm: {{flow|Beschreibung}}, {{frame|Name}}, {{col}}, {{node|Symbol|Name|Zusatz}}, {{main|…}} hervorgehoben, {{arrow|Text}}."""
    icon = lambda n: f'<svg aria-hidden="true"><use href="#i-{n}"/></svg>'
    def picture(name, alt, caption, cls):
        w, h = struct.unpack(">II", (ROOT / f"docs/bilder/setup-{name}-{lang}.png").read_bytes()[16:24])
        return f'<figure class="{cls}"><img loading="lazy" src="@ROOT@img/setup-{name}-{lang}.png" width="{w}" height="{h}" alt="{html.escape(alt)}"><figcaption>{caption}</figcaption></figure>'
    node = lambda cls: lambda i, name, note="": f'<div class="{cls}">{icon(i)}<strong>{name}</strong>' + (f"<span>{note}</span>" if note else "") + "</div>"
    make = {"shot": lambda n, a, c: picture(n, a, c, "shot step-shot"), "phone": lambda n, a, c: picture(n, a, c, "shot step-shot phone"),
            "flow": lambda d: f'<figure class="flow" role="group" aria-label="{html.escape(d)}">', "/flow": lambda: "</figure>",
            "frame": lambda t: f'<div class="flow-frame"><p>{t}</p>', "/frame": lambda: "</div>", "col": lambda: '<div class="flow-col">', "/col": lambda: "</div>",
            "node": node("node"), "main": node("node main"), "arrow": lambda t: f'<div class="flow-arrow"><span>{t}</span>{icon("arrow")}</div>'}
    return re.sub(r"\{\{(.+?)\}\}", lambda m: make[m[1].split("|")[0]](*m[1].split("|")[1:]), page, flags=re.S)


def setup_pages(lang, group, folder, header, footer):
    """Übersicht und je Beispiel eine Seite; liefert (Unterordner, Inhalt)."""
    def pick(t):   # von innen nach außen, damit in einem Text auch ein Link je Sprache stehen kann
        while PAIR.search(t): t = PAIR.sub(lambda m: m[group], t)
        return t
    layout = pick((SITE / "setup/layout.html").read_text(encoding="utf-8"))
    raw = {n: (SITE / f"setup/{n}.html").read_text(encoding="utf-8") for n in ("index", *SETUP)}
    for n, t in raw.items():
        for k, v in SHARED.items(): t = t.replace(k, v)
        raw[n] = expand(pick(t), lang)
    field = lambda n, k: re.search(rf"<!-- {k}: (.*?) -->", raw[n], re.S)[1]
    flow = {n: re.search(r"<!--flow-->(.*?)<!--/flow-->", raw[n], re.S)[1] for n in SETUP}
    word, more, here = ("Beispiel", "Zur Anleitung mit Bildern", "Einrichten") if lang == "de" else ("Example", "To the guide with pictures", "Setup")
    overview = "".join(f'<article class="card case" id="{n}"><p class="case-no">{word} {i}</p><h2><a href="{n}/">{field(n, "title")}</a></h2><p>{field(n, "summary")}</p>{flow[n]}'
                       f'<p><a class="button plain" href="{n}/" aria-label="{word} {i}: {more}">{more}</a></p></article>\n' for i, n in enumerate(SETUP, 1))
    for n in ("index", *SETUP):
        sub = "setup/" if n == "index" else f"setup/{n}/"
        body = re.sub(r"<!-- (title|seo|description|summary|images): .*? -->\n?", "", raw[n], flags=re.S)
        trail = [("screentool", BASE + folder), (here, BASE + folder + "setup/")]
        if n == "index": content = body.replace("@OVERVIEW@", overview)
        else:
            i = SETUP.index(n); trail.append((field(n, "title"), BASE + folder + sub))
            links = "".join(f'<li><a href="../{o}/">{word} {j}: {field(o, "title")}</a></li>' for j, o in enumerate(SETUP, 1) if o != n)
            rest = ("Passt doch nicht ganz? Die anderen Beispiele", "Zurück zur Übersicht", "So sieht der Aufbau aus") if lang == "de" else ("Not quite your case? The other examples", "Back to the overview", "What the setup looks like")
            body = re.sub(r"<!--/?flow-->", "", body.replace(flow[n], f'<h2 class="flow-title">{rest[2]}</h2>{flow[n]}'))
            content = (f'<section class="setup guide"><div class="wrap">\n<p class="crumb"><a href="@ROOT@{folder}">screentool</a> › <a href="@ROOT@{folder}setup/">{here}</a> › {word} {i + 1}</p>\n'
                       f'<p class="case-no">{word} {i + 1}</p><h1>{field(n, "title")}</h1>\n<p class="lead">{field(n, "summary")}</p>\n{body}\n'
                       f'<nav class="card others" aria-label="{rest[0]}"><h2>{rest[0]}</h2><ul>{links}</ul><p><a href="../">{rest[1]}</a></p></nav>\n</div></section>')
        data = {"@context": "https://schema.org", "@type": "BreadcrumbList", "itemListElement": [{"@type": "ListItem", "position": p, "name": t, "item": u} for p, (t, u) in enumerate(trail, 1)]}
        ld = '<script type="application/ld+json">\n' + json.dumps(data, ensure_ascii=False).replace("</", "<\\/") + "\n</script>"
        yield sub, layout, {"@CONTENT@": content, "@TITLE@": html.escape(field(n, "title")), "@SEO@": html.escape(field(n, "seo")), "@DESCRIPTION@": html.escape(field(n, "description")), "@SCHEMA@": ld, "@HEADER@": header, "@FOOTER@": footer}


for lang, group, folder, up in (("de", 1, "de/", "../"), ("en", 2, "", "./")):
    start, answers = (PAIR.sub(lambda m: m[group], t) for t in (template, faq))
    questions = QA.findall(answers)
    assert len(questions) == answers.count('class="qa"') == len({i for i, _, _ in questions}) >= 10, f"{lang}: Fragen unvollständig oder doppelt"
    toc = lambda prefix: "<ol>" + "".join(f'<li><a href="{prefix}#{i}">{q}</a></li>' for i, q, _ in questions) + "</ol>"
    header = re.search(r'<a class="skip".*?</header>', start, re.S)[0].replace('href="#', f'href="@ROOT@{folder}#').replace(f'href="@ROOT@{folder}#main"', 'href="#main"')
    current = lambda name: header.replace(f'<a href="@ROOT@{folder}{name}/">', f'<a href="@ROOT@{folder}{name}/" aria-current="page">')
    footer = re.search(r"<footer>.*?</footer>", start, re.S)[0]
    for sub, root, page, own in (("", up, start, {"@QUESTIONS@": toc("faq/")}),
                                 ("faq/", "../" if lang == "en" else "../../", answers,
                                  {"@SCHEMA@": schema(lang, BASE + folder + "faq/", BASE + folder, questions), "@HEADER@": current("faq"), "@FOOTER@": footer, "@QUESTIONS@": toc("")}),
                                 *((s, "../" * ((folder + s).count("/")), p, o) for s, p, o in setup_pages(lang, group, folder, current("setup"), footer))):
        for k, v in {**own, "@BASE@": BASE, "@REPO@": REPO, "@ROOT@": root, "@PAGE@": sub, "@VERSION@": version}.items(): page = page.replace(k, v)
        assert not re.search(r"\[\[|\]\]|\|\||\{\{|@[A-Z]+@", page), f"{lang}/{sub}: Platzhalter übrig"
        for f in set(re.findall(r'img/([\w-]+\.png)', page)): shutil.copy(ROOT / "docs/bilder" / f, OUT / "img" / f)   # fehlt ein Bild, bricht der Bau ab
        (OUT / folder / sub).mkdir(parents=True, exist_ok=True); (OUT / folder / sub / "index.html").write_text(page, encoding="utf-8")

for f in ("index.html", "de/index.html"):   # Bing prüft den Nachweis immer wieder, er muss in jeder Fassung im Kopf stehen
    assert '<meta name="msvalidate.01" content="FAEB2E672D676FDFBBD193542A453BAC">' in (OUT / f).read_text(encoding="utf-8").split("</head>")[0], f"{f}: Nachweis für Bing fehlt"
for f in ("sti.svg", "stv.svg"): shutil.copy(ROOT / "assets/icons" / f, OUT / "img" / f)
shutil.copy(SITE / "style.css", OUT); shutil.copy(ROOT / "dist/stv.html", OUT); shutil.copytree(ROOT / "dist/webapp", OUT / "app")
links = lambda sub: "".join(f'<xhtml:link rel="alternate" hreflang="{l}" href="{BASE}{p}{sub}"/>' for l, p in (("en", ""), ("de", "de/"), ("x-default", "")))
(OUT / "sitemap.xml").write_text('<?xml version="1.0" encoding="UTF-8"?>\n<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9" xmlns:xhtml="http://www.w3.org/1999/xhtml">'
    + "".join(f"<url><loc>{BASE}{p}{sub}</loc>{links(sub)}</url>" for sub in ("", "faq/", "setup/", *(f"setup/{n}/" for n in SETUP)) for p in ("", "de/")) + "</urlset>\n", encoding="utf-8")
print(f"{OUT} (Version {version})")
