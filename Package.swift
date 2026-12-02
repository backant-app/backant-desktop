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
    targets: [
        .executableTarget(
            name: "BackantMenuBar",
            path: "Sources/BackantMenuBar",
            swiftSettings: [
                .swiftLanguageMode(.v5)
            ]
        )
    ]
)
