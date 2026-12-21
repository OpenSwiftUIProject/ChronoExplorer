// swift-tools-version: 6.3

import Foundation
import PackageDescription

let openSwiftUIPath = Context.environment["CHRONO_EXPLORER_OPENSWIFTUI_PATH"] ?? "../OpenSwiftUI"
let darwinPrivateFrameworksPath = Context.environment["CHRONO_EXPLORER_PRIVATE_FRAMEWORKS_PATH"] ?? "../DarwinPrivateFrameworks"
let chronoArchiveKitPath = Context.environment["CHRONO_EXPLORER_ARCHIVEKIT_PATH"] ?? "../../../Repos/ChronoArchiveKit"

let darwinPrivateFrameworkDependencies: [Target.Dependency] = [
    .product(name: "AttributeGraph", package: "DarwinPrivateFrameworks"),
    .product(name: "RenderBox", package: "DarwinPrivateFrameworks"),
    .product(name: "CoreUI", package: "DarwinPrivateFrameworks"),
    .product(name: "CoreMaterial", package: "DarwinPrivateFrameworks"),
    .product(name: "CoreSVG", package: "DarwinPrivateFrameworks"),
    .product(name: "SFSymbols", package: "DarwinPrivateFrameworks"),
    .product(name: "Symbols", package: "DarwinPrivateFrameworks"),
    .product(name: "FeatureFlags", package: "DarwinPrivateFrameworks"),
]

let package = Package(
    name: "ChronoExplorer",
    platforms: [
        .macOS(.v15),
    ],
    products: [
        .library(name: "ChronoExplorerCore", targets: ["ChronoExplorerCore"]),
        .library(name: "ChronoOpenSwiftUIRenderer", targets: ["ChronoOpenSwiftUIRenderer"]),
        .executable(name: "ChronoExplorer", targets: ["ChronoExplorerApp"]),
        .executable(name: "chrono-explorer", targets: ["ChronoExplorerCLI"]),
    ],
    dependencies: [
        .package(path: openSwiftUIPath),
        .package(path: darwinPrivateFrameworksPath),
        .package(path: chronoArchiveKitPath),
        .package(url: "https://github.com/apple/swift-argument-parser", from: "1.5.0"),
    ],
    targets: [
        .target(
            name: "ChronoExplorerCore",
            path: "Sources/ChronoExplorerCore",
            linkerSettings: [
                .linkedLibrary("sqlite3"),
            ]
        ),
        .target(
            name: "ChronoOpenSwiftUIRenderer",
            dependencies: [
                "ChronoExplorerCore",
                .product(name: "ChronoArchiveKit", package: "ChronoArchiveKit"),
                .product(name: "OpenSwiftUI", package: "OpenSwiftUI"),
                .product(name: "OpenSwiftUICore", package: "OpenSwiftUI"),
            ] + darwinPrivateFrameworkDependencies,
            path: "Sources/ChronoOpenSwiftUIRenderer",
            swiftSettings: [
                .swiftLanguageMode(.v5),
            ]
        ),
        .executableTarget(
            name: "ChronoExplorerApp",
            dependencies: [
                "ChronoExplorerCore",
                "ChronoOpenSwiftUIRenderer",
            ] + darwinPrivateFrameworkDependencies,
            path: "App/Sources"
        ),
        .executableTarget(
            name: "ChronoExplorerCLI",
            dependencies: [
                "ChronoExplorerCore",
                "ChronoOpenSwiftUIRenderer",
                .product(name: "ArgumentParser", package: "swift-argument-parser"),
            ] + darwinPrivateFrameworkDependencies,
            path: "CLI/Sources"
        ),
        .testTarget(
            name: "ChronoExplorerCoreTests",
            dependencies: ["ChronoExplorerCore"],
            path: "Tests/ChronoExplorerCoreTests"
        ),
        .testTarget(
            name: "ChronoOpenSwiftUIRendererTests",
            dependencies: [
                "ChronoExplorerCore",
                "ChronoOpenSwiftUIRenderer",
            ] + darwinPrivateFrameworkDependencies,
            path: "Tests/ChronoOpenSwiftUIRendererTests",
            swiftSettings: [
                .swiftLanguageMode(.v5),
            ]
        ),
        .testTarget(
            name: "ChronoExplorerCLITests",
            dependencies: [
                "ChronoExplorerCore",
                "ChronoOpenSwiftUIRenderer",
            ] + darwinPrivateFrameworkDependencies,
            path: "Tests/ChronoExplorerCLITests"
        ),
    ]
)
