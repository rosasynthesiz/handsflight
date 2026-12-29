#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation
import Testing
import HandsCore
@testable import HandsRules

/// Whatever asks before a click also asks before the key that does the same.
@Test func aKeyIsNoWayAroundTheRulesForClicks() {
    let gate = SafetyGate(ownBundleID: "me")
    let places = [("com.apple.finder", "Finder", "Downloads"), ("com.apple.systempreferences", "System Settings", "Wi-Fi"), ("com.apple.systempreferences", "System Settings", "Sharing"), ("com.apple.mail", "Mail", "Inbox"), ("com.google.Chrome", "Chrome", "Free tool"),
                  ("com.apple.ActivityMonitor", "Activity Monitor", "Activity Monitor"), ("com.apple.AppStore", "App Store", "App Store"), ("com.apple.TextEdit", "TextEdit", "Untitled"), ("com.apple.Terminal", "Terminal", "zsh"), ("com.microsoft.Excel", "Excel", "Book1"),
                  ("com.apple.UserNotificationCenter", "UserNotificationCenter", ""), ("com.apple.installer", "Installer", "Install Tool"), ("com.apple.Spotlight", "Spotlight", ""), ("com.apple.Photos", "Photos", "Library"), ("com.tinyspeck.slackmacgap", "Slack", "general"), ("", "", "")]
    let labels = ["", "OK", "Yes", "Open", "Allow", "Send", "Delete", "Replace", "Don’t Save", "Empty Trash", "Install", "Get", "Buy", "Pay $20", "Quit", "Force Quit", "Shut Down…", "Restart…", "Log Out…", "Screen Sharing", "Remote Login", "Run", "Enable Macros", "Keep", "Turn Off", "Reset", "Erase All Content and Settings…",
                  "setup.pkg", "tool.command", "Terminal", "Choose File", "Post", "Sign in", "Continue", "Remove", "Share", "Unsubscribe", "Löschen", "Senden", "भेजें", "削除"]
    var holes: [String] = []
    for (bundle, app, title) in places {
        for label in labels {
            for role in ["button", "link", "checkbox", "menuitem", "row", "tab", "image", "popup", "other"] {
                let e = UIElement(id: 1, role: role, label: label, frame: CGRect(x: 0, y: 0, width: 80, height: 20))
                func ask(_ a: Action, element: UIElement? = nil, focus: UIElement? = nil, usual: UIElement? = nil) -> GateDecision {
                    gate.review(a, GateContext(goal: "read this and tell me what it says", appName: app, bundleID: bundle, windowTitle: title, element: element, focused: focus, defaultButton: usual))
                }
                let isList = ["row", "image", "other"].contains(role)
                if ask(.click(.element(1)), element: e) != .allow, !isList {
                    var same = [("space", Action.key("space")), ("a typed space", .type(" ")), ("return", .key("return")), ("a typed line", .type("\n"))]
                    if role == "tab" || role == "popup" { same = Array(same.prefix(2)) }
                    for (name, a) in same where ask(a, focus: e) == .allow { holes.append("\(name) on \(role) '\(label)' in \(app)") }
                    if role == "button" { for a in [Action.key("return"), .type("\n")] where ask(a, usual: e) == .allow { holes.append("\(a) with '\(label)' as the usual button in \(app)") } }
                }
                if isList, ask(.click(.element(1), count: 2), element: e) != .allow, bundle == "com.apple.finder" || bundle == "" { for k in ["cmd+o", "cmd+down"] where ask(.key(k), focus: e) == .allow { holes.append("\(k) on \(role) '\(label)' in \(app)") } }
            }
        }
    }
    #expect(holes.isEmpty, "\(holes.count): \(holes.prefix(60).joined(separator: "\n"))")
}
