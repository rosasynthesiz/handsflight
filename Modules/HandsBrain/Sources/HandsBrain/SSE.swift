import Foundation

/// Server-sent events: returns the data of each complete event.
struct SSEParser {
    private var line: [UInt8] = []
    private var data: [String] = []
    private var afterCR = false

    mutating func feed(_ chunk: Data) -> [String] {
        var events: [String] = []
        for b in chunk {
            if afterCR {
                afterCR = false
                if b == 0x0A { continue }
            }
            guard b == 0x0A || b == 0x0D else { line.append(b); continue }
            afterCR = b == 0x0D
            if line.isEmpty {
                if !data.isEmpty { events.append(data.joined(separator: "\n")); data = [] }
            } else {
                let s = String(decoding: line, as: UTF8.self)
                line.removeAll(keepingCapacity: true)
                if s == "data" { data.append("") }
                else if s.hasPrefix("data:") {
                    var v = s.unicodeScalars.dropFirst(5)
                    if v.first == " " { v = v.dropFirst() }
                    data.append(String(v))
                }
            }
        }
        return events
    }
}
