// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Murmure",
    defaultLocalization: "fr",
    platforms: [.macOS(.v26)],
    products: [
        .executable(name: "Murmure", targets: ["Murmure"]),
        .executable(name: "murmure-bench", targets: ["MurmureBench"]),
        .library(name: "MurmureKit", targets: ["MurmureKit"]),
    ],
    dependencies: [
        .package(url: "https://github.com/FluidInference/FluidAudio.git", from: "0.18.6"),
        .package(url: "https://github.com/argmaxinc/WhisperKit.git", from: "1.1.1"),
    ],
    targets: [
        .target(
            name: "MurmureKit",
            dependencies: [
                .product(name: "FluidAudio", package: "FluidAudio"),
                .product(name: "WhisperKit", package: "WhisperKit"),
            ],
            path: "Sources/MurmureKit"
        ),
        .executableTarget(name: "Murmure", dependencies: ["MurmureKit"], path: "Sources/Murmure"),
        .executableTarget(name: "MurmureBench", dependencies: ["MurmureKit"], path: "Sources/MurmureBench"),
        .testTarget(name: "MurmureKitTests", dependencies: ["MurmureKit"], path: "Tests/MurmureKitTests"),
    ],
    swiftLanguageModes: [.v5]
)
