// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "TayoCore",
    defaultLocalization: "zh-Hans",
    platforms: [
        .iOS(.v16),
        .macOS(.v13)
    ],
    products: [
        .library(name: "TayoCore", targets: ["TayoCore"])
    ],
    targets: [
        .target(
            name: "TayoCore",
            path: "Sources/TayoCore"
        ),
        .testTarget(
            name: "TayoCoreTests",
            dependencies: ["TayoCore"],
            path: "Tests/TayoCoreTests"
        )
    ]
)
