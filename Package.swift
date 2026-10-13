// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "TranslatorforOtome",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "TranslatorforOtome", targets: ["TranslatorforOtome"]),
        .executable(name: "TranslationCoreChecks", targets: ["TranslationCoreChecks"])
    ],
    targets: [
        .systemLibrary(name: "CSQLite"),
        .target(name: "TranslationCore", dependencies: ["CSQLite"]),
        .executableTarget(name: "TranslatorforOtome", dependencies: ["TranslationCore"]),
        .executableTarget(name: "TranslationCoreChecks", dependencies: ["TranslationCore", "CSQLite"], path: "Tests/TranslationCoreTests")
    ]
)
