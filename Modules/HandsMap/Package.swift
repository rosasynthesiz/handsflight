// swift-tools-version: 6.0
import PackageDescription
let package = Package(
    name: "HandsMap",
    platforms: [.macOS("26.0")],
    products: [.library(name: "HandsMap", targets: ["HandsMap"])],
    dependencies: [.package(path: "../HandsCore")],
    targets: [
        .target(name: "HandsMap", dependencies: ["HandsCore"]),
        .executableTarget(name: "map-check", dependencies: ["HandsMap"]),
        .testTarget(name: "HandsMapTests", dependencies: ["HandsMap", "HandsCore"]),
    ],
    swiftLanguageModes: [.v5]
)
