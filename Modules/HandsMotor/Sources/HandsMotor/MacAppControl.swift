#if canImport(AppKit)
import AppKit
import ApplicationServices
import HandsCore

public final class MacAppControl: AppControl, @unchecked Sendable {
    private let lock = NSLock()
    private var index: [AppRef]?

    public init() {}

    public func findApp(_ name: String) -> AppRef? {
        let running = Self.running()
        lock.lock(); defer { lock.unlock() }
        let cached = index != nil
        if index == nil { index = Self.installed() }
        if let app = Self.pick(name, running + index!) { return app }
        // Something may have been installed since the index was made.
        guard cached else { return nil }
        index = Self.installed()
        return Self.pick(name, running + index!)
    }

    public func nearestApps(_ name: String) -> [String] {
        let running = Self.running()
        lock.lock(); defer { lock.unlock() }
        return AppNames.nearest(name, in: (running + (index ?? Self.installed())).map(\.name))
    }

    /// A running app can have another name than its file, so two names that fit may still be one app.
    static func pick(_ name: String, _ apps: [AppRef]) -> AppRef? {
        let hits = AppNames.matches(name, in: apps.map(\.name)).map { apps[$0] }
        let one = Set(hits.map { AppNames.key($0.name) }).count == 1 || Set(hits.map { $0.url.standardizedFileURL.path }).count == 1
        return one ? hits[0] : nil
    }

    private static func running() -> [AppRef] {
        NSWorkspace.shared.runningApplications.compactMap { app in
            guard app.activationPolicy == .regular, let url = app.bundleURL, let n = app.localizedName else { return nil }
            return AppRef(name: n, url: url)
        }
    }

    /// Names the reflex can match spoken words against.
    /// Without ourselves: "HandsFlight, make it red" names nobody to work in.
    public static func installedNames() -> [String] { Array(Set(installed().map(\.name).filter { OurName.joined($0.lowercased()) != OurName.word })).sorted() }

    private static func installed() -> [AppRef] {
        let folders = ["/Applications", "/Applications/Utilities", "/System/Applications",
                       "/System/Applications/Utilities", NSHomeDirectory() + "/Applications"]
        var apps = [URL(fileURLWithPath: "/System/Library/CoreServices/Finder.app")]
        for folder in folders {
            apps += (try? FileManager.default.contentsOfDirectory(
                at: URL(fileURLWithPath: folder), includingPropertiesForKeys: nil)) ?? []
        }
        return apps.filter { $0.pathExtension == "app" }
            .map { AppRef(name: $0.deletingPathExtension().lastPathComponent, url: $0) }
    }

    public func activate(_ app: AppRef) {
        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        NSWorkspace.shared.openApplication(at: app.url, configuration: config, completionHandler: nil)
    }

    public func isFrontmost(_ app: AppRef) -> Bool {
        NSWorkspace.shared.frontmostApplication?.bundleURL?.standardizedFileURL.path == app.url.standardizedFileURL.path
    }

    /// A person with a browser in front means that one, not the one that links open in otherwise.
    public func openURL(_ url: URL) -> Bool {
        guard ["http", "https"].contains(url.scheme?.lowercased()), let front = NSWorkspace.shared.frontmostApplication,
              let app = front.bundleURL, Browsers.has(front.bundleIdentifier ?? "") else { return NSWorkspace.shared.open(url) }
        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        NSWorkspace.shared.open([url], withApplicationAt: app, configuration: config, completionHandler: nil)
        return true
    }

    public func focusWindow(_ query: String) -> Bool {
        let apps = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }
        let names = apps.map { $0.localizedName ?? "" }
        let q = AppNames.normal(query)
        guard !q.isEmpty else { return false }
        if let i = names.map(AppNames.normal).firstIndex(of: q) { return apps[i].activate() }
        if AXIsProcessTrusted() {
            let deadline = Date().addingTimeInterval(1)
            for app in apps {
                guard Date() < deadline, !Task.isCancelled else { break }
                let element = AXUIElementCreateApplication(app.processIdentifier)
                AXUIElementSetMessagingTimeout(element, 0.25)
                var value: CFTypeRef?
                guard AXUIElementCopyAttributeValue(element, kAXWindowsAttribute as CFString, &value) == .success,
                      let windows = value as? [AXUIElement] else { continue }
                for window in windows {
                    var title: CFTypeRef?
                    AXUIElementCopyAttributeValue(window, kAXTitleAttribute as CFString, &title)
                    guard let t = title as? String, t.localizedCaseInsensitiveContains(q) else { continue }
                    // Asking the apps takes a while. After Stop nothing comes to the front.
                    if Task.isCancelled { return false }
                    AXUIElementPerformAction(window, kAXRaiseAction as CFString)
                    return app.activate()
                }
            }
        }
        if Task.isCancelled { return false }
        return AppNames.best(query, in: names).map { apps[$0].activate() } ?? false
    }

    public func frontWindowFrame() -> CGRect? {
        guard let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier,
              let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
                as? [[String: Any]] else { return nil }
        for window in list where window[kCGWindowOwnerPID as String] as? Int32 == pid
            && window[kCGWindowLayer as String] as? Int == 0 {
            guard let bounds = window[kCGWindowBounds as String] as? NSDictionary,
                  let rect = CGRect(dictionaryRepresentation: bounds) else { continue }
            return rect
        }
        return nil
    }
}
#endif
