import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public enum HTTPPart: Sendable {
    case response(HTTPURLResponse)
    case data(Data)
}

/// A request that is on its way.
public protocol HTTPTask: Sendable { func cancel() }
extension URLSessionDataTask: HTTPTask {}

/// Delivers each request's bytes as they arrive. Redirects are never followed, so the key stays with the configured address.
public final class HTTPReader: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    private let lock = NSLock()
    // Guarded by `lock`.
    private var open: [Int: AsyncThrowingStream<HTTPPart, Error>.Continuation] = [:]

    public static func session(_ configuration: URLSessionConfiguration) -> URLSession {
        URLSession(configuration: configuration, delegate: HTTPReader(), delegateQueue: nil)
    }

    /// Only for a session made here. Ending or cancelling the reading of `parts` cancels the request.
    public static func start(_ request: URLRequest, on session: URLSession)
        -> (parts: AsyncThrowingStream<HTTPPart, Error>, task: any HTTPTask) {
        let (stream, out) = AsyncThrowingStream<HTTPPart, Error>.makeStream()
        #if os(Windows)
        if isPlain(session) {
            let task = WindowsRequest(request, longest: session.configuration.timeoutIntervalForResource, out)
            out.onTermination = { _ in task.cancel() }
            task.start()
            return (stream, task)
        }
        #endif
        let task = session.dataTask(with: request)
        guard let reader = session.delegate as? HTTPReader else { preconditionFailure("not a session of HTTPReader") }
        reader.lock.withLock { reader.open[task.taskIdentifier] = out }
        out.onTermination = { _ in task.cancel() }
        task.resume()
        return (stream, task)
    }

    #if os(Windows)
    /// A test can bring a server that is none, as a protocol of the session. Only Foundation asks that one.
    private static func isPlain(_ session: URLSession) -> Bool {
        session.configuration.protocolClasses?.first.map { ObjectIdentifier($0) } == usual
    }
    private static let usual = URLSessionConfiguration.ephemeral.protocolClasses?.first.map { ObjectIdentifier($0) }
    #endif

    /// The whole answer at once.
    public static func whole(_ request: URLRequest, on session: URLSession) async throws -> (data: Data, status: Int) {
        var data = Data(), status = 0
        for try await part in start(request, on: session).parts {
            switch part {
            case .response(let r): status = r.statusCode
            case .data(let d): data += d
            }
        }
        // Reading ends without an error when the task that reads is cancelled.
        try Task.checkCancellation()
        return (data, status)
    }

    private func out(_ task: URLSessionTask) -> AsyncThrowingStream<HTTPPart, Error>.Continuation? {
        lock.withLock { open[task.taskIdentifier] }
    }

    public func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }

    public func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
                    completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        if let r = response as? HTTPURLResponse { out(dataTask)?.yield(.response(r)) }
        completionHandler(.allow)
    }

    public func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        out(dataTask)?.yield(.data(data))
    }

    public func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        lock.withLock { open.removeValue(forKey: task.taskIdentifier) }?.finish(throwing: error)
    }
}
