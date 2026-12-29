// swift-tools-version: 6.0
import PackageDescription
let package = Package(
    name: "HandsBrain",
    platforms: [.macOS("26.0")],
    products: [
        .library(name: "HandsBrain", targets: ["HandsBrain"]),
        .library(name: "HandsPretendServer", targets: ["HandsPretendServer"]),
    ],
    dependencies: [.package(path: "../HandsCore")],
    targets: [
        .target(name: "HandsBrain", dependencies: ["HandsCore"]),
        // Only for tests: a model service that says what the test wants.
        .target(name: "HandsPretendServer", dependencies: ["HandsCore"]),
        .testTarget(name: "HandsBrainTests", dependencies: ["HandsBrain", "HandsPretendServer", "HandsCore"]),
    ],
    swiftLanguageModes: [.v5]
)
