// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Yomani",
    defaultLocalization: "en",
    platforms: [
        .macOS(.v15)
    ],
    products: [
        .library(
            name: "YomaniCore",
            targets: ["YomaniCore"]
        ),
        .executable(
            name: "Yomani",
            targets: ["YomaniApp"]
        )
    ],
    targets: [
        .target(
            name: "YomaniCore",
            path: "Sources/YomaniCore",
            resources: [
                .process("Resources/PromptsBank.json")
            ],
            linkerSettings: [
                .linkedLibrary("sqlite3")
            ]
        ),
        .executableTarget(
            name: "YomaniApp",
            dependencies: ["YomaniCore"],
            path: "Sources/YomaniApp"
        ),
        .testTarget(
            name: "YomaniCoreTests",
            dependencies: ["YomaniCore"],
            path: "Tests/YomaniCoreTests"
        )
    ]
)
