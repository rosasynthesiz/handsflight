import CoreGraphics

/// Fixed places inside the pill's panel, origin bottom-left. The drawing and the click areas both use these rects.
/// Everything is anchored to the bottom row and the card grows upward, so Stop never moves under the pointer.
public enum PillLayout {
    public static let margin: CGFloat = 48
    public static let wide: CGFloat = 408
    public static let compact = CGSize(width: 88, height: 40)
    public static let row: CGFloat = 52
    public static let radius: CGFloat = 26
    public static let inset: CGFloat = 10
    public static let button: CGFloat = 44
    static let round: CGFloat = 32
    /// The button in the small pill, and the X of a card.
    static let small: CGFloat = 28
    /// Room for four large lines, or eight at reading size.
    static let question: CGFloat = Type.body.line * 8
    public static let panel = CGSize(width: wide + margin * 2, height: tallest + margin * 2)
    /// Tallest the card can get.
    public static let tallest: CGFloat = QuestionText.top + question + QuestionText.bottom + button + row + Type.body.line

    static let rowCentre = margin + row / 2
    private static let left = margin, right = margin + wide

    public static func rect(_ c: PillControl, in s: PillState) -> CGRect {
        func disc(_ x: CGFloat, _ y: CGFloat = rowCentre, _ side: CGFloat = round) -> CGRect {
            CGRect(x: x - side / 2, y: y - side / 2, width: side, height: side)
        }
        let half = (wide - inset * 2 - 8) / 2, corner = (compact.height - small) / 2 + small / 2
        let tiny = CGRect(x: panel.width / 2 - compact.width / 2, y: rowCentre - compact.height / 2, width: compact.width, height: compact.height)
        switch c {
        case .grip:
            return s.isCompact
                ? CGRect(x: tiny.minX, y: tiny.minY, width: compact.width - corner * 2, height: compact.height)
                : CGRect(x: left, y: margin, width: row, height: row)
        case .stop, .start, .type: return s.isCompact ? disc(tiny.maxX - corner, rowCentre, small) : disc(right - row / 2)
        case .resume, .remember: return disc(right - row / 2 - round - 8)
        case .fix: return CGRect(x: left + row, y: rowCentre - round / 2, width: 118, height: round)
        case .close: return disc(right - 12 - small / 2, margin + top(s) - 12 - small / 2, small)
        // No sits above Stop, so a missed Stop can never land on Yes.
        case .yes: return CGRect(x: left + inset, y: margin + rowHeight(s), width: half, height: button)
        case .no: return CGRect(x: right - inset - half, y: margin + rowHeight(s), width: half, height: button)
        }
    }

    /// A button under the words lifts them above the round buttons, and they get the whole width.
    static func lift(_ s: PillState) -> CGFloat { s.controls.contains(.fix) ? round + 8 : 0 }
    /// Room right of the words, for the round buttons.
    static func trailing(_ s: PillState) -> CGFloat { lift(s) > 0 ? 22 : s.controls.contains(.resume) || s.canRemember ? 10 + 2 * (round + 8) : 18 + round + 8 }

    /// Lines of words in the bottom row. A problem is shown whole, because it says what to do.
    static func most(_ s: PillState) -> Int { s.mode == .problem ? 6 : 2 }
    static func lines(_ s: PillState) -> Int { min(allLines(s), most(s)) }
    /// What stands at the end of the row, beside the words.
    private static func beside(_ s: PillState) -> CGFloat {
        s.question != nil ? TimeLeft.width : s.watched ? LiveMark.width : s.receipt.isEmpty ? 0 : ReceiptMark.width(s.receipt)
    }
    static func allLines(_ s: PillState) -> Int { max(Type.body.lines(s.line, width: wide - row - trailing(s) - beside(s), .regular), 1) }
    private static func rowHeight(_ s: PillState) -> CGFloat { row + lift(s) + CGFloat(lines(s) - 1) * Type.body.line }

    /// Upper edge of a card with a note, above the lower edge of the pill.
    private static func top(_ s: PillState) -> CGFloat {
        rowHeight(s) + (s.note.map { NoteText.height($0.text) } ?? 0)
    }

    /// Height the pill can reach in this state, with a second line in the row. It keeps the pill on the screen.
    public static func height(_ s: PillState) -> CGFloat {
        if let q = s.question { return row + Type.body.line + button + QuestionText.height(q.text) }
        return max(row + (s.note.map { NoteText.height($0.text) } ?? 0) + Type.body.line, top(s))
    }
}
