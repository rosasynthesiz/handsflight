import Foundation

/// How much longer a step may take than on a Mac of one's own. ROOM=3 is for a slow, shared computer.
let room = Double(ProcessInfo.processInfo.environment["ROOM"] ?? "") ?? 1
