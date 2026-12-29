#if os(Windows)
import WinSDK
#endif

/// Windows wakes a sleeping program only every 15 ms, too seldom for reading a screen and hearing "stop". This asks for every millisecond.
public enum FineTimer {
    public static func start() { _ = started }

    #if os(Windows)
    private static let started: Void = {
        _ = timeBeginPeriod(1)
        // Windows 11 takes that away again from a program without a window, unless it says that it means it.
        var s = PROCESS_POWER_THROTTLING_STATE()
        s.Version = 1; s.ControlMask = 4; s.StateMask = 0
        _ = SetProcessInformation(GetCurrentProcess(), ProcessPowerThrottling, &s, DWORD(MemoryLayout<PROCESS_POWER_THROTTLING_STATE>.size))
    }()
    #else
    private static let started: Void = ()
    #endif
}
