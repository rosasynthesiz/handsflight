import Darwin

/// A running copy of the app. Two of them would both listen and both move the pointer.
public struct RunningCopy: Equatable, Sendable {
    public var pid: Int32
    /// Seconds since 1970.
    public var started: Double
    public init(pid: Int32, started: Double) { self.pid = pid; self.started = started }

    public init?(pid: Int32) {
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size else { return nil }
        self.init(pid: pid, started: Double(info.pbi_start_tvsec) + Double(info.pbi_start_tvusec) / 1_000_000)
    }

    /// The copy that was there first and stays. Nil when this one is the first, so that of two started together exactly one is left.
    public func first(of others: [RunningCopy]) -> RunningCopy? {
        others.filter { $0.pid != pid && ($0.started, $0.pid) < (started, pid) }.min { ($0.started, $0.pid) < ($1.started, $1.pid) }
    }
}
