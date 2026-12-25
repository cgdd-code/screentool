"""Wandelt die Anleitungen (docs/anleitung.md, docs/guide.md) in HTML um. Bewusst klein: nur die Markdown-Teile, die dort vorkommen.
Unbekanntes HTML wird maskiert; erlaubt ist allein die Sprungmarke <a id="…"></a>. Marken erhalten den Vorsatz „g-“, damit sie nicht mit der Seite kollidieren."""
import base64, html, re


def inline(t, images):
    t = html.escape(t, quote=False)
    code = []
    t = re.sub(r"`([^`]+)`", lambda m: code.append(m[1]) or f"\0{len(code) - 1}\0", t)
    t = re.sub(r'&lt;a id="([\w-]+)"&gt;&lt;/a&gt;', r'<span id="g-\1"></span>', t)
    def image(m):
        if images is None: return ""
        data = base64.b64encode((images / m[2]).read_bytes()).decode()
        return f'<img alt="{html.escape(m[1])}" src="data:image/{"jpeg" if m[2].endswith("jpg") else "png"};base64,{data}">'
    t = re.sub(r"!\[([^\]]*)\]\(([^)]+)\)", image, t)
    t = re.sub(r"( · )?\[[^\]]+\]\([\w-]+\.md\)", "", t)   # Verweis auf die andere Sprachfassung: nur auf GitHub sinnvoll
    t = re.sub(r"\[([^\]]+)\]\(#([\w-]+)\)", r'<a href="#g-\2">\1</a>', t)
    t = re.sub(r"\[([^\]]+)\]\((https://[^)\"]+)\)", r'<a href="\2" target="_blank" rel="noreferrer">\1</a>', t)
    t = re.sub(r"\*\*(.+?)\*\*", r"<b>\1</b>", t)
    return re.sub(r"\0(\d+)\0", lambda m: f"<code>{code[int(m[1])]}</code>", t)


def convert(md, images):
    out, lines, i = [], md.split("\n"), 0
    f = lambda t: inline(t, images)
    while i < len(lines):
        l = lines[i]
        if not l.strip(): i += 1; continue
        if m := re.match(r"(#+) (.*)", l): out.append(f"<h{len(m[1])}>{f(m[2])}</h{len(m[1])}>"); i += 1; continue
        if l.startswith("|"):
            rows = []
            while i < len(lines) and lines[i].startswith("|"): rows.append([c.strip() for c in lines[i].strip().strip("|").split("|")]); i += 1
            cell = lambda r, t: "<tr>" + "".join(f"<{t}>{f(c)}</{t}>" for c in r) + "</tr>"
            out.append("<table>" + cell(rows[0], "th") + "".join(cell(r, "td") for r in rows[2:]) + "</table>"); continue
        if l.startswith(">"):
            block = []
            while i < len(lines) and lines[i].startswith(">"): block.append(lines[i][1:].removeprefix(" ")); i += 1
            out.append("<blockquote>" + convert("\n".join(block), images) + "</blockquote>"); continue
        if m := re.match(r"(\d+\.|-) ", l):
            tag, items = ("ul" if m[1] == "-" else "ol"), []
            while i < len(lines) and (n := re.match(r"(\d+\.|-) (.*)", lines[i])) and (n[1] == "-") == (tag == "ul"):
                item = n[2]; i += 1
                while i < len(lines) and lines[i].startswith("  "): item += " " + lines[i].strip(); i += 1
                items.append(f"<li>{f(item)}</li>")
            out.append(f"<{tag}>" + "".join(items) + f"</{tag}>"); continue
        para = []
        while i < len(lines) and lines[i].strip() and not re.match(r"#+ |\||>|(\d+\.|-) ", lines[i]): para.append(lines[i]); i += 1
        body = f(" ".join(para))
        if body.strip(): out.append(f"<p>{body}</p>")
    return "\n".join(out)


def page(path, lang, css):
    """Eigenständige Seite für das Hilfefenster der Apps: keine Skripte, kein Netz."""
    root, own = css[css.index(":root {"):css.index("* { box-sizing")], css.split("/* GUIDE */")[1]
    return f"""<!DOCTYPE html>
<html lang="{lang}"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">
<meta http-equiv="Content-Security-Policy" content="default-src 'none'; style-src 'unsafe-inline'; img-src data:; base-uri 'none'; form-action 'none'">
<title>screentool</title><style>{root}
body {{ margin: 0; background: var(--panel); color: var(--text); font-size: 15px; }} code {{ font-family: ui-monospace, Menlo, monospace; font-size: .92em; }}
main {{ max-width: 46em; margin: 0 auto; padding: 1.6em 1.6em 4em; }}{own}</style></head>
<body><main class="guide">
{convert(path.read_text(encoding="utf-8"), path.parent)}
</main></body></html>
"""
