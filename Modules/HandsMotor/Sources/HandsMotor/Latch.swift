import Foundation

enum Stop: Error {
    case cancelled, stale
    /// Another window was there, and nothing was sent.
    case moved
    /// The same in the middle of a text, after so many UTF-16 units of it.
    case cut(Int)
    case failed(String)
}

/// The one door to the event poster. Checking for halt and posting happen under one lock,
/// so nothing can be posted once halt() has returned.
final class Latch: @unchecked Sendable {
    /// One action's permission to post; void after any halt().
    struct Ticket: Equatable {
        var epoch: Int
        var owner: Int
        /// The only window that may get what presses and writes, where windows have numbers.
        var window: Int?
    }

    private let poster: any EventPoster
    private let lock = NSLock()
    private var halted = false
    private var epoch = 0
    private var owners = 0
    private var stops = 0
    /// What would let go of everything currently held down.
    private var held: [(owner: Int, up: InputEvent)] = []
    /// The actions of which something has arrived, and how many UTF-16 units of their text.
    private var begun: [Int: Int] = [:]

    init(_ poster: any EventPoster) { self.poster = poster }

    func begin(window: Int? = nil) throws -> Ticket {
        lock.lock(); defer { lock.unlock() }
        if halted || Task.isCancelled { throw Stop.cancelled }
        owners += 1
        return Ticket(epoch: epoch, owner: owners, window: window)
    }

    func check(_ ticket: Ticket) throws { try locked(ticket) {} }

    func locked<T>(_ ticket: Ticket, _ body: () throws -> T) throws -> T {
        lock.lock(); defer { lock.unlock() }
        if halted || ticket.epoch != epoch || Task.isCancelled { throw Stop.cancelled }
        return try body()
    }

    func post(_ event: InputEvent, _ ticket: Ticket) throws {
        try locked(ticket) {
            poster.post(event)
            hold(event, ticket)
        }
    }

    /// What presses or writes, for the window of the ticket: all of it, or nothing. The answer is waited for without the lock, so a stop does not wait for it.
    func post(_ events: [InputEvent], _ ticket: Ticket) throws -> @Sendable () async -> Landing {
        try locked(ticket) {
            defer { for e in events { hold(e, ticket) } }
            return poster.post(events, in: ticket.window)
        }
    }

    private func hold(_ event: InputEvent, _ ticket: Ticket) {
        var up = event
        up.flags = []
        switch event.kind {
        case .down(let b, let click): up.kind = .up(b, click: click); held.append((ticket.owner, up))
        case .key(let code, true): up.kind = .key(code: code, down: false); held.append((ticket.owner, up))
        case .text(let s, let code, true): up.kind = .text(s, code: code, down: false); held.append((ticket.owner, up))
        case .drag(let b):
            if let i = held.lastIndex(where: { if case .up(b, _) = $0.up.kind { true } else { false } }) {
                held[i].up.point = event.point
            }
        case .up, .key(_, false), .text(_, _, false):
            if let i = held.lastIndex(where: { $0.up.kind == event.kind }) { held.remove(at: i) }
        case .move, .scroll: break
        }
    }

    func arrived(_ ticket: Ticket, letters: Int) { lock.withLock { begun[ticket.owner, default: 0] += letters } }
    /// The last events never went out, so there is nothing to let go of.
    /// - Returns: how much of the text had arrived before. Nil when nothing at all had.
    func forget(_ ticket: Ticket) -> Int? {
        lock.withLock {
            held.removeAll { $0.owner == ticket.owner }
            return begun[ticket.owner]
        }
    }

    /// Lets go of what one action still holds.
    func release(_ ticket: Ticket) {
        lock.lock(); defer { lock.unlock() }
        for item in held.reversed() where item.owner == ticket.owner { poster.post(item.up) }
        held.removeAll { $0.owner == ticket.owner }
        begun[ticket.owner] = nil
    }

    func halt() {
        lock.lock(); defer { lock.unlock() }
        halted = true
        epoch += 1
        for item in held.reversed() { poster.post(item.up) }
        held = []
        poster.halted()
    }

    func resume() {
        lock.lock(); defer { lock.unlock() }
        halted = false
        poster.resumed(stops: stops)
    }

    /// Counted only after halt(): a resume that crossed the stop carries the old number, and the other side does not obey it.
    func countStop() {
        lock.lock(); defer { lock.unlock() }
        stops += 1
        // Resumed since that halt, so by somebody who knew of the stop. Say it again with the right number.
        if !halted { poster.resumed(stops: stops) }
    }
}
