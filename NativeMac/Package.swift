// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "Worlds",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(name: "WorldsCore", targets: ["WorldsCore"]),
        .library(name: "WorldsRenderer", targets: ["WorldsRenderer"]),
        .executable(name: "Worlds", targets: ["WorldsMac"])
    ],
    targets: [
        .target(
            name: "WorldsCore",
            resources: [.copy("Resources/Base")]
        ),
        .target(
            name: "WorldsRenderer",
            dependencies: ["WorldsCore"]
        ),
        .executableTarget(
            name: "WorldsMac",
            dependencies: ["WorldsCore", "WorldsRenderer"]
        ),
        .testTarget(
            name: "WorldsCoreTests",
            dependencies: ["WorldsCore"]
        )
    ],
    swiftLanguageModes: [.v5]
)
