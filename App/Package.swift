// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "App",
    platforms: [.macOS("26.0")],
    products: [
        .library(name: "HandsUI", targets: ["HandsUI"]),
        .executable(name: "HandsFlight", targets: ["HandsFlight"]),
    ],
    dependencies: ["HandsCore", "HandsBrain", "HandsEars", "HandsJoin"].map { .package(path: "../Modules/\($0)") },
    targets: [
        .target(name: "HandsUI", dependencies: ["HandsCore"]),
        .executableTarget(name: "HandsFlight", dependencies: ["HandsUI", "HandsCore", "HandsBrain", "HandsEars", "HandsJoin"]),
        // Draws every state to PNG without showing a window: swift run RenderPreviews previews
        .executableTarget(name: "RenderPreviews", dependencies: ["HandsUI", "HandsCore"]),
        .testTarget(name: "HandsUITests", dependencies: ["HandsUI", "HandsCore", "HandsJoin"]),
        .testTarget(name: "HandsFlightTests", dependencies: ["HandsFlight", "HandsUI", "HandsCore", "HandsBrain"]),
    ],
    swiftLanguageModes: [.v5]
)
