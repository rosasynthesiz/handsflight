enum TypedText {
    /// Longer than this goes through the pasteboard.
    static let pasteOver = 200
    /// UTF-16 units one keyboard event reliably carries.
    static let chunkUnits = 20

    /// Never splits a grapheme cluster; one that is longer than the limit goes alone.
    static func chunks(_ text: String) -> [String] {
        var out: [String] = []
        var chunk = ""
        for c in text {
            if !chunk.isEmpty, chunk.utf16.count + String(c).utf16.count > chunkUnits {
                out.append(chunk); chunk = ""
            }
            chunk.append(c)
        }
        if !chunk.isEmpty { out.append(chunk) }
        return out
    }

    /// One letter for each keyboard event. Apps that draw their own fields, such as Blender and games, keep only the first
    /// letter of an event: "Apple" sent whole arrives as "A", and "0.9" as "0".
    static func letters(_ text: String) -> [String] { text.unicodeScalars.map { String($0) } }

    /// Line breaks and tabs sent as key events can submit a form or move focus, so such text is pasted.
    static func needsPaste(_ text: String) -> Bool {
        text.count > pasteOver || text.unicodeScalars.contains { $0.properties.generalCategory == .control }
            || text.contains(where: \.isNewline)
    }
}
