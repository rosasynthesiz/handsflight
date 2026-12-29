import Foundation
import HandsWire

/// A program that we started, with its standard input and output in our hands.
public final class Child: @unchecked Sendable {
    public let process = Process()
    private let input = Pipe(), output = Pipe()
    private var rest = Data()

    /// - Parameter environment: added to our own.
    public init(_ program: URL, environment: [String: String] = [:]) throws {
        process.executableURL = program
        process.environment = ProcessInfo.processInfo.environment.merging(environment) { $1 }
        process.standardInput = input; process.standardOutput = output
        #if !os(Windows)
        signal(SIGPIPE, SIG_IGN)
        #endif
        try process.run()
    }

    public func read(_ buffer: UnsafeMutableRawBufferPointer) -> Int {
        if rest.isEmpty { rest = output.fileHandleForReading.availableData }
        let n = min(rest.count, buffer.count)
        rest.copyBytes(to: buffer, count: n)
        rest = n == rest.count ? Data() : rest.dropFirst(n)
        return n
    }
    public func write(_ bytes: UnsafeRawBufferPointer) -> Bool { (try? input.fileHandleForWriting.write(contentsOf: bytes)) != nil }
    public func closeInput() { try? input.fileHandleForWriting.close() }
    public var wire: Wire { Wire(read: { [self] in read($0) }, write: { [self] in write($0) }) }

    /// Nil when it still runs after that time.
    public func exitCode(within seconds: Double) async -> Int32? {
        let end = Date(timeIntervalSinceNow: seconds)
        while process.isRunning { if Date() > end { return nil }; try? await Task.sleep(for: .milliseconds(5)) }
        return process.terminationStatus
    }
    /// Only for a program that did not end by itself.
    public func kill() { if process.isRunning { process.terminate() } }

    /// The real program, as it was built together with whoever asks.
    public static func core() -> URL {
        #if os(Windows)
        let name = "hands-core.exe"
        #else
        let name = "hands-core"
        #endif
        let own = URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent().appendingPathComponent(name)
        if FileManager.default.fileExists(atPath: own.path) { return own }
        let build = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent(".build")
        #if DEBUG
        let mode = "debug"
        #else
        let mode = "release"
        #endif
        // The build keeps this as a link to where it put the newest one. Other folders in there can hold an old program.
        let newest = build.appendingPathComponent(mode).appendingPathComponent(name)
        if FileManager.default.fileExists(atPath: newest.path) { return newest }
        let kinds = (try? FileManager.default.contentsOfDirectory(at: build, includingPropertiesForKeys: nil)) ?? []
        return kinds.map { $0.appendingPathComponent(mode).appendingPathComponent(name) }.first { FileManager.default.fileExists(atPath: $0.path) } ?? newest
    }
}
