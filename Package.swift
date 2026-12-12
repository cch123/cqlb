// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "cqlb",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "CqlbCore", targets: ["CqlbCore"]),
        .library(name: "CqlbSettingsUI", targets: ["CqlbSettingsUI"]),
        .executable(name: "cqlb-query", targets: ["CqlbQuery"]),
        .executable(name: "cqlb-repl", targets: ["CqlbRepl"]),
        .executable(name: "cqlb-ime", targets: ["CqlbIME"]),
        .executable(name: "cqlb-settings-preview", targets: ["CqlbSettingsPreview"]),
    ],
    targets: [
        .target(
            name: "CqlbCore",
            path: "Sources/CqlbCore"
        ),
        .target(
            name: "CqlbCandidateUI",
            dependencies: ["CqlbCore"]
        ),
        .executableTarget(
            name: "CqlbQuery",
            dependencies: ["CqlbCore"],
            path: "Sources/CqlbQuery"
        ),
        .executableTarget(
            name: "CqlbRepl",
            dependencies: ["CqlbCore"],
            path: "Sources/CqlbRepl"
        ),
        .executableTarget(
            name: "CqlbIME",
            dependencies: ["CqlbCore", "CqlbCandidateUI", "CqlbSettingsUI"],
            path: "Sources/CqlbIME",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("InputMethodKit"),
                .linkedFramework("Carbon"),
            ]
        ),
        .executableTarget(
            name: "CqlbSettingsPreview",
            dependencies: ["CqlbSettingsUI"],
            path: "Sources/CqlbSettingsPreview"
        ),
        .testTarget(
            name: "CqlbCoreTests",
            dependencies: ["CqlbCore"],
            path: "Tests/CqlbCoreTests"
        ),
        .testTarget(
            name: "CqlbCandidateUITests",
            dependencies: ["CqlbCandidateUI", "CqlbCore"]
        ),
        .target(
            name: "CqlbSettingsUI",
            dependencies: ["CqlbCore", "CqlbCandidateUI"],
            path: "Sources/CqlbSettingsUI",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
            ]
        ),
    ]
)
