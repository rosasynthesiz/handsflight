#if canImport(AppKit)
import AppKit

public final class SystemClipboard: Clipboard, @unchecked Sendable {
    static let privateTypes = ["org.nspasteboard.TransientType", "org.nspasteboard.ConcealedType"]
    private let board: NSPasteboard

    public init(_ board: NSPasteboard = .general) { self.board = board }

    public var changeCount: Int { board.changeCount }

    public func save() -> [[String: Data]] {
        (board.pasteboardItems ?? []).map { item in
            var out: [String: Data] = [:]
            for type in item.types { out[type.rawValue] = item.data(forType: type) }
            return out
        }
    }

    public func write(_ text: String) -> Int {
        let item = NSPasteboardItem()
        item.setString(text, forType: .string)
        for type in Self.privateTypes { item.setData(Data(), forType: .init(type)) }
        board.clearContents()
        board.writeObjects([item])
        return board.changeCount
    }

    public func restore(_ items: [[String: Data]]) {
        board.clearContents()
        let objects = items.map { saved in
            let item = NSPasteboardItem()
            for (type, data) in saved { item.setData(data, forType: .init(type)) }
            return item
        }
        if !objects.isEmpty { board.writeObjects(objects) }
    }
}
#endif
