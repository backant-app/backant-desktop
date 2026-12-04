// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "BackantMenuBar",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "BackantMenuBar", targets: ["BackantMenuBar"])
    ],
    dependencies: [
        .package(url: "https://github.com/sparkle-project/Sparkle", from: "2.6.0")
    ],
    targets: [
        .executableTarget(
            name: "BackantMenuBar",
            dependencies: [
                .product(name: "Sparkle", package: "Sparkle")
            ],
            path: "Sources/BackantMenuBar",
            swiftSettings: [
                .swiftLanguageMode(.v5)
            ]
        )
    ]
)
