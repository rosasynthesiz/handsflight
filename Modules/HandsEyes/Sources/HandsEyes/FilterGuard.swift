#if canImport(AppKit)
import CoreGraphics
import Foundation

struct WindowRule: Sendable {
    let excluded: Set<String>
    let mayLook: @Sendable (_ bundleID: String, _ windowTitle: String) -> Bool

    func blocks(bundleID: String, title: String) -> Bool {
        excluded.contains(bundleID) || !mayLook(bundleID, title)
    }

    /// Which of these windows nobody may see. Menus, suggestions and sheets are windows of their own without a title. While an app has a private window,
    /// those of the whole app are left out, because nothing tells which window opened them.
    func blocked<Window>(_ windows: [Window], _ name: (Window) -> (bundleID: String, title: String)) -> [Window] {
        let names = windows.map(name), out = names.map { blocks(bundleID: $0.bundleID, title: $0.title) }
        let apps = Set(zip(names, out).filter { $0.1 && !$0.0.bundleID.isEmpty }.map(\.0.bundleID))
        return windows.indices.filter { out[$0] || (names[$0].title.isEmpty && apps.contains(names[$0].bundleID)) }.map { windows[$0] }
    }
}

/// Stands between one stream and its reader: nothing passes that may show a window the filter does not yet leave out.
final class FilterGuard: @unchecked Sendable {
    private let lock = NSLock()
    private let sink: @Sendable (FeedEvent) -> Void
    private var hidden: Set<CGWindowID>
    private var held = false
    /// Pictures captured before this were made with an older filter.
    private var validFrom = 0.0
    /// After a hold, "idle" would vouch for a picture that was never delivered.
    private var needsPicture = false

    init(leftOut: Set<CGWindowID>, sink: @escaping @Sendable (FeedEvent) -> Void) {
        hidden = leftOut
        self.sink = sink
    }

    /// Windows the active filter leaves out.
    var leftOut: Set<CGWindowID> { lock.withLock { hidden } }
    var isHeld: Bool { lock.withLock { held } }
    /// "Nothing changed" would say nothing now: the reader has no picture yet.
    var wantsPicture: Bool { lock.withLock { held || needsPicture } }

    /// `blocked` is every blocked window on screen now. Returns true when a new filter is needed.
    /// The sink is called with the lock held, so nothing can slip past a later `hold`.
    @discardableResult
    func deliver(_ event: FeedEvent, blocked: Set<CGWindowID> = []) -> Bool {
        lock.withLock {
            if case .failed = event {
                sink(event)
                return false
            }
            if !blocked.isSubset(of: hidden) {
                holdLocked()
                return true
            }
            if held { return false }
            switch event {
            case let .picture(_, time, _, _):
                guard time >= validFrom else { return false }
                needsPicture = false
            case let .idle(time):
                guard time >= validFrom, !needsPicture else { return false }
            case .withheld, .failed:
                break
            }
            sink(event)
            return false
        }
    }

    func hold() { lock.withLock { holdLocked() } }

    /// The filter leaving out `windows` became active at `time`.
    func applied(leftOut windows: Set<CGWindowID>, at time: Double) {
        lock.withLock {
            hidden = windows
            if held { validFrom = time }
            held = false
        }
    }

    private func holdLocked() {
        guard !held else { return }
        held = true
        needsPicture = true
        sink(.withheld)
    }
}
#endif
