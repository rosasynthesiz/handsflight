import AppKit
import HandsCore
import HandsUI
import SwiftUI

// Draws every state to PNG. Nothing is shown: ImageRenderer draws in memory, and the setup pages are drawn by a
// hosting view in a window that is never ordered in. Real glass is not drawn offscreen, so `previewBackdrop` stands in.

@MainActor func save(_ image: CGImage?, _ name: String) {
    guard let image, let data = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else {
        print("could not draw \(name)"); return
    }
    try! data.write(to: folder.appendingPathComponent(name + ".png"))
    print(name, image.width, image.height)
}

@MainActor func draw(_ view: some View, scale: CGFloat = 2) -> CGImage? {
    let r = ImageRenderer(content: view)
    r.scale = scale
    return r.cgImage
}

let folder = URL(fileURLWithPath: CommandLine.arguments.dropFirst().first ?? "previews")
let only = CommandLine.arguments.dropFirst(2).first
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

@MainActor func run(_ name: String, _ make: () -> CGImage?) {
    if let only, !name.contains(only) { return }
    save(make(), name)
}

MainActor.assumeIsolated {
    _ = NSApplication.shared
    pillSheets()
    setupSheets()
    otherSheets()
    pageSheets()
}
