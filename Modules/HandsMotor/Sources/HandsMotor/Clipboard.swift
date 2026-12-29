import Foundation

public protocol Clipboard: Sendable {
    /// Every item, as data per type.
    func save() -> [[String: Data]]
    /// Replaces the content with private text and returns the change count after writing.
    func write(_ text: String) -> Int
    var changeCount: Int { get }
    func restore(_ items: [[String: Data]])
    /// The text of `write` has arrived. Where another program does the writing, only it can tell.
    func wrote(_ count: Int) async -> Bool
    /// Puts the old content back, unless somebody has copied something since `count`.
    func restore(_ items: [[String: Data]], ifStill count: Int) async
}

public extension Clipboard {
    func wrote(_ count: Int) async -> Bool { true }
    func restore(_ items: [[String: Data]], ifStill count: Int) async { if changeCount == count { restore(items) } }
}
