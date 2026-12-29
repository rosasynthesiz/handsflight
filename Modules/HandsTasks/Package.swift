// swift-tools-version: 6.0
import PackageDescription
let parts = ["HandsCore", "HandsBrain", "HandsRules", "HandsLoop", "HandsSim"]
let package = Package(
    name: "HandsTasks",
    platforms: [.macOS("26.0")],
    dependencies: parts.map { .package(path: "../\($0)") },
    targets: [.executableTarget(name: "hands-tasks", dependencies: parts.map { .product(name: $0, package: $0) })],
    swiftLanguageModes: [.v5]
)
