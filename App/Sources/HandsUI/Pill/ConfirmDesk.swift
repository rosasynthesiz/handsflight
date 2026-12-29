import Foundation
import HandsCore

/// Makes sure one question gets one answer, with the right id, and that silence means no.
public struct ConfirmDesk: Sendable {
    public struct Answer: Equatable, Sendable {
        public var yes: Bool
        public var id: UUID
    }
    /// A yes this soon after the card appears was meant for something else.
    public static let settle = 0.35

    public private(set) var question: SessionSnapshot.Question?
    public private(set) var closed: UUID?
    private var shownAt = 0.0

    public init() {}

    public mutating func show(_ q: SessionSnapshot.Question?, now: Double) {
        guard let q, q.id != closed else { question = nil; return }
        if q.id != question?.id || q.text != question?.text { shownAt = now }
        question = q
    }

    /// nil means: send nothing.
    public mutating func answer(_ yes: Bool, to id: UUID, now: Double) -> Answer? {
        guard let q = question, q.id == id else { return nil }
        if yes, now < q.expires, now - shownAt < Self.settle { return nil }
        question = nil
        closed = id
        return Answer(yes: yes && now < q.expires, id: id)
    }

    public mutating func expire(now: Double) -> Answer? {
        guard let q = question, now >= q.expires else { return nil }
        return answer(false, to: q.id, now: now)
    }

    /// The only key that answers a question is Esc, and it says no.
    public static func answer(forKeyCode code: UInt16) -> Bool? { code == 53 ? false : nil }
}
