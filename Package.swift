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
        .library(name: "MurmureUI", targets: ["MurmureUI"]),
    ],
    dependencies: [
        // L'île commune à canif et à Murmure: dépôt local, à remplacer par son adresse à la publication.
        .package(path: "../islandkit"),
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
        // La dictée au complet (centre, île, palette, réglages), partagée avec canif.
        .target(
            name: "MurmureUI",
            dependencies: ["MurmureKit", .product(name: "IslandKit", package: "islandkit")],
            path: "Sources/MurmureUI"
        ),
        .executableTarget(
            name: "Murmure",
            dependencies: ["MurmureKit", "MurmureUI", .product(name: "IslandKit", package: "islandkit")],
            path: "Sources/Murmure"
        ),
        .executableTarget(name: "MurmureBench", dependencies: ["MurmureKit"], path: "Sources/MurmureBench"),
        .testTarget(name: "MurmureKitTests", dependencies: ["MurmureKit"], path: "Tests/MurmureKitTests"),
        .testTarget(name: "MurmureUITests", dependencies: ["MurmureUI", "MurmureKit"], path: "Tests/MurmureUITests"),
    ],
    swiftLanguageModes: [.v5]
)
