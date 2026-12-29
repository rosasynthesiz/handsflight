import Foundation
import HandsCore

/// A file of `NAME=value` lines that only this person can read.
public enum KeyFile {
    public struct Unwritable: LocalizedError { public var errorDescription: String? { "The key could not be saved." } }

    /// Puts one key in, in place of an older one with the same name. Other lines stay.
    public static func save(_ key: String, name: String, to file: URL) throws {
        let files = FileManager.default, folder = file.deletingLastPathComponent()
        try files.createDirectory(at: folder, withIntermediateDirectories: true)
        // A file that is there but cannot be read must not be replaced: it may hold other keys.
        let old = files.fileExists(atPath: file.path) ? try String(contentsOf: file, encoding: .utf8) : ""
        var lines = old.split(whereSeparator: \.isNewline).map(String.init).filter { !$0.hasPrefix(name + "=") }
        lines.append("\(name)=\(key)")
        let fresh = folder.appending(path: ".keys-\(UUID().uuidString)")
        guard files.createFile(atPath: fresh.path, contents: Data((lines.joined(separator: "\n") + "\n").utf8), attributes: [.posixPermissions: 0o600]),
              Files.replace(file, with: fresh) else {
            try? files.removeItem(at: fresh)
            throw Unwritable()
        }
    }
}
