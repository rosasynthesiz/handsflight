#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation

public enum WireError: LocalizedError, Equatable, Sendable {
    /// The numbers in front of a message are not possible, so nobody knows where the next one begins.
    case badHead
    case badMessage
    case cutShort
    /// The other side could not do it, in a sentence for the person.
    case refused(String)
    /// Another window lies there now. `letters`: how much of a text had gone out by then.
    case moved(letters: Int)
    case noAnswer(String)
    case ended

    public var errorDescription: String? {
        switch self {
        case .refused(let why): why
        case .moved: "The window changed."
        case .noAnswer: "HandsFlight gives no answer. Close it and open it again."
        case .badHead, .badMessage, .cutShort, .ended: "The two parts of HandsFlight lost each other. Close it and open it again."
        }
    }
}

/// The JSON object of a message. What is missing, unknown or of another kind is nil and never an error.
public struct Fields: @unchecked Sendable {
    public var all: [String: Any]
    public init(_ all: [String: Any] = [:]) { self.all = all }

    /// For sending: what is unknown, false or empty is left out.
    public static func filled(_ all: [String: Any?]) -> [String: Any] {
        all.compactMapValues { value in
            switch value {
            case nil, false as Bool: nil
            case let s as String where s.isEmpty: nil
            case let a as [Any] where a.isEmpty: nil
            default: value
            }
        }
    }

    public func string(_ name: String) -> String? { all[name] as? String }
    public func text(_ name: String) -> String { string(name) ?? "" }
    public func number(_ name: String) -> Double? { (all[name] as? NSNumber)?.doubleValue }
    public func int(_ name: String) -> Int? { number(name).flatMap { Int(exactly: $0) } }
    public func isOn(_ name: String) -> Bool { all[name] as? Bool ?? false }
    public func inner(_ name: String) -> Fields? { (all[name] as? [String: Any]).map(Fields.init) }
    public func list(_ name: String) -> [Fields] { (all[name] as? [Any] ?? []).compactMap { ($0 as? [String: Any]).map(Fields.init) } }
    public func strings(_ name: String) -> [String] { (all[name] as? [Any] ?? []).compactMap { $0 as? String } }
    public func numbers(_ name: String) -> [Double]? { Self.numbers(all[name]) }
    public func point(_ name: String) -> CGPoint? { numbers(name).flatMap { $0.count == 2 ? CGPoint(x: $0[0], y: $0[1]) : nil } }
    public func area(_ name: String) -> CGRect? { numbers(name).flatMap(Self.area) }
    public func areas(_ name: String) -> [CGRect]? { (all[name] as? [Any])?.compactMap { Self.numbers($0).flatMap(Self.area) } }

    private static func numbers(_ value: Any?) -> [Double]? {
        guard let list = value as? [Any] else { return nil }
        let n = list.compactMap { ($0 as? NSNumber)?.doubleValue }
        return n.count == list.count && n.allSatisfy(\.isFinite) ? n : nil
    }
    private static func area(_ n: [Double]) -> CGRect? { n.count == 4 && n[2] >= 0 && n[3] >= 0 ? CGRect(x: n[0], y: n[1], width: n[2], height: n[3]) : nil }

    public static func list(_ p: CGPoint) -> [Double] { [tidy(p.x), tidy(p.y)] }
    public static func list(_ r: CGRect) -> [Double]? {
        guard !r.isNull, !r.isInfinite else { return nil }
        return [tidy(r.minX), tidy(r.minY), tidy(r.width), tidy(r.height)]
    }
    /// A hundredth of a pixel is enough, and a number without an end does not fit into JSON.
    private static func tidy(_ x: CGFloat) -> Double { x.isFinite ? (Double(x) * 100).rounded() / 100 : 0 }
}

/// One message: a JSON object, and the bytes of a picture or of sound behind it.
public struct Packet: Sendable {
    static let headLength = 8, maxJSON = 8 << 20, maxBytes = 64 << 20
    public var fields: Fields
    public var bytes: [UInt8]
    public init(_ fields: Fields, bytes: [UInt8] = []) { self.fields = fields; self.bytes = bytes }

    public var kind: String { fields.text("k") }
    /// Set when the other side waits for an answer.
    public var id: Int? { fields.int("id") }

    /// The lengths and the JSON. The bytes are written behind it, so that a picture is not copied once more.
    static func front(_ fields: [String: Any], bytes: Int) throws -> [UInt8] {
        guard JSONSerialization.isValidJSONObject(fields) else { throw WireError.badMessage }
        let json = try JSONSerialization.data(withJSONObject: fields, options: .withoutEscapingSlashes)
        guard json.count <= maxJSON, bytes <= maxBytes else { throw WireError.badHead }
        var out: [UInt8] = []
        out.reserveCapacity(headLength + json.count)
        for n in [json.count, bytes] { for i in 0..<4 { out.append(UInt8(truncatingIfNeeded: n >> (8 * i))) } }
        return out + json
    }

    /// Nil when the other side has closed the pipe between two messages.
    static func next(_ read: (UnsafeMutableRawBufferPointer) -> Int) throws -> Packet? {
        guard let head = try take(headLength, read, mayEnd: true) else { return nil }
        func number(_ at: Int) -> Int { (0..<4).reduce(0) { $0 | Int(head[at + $1]) << (8 * $1) } }
        guard number(0) <= maxJSON, number(4) <= maxBytes else { throw WireError.badHead }
        let json = try take(number(0), read)!, bytes = try take(number(4), read)!
        guard let object = try? JSONSerialization.jsonObject(with: Data(json)) as? [String: Any] else { throw WireError.badMessage }
        return Packet(Fields(object), bytes: bytes)
    }

    /// A pipe gives what is there, often only a part.
    private static func take(_ count: Int, _ read: (UnsafeMutableRawBufferPointer) -> Int, mayEnd: Bool = false) throws -> [UInt8]? {
        var got = 0
        let out = [UInt8](unsafeUninitializedCapacity: count) { buffer, filled in
            while got < count {
                let n = read(UnsafeMutableRawBufferPointer(rebasing: UnsafeMutableRawBufferPointer(buffer)[got..<count]))
                if n <= 0 { break }
                got += n
            }
            filled = got
        }
        if got == count { return out }
        if got == 0, mayEnd { return nil }
        throw WireError.cutShort
    }
}
