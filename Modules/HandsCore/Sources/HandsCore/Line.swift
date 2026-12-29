import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// A line to a server that stays open. Whole messages of text go both ways.
public protocol TextLine: Sendable {
    /// Comes back when the message was handed over.
    func send(_ text: String) async throws
    /// What the server says, in its order. Ends when either side closes the line, and throws when it is lost. For one reader.
    var incoming: AsyncThrowingStream<String, Error> { get }
    func close()
}

public enum LineError: Error, Equatable, Sendable {
    /// The server answered with this status and did not open a line.
    case refused(Int)
    /// The server ended an open line with this code, and maybe a few words of its own.
    case ended(Int, String)

    /// 1000 and 1001 are goodbyes. 1005 says that there was no code.
    init?(code: Int, _ why: String) {
        guard ![0, 1000, 1001, 1005].contains(code) else { return nil }
        self = .ended(code, why)
    }
}

public enum Line {
    /// Comes back when the line is open. Redirects are never followed, so the key stays with the address that the person has chosen.
    /// - Parameter within: seconds.
    public static func open(_ request: URLRequest, within: Double = 10) async throws -> any TextLine {
        #if os(Windows)
        let line = WindowsLine(request)
        #else
        let line = FoundationLine(request)
        #endif
        let clock = Task { try await Task.sleep(for: .seconds(within)); line.giveUp() }
        defer { clock.cancel() }
        return try await withTaskCancellationHandler {
            do { try await line.open() } catch { line.close(); try Task.checkCancellation(); throw error }
            return line
        } onCancel: { line.close() }
    }

    /// The largest message that is taken in.
    static let largest = 16 << 20
}

/// Whether a line is open yet, for the one who waits for it. Any thread may tell, and only the first word counts.
final class Opening: @unchecked Sendable {
    private let lock = NSLock()
    private var result: Result<Void, Error>?, waiter: CheckedContinuation<Void, Error>?

    /// False when it was told before.
    @discardableResult func tell(_ r: Result<Void, Error>) -> Bool {
        let (isFirst, w) = lock.withLock {
            guard result == nil else { return (false, CheckedContinuation<Void, Error>?.none) }
            result = r
            defer { waiter = nil }
            return (true, waiter)
        }
        w?.resume(with: r)
        return isFirst
    }

    func wait() async throws {
        try await withCheckedThrowingContinuation { c in
            let known = lock.withLock { if result == nil { waiter = c }; return result }
            if let known { c.resume(with: known) }
        }
    }
}

#if !os(Windows)
private final class FoundationLine: NSObject, TextLine, URLSessionWebSocketDelegate, @unchecked Sendable {
    let incoming: AsyncThrowingStream<String, Error>
    private let out: AsyncThrowingStream<String, Error>.Continuation
    private let opening = Opening(), request: URLRequest
    private let lock = NSLock()
    // Guarded by `lock`.
    private var session: URLSession?, task: URLSessionWebSocketTask?, isClosed = false

    init(_ request: URLRequest) {
        self.request = request
        (incoming, out) = AsyncThrowingStream<String, Error>.makeStream()
    }

    func open() async throws {
        let s = URLSessionConfiguration.ephemeral
        s.httpShouldSetCookies = false
        s.urlCache = nil
        // Nobody may say anything for a long time. `within` is the limit for the opening.
        s.timeoutIntervalForRequest = 86_400
        let session = URLSession(configuration: s, delegate: self, delegateQueue: nil)
        let task = session.webSocketTask(with: request)
        task.maximumMessageSize = Line.largest
        let isLate = lock.withLock { (self.session, self.task) = (session, task); return isClosed }
        if isLate { session.invalidateAndCancel(); throw CancellationError() }
        task.resume()
        try await opening.wait()
        listen(task)
    }

    private func listen(_ task: URLSessionWebSocketTask) {
        task.receive { [self] result in
            switch result {
            case .success(.string(let s)): out.yield(s); listen(task)
            case .success(.data(let d)): out.yield(String(decoding: d, as: UTF8.self)); listen(task)
            case .success: listen(task)
            // Why it ended comes to the delegate.
            case .failure: break
            }
        }
    }

    func send(_ text: String) async throws {
        guard let task = lock.withLock({ isClosed ? nil : task }) else { throw URLError(.networkConnectionLost) }
        try await task.send(.string(text))
    }

    func giveUp() { if opening.tell(.failure(URLError(.timedOut))) { close() } }

    func close() {
        let (task, session) = lock.withLock { isClosed = true; return (self.task, self.session) }
        opening.tell(.failure(CancellationError()))
        task?.cancel(with: .normalClosure, reason: nil)
        // It lets go of this object when the goodbye was sent.
        session?.finishTasksAndInvalidate()
        out.finish()
    }

    // MARK: what URLSession tells

    func urlSession(_ session: URLSession, webSocketTask: URLSessionWebSocketTask, didOpenWithProtocol protocol: String?) { opening.tell(.success(())) }

    func urlSession(_ session: URLSession, webSocketTask: URLSessionWebSocketTask, didCloseWith code: URLSessionWebSocketTask.CloseCode, reason: Data?) {
        end(LineError(code: code.rawValue, reason.map { String(decoding: $0, as: UTF8.self) } ?? ""))
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        let status = (task.response as? HTTPURLResponse)?.statusCode ?? 101
        opening.tell(.failure(status == 101 ? error ?? URLError(.networkConnectionLost) : LineError.refused(status)))
        end(error)
    }

    private func end(_ error: Error?) {
        let session = lock.withLock { isClosed = true; return self.session }
        if let error { out.finish(throwing: error) } else { out.finish() }
        session?.finishTasksAndInvalidate()
    }
}
#endif
