// swift-tools-version: 6.0
import PackageDescription
let package = Package(
    name: "HandsSim",
    platforms: [.macOS("26.0")],
    products: [
        .library(name: "HandsSim", targets: ["HandsSim"]),
        .executable(name: "hands-bench", targets: ["hands-bench"]),
    ],
    dependencies: [.package(path: "../HandsCore")],
    targets: [
        .target(name: "HandsSim", dependencies: ["HandsCore"]),
        .executableTarget(name: "hands-bench", dependencies: ["HandsSim"]),
        .testTarget(name: "HandsSimTests", dependencies: ["HandsSim", "HandsCore"]),
    ],
    swiftLanguageModes: [.v5]
)
