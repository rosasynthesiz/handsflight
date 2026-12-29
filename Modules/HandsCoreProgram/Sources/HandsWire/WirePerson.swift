import Foundation
import HandsCore

/// What the person's own hand does, as the shell tells it. A stop does not come this way: it goes straight to the hands.
final class WirePerson: UserInputSource, @unchecked Sendable {
    private let out = Broadcast<UserInputEvent>()
    func start() throws {}
    func stop() { out.finish() }
    func events() -> AsyncStream<UserInputEvent> { out.stream() }

    func take(_ f: Fields) {
        let touch: Touch? = switch f.text("did") {
        case "click": .click
        case "key": .key
        case "scroll": .scroll
        case "move": .move(f.number("far") ?? 0)
        default: nil
        }
        if let touch { out.send(.touched(touch)) }
    }
}
