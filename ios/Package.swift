// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "WeighIn",
    platforms: [
        .iOS(.v16),
        .macOS(.v13)
    ],
    products: [
        .library(
            name: "WeighInKit",
            targets: ["WeighInKit"]
        ),
    ],
    targets: [
        .target(
            name: "WeighInKit",
            dependencies: [],
            path: "Sources/WeighInKit"
        ),
        .testTarget(
            name: "WeighInKitTests",
            dependencies: ["WeighInKit"],
            path: "Tests/WeighInKitTests"
        )
    ]
)
