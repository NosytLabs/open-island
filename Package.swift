// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "OpenIsland",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "OpenIsland", targets: ["OpenIsland"]),
    ],
    targets: [
        .target(
            name: "IslandCore",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .executableTarget(
            name: "OpenIsland",
            dependencies: ["IslandCore"],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
    ]
)
