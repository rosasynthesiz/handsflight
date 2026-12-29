// swift-tools-version: 6.0
import PackageDescription
let package = Package(
    name: "HandsLoop",
    platforms: [.macOS("26.0")],
    products: [.library(name: "HandsLoop", targets: ["HandsLoop"])],
    dependencies: [.package(path: "../HandsCore")],
    targets: [
        .target(name: "HandsLoop", dependencies: ["HandsCore"]),
        .testTarget(name: "HandsLoopTests", dependencies: ["HandsLoop", "HandsCore"]),
    ],
    swiftLanguageModes: [.v5]
)
