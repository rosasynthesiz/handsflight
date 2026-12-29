#if canImport(AppKit)
import ApplicationServices
import HandsCore

public typealias MacMotor = EventMotor

public extension EventMotor {
    convenience init(map: any MapSource, poster: any EventPoster, apps: any AppControl,
                     clipboard: any Clipboard = SystemClipboard(), isAllowed: @escaping @Sendable () -> Bool = { AXIsProcessTrusted() }) {
        self.init(map: map, poster: poster, apps: apps, clipboard: clipboard, os: .mac, isAllowed: isAllowed)
    }
}
#endif
