import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif
import HandsCore

extension Runner {
    /// Something else than the task's app at a point that the action goes to. The picture shows all windows, and a click on one of
    /// another app brings that app to the front.
    func stranger(_ a: Action, _ map: ScreenMap?, _ ctx: GateContext, _ m: Marks) async -> Place? {
        switch a { case .click, .fill, .drag, .draw, .trace, .scroll: break; default: return nil }
        var places: [Place?] = []
        if case .point = Self.target(a) { places.append(ctx.element?.place) }
        if case .point(let from)? = a.pull?.from { places.append(await parts.map.element(at: from)?.place) }
        for case let p? in places where !(await belongs(p, map, m)) { return p }
        return nil
    }

    private func belongs(_ p: Place, _ map: ScreenMap?, _ m: Marks) async -> Bool {
        if p.bundleID.isEmpty && p.appName.isEmpty { return true }
        if let map {
            if p.bundleID.isEmpty ? p.appName == map.appName : p.bundleID == map.bundleID || p.bundleID.hasPrefix(map.bundleID + ".") { return true }
            // Parts of a window can be drawn by a helper with its own name, such as a web page or a preview.
            let id = p.bundleID.lowercased()
            if !p.windowTitle.isEmpty, p.windowTitle == map.windowTitle, ["helper", "service", "extension", "content", "xpc"].contains(where: id.contains) { return true }
        }
        if Self.system.contains(where: p.bundleID.lowercased().hasPrefix) { return true }
        if parts.reflex.apps(in: work.sure).contains(p.appName) || work.history.contains(where: { $0.who == .hands && $0.text == "open \(p.appName)" }) { return true }
        // An app opened in this answer is newer than the map.
        guard map == nil || m.moved == m.answer else { return false }
        return await parts.map.front()?.bundleID == p.bundleID
    }

    /// The Dock, the menu bar, and panels that macOS shows for an app. The gate still judges what is in them.
    private static let system = ["com.apple.dock", "com.apple.systemuiserver", "com.apple.controlcenter", "com.apple.notificationcenterui", "com.apple.spotlight",
                                 "com.apple.windowmanager", "com.apple.apps.launcher", "com.apple.launchpad", "com.apple.appkit.xpc.", "com.apple.webkit.",
                                 "com.apple.quicklook", "com.apple.viewbridgeauxiliary", "com.apple.characterpaletteim", "com.apple.textinput", "com.apple.screencaptureui",
                                 "com.apple.usernotificationcenter", "com.apple.securityagent", "com.apple.coreservices.uiagent", "com.apple.loginwindow",
                                 "explorer.exe#taskbar", "explorer.exe#dialog", "startmenuexperiencehost.exe", "searchhost.exe", "shellexperiencehost.exe", "shellhost.exe", "textinputhost.exe", "consent.exe", "credentialuibroker.exe", "lockapp.exe"]
}
