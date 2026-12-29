// swift-tools-version: 6.0
import PackageDescription
let package = Package(
    name: "HandsRules",
    platforms: [.macOS("26.0")],
    products: [.library(name: "HandsRules", targets: ["HandsRules"])],
    dependencies: [.package(path: "../HandsCore")],
    targets: [
        .target(name: "HandsRules", dependencies: ["HandsCore"]),
        .testTarget(name: "HandsRulesTests", dependencies: ["HandsRules", "HandsCore"]),
    ],
    swiftLanguageModes: [.v5]
)
