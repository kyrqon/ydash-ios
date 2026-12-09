// swift-tools-version: 5.10

import PackageDescription

let package = Package(
    name: "YDash",
    defaultLocalization: "zh-Hans",
    platforms: [
        .iOS(.v17),
        .macOS(.v13)
    ],
    products: [
        .library(
            name: "YDashCore",
            targets: ["YDashCore"]
        )
    ],
    targets: [
        .target(
            name: "YDashCore",
            path: "Sources/YDashCore"
        ),
        .testTarget(
            name: "YDashCoreTests",
            dependencies: ["YDashCore"],
            path: "Tests/YDashCoreTests"
        )
    ],
    swiftLanguageVersions: [.v5]
)
