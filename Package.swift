// swift-tools-version: 6.3

import Foundation
import PackageDescription

let packageDir = URL(fileURLWithPath: #filePath).deletingLastPathComponent()

func findLocalPackagePath(_ name: String, envKey: String) -> String? {
    if let override = Context.environment[envKey], !override.isEmpty {
        return override
    }
    for candidate in ["../\(name)", "../../Repos/\(name)", "../../../Repos/\(name)"] {
        let manifest = packageDir
            .appendingPathComponent(candidate)
            .appendingPathComponent("Package.swift")
            .standardizedFileURL
        if FileManager.default.fileExists(atPath: manifest.path) {
            return candidate
        }
    }
    return nil
}

let useRemoteOpenSwiftUI = Context.environment["CHRONO_EXPLORER_USE_REMOTE_OPENSWIFTUI"] == "1"
let localOpenSwiftUIPath = useRemoteOpenSwiftUI ? nil : findLocalPackagePath("OpenSwiftUI", envKey: "CHRONO_EXPLORER_OPENSWIFTUI_PATH")
let localPrivateFrameworksPath = useRemoteOpenSwiftUI ? nil : findLocalPackagePath("DarwinPrivateFrameworks", envKey: "CHRONO_EXPLORER_PRIVATE_FRAMEWORKS_PATH")

let useRemoteArchiveKit = Context.environment["CHRONO_EXPLORER_USE_REMOTE_ARCHIVEKIT"] == "1"
let localArchiveKitPath = useRemoteArchiveKit ? nil : findLocalPackagePath("ChronoArchiveKit", envKey: "CHRONO_EXPLORER_ARCHIVEKIT_PATH")

var packageDependencies: [Package.Dependency] = [
    .package(url: "https://github.com/apple/swift-argument-parser", from: "1.5.0"),
]

let chronoArchiveKitPackageName: String
if let localArchiveKitPath {
    chronoArchiveKitPackageName = URL(fileURLWithPath: localArchiveKitPath, relativeTo: packageDir).standardizedFileURL.lastPathComponent
    packageDependencies.append(.package(path: localArchiveKitPath))
} else {
    chronoArchiveKitPackageName = "ChronoArchiveKit"
    packageDependencies.append(.package(url: "https://github.com/OpenSwiftUIProject/ChronoArchiveKit.git", from: "0.0.4"))
}

let darwinPrivateFrameworkDependencies: [Target.Dependency]
let openSwiftUIProductDependencies: [Target.Dependency]

if let localOpenSwiftUIPath, let localPrivateFrameworksPath {
    let openSwiftUIPackageName = URL(fileURLWithPath: localOpenSwiftUIPath, relativeTo: packageDir).standardizedFileURL.lastPathComponent
    let privateFrameworksPackageName = URL(fileURLWithPath: localPrivateFrameworksPath, relativeTo: packageDir).standardizedFileURL.lastPathComponent
    packageDependencies.append(.package(path: localOpenSwiftUIPath))
    packageDependencies.append(.package(path: localPrivateFrameworksPath))

    darwinPrivateFrameworkDependencies = [
        .product(name: "AttributeGraph", package: privateFrameworksPackageName),
        .product(name: "RenderBox", package: privateFrameworksPackageName),
        .product(name: "CoreUI", package: privateFrameworksPackageName),
        .product(name: "CoreMaterial", package: privateFrameworksPackageName),
        .product(name: "CoreSVG", package: privateFrameworksPackageName),
        .product(name: "SFSymbols", package: privateFrameworksPackageName),
        .product(name: "Symbols", package: privateFrameworksPackageName),
        .product(name: "FeatureFlags", package: privateFrameworksPackageName),
    ]
    openSwiftUIProductDependencies = [
        .product(name: "OpenSwiftUI", package: openSwiftUIPackageName),
        .product(name: "OpenSwiftUICore", package: openSwiftUIPackageName),
    ]
} else {
    packageDependencies.append(.package(url: "https://github.com/OpenSwiftUIProject/OpenSwiftUI-spm.git", from: "0.28.0"))
    darwinPrivateFrameworkDependencies = []
    openSwiftUIProductDependencies = [
        .product(name: "OpenSwiftUI", package: "OpenSwiftUI-spm"),
    ]
}

let package = Package(
    name: "ChronoExplorer",
    platforms: [
        .macOS(.v15),
    ],
    products: [
        .library(name: "ChronoExplorerCore", targets: ["ChronoExplorerCore"]),
        .library(name: "ChronoOpenSwiftUIRenderer", targets: ["ChronoOpenSwiftUIRenderer"]),
        .library(name: "ChronoSampleArchives", targets: ["ChronoSampleArchives"]),
        .executable(name: "ChronoExplorerReader", targets: ["ChronoExplorerReader"]),
        .executable(name: "ChronoExplorer", targets: ["ChronoExplorerApp"]),
        .executable(name: "chrono-explorer", targets: ["ChronoExplorerCLI"]),
    ],
    dependencies: packageDependencies,
    targets: [
        .target(
            name: "ChronoExplorerCore",
            dependencies: [
                .product(name: "ChronoArchiveCore", package: chronoArchiveKitPackageName),
            ],
            path: "Sources/ChronoExplorerCore",
            linkerSettings: [
                .linkedLibrary("sqlite3"),
            ]
        ),
        .target(
            name: "ChronoOpenSwiftUIRenderer",
            dependencies: [
                "ChronoExplorerCore",
            ] + openSwiftUIProductDependencies + darwinPrivateFrameworkDependencies,
            path: "Sources/ChronoOpenSwiftUIRenderer",
            swiftSettings: [
                .swiftLanguageMode(.v5),
            ]
        ),
        .target(
            name: "ChronoSampleArchives",
            dependencies: [
                .product(name: "ChronoArchiveCore", package: chronoArchiveKitPackageName),
                .product(name: "ChronoArchiveSamples", package: chronoArchiveKitPackageName),
            ] + openSwiftUIProductDependencies + darwinPrivateFrameworkDependencies,
            path: "Sources/ChronoSampleArchives",
            swiftSettings: [
                .swiftLanguageMode(.v5),
            ]
        ),
        .executableTarget(
            name: "ChronoExplorerReader",
            dependencies: ["ChronoWidgetAccess"],
            path: "Reader/Sources"
        ),
        .target(
            name: "ChronoWidgetAccess",
            dependencies: ["ChronoExplorerCore"]
        ),
        .testTarget(
            name: "ChronoWidgetAccessTests",
            dependencies: ["ChronoWidgetAccess", "ChronoExplorerCore"]
        ),
        .executableTarget(
            name: "ChronoExplorerApp",
            dependencies: [
                "ChronoWidgetAccess",
                "ChronoExplorerCore",
                "ChronoOpenSwiftUIRenderer",
                "ChronoSampleArchives",
            ] + darwinPrivateFrameworkDependencies,
            path: "App/Sources"
        ),
        .executableTarget(
            name: "ChronoExplorerCLI",
            dependencies: [
                "ChronoExplorerCore",
                "ChronoOpenSwiftUIRenderer",
                "ChronoSampleArchives",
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
                "ChronoSampleArchives",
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
                "ChronoSampleArchives",
            ] + darwinPrivateFrameworkDependencies,
            path: "Tests/ChronoExplorerCLITests"
        ),
    ]
)
