import CoreGraphics
import Foundation
import HandsBrain
import HandsCore
import Testing
@testable import HandsJoin

/// Runs only with HANDSFLIGHT_LIVE_FREE=1 and a pasted key. Uses free models and a made-up picture, so it costs nothing and shows nothing private.
@Test(.enabled(if: ProcessInfo.processInfo.environment["HANDSFLIGHT_LIVE_FREE"] == "1"), .timeLimit(.minutes(2)))
func openRouterAnswersInTheAppsOwnWay() async throws {
    let key = HandsConfig.ownKey(for: "openrouter.ai"), folder = FileManager.default.temporaryDirectory.appending(path: "hands-live-\(UUID().uuidString)")
    func brain(_ info: ModelInfo) -> ChatBrain {
        ChatBrain(config: HandsConfig.provider(name: "OpenRouter", address: "https://openrouter.ai/api/v1", model: info.id, key: key,
                                               usdPerTask: 0.01, usdPerDay: 0.01, info: info, privateOnly: false), spend: SpendGuard(file: folder.appending(path: "spend.json")))
    }
    let asker = brain(.init(id: "none"))
    print("left on the key:", try await asker.credit() ?? -1)
    let list = try await asker.listModels()
    print("models:", list.count, "quick:", list.filter { $0.seesPictures && $0.thinking != .always }.count, "free:", list.filter(\.isFree).count)
    let c = try #require(CGContext(data: nil, width: 800, height: 500, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                   bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
    c.setFillColor(CGColor(gray: 0.95, alpha: 1)); c.fill(CGRect(x: 0, y: 0, width: 800, height: 500))
    c.setFillColor(CGColor(red: 0.2, green: 0.4, blue: 0.9, alpha: 1)); c.fill(CGRect(x: 100, y: 380, width: 120, height: 40))
    let frame = ScreenFrame(seq: 1, time: 0, image: try #require(c.makeImage()), bounds: CGRect(x: 0, y: 0, width: 800, height: 500))
    let map = ScreenMap(seq: 1, time: 0, appName: "Demo", bundleID: "x.demo", pid: 1, windowTitle: "Demo", windowFrame: frame.bounds, elements: [
        UIElement(id: 3, role: "button", label: "Refresh", frame: CGRect(x: 100, y: 80, width: 120, height: 40)),
        UIElement(id: 4, role: "button", label: "Help", frame: CGRect(x: 300, y: 80, width: 120, height: 40)),
    ], complete: true, ms: 1)
    var good = 0
    // One of each kind: sees and answers at once, thinks first, cannot see.
    let kinds: [(String, (ModelInfo) -> Bool)] = [("quick", { $0.seesPictures && $0.thinking != .always }), ("thinks first", { $0.thinking == .always }),
                                                  ("no pictures", { !$0.seesPictures && $0.thinking != .always })]
    for (kind, fits) in kinds {
        for info in list.filter({ $0.isFree && fits($0) }).prefix(3) {
            let sent = Mono.now
            var got: [String] = []
            do {
                for try await e in brain(info).act(BrainRequest(goal: "press Refresh", history: [], frame: frame, map: map)) { got.append("\(e)") }
                print(kind, info.id, Int(Mono.ms(since: sent)), "ms", got)
                if got.contains(where: { $0.contains("element(3)") }) { good += 1; break }
            } catch { print(kind, info.id, Int(Mono.ms(since: sent)), "ms failed:", error) }
        }
    }
    print("left on the key:", try await asker.credit() ?? -1)
    #expect(good > 0)
}
