#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation
import HandsCore
@testable import HandsBrain
import HandsPretendServer

func picture(_ w: Int = 800, _ h: Int = 600, bounds: CGRect = CGRect(x: 100, y: 50, width: 1600, height: 1200)) -> ScreenFrame {
    #if canImport(CoreGraphics)
    let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    c.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
    c.fill(CGRect(x: 0, y: 0, width: w, height: h))
    let image = c.makeImage()!
    #else
    // Not a real JPEG: these tests only ask whether the picture that the app made is sent.
    Picture.jpeg = { p, _ in Data([0xFF, 0xD8, 0xFF]) + Data(repeating: 1, count: p.width) }
    let image = Picture(width: w, height: h, pixels: [UInt8](repeating: 255, count: w * h * 4))
    #endif
    return ScreenFrame(seq: 1, time: 0, image: image, bounds: bounds)
}

func map(_ elements: [UIElement]) -> ScreenMap {
    ScreenMap(seq: 1, time: 0, appName: "Demo", bundleID: "x.demo", pid: 1, windowTitle: "Window",
              windowFrame: .zero, elements: elements, complete: true, ms: 1)
}

let twelve = map([UIElement(id: 12, role: "button", label: "Send", frame: CGRect(x: 200, y: 100, width: 80, height: 40)),
                  UIElement(id: 7, role: "field", label: "Name", frame: CGRect(x: 200, y: 200, width: 300, height: 40))])

func temp(_ name: String) -> URL {
    let d = FileManager.default.temporaryDirectory.appending(path: "handsbrain-" + UUID().uuidString)
    try! FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
    return d.appending(path: name)
}

func brain(_ server: Server, spend: URL = temp("spend.json"), trace: Trace = Trace(),
           _ change: (inout ProviderConfig) -> Void = { _ in }) -> ChatBrain {
    var c = ProviderConfig(name: "test", baseURL: server.url, model: "m")
    change(&c)
    return ChatBrain(config: c, spend: SpendGuard(file: spend), trace: trace)
}

let request = BrainRequest(goal: "send it", history: [Turn(.hands, "click 7")], frame: picture(), map: twelve)

struct Outcome {
    var actions: [Action] = []
    var unreadable: [String] = []
    var usage: Usage?
    var error: BrainError?
}

func run(_ b: ChatBrain, _ r: BrainRequest = request) async -> Outcome {
    var o = Outcome()
    do {
        for try await e in b.act(r) {
            switch e {
            case .action(let a): o.actions.append(a)
            case .unreadable(let s): o.unreadable.append(s)
            case .finished(let u): o.usage = u
            }
        }
    } catch { o.error = error as? BrainError }
    return o
}
