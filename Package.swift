// swift-tools-version:6.1
// screentool – sti (Indexer) und stv (Viewer). Lizenz: Apache-2.0
import PackageDescription

let package = Package(
    name: "screentool",
    platforms: [.macOS(.v15)],
    products: [
        .executable(name: "sti-cli", targets: ["sti-cli"]),
        .executable(name: "sti", targets: ["sti"]),
        .executable(name: "stv-mac", targets: ["stv-mac"]),
    ],
    dependencies: [
        // Lokales VLM (ADR 0003). Bewusst exakt gepinnt; Lizenzen in THIRD_PARTY_LICENSES.md.
        .package(url: "https://github.com/ml-explore/mlx-swift-lm", exact: "3.33.0", traits: []),
        .package(url: "https://github.com/huggingface/swift-transformers", exact: "1.4.0"),
        // scrypt für verschlüsselte Snapshots (ADR 0004); war bereits transitiv dabei.
        .package(url: "https://github.com/apple/swift-crypto.git", exact: "4.5.2"),
    ],
    targets: [
        .systemLibrary(name: "CZlib", path: "Sources/CZlib"),
        .target(name: "STCore", dependencies: ["CZlib", .product(name: "CryptoExtras", package: "swift-crypto")],
                linkerSettings: [.linkedLibrary("sqlite3")]),
        .target(name: "STIndexer", dependencies: ["STCore"]),
        // KI-Beschreibungen über MLX; getrennt, damit STIndexer und Selbsttest ohne MLX bauen.
        .target(name: "STVLM", dependencies: [
            "STCore", "STIndexer",
            .product(name: "MLXVLM", package: "mlx-swift-lm"),
            .product(name: "MLXLMCommon", package: "mlx-swift-lm"),
            .product(name: "MLXGuidedGeneration", package: "mlx-swift-lm"),
            .product(name: "Tokenizers", package: "swift-transformers"),
        ]),
        .executableTarget(name: "sti-cli", dependencies: ["STCore", "STIndexer", "STVLM"]),
        // Gemeinsame WKWebView-Einbettung der Web-UI (dist/stv.html) für sti und stv-mac.
        .target(name: "STViewerKit", dependencies: ["STCore"]),
        .executableTarget(name: "sti", dependencies: ["STCore", "STIndexer", "STVLM", "STViewerKit"]),
        .executableTarget(name: "stv-mac", dependencies: ["STCore", "STViewerKit"]),
        // Selbsttest-Runner: läuft auch ohne Xcode (CLT liefert kein XCTest/Swift Testing).
        .executableTarget(name: "st-selftest", dependencies: ["STCore", "STIndexer"]),
    ]
)
