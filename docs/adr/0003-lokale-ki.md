# ADR 0003 – Lokale KI: Vision für OCR/Labels, MLX-Swift-VLM für Beschreibungen

Status: angenommen (2026-12-22)

## Kontext
Ziel: OCR, Beschreibung (~120 und ~20 Wörter), Kategorie und Tags – ausschließlich lokal auf macOS.
Zielrechner: macOS-VM, Apple M4 Pro (virtuell), 6 Kerne, 10 GB RAM, Metal „Apple Paravirtual device“
(ca. 7 GB Working Set, keine GPU-Familie apple9, keine Neural Engine).

## Bewertung
| Option | Ergebnis |
|---|---|
| Apple Vision `VNRecognizeTextRequest` | **gesetzt** für OCR (de/en). Gemessen: ~0,5 s/Bild inkl. Klassifikation in der VM |
| Apple Vision `VNClassifyImageRequest` | **gesetzt** für schnelle Labels/Tags |
| Core ML | kein fertiges VLM für Freitext; ANE in VM nicht verfügbar → nur für kleine Klassifikatoren sinnvoll |
| Apple Foundation Models | textbasiert, setzt Apple Intelligence voraus (in VMs i. d. R. nicht verfügbar) → im Spike prüfen |
| MLX-Swift (mlx-swift-lm, MIT) + Qwen3-VL-2B/4B 4-bit (Apache-2.0) | **gesetzt: 4B** für Beschreibungen (`Sources/STVLM`); Build braucht Xcode + Metal Toolchain |
| Fallback llama.cpp (MIT) + Qwen-VL-GGUF | falls MLX auf der Paravirtual-GPU scheitert |

## Messungen / Beobachtungen
- HEIC/HEVC: Der Codec braucht in der VM **einmalig pro Prozess ~15 s** (Hardware-Scaler `AppleM2ScalerParavirtDriver`
  fehlt), danach ~30 ms pro Bild. Für Langläufe unerheblich.
- Transparente PNGs (macOS-Fensterscreenshots) müssen vor OCR/KI auf Weiß flachgerechnet werden.

## Spike-Ergebnis (2026-12-22, Xcode 27.3, mlx-swift-lm 3.33.0, 6 synthetische Screenshots, 1280 px)
| | 4B 4-bit | 2B 4-bit |
|---|---|---|
| Zeit pro Bild | 5,5–6,5 s | 10,8 s (ein Bild, erster Lauf nach dem Build) |
| RAM-Spitze (Prozess) | ~4,1 GB | ~2,6 GB |
| Ergebnis | 6/6 gültig, Kategorien plausibel | Endlosausgabe beim ersten Bild der Messreihe |

Im Komplettlauf (mit OCR-Text im Prompt, DE + EN) etwa 8 s pro Bild **und Sprache**.

## Entscheidung
- Qwen3-VL-4B-Instruct-4bit; 2B verworfen. llama.cpp-Fallback nicht nötig.
- Ausgabe per Grammatik (JSON-Schema, `MLXGuidedGeneration`) gebunden: gültiges JSON und nur bekannte Kategorien.
  Läuft das Modell in eine Endlosausgabe, ein zweiter Versuch mit Wiederholungsstrafe, danach `last_error`.
- Modell nur aus lokalem Ordner; Download einmalig in sti („Quellen & Einstellungen → KI-Modell“, Ort wählbar) oder mit
  `sti-cli model download` (`Sources/STCore/ModelInstaller.swift`: feste Revision, SHA-256 je Datei, fortsetzbar).
- `swift build` aus Xcode 27 kompiliert die Metal-Shader selbst; `*.bundle` müssen neben `sti-cli` bzw. in der App liegen.

## Prompt-Abstimmung (2026-12-22, Prompt-Version 3)
- Statt eines freien Langtexts 3–6 einzelne Sätze mit Fakten: deutlich dichter als Version 1. Mehr Länge (5–8 Sätze,
  ~115 Wörter) brachte nur Füllsätze, erfundene Handlungen und Endlosausgaben.
- Chats: Regeln im Prompt beheben falsche Verfasser nicht. `ChatTranscript` leitet sie bei Hochformat-Screenshots aus den
  OCR-Positionen ab (rechts = Gerätebesitzer); ein zweiter Durchgang fasst nur dieses Transkript zusammen, ohne Bild.
- Messung auf 16 echten Screenshots (nur Kennzahlen, Inhalte nicht eingesehen):
  0 Fehler, Median 10 s pro Bild, 66 Wörter, RAM-Spitze 4,9 GB; 70 von 73 genannten Zahlen im OCR-Text belegt.

## Bekannte Grenzen
- `long_desc` hat meist 45–85 statt der angestrebten ~120 Wörter (bewusst, siehe oben).
- Chats im Querformat (Desktop mit Seitenleiste) bekommen keine gesicherte Verfasser-Zuordnung.
- Die inhaltliche Qualität auf echten Screenshots muss der Nutzer beurteilen.
