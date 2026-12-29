// swift-tools-version: 6.0
import PackageDescription
let package = Package(
    name: "HandsMotor",
    platforms: [.macOS("26.0")],
    products: [.library(name: "HandsMotor", targets: ["HandsMotor"])],
    dependencies: [.package(path: "../HandsCore")],
    targets: [
        .target(name: "HandsMotor", dependencies: ["HandsCore"]),
        .testTarget(name: "HandsMotorTests", dependencies: ["HandsMotor", "HandsCore"]),
    ],
    swiftLanguageModes: [.v5]
)
#if os(macOS)
package.products.append(.executable(name: "motor-check", targets: ["motor-check"]))
package.targets.append(.executableTarget(name: "motor-check", dependencies: ["HandsMotor", "HandsCore"]))
#endif
