// swift-tools-version: 6.0
import PackageDescription
/// Windows has no Accelerate, and plain sums that are not optimised are slower than the sound. So they always are, in tests too.
let quick: [SwiftSetting] = [.unsafeFlags(["-O"], .when(platforms: [.windows]))]

let package = Package(
    name: "HandsEars",
    platforms: [.macOS("26.0")],
    products: [
        .library(name: "HandsEars", targets: ["HandsEars"]),
        .library(name: "HandsPretendVoice", targets: ["HandsPretendVoice"]),
    ],
    dependencies: [.package(path: "../HandsCore"), .package(path: "../HandsBrain")],
    targets: [
        .target(name: "HandsEars", dependencies: ["HandsCore"], swiftSettings: quick),
        // Measures with WAV files; loads the real speech model, so never part of a test run.
        .executableTarget(name: "ears-bench", dependencies: ["HandsEars", "HandsCore"]),
        // Only for tests: sounds made by code.
        .target(name: "HandsPretendVoice", swiftSettings: quick),
        .testTarget(name: "HandsEarsTests", dependencies: ["HandsEars", "HandsCore", "HandsPretendVoice", .product(name: "HandsPretendServer", package: "HandsBrain")]),
    ],
    swiftLanguageModes: [.v5]
)
