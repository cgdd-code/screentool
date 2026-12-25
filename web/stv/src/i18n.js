// Sprache der Oberfläche: Der deutsche Wortlaut ist der Schlüssel, eingesetzte Werte werden zu {0}, {1}, … (wie Localization.swift).
// Englische Texte: english.js. Vollständigkeit prüft scripts/check-texts.py.
"use strict";

const STVText = (() => {
  const LS = "stv.language", shell = window.STV_NATIVE?.lang;
  const stored = () => { try { return localStorage.getItem(LS); } catch { return null; } };
  const system = () => ((navigator.languages || [navigator.language]).map((l) => l.slice(0, 2).toLowerCase()).find((l) => l === "de" || l === "en")) || "en";
  let lang = shell || (["de", "en"].includes(stored()) ? stored() : system());

  /** T`Text mit ${wert}` oder T("Text") */
  function T(s, ...values) {
    const key = typeof s === "string" ? s : s.reduce((a, x, i) => a + (i ? `{${i - 1}}` : "") + x, "");
    const pattern = lang === "de" ? key : STV_ENGLISH[key] ?? key;
    return values.length ? pattern.replace(/\{(\d+)\}/g, (m, i) => (i < values.length ? String(values[i]) : m)) : pattern;
  }

  /** Feste Texte der Seite: beim ersten Mal merken, danach beliebig oft umstellen. */
  let fixed = null;
  function apply() {
    document.documentElement.lang = lang;
    if (!fixed) {
      fixed = [];
      const walk = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT, (n) => (n.parentElement.closest("script, style, [data-raw]") || !/[A-Za-zÄÖÜäöü]{2}/.test(n.data) ? NodeFilter.FILTER_REJECT : NodeFilter.FILTER_ACCEPT));
      while (walk.nextNode()) { const n = walk.currentNode, text = n.data, key = text.trim(); fixed.push(() => { n.data = text.replace(key, () => T(key)); }); }
      for (const a of ["title", "placeholder", "aria-label"]) for (const e of document.body.querySelectorAll(`[${a}]:not([data-raw])`)) { const key = e.getAttribute(a); fixed.push(() => e.setAttribute(a, T(key))); }
    }
    fixed.forEach((f) => f());
  }

  return {
    T, apply,
    get lang() { return lang; },
    /** Datums- und Zahlenformate: gewählte Sprache mit der Region des Browsers. */
    get locale() { let r; try { r = new Intl.Locale(navigator.language).region; } catch { /* ohne Region */ } return r ? `${lang}-${r}` : lang; },
    /** In stv.app und sti gilt die Sprache der App. */
    fixedByShell: !!shell,
    choose(l) { lang = l; try { localStorage.setItem(LS, l); } catch { /* privater Modus: gilt nur bis zum Schließen */ } apply(); },
  };
})();
const T = STVText.T;
