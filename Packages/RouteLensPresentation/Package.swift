// swift-tools-version: 6.2

import PackageDescription

let package = Package(
    name: "RouteLensPresentation",
    platforms: [
        .macOS("26.0")
    ],
    products: [
        .library(name: "RouteLensPresentation", targets: ["RouteLensPresentation"])
    ],
    dependencies: [
        .package(path: "../RouteLensCore")
    ],
    targets: [
        .target(
            name: "RouteLensPresentation",
            dependencies: [
                .product(name: "RouteLensCore", package: "RouteLensCore")
            ],
            path: "Sources/RouteLensPresentation"
        ),
        .testTarget(
            name: "RouteLensPresentationTests",
            dependencies: [
                "RouteLensPresentation",
                .product(name: "RouteLensCore", package: "RouteLensCore")
            ],
            path: "Tests/RouteLensPresentationTests"
        )
    ],
    swiftLanguageModes: [.v6]
)
