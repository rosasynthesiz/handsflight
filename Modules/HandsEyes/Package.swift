// swift-tools-version: 6.0
import PackageDescription
let package = Package(
    name: "HandsEyes",
    platforms: [.macOS("26.0")],
    products: [.library(name: "HandsEyes", targets: ["HandsEyes"])],
    dependencies: [.package(path: "../HandsCore")],
    targets: [
        .target(name: "HandsEyes", dependencies: ["HandsCore"]),
        .testTarget(name: "HandsEyesTests", dependencies: ["HandsEyes", "HandsCore"]),
    ],
    swiftLanguageModes: [.v5]
)
#if os(macOS)
package.products.append(.executable(name: "eyes-check", targets: ["eyes-check"]))
package.targets.append(.executableTarget(name: "eyes-check", dependencies: ["HandsEyes", "HandsCore"]))
#endif
