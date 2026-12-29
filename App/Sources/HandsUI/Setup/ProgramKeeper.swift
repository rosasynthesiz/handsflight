import Foundation

/// The free programs that run models on this Mac.
public protocol ProgramKeeper: Sendable {
    func isHere(_ p: BrainChoice.LocalProgram) -> Bool
    @MainActor func open(_ p: BrainChoice.LocalProgram)
    /// Shows its own web page in the browser.
    @MainActor func get(_ p: BrainChoice.LocalProgram)
}

/// Nothing answers at the address of the program.
public struct NotRunning: LocalizedError {
    var name: String
    public init(_ name: String) { self.name = name }
    public var errorDescription: String? { "\(name) is not running. Open \(name) and try again." }
}
