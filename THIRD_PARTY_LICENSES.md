# Drittkomponenten

screentool steht unter der Apache License 2.0 (siehe `LICENSE`). Verwendete Komponenten:

| Komponente | Verwendung | Lizenz | Quelle |
|---|---|---|---|
| SQLite (System-Bibliothek macOS) | Datenbank in sti | Public Domain | https://sqlite.org/copyright.html |
| SQLite WASM 3.55.0 (`sqlite3.js`, `sqlite3.wasm`) | in `dist/stv.html` eingebettet | Public Domain | https://sqlite.org/wasm |
| zlib (System-Bibliothek macOS) | gzip-Backups | zlib License | https://zlib.net/zlib_license.html |
| Apple Frameworks (Vision, ImageIO, CoreGraphics, CryptoKit, SwiftUI, WebKit) | Systembestandteile, nicht weiterverteilt | Apple SDK | – |
| mlx-swift 0.33.1 (inkl. MLX, mlx-c, fmt, nlohmann/json: MIT; metal-cpp: Apache-2.0) | GPU-Inferenz in sti | MIT / Apache-2.0 | https://github.com/ml-explore/mlx-swift |
| mlx-swift-lm 3.33.0 (inkl. XGrammar: Apache-2.0) | KI-Beschreibungen in sti | MIT / Apache-2.0 | https://github.com/ml-explore/mlx-swift-lm |
| swift-transformers 1.4.0, swift-huggingface 1.0.2, swift-jinja 3.4.0 | Tokenizer (nur lokale Dateien) | Apache-2.0 | https://github.com/huggingface |
| swift-crypto 4.5.2 (`CryptoExtras`, inkl. BoringSSL) | scrypt für verschlüsselte Snapshots | Apache-2.0; BoringSSL: siehe Lizenzdateien im Paket | https://github.com/apple/swift-crypto |
| @noble/hashes 2.5.1 (`scrypt.js`, gebündelt) | in `dist/stv.html` eingebettet: scrypt | MIT | https://github.com/paulmillr/noble-hashes |
| swift-asn1 1.8.1, swift-collections 1.7.8, swift-numerics 1.1.1 | transitiv | Apache-2.0 | https://github.com/apple |
| swift-syntax 603.0.2 | transitiv (nur Build) | Apache-2.0 | https://github.com/swiftlang/swift-syntax |
| yyjson 0.13.0, EventSource 1.6.1 | transitiv | MIT | https://github.com/ibireme/yyjson, https://github.com/mattt/EventSource |
| Microsoft.Web.WebView2 1.0.4402.50 (NuGet) | Windows-Hülle `windows/stv-win` | BSD-3-Clause | https://www.nuget.org/packages/Microsoft.Web.WebView2 |

Modellgewichte Qwen3-VL-4B-Instruct (4-bit, mlx-community; Apache-2.0) werden nicht mitverteilt, sondern beim Setup
einmalig mit sti („Quellen & Einstellungen“) oder `sti-cli model download` geladen.
