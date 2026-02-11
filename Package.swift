// swift-tools-version: 5.12
import PackageDescription

let package = Package(
    name: "VLMService",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "vlm-service", targets: ["VLMService"])
    ],
    dependencies: [
        .package(url: "https://github.com/apple/swift-nio.git", from: "2.0.0"),
        .package(url: "https://github.com/ml-explore/mlx-swift-lm", branch: "main")
    ],
    targets: [
        .executableTarget(
            name: "VLMService",
            dependencies: [
                .product(name: "NIO", package: "swift-nio"),
                .product(name: "NIOHTTP1", package: "swift-nio"),
                .product(name: "MLXLMCommon", package: "mlx-swift-lm"),
                .product(name: "MLXVLM", package: "mlx-swift-lm")
            ]
        )
    ]
)

