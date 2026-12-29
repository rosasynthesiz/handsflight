// swift-tools-version: 6.0
import PackageDescription
let package = Package(
    name: "HandsCore",
    platforms: [.macOS("26.0")],
    products: [.library(name: "HandsCore", targets: ["HandsCore"])],
    targets: [
        .target(name: "HandsCore", linkerSettings: [.linkedLibrary("winmm", .when(platforms: [.windows]))]),
        .testTarget(name: "HandsCoreTests", dependencies: ["HandsCore"]),
    ],
    swiftLanguageModes: [.v5]
)
