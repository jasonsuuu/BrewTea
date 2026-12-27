// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "BrewTea",
    platforms: [.macOS(.v15)],
    products: [
        .executable(name: "BrewTea", targets: ["BrewTea"]),
        .library(name: "BrewTeaCore", targets: ["BrewTeaCore"]),
    ],
    dependencies: [],
    targets: [
        .target(
            name: "BrewTeaCore",
            path: "Sources/BrewTeaCore"
        ),
        .executableTarget(
            name: "BrewTea",
            dependencies: [
                "BrewTeaCore",
            ],
            path: "Sources/BrewTea",
            resources: [.copy("Resources/Localizable.xcstrings")]
        ),
        .testTarget(
            name: "BrewTeaCoreTests",
            dependencies: ["BrewTeaCore"],
            path: "Tests/BrewTeaCoreTests"
        ),
    ],
    swiftLanguageModes: [.v5]
)
