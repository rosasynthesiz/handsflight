import AppKit
import HandsUI

/// Keeps a second copy of the app from listening beside the first one.
@MainActor enum OtherCopy {
    /// The copies talk with this. Opening the app again could reach the wrong one when both have the same place on disk.
    private static let show = Notification.Name((Bundle.main.bundleIdentifier ?? "") + ".show")

    /// Asks the copy that already runs to show itself, and ends this one. Returns when this copy may go on.
    static func giveWay() async {
        guard let first = find() else { return }
        DistributedNotificationCenter.default().postNotificationName(show, object: "\(first.processIdentifier)", userInfo: nil, deliverImmediately: true)
        // A copy that is just quitting, as after a permission was given, must not take this one with it.
        for _ in 0..<30 where !first.isTerminated { try? await Task.sleep(for: .milliseconds(100)) }
        if !first.isTerminated { exit(0) }
    }

    static func whenAskedToShow(_ act: @escaping @MainActor () -> Void) {
        DistributedNotificationCenter.default().addObserver(forName: show, object: "\(getpid())", queue: .main) { _ in MainActor.assumeIsolated(act) }
    }

    private static func find() -> NSRunningApplication? {
        guard let id = Bundle.main.bundleIdentifier, let me = RunningCopy(pid: getpid()) else { return nil }
        let others = NSRunningApplication.runningApplications(withBundleIdentifier: id).filter { !$0.isTerminated }
        let first = me.first(of: others.compactMap { RunningCopy(pid: $0.processIdentifier) })
        return others.first { $0.processIdentifier == first?.pid }
    }
}
