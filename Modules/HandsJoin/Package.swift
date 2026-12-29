// swift-tools-version: 6.0
import PackageDescription
let parts = ["HandsCore", "HandsEars", "HandsEyes", "HandsMap", "HandsMotor", "HandsBrain", "HandsRules", "HandsLoop"]
let package = Package(
    name: "HandsJoin",
    platforms: [.macOS("26.0")],
    products: [.library(name: "HandsJoin", targets: ["HandsJoin"]), .executable(name: "hands-sim", targets: ["hands-sim"])],
    dependencies: (parts + ["HandsSim"]).map { .package(path: "../\($0)") },
    targets: [
        .target(name: "HandsJoin", dependencies: parts.map { .product(name: $0, package: $0) }),
        .executableTarget(name: "hands-sim", dependencies: ["HandsJoin"] + ["HandsCore", "HandsEars", "HandsBrain", "HandsRules", "HandsLoop", "HandsSim"].map { .product(name: $0, package: $0) }),
        .testTarget(name: "HandsJoinTests", dependencies: ["HandsJoin"] + ["HandsBrain", "HandsCore", "HandsEars", "HandsRules"].map { .product(name: $0, package: $0) }),
    ],
    swiftLanguageModes: [.v5]
)
