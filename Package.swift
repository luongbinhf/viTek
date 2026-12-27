// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "viTek",
    platforms: [.macOS(.v14), .iOS(.v17)],
    products: [
        .library(name: "VitekEngine", targets: ["VitekEngine"]),
        .library(name: "VitekSession", targets: ["VitekSession"]),
        .library(name: "VitekCore", type: .dynamic, targets: ["CVitekCore"]),
        .executable(name: "vitek", targets: ["vitek-cli"]),
    ],
    targets: [
        // Vietnamese orthography and keystroke composition. Pure Swift standard library: no Foundation
        // overhead, so the same code runs fast in the macOS input method and memory-constrained iOS
        // keyboard extension.
        .target(name: "VitekEngine"),
        // The editing protocol between the engine and any host: key events in, insert/mark commands out.
        .target(name: "VitekSession", dependencies: ["VitekEngine"]),
        // Stable C11 header & modulemap exported for Linux (Fcitx5/IBus), Windows (TSF), and Android (JNI).
        .target(name: "CVitekCoreHeaders"),
        // Pure-Swift zero-Foundation C ABI implementation exporting `vitek_*` symbols.
        .target(name: "CVitekCore", dependencies: ["CVitekCoreHeaders", "VitekEngine", "VitekSession"]),
        .executableTarget(name: "vitek-cli", dependencies: ["VitekSession"]),
        /// Regenerates Sources/VitekEngine/EnglishWordList.swift; a development tool, not a product.
        .executableTarget(name: "vitek-wordlist", dependencies: ["VitekEngine"]),
        /// Per-key latency through InputSession; `swift run -c release vitek-bench`.
        .executableTarget(name: "vitek-bench", dependencies: ["VitekSession"]),
        /// Local dictionary latency and reproducible prediction examples, independent of macOS spellcheck.
        .executableTarget(name: "vitek-prediction-bench", dependencies: ["VitekSession"]),
        /// Reproducible accuracy benchmark for Vietnamese orthography, bilingual code-switching, and semantic ranking.
        .executableTarget(name: "vitek-eval", dependencies: ["VitekEngine", "VitekSession"]),
        /// Cross-platform golden test-vector generator and Swift/C-ABI parity verifier (`spec/test-vectors.json`).
        .executableTarget(name: "vitek-spec", dependencies: ["VitekEngine", "VitekSession", "CVitekCore", "CVitekCoreHeaders"]),
        .testTarget(name: "VitekEngineTests", dependencies: ["VitekEngine"]),
        .testTarget(name: "VitekSessionTests", dependencies: ["VitekSession"]),
        .testTarget(name: "CVitekCoreTests", dependencies: ["CVitekCore", "CVitekCoreHeaders", "VitekEngine", "VitekSession"]),
        .testTarget(name: "RepositoryTests"),
    ],
    swiftLanguageModes: [.v6]
)
