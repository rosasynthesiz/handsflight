#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation
import HandsCore

public enum EyesError: LocalizedError, Equatable, Sendable {
    /// Screen Recording permission is not granted. It is never requested from here.
    case noPermission
    /// The display asked for is not connected.
    case noDisplay
    /// The person stopped the capture from the system menu. Not restarted.
    case stoppedByUser
    /// The system stopped the capture or refused to start it.
    case streamStopped(code: Int)
    /// The program that looks for us says why it cannot, in a sentence for the person.
    case told(String)

    public var errorDescription: String? {
        switch self {
        case .noPermission: "The screen is not allowed yet. Open Setup from the \(OS.here.bar)."
        case .noDisplay: "No screen is connected."
        case .stoppedByUser: "You stopped the screen sharing. Turn listening on again to go on."
        case .streamStopped: "\(OS.here.name) stopped the screen sharing. Turn listening on again."
        case .told(let why): why
        }
    }
}

public enum FeedEvent: @unchecked Sendable {
    /// `bounds` and `dirty` are global points. `dirty` nil means unknown, so everything counts as changed.
    case picture(image: Picture, time: Double, bounds: CGRect, dirty: [CGRect]?)
    /// Captured at `time` and identical to the last picture.
    case idle(time: Double)
    /// Pictures are held back for privacy; the last one no longer says what the screen shows.
    case withheld
    case failed(EyesError)
}

/// Where pictures come from. `start` may be called again after `stop`.
public protocol FrameFeed: AnyObject, Sendable {
    func start(_ sink: @escaping @Sendable (FeedEvent) -> Void) async throws
    func stop() async
    /// One sharp picture of a part of the screen, without what may not be seen. Nil when the last picture has to do.
    func closeUp(_ area: CGRect) async -> Picture?
}

extension FrameFeed {
    public func closeUp(_ area: CGRect) async -> Picture? { nil }
}
