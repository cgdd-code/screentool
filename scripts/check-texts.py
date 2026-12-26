#!/usr/bin/env python3
"""Prüft die zweisprachigen Texte: Jeder Text der Oberfläche hat eine englische Fassung, und beide Anleitungen passen zum Programm.

Aufruf: python3 -I scripts/check-texts.py [--missing]   (läuft auch bei jedem web/build.sh)

Geprüft wird:
- Swift: jeder Schlüssel in tr("…") steht in Sources/STCore/English.swift, Viewer: T`…`, Spaltentitel und feste Texte in english.js.
- Kein Eintrag ist überflüssig, und die Platzhalter {0}, {1} … stimmen überein.
- docs/anleitung.md und docs/guide.md nennen die aktuelle Version, haben denselben Aufbau, und jede **fett** gesetzte
  Beschriftung kommt in der jeweiligen Sprache wirklich im Programm vor.
"""
import html.parser, json, pathlib, re, sys

ROOT = pathlib.Path(__file__).resolve().parents[1]
problems = []


def swift_literals(s):
    """(start, ende, schlüssel, mehrzeilig) für jede Zeichenkette, auch in Interpolationen."""
    out = []
    def string(i):
        multi = s.startswith('"""', i); j = i + (3 if multi else 1); key = ""; n = 0
        while True:
            if s.startswith('"""' if multi else '"', j): j += 3 if multi else 1; break
            if s[j] == "\\":
                if s[j + 1] == "(": j = code(j + 2, True); key += "{%d}" % n; n += 1
                else: key += s[j:j + 2]; j += 2
                continue
            key += s[j]; j += 1
        out.append((i, j, key, multi)); return j
    def code(i, paren):
        level = 0
        while i < len(s):
            if s.startswith("//", i): i = s.find("\n", i); i = len(s) if i < 0 else i; continue
            if s.startswith("/*", i): i = s.find("*/", i) + 2; continue
            raw = re.compile(r'#+"').match(s, i)
            if raw:
                h = raw.group()[:-1]; q = '"""' if s.startswith('"""', i + len(h)) else '"'
                i = s.find(q + h, i + len(h) + len(q)) + len(q + h); continue
            if s[i] == '"': i = string(i); continue
            if paren and s[i] == "(": level += 1
            if paren and s[i] == ")":
                if level == 0: return i + 1
                level -= 1
            i += 1
        return i
    code(0, False)
    return sorted(out)


def js_keys(s):
    """Schlüssel aus T`…${…}…` (auch verschachtelt)."""
    keys = []
    def template(i):
        key, n = "", 0
        while s[i] != "`":
            if s.startswith("${", i): i = code(i + 2); key += "{%d}" % n; n += 1; continue
            if s[i] == "\\": key += s[i + 1]; i += 2; continue
            key += s[i]; i += 1
        return i + 1, key
    def code(i, top=False):
        level = 0
        while i < len(s):
            c = s[i]
            if s.startswith("//", i) and s[i - 1] in " \t\n": i = s.find("\n", i); i = len(s) if i < 0 else i; continue
            if s.startswith("/*", i) and not re.match(r"/\*@@", s[i:i + 4]): i = s.find("*/", i) + 2; continue
            if c == "`":
                tagged = s[i - 1] == "T" and not re.match(r"[\w$.]", s[i - 2]); i, k = template(i + 1)
                if tagged: keys.append(k)
                continue
            if c in "\"'":
                j = i + 1
                while s[j] != c and s[j] != "\n": j += 2 if s[j] == "\\" else 1
                i = j + 1; continue
            if c == "/" and re.search(r"[(,=:!&|?]\s*$", s[max(0, i - 3):i]):   # regulärer Ausdruck
                j, cls = i + 1, False
                while s[j] != "/" or cls:
                    if s[j] == "[": cls = True
                    if s[j] == "]": cls = False
                    j += 2 if s[j] == "\\" else 1
                i = j + 1; continue
            if not top:
                if c == "{": level += 1
                if c == "}":
                    if level == 0: return i + 1
                    level -= 1
            i += 1
        return i
    code(0, True)
    return keys


class Page(html.parser.HTMLParser):
    """Feste Texte der Seite, wie i18n.js sie findet."""
    VOID = {"meta", "input", "progress", "br", "img", "link", "path"}
    def __init__(self): super().__init__(); self.stack, self.keys = [], []
    def handle_starttag(self, tag, attrs):
        a = dict(attrs)
        if tag not in self.VOID: self.stack.append((tag, "data-raw" in a))
        if any(t == "body" for t, _ in self.stack) and "data-raw" not in a: self.keys += [a[k] for k in ("title", "placeholder", "aria-label") if a.get(k)]
    def handle_endtag(self, tag):
        if tag in self.VOID: return
        while self.stack and self.stack.pop()[0] != tag: pass
    def handle_data(self, d):
        if any(t in ("script", "style", "head", "template") or raw for t, raw in self.stack) or not self.stack: return
        if re.search(r"[A-Za-zÄÖÜäöü]{2}", d): self.keys.append(d.strip())


def compare(name, used, table, same=()):
    for k in sorted(set(used) - set(table)): problems.append(f"{name}: ohne englische Fassung: {k!r}")
    for k in sorted(set(table) - set(used)): problems.append(f"{name}: Eintrag wird nicht mehr gebraucht: {k!r}")
    slots = lambda t: sorted(re.findall(r"\{\d+\}", t))
    for k, v in table.items():
        if slots(k) != slots(v): problems.append(f"{name}: Platzhalter weichen ab: {k!r}")
        if not v.strip(): problems.append(f"{name}: leere Übersetzung: {k!r}")


swift = []
for p in sorted((ROOT / "Sources").glob("*/*.swift")):
    if p.name in ("English.swift", "Localization.swift") or p.parent.name == "st-selftest": continue
    s = p.read_text(encoding="utf-8")
    swift += [k for a, b, k, multi in swift_literals(s) if s[:a].endswith("tr(")]
english = [k for _, _, k, _ in swift_literals((ROOT / "Sources/STCore/English.swift").read_text(encoding="utf-8"))]
if len(set(english[::2])) != len(english[::2]): problems.append("English.swift: doppelter Schlüssel")
native = dict(zip(english[::2], english[1::2]))
compare("App", swift, native)

src = ROOT / "web/stv/src"
web = [k for f in ("crypt.js", "s3.js", "packs.js", "webapp.js", "unlock.js", "db.js", "macs.js", "app.js") for k in js_keys((src / f).read_text(encoding="utf-8"))]
web += re.findall(r'\blabel: "([^"]+)"', (src / "app.js").read_text(encoding="utf-8"))
page = Page(); page.feed((src / "index.html").read_text(encoding="utf-8")); web += page.keys
viewer = json.loads(re.search(r"STV_ENGLISH = (\{.*\});", (src / "english.js").read_text(encoding="utf-8"), re.S)[1])
compare("Viewer", web, viewer)
if "--missing" in sys.argv: print(json.dumps([k for k in dict.fromkeys(web) if k not in viewer] + [k for k in dict.fromkeys(swift) if k not in native], ensure_ascii=False)); sys.exit()

# Anleitungen, README und Projektseite
version = re.search(r'appVersion = "(.*?)"', (ROOT / "Sources/STIndexer/Indexer.swift").read_text(encoding="utf-8"))[1]
plain = lambda t: re.sub(r"\s+", " ", re.sub(r"\{\d+\}", "", t.replace("…", "").replace("\\n", " "))).strip(" :.·–")
labels = {"de": {plain(k) for k in [*native, *viewer]}, "en": {plain(v) for v in [*native.values(), *viewer.values()]}}
if f'data-version="{version.rsplit(".", 1)[0]}"' not in (ROOT / "site/template.html").read_text(encoding="utf-8"):
    problems.append(f"site/template.html: Der Bereich „Neue Version“ gehört zu einer anderen Version als {version} – neue Funktionen eintragen, dann data-version anpassen")
readme = (ROOT / "README.md").read_text(encoding="utf-8")
for t in ("New version", "Neue Version"):
    if re.findall(t + r" (\d[\d.]*\d)", readme) != [version] * 2: problems.append(f"README.md: „{t} {version}“ muss oben beim Stern und im Abschnitt am Ende stehen")
shape = {}
for lang, f, stamp in (("de", "docs/anleitung.md", "Stand: Version "), ("en", "docs/guide.md", "As of version ")):
    if not (ROOT / f).exists(): problems.append(f"{f} fehlt"); continue
    t = (ROOT / f).read_text(encoding="utf-8")
    if stamp + version not in t: problems.append(f"{f}: nennt nicht „{stamp}{version}“ – bitte auf neue Funktionen durchsehen und danach die Version anpassen")
    for b in re.findall(r"\*\*(.+?)\*\*", t):
        if plain(b) not in labels[lang]: problems.append(f"{f}: „{b}“ gibt es im Programm nicht (fett nur für Beschriftungen)")
    shape[lang] = re.findall(r'^#+|<a id="[^"]+">|^!\[|^\|', t, re.M)
    ids = re.findall(r'<a id="([^"]+)">', t)
    for target in re.findall(r"\]\(#([^)]+)\)", t):
        if target not in ids: problems.append(f"{f}: Sprungziel #{target} fehlt")
    for img in re.findall(r"!\[[^\]]*\]\(([^)]+)\)", t):
        if not (ROOT / "docs" / img).exists(): problems.append(f"{f}: Bild {img} fehlt")
if len(shape) == 2 and shape["de"] != shape["en"]: problems.append("Die beiden Anleitungen haben nicht denselben Aufbau (Überschriften, Sprungmarken, Bilder, Tabellen)")

for f in sorted((ROOT / "site/setup").glob("*.html")) + [ROOT / "site/build.py"]:   # <b> nur für Beschriftungen, die es im Programm gibt
    t = f.read_text(encoding="utf-8")
    for lang, i in (("de", 1), ("en", 2)):
        part, pair = t, re.compile(r"\[\[((?:(?!\[\[|\]\]).)*?)\|\|((?:(?!\[\[|\]\]).)*?)\]\]", re.S)
        while pair.search(part): part = pair.sub(lambda m: m[i], part)
        for b in re.findall(r"<b>(.+?)</b>", part):
            if plain(b) not in labels[lang]: problems.append(f"site/{f.name}: „{b}“ gibt es im Programm nicht ({lang}; <b> nur für Beschriftungen, sonst <strong>)")

for p in problems: print("FEHLER", p, file=sys.stderr)
if problems: sys.exit(1)
print(f"Texte vollständig zweisprachig ({len(native)} App, {len(viewer)} Viewer), Anleitungen passen zu Version {version}")
