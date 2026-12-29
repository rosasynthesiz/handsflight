#if canImport(AppKit)
import CoreGraphics
import Foundation
import HandsCore

public enum PersonWatcherError: Error, LocalizedError, Equatable {
    case noPermission
    case tapFailed
    public var errorDescription: String? {
        switch self {
        case .noPermission: "Input Monitoring is not allowed yet. Open Setup from the menu bar."
        case .tapFailed: "macOS did not allow watching the keyboard and mouse."
        }
    }
}

/// Decides what one input event means. Keeps times and a pointer position, never which keys were pressed.
struct InputJudge {
    /// Mouse travel, in points, that counts as the person's hand rather than desk vibration.
    static let travelThreshold: CGFloat = 12
    /// The threshold has to be reached in this time. A worn sensor drifts for ever, but slowly.
    static let travelTime = 0.5
    /// A pause this long starts a new movement.
    static let travelGap = 0.3
    static let touchEvery = 0.3
    static let escapeWindow = 1.0
    private static let escapeCode: Int64 = 53

    /// Where the pointer was at the last event, ours included.
    private var pointer: CGPoint?
    /// The movement that is going on: its last piece since `since`, all of it, and what was told of it.
    private var piece = CGVector.zero, since = 0.0, far = 0.0, told = 0.0
    private var lastMove = 0.0, lastTold = 0.0
    private var lastTouch = -Double.infinity
    private var lastEscape = -Double.infinity

    /// - Parameter delta: how far the hand moved the mouse. The pointer itself also jumps when we or an app put it somewhere.
    mutating func judge(_ type: CGEventType, marker: Int64, location: CGPoint, delta: CGVector = .zero, keyCode: Int64 = 0,
                        repeated: Bool = false, at now: Double) -> [UserInputEvent] {
        let before = pointer
        pointer = location
        if marker == handsEventMarker { return [] }
        var out: [UserInputEvent] = [], touch = Touch.click
        switch type {
        case .keyDown:
            touch = .key
            if keyCode == Self.escapeCode, !repeated {
                if now - lastEscape <= Self.escapeWindow {
                    out.append(.escapeTwice)
                    lastEscape = -.infinity
                } else {
                    lastEscape = now
                }
            }
        case .leftMouseDown, .rightMouseDown, .otherMouseDown:
            break
        case .scrollWheel:
            touch = .scroll
        case .mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged:
            return moved(from: before, to: location, delta, at: now)
        default:
            return []
        }
        if now - lastTouch >= Self.touchEvery {
            lastTouch = now
            out.insert(.touched(touch), at: 0)
        }
        return out
    }

    /// Tells of a movement at once, again each time it has gone twice as far, and as long as it goes on.
    private mutating func moved(from before: CGPoint?, to location: CGPoint, _ delta: CGVector, at now: Double) -> [UserInputEvent] {
        let begins = now - lastMove > Self.travelGap
        lastMove = now
        if begins { piece = .zero; since = now; far = 0; told = 0 }
        if now - since > Self.travelTime { piece = .zero; since = now }
        if delta != .zero { piece.dx += delta.dx; piece.dy += delta.dy }
        // Some tools give no distance. Where the pointer was before the movement may be the work of an app.
        else if let before, !begins { piece.dx += location.x - before.x; piece.dy += location.y - before.y }
        let went = hypot(piece.dx, piece.dy)
        if went < Self.travelThreshold { return [] }
        far += went; piece = .zero; since = now
        guard far >= told * 2 || now - lastTold >= Self.touchEvery else { return [] }
        told = far; lastTold = now
        return [.touched(.move(far))]
    }

    /// A finger that only rests on the trackpad, and a page that rolls on after the finger has left.
    static func isIdleScroll(_ e: CGEvent) -> Bool {
        e.getIntegerValueField(.scrollWheelEventMomentumPhase) != 0
            || [.scrollWheelEventDeltaAxis1, .scrollWheelEventDeltaAxis2, .scrollWheelEventPointDeltaAxis1, .scrollWheelEventPointDeltaAxis2].allSatisfy { e.getIntegerValueField($0) == 0 }
    }

    /// Our own events carry a marker. A tool that rewrites events may lose it, but not where they came from.
    static func marker(_ e: CGEvent) -> Int64 {
        e.getIntegerValueField(.eventSourceUnixProcessID) == Int64(getpid()) ? handsEventMarker : e.getIntegerValueField(.eventSourceUserData)
    }
}

public final class PersonWatcher: UserInputSource, @unchecked Sendable {
    private final class Tap {
        var judge = InputJudge()
        var port: CFMachPort?
        var loop: CFRunLoop?
        let out: Broadcast<UserInputEvent>
        init(_ out: Broadcast<UserInputEvent>) { self.out = out }
    }

    private let out = Broadcast<UserInputEvent>()
    private let lock = NSLock()
    private var tap: Tap?
    private let permitted: @Sendable () -> Bool

    public convenience init() { self.init(permitted: { CGPreflightListenEventAccess() }) }
    init(permitted: @escaping @Sendable () -> Bool) { self.permitted = permitted }

    deinit { stop() }

    public func events() -> AsyncStream<UserInputEvent> { out.stream() }

    public func start() throws {
        lock.lock(); defer { lock.unlock() }
        if tap != nil { return }
        guard permitted() else { throw PersonWatcherError.noPermission }

        let state = Tap(out)
        let types: [CGEventType] = [.keyDown, .leftMouseDown, .rightMouseDown, .otherMouseDown, .scrollWheel,
                                    .mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged]
        let mask = types.reduce(CGEventMask(0)) { $0 | (1 << $1.rawValue) }
        guard let port = CGEvent.tapCreate(
            tap: .cgSessionEventTap, place: .headInsertEventTap, options: .listenOnly, eventsOfInterest: mask,
            callback: { _, type, event, info in
                let state = Unmanaged<Tap>.fromOpaque(info!).takeUnretainedValue()
                if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                    if let port = state.port { CGEvent.tapEnable(tap: port, enable: true) }
                } else if type != .scrollWheel || !InputJudge.isIdleScroll(event) {
                    let found = state.judge.judge(
                        type, marker: InputJudge.marker(event), location: event.location,
                        delta: CGVector(dx: Double(event.getIntegerValueField(.mouseEventDeltaX)), dy: Double(event.getIntegerValueField(.mouseEventDeltaY))),
                        keyCode: type == .keyDown ? event.getIntegerValueField(.keyboardEventKeycode) : 0,
                        repeated: type == .keyDown && event.getIntegerValueField(.keyboardEventAutorepeat) != 0,
                        at: Mono.now)
                    for e in found { state.out.send(e) }
                }
                return Unmanaged.passUnretained(event)
            },
            userInfo: Unmanaged.passUnretained(state).toOpaque())
        else { throw PersonWatcherError.tapFailed }
        state.port = port

        let ready = DispatchSemaphore(value: 0)
        let thread = Thread {
            let loop = CFRunLoopGetCurrent()!
            state.loop = loop
            CFRunLoopAddSource(loop, CFMachPortCreateRunLoopSource(nil, port, 0), .commonModes)
            CFRunLoopPerformBlock(loop, CFRunLoopMode.commonModes.rawValue) { ready.signal() }
            // The closure keeps `state` alive for as long as callbacks can arrive.
            withExtendedLifetime(state) { CFRunLoopRun() }
        }
        thread.name = "hands.person-watcher"
        thread.qualityOfService = .userInteractive
        thread.start()
        ready.wait()
        tap = state
    }

    public func stop() {
        lock.lock(); defer { lock.unlock() }
        guard let state = tap else { return }
        if let port = state.port { CGEvent.tapEnable(tap: port, enable: false); CFMachPortInvalidate(port) }
        if let loop = state.loop { CFRunLoopStop(loop) }
        tap = nil
    }
}
#endif
