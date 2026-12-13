// swift-tools-version: 6.2

import PackageDescription

let package = Package(
    name: "RouteLensCore",
    platforms: [
        .macOS("26.0")
    ],
    products: [
        .library(name: "RouteLensCore", targets: ["RouteLensCore"])
    ],
    targets: [
        .target(
            name: "RouteLensCore",
            path: "Sources/RouteLensCore"
        ),
        .testTarget(
            name: "RouteLensCoreTests",
            dependencies: ["RouteLensCore"],
            path: "Tests/RouteLensCoreTests",
            resources: [
                .copy("Fixtures")
            ]
        )
    ],
    swiftLanguageModes: [.v6]
)
