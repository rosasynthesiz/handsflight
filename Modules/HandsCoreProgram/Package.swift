// swift-tools-version: 6.0
import PackageDescription
let parts = ["HandsCore", "HandsRules", "HandsBrain", "HandsLoop", "HandsMotor", "HandsEyes", "HandsEars"]
func from(_ names: [String]) -> [Target.Dependency] { names.map { .product(name: $0, package: $0) } }
let package = Package(
    name: "HandsCoreProgram",
    platforms: [.macOS("26.0")],
    products: [
        .library(name: "HandsWire", targets: ["HandsWire"]),
        .executable(name: "hands-core", targets: ["hands-core"]),
        .executable(name: "core-tasks", targets: ["core-tasks"]),
    ],
    dependencies: (parts + ["HandsSim"]).map { .package(path: "../\($0)") },
    targets: [
        .target(name: "HandsWire", dependencies: from(parts)),
        .executableTarget(name: "hands-core", dependencies: ["HandsWire"]),
        // Not part of the app: the other side of the wire, with the practice screen behind it.
        .target(name: "PretendShell", dependencies: ["HandsWire", .product(name: "HandsPretendServer", package: "HandsBrain")] + from(parts + ["HandsSim"])),
        .executableTarget(name: "core-tasks", dependencies: ["PretendShell"]),
        .testTarget(name: "HandsWireTests", dependencies: ["HandsWire", "PretendShell", "hands-core", .product(name: "HandsPretendVoice", package: "HandsEars"), .product(name: "HandsPretendServer", package: "HandsBrain")]),
    ],
    swiftLanguageModes: [.v5]
)
