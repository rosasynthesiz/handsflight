#if canImport(CoreText)
#if canImport(CoreGraphics)
import CoreGraphics
#endif
import CoreText
import Foundation
import HandsCore
import Testing
@testable import HandsBrain

/// Off by default: `HANDS_OLLAMA=1 scripts/t.sh HandsBrain --filter liveOllama`. The picture is drawn here.
@Test(.enabled(if: ProcessInfo.processInfo.environment["HANDS_OLLAMA"] != nil))
func liveOllama() async throws {
    let c = CGContext(data: nil, width: 640, height: 400, bitsPerComponent: 8, bytesPerRow: 0,
                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    func box(_ r: CGRect, _ grey: CGFloat, _ label: String) {
        let flipped = CGRect(x: r.minX, y: 400 - r.maxY, width: r.width, height: r.height)
        c.setFillColor(CGColor(gray: grey, alpha: 1)); c.fill(flipped)
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: label, attributes: [
            NSAttributedString.Key(kCTFontAttributeName as String): CTFontCreateWithName("Helvetica" as CFString, 18, nil)]))
        c.textPosition = CGPoint(x: flipped.minX + 10, y: flipped.midY - 6)
        CTLineDraw(line, c)
    }
    box(CGRect(x: 0, y: 0, width: 640, height: 400), 0.95, "")
    let fields = [UIElement(id: 1, role: "field", label: "Name", frame: CGRect(x: 40, y: 60, width: 360, height: 40)),
                  UIElement(id: 2, role: "button", label: "Cancel", frame: CGRect(x: 40, y: 140, width: 120, height: 44)),
                  UIElement(id: 3, role: "button", label: "Save", frame: CGRect(x: 200, y: 140, width: 120, height: 44))]
    for e in fields { box(e.frame, e.role == "field" ? 1 : 0.8, e.label) }
    let frame = ScreenFrame(seq: 1, time: 0, image: c.makeImage()!, bounds: CGRect(x: 0, y: 0, width: 640, height: 400))

    var config = ProviderConfig(name: "ollama", baseURL: "http://127.0.0.1:11434/v1", model: "gemma4:e4b-it-qat",
                                coordinates: .norm1000, firstTokenTimeoutMs: 60_000)
    config.extraBody = ["reasoning_effort": .string("none")]
    let brain = ChatBrain(config: config, spend: SpendGuard(file: temp("spend.json")), trace: Trace())
    let goals = ["Type Kavin in the name box and press Save", "Name box la Kavin nu type pannu",
                 "cancel பட்டனை அழுத்து", "open Safari"]
    for goal in goals + [goals[0]] {
        let start = Mono.now
        var first: Double?
        var lines: [String] = []
        for try await e in brain.act(BrainRequest(goal: goal, frame: frame, map: map(fields))) {
            switch e {
            case .action(let a):
                first = first ?? Mono.ms(since: start)
                lines.append("\(a)")
            case .unreadable(let s): lines.append("UNREADABLE \(s)")
            case .finished(let u): lines.append("in \(u.inputTokens) out \(u.outputTokens)")
            }
        }
        print("[\(goal)] first action \(Int(first ?? -1)) ms, all \(Int(Mono.ms(since: start))) ms: \(lines)")
    }
}
#endif
