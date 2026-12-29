import Foundation
#if os(Windows)
import WinSDK
#endif

/// One clock for everything, so times from different parts can be subtracted.
public enum Mono {
    #if os(Windows)
    private static let perSecond: Double = { var f = LARGE_INTEGER(); _ = QueryPerformanceFrequency(&f); return Double(f.QuadPart) }()
    /// The counter that every program can read, so times from another program fit too. The clock of Dispatch is some milliseconds away from it.
    public static var now: Double { var c = LARGE_INTEGER(); _ = QueryPerformanceCounter(&c); return Double(c.QuadPart) / perSecond }
    #else
    public static var now: Double { Double(DispatchTime.now().uptimeNanoseconds) / 1_000_000_000 }
    #endif
    public static func ms(since t: Double) -> Double { (now - t) * 1000 }
}
