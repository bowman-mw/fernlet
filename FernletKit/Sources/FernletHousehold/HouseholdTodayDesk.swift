// HouseholdTodayDesk.swift
// FernletHousehold
//
// Everything one device does with what passes only in person (household step 3a), in one place: it holds the
// board, writes it down, and runs each catch-up's talk against the session and the board. A radio hands it
// the messages it received and sends the ones it is given; it never sees a row.
//
// An actor, so that two catch-ups at once cannot both change the board. While one waits for the session, the
// other goes on, and a message that arrives for the first meanwhile waits its turn.

import Foundation

/// What a radio does next.
public nonisolated struct HouseholdTodayReply: Equatable, Sendable {
    /// Messages to send to the partner, in order.
    public var messages: [Data] = []
    /// How the catch-up ended, once it has: the connection can be dropped when the messages have gone.
    public var ending: HouseholdTodayEnding?
    /// Whether this device now holds something it did not before, a row, a roster statement or a key's wrap: a reason to
    /// tell the other devices nearby.
    public var learnedSomething = false
}

/// One device's board at work.
public actor HouseholdTodayDesk {
    /// A catch-up under way. The number tells it from an earlier one with the same device, whose last step may
    /// still be waiting for the session.
    private struct Running {
        let number: Int
        var talk: HouseholdTodayTalk
        /// What came and was not looked at yet, in the order it came.
        var inbox: [Data] = []
        /// Whether a step is being carried out. What comes meanwhile waits in the inbox for it, so that two
        /// messages are never looked at in the wrong order, nor one before this side has begun.
        var isBusy = true
    }

    /// Catch-ups that may be under way at once: more than a radio keeps open.
    private static let maxTalks = 8

    /// The board.
    public internal(set) var board: HouseholdTodayBoard
    private let session: HouseholdSession
    private let store: (any HouseholdTodayStoring)?
    private let mayRun: @Sendable () -> Bool
    private var running: [Data: Running] = [:]
    private var lastNumber = 0
    /// Whether the board has changed since it was last written down.
    private var isUnsaved = false

    /// A desk over a board read from `store` (``HouseholdTodayBoard/stored(in:household:me:device:)``).
    /// `mayRun` is asked before every step and every write, as the session's is: after a wipe or in a decoy
    /// nothing may be written down.
    public init(board: HouseholdTodayBoard, session: HouseholdSession, store: (any HouseholdTodayStoring)?,
                mayRun: @escaping @Sendable () -> Bool) {
        self.board = board
        self.session = session
        self.store = store
        self.mayRun = mayRun
    }

    // MARK: - Catching up

    /// The devices to look for and to answer, by the roster, the list of who is blocked and the switch as they
    /// are now (``HouseholdTodaySide/partners``), each with whose it is. Nobody while the household may not run.
    public func partners(now: Date) async -> [HouseholdTodayPartner] {
        guard mayRun() else { return [] }
        let side = await side(now: now)
        return mayRun() ? side.partnersAndPeople : []
    }

    /// Begins a catch-up with the device whose signing key is `partner`, over a connection on which that key
    /// was verified. Both devices begin, whoever dialled.
    public func begin(with partner: Data, now: Date) async -> HouseholdTodayReply {
        guard mayRun() else { return HouseholdTodayReply(ending: .stopped) }
        guard running[partner] != nil || running.count < Self.maxTalks else { return HouseholdTodayReply(ending: .notAllowed) }
        lastNumber += 1
        let number = lastNumber
        running[partner] = Running(number: number, talk: HouseholdTodayTalk(partner: partner))
        let side = await side(now: now)
        guard mayRun(), running[partner]?.number == number, let steps = running[partner]?.talk.begin(side) else {
            return stop(partner, number: number)
        }
        var reply = HouseholdTodayReply()
        await carryOut(steps, partner, number: number, now: now, reply: &reply)
        await readInbox(partner, number: number, now: now, reply: &reply)
        return reply
    }

    /// Takes a message from the device whose signing key is `partner`. Messages are handed over in the order
    /// they came; one that comes while an earlier one is worked on is answered by that call, and this one then
    /// returns at once with nothing. With no catch-up under way with that device, the message is nothing.
    public func receive(_ message: Data, from partner: Data, now: Date) async -> HouseholdTodayReply {
        guard let catchUp = running[partner] else { return HouseholdTodayReply() }
        guard mayRun() else { return stop(partner, number: catchUp.number) }
        let bytes = catchUp.inbox.reduce(message.count) { $0 + $1.count }
        guard catchUp.inbox.count < HouseholdTodayBounds.maxQueuedMessages, bytes <= HouseholdTodayBounds.maxQueuedBytes else {
            running[partner] = nil
            return HouseholdTodayReply(ending: .tooMuch)
        }
        running[partner]?.inbox.append(message)
        guard !catchUp.isBusy else { return HouseholdTodayReply() }
        running[partner]?.isBusy = true
        var reply = HouseholdTodayReply()
        await readInbox(partner, number: catchUp.number, now: now, reply: &reply)
        return reply
    }

    /// Looks at what came, one message after another, until nothing is left.
    private func readInbox(_ partner: Data, number: Int, now: Date, reply: inout HouseholdTodayReply) async {
        // R2: bounded by what one talk takes before it ends: its five messages, the rows in at most maxParts.
        for _ in 0 ..< HouseholdTodayBounds.maxParts + 8 {
            guard reply.ending == nil, running[partner]?.number == number, running[partner]?.inbox.isEmpty == false else { break }
            let replica = await session.replica
            guard mayRun(), running[partner]?.number == number, let message = running[partner]?.inbox.removeFirst() else {
                reply.ending = stop(partner, number: number).ending
                return
            }
            // The board as it is now, with nothing awaited between reading it and answering by it.
            let side = HouseholdTodaySide(replica: replica, board: board, now: now)
            let steps = running[partner]?.talk.receive(message, side) ?? []
            await carryOut(steps, partner, number: number, now: now, reply: &reply)
        }
        if running[partner]?.number == number { running[partner]?.isBusy = false }
    }

    /// The connection is gone, or is to be dropped. What was taken stays.
    public func cut(_ partner: Data) {
        running[partner] = nil
    }

    /// Ends every catch-up.
    public func cutAll() {
        running = [:]
    }

    private func stop(_ partner: Data, number: Int) -> HouseholdTodayReply {
        if running[partner]?.number == number { running[partner] = nil }
        return HouseholdTodayReply(ending: .stopped)
    }

    private func side(now: Date) async -> HouseholdTodaySide {
        let replica = await session.replica
        return HouseholdTodaySide(replica: replica, board: board, now: now)
    }

    /// Does what a talk says, until it waits for the partner or is over.
    private func carryOut(_ first: [HouseholdTodayStep], _ partner: Data, number: Int, now: Date,
                          reply: inout HouseholdTodayReply) async {
        var steps = first
        // R2: bounded by what one talk may take (its parts), and the two steps after the last of them.
        for _ in 0 ..< HouseholdTodayBounds.maxParts + 4 {
            var isWritten: Bool?
            for step in steps {
                switch step {
                case .send(let message): reply.messages.append(message)
                case .keepStatements(let rows): isWritten = await keepStatements(rows, now: now, reply: &reply)
                case .keepRows(let wraps, let rows):
                    isWritten = await keepRows(wraps: wraps, rows: rows, partner, number: number, now: now, reply: &reply)
                case .end(let ending): reply.ending = ending
                }
            }
            if reply.ending != nil {
                if running[partner]?.number == number { running[partner] = nil }
                return
            }
            guard let isWritten else { return }
            let side = await side(now: now)
            guard mayRun(), running[partner]?.number == number else {
                reply.ending = stop(partner, number: number).ending
                return
            }
            steps = running[partner]?.talk.kept(written: isWritten, side: side) ?? []
        }
    }

    private func keepStatements(_ rows: [Data], now: Date, reply: inout HouseholdTodayReply) async -> Bool {
        let report = await session.takeInPerson(rows, only: [.roster], now: now)
        if report.rosterGrew { reply.learnedSomething = true }
        guard report.isWritten else { return false }
        // Who may write and hand over has changed with it.
        let view = await session.replica.roster.view
        if board.settle(roster: view, now: now).changed { isUnsaved = true }
        return save()
    }

    private func keepRows(wraps: [Data], rows: [Data], _ partner: Data, number: Int, now: Date,
                          reply: inout HouseholdTodayReply) async -> Bool {
        var wrapsAreWritten = true
        if !wraps.isEmpty {
            let report = await session.takeInPerson(wraps, only: [.keyWrap], now: now)
            wrapsAreWritten = report.isWritten
            if report.rowsTaken > 0 { reply.learnedSomething = true }
        }
        let view = await session.replica.roster.view
        guard wrapsAreWritten, mayRun(), board.isOn, running[partner]?.number == number else { return false }
        // The board asks this roster once more whether both are in, with nothing awaited in between.
        let taken = board.take(rows, from: partner, roster: view, now: now)
        if taken.taken > 0 { reply.learnedSomething = true }
        if taken.changed { isUnsaved = true }
        return save()
    }

    // MARK: - The board

    /// Writes the board down if it changed. Returns whether nothing is left unwritten.
    @discardableResult
    private func save() -> Bool {
        guard isUnsaved else { return true }
        guard mayRun() else { return false }
        guard let store else {
            isUnsaved = false
            return true
        }
        do {
            try store.saveToday(board.persisted)
            isUnsaved = false
            return true
        } catch {
            return false
        }
    }

    /// Drops what is over and holds the board to the roster as it is now: after a refresh that changed the
    /// roster, and when Fernlet comes to the front. Returns whether anything changed.
    @discardableResult
    public func settle(now: Date) async -> Bool {
        guard mayRun() else { return false }
        let view = await session.replica.roster.view
        guard mayRun() else { return false }
        let changed = board.settle(roster: view, now: now).changed
        if changed { isUnsaved = true }
        save()
        return changed
    }

    /// Turns "When you're close" on or off for this device. Rows already here stay until they are over.
    /// Returns whether that is written down.
    @discardableResult
    public func setOn(_ isOn: Bool) -> Bool {
        guard mayRun() else { return false }
        guard board.isOn != isOn else { return true }
        board.isOn = isOn
        if !isOn { cutAll() }
        isUnsaved = true
        return save()
    }

    /// Puts something this person made on the board: a dish or a walk. Returns whether it is there and
    /// written down.
    public func put(_ kind: HouseholdTodayKind, item: HouseholdItemID, body: Data, rank: UInt8 = HouseholdTodayRank.plain,
                    keepUntil: Date, now: Date) async throws -> Bool {
        let replica = await session.replica
        let draft = try board.draft(kind, item: item, body: body, rank: rank, keepUntil: keepUntil,
                                    hasBlockedSomeone: !replica.blocked.isEmpty, now: now)
        return try await keep(draft, now: now)
    }

    /// Says what became of a dish that is here, whoever cooked it.
    public func say(_ state: HouseholdTodayDishState, owner: HouseholdMemberID, item: HouseholdItemID, now: Date) async throws -> Bool {
        let replica = await session.replica
        let draft = try board.draftState(state, owner: owner, item: item, hasBlockedSomeone: !replica.blocked.isEmpty, now: now)
        return try await keep(draft, now: now)
    }

    /// Writes this person's live rows again once they have somebody blocked, so that nothing of theirs goes on
    /// through a housemate's phone. Asked after every change of who is blocked, also one read from the person's
    /// other device; where nobody is blocked or every row is already so, it does nothing. Returns whether any
    /// row was written.
    public func applyBlocks(now: Date) async throws -> Bool {
        guard await !session.replica.blocked.isEmpty else { return false }
        var any = false
        for draft in board.draftsAfterBlocking(now: now) {
            if try await keep(draft, now: now) { any = true }
        }
        return any
    }

    private func keep(_ draft: HouseholdTodayDraft, now: Date) async throws -> Bool {
        guard mayRun() else { return false }
        let row = try await session.codeIdentity.sign(draft)
        let view = await session.replica.roster.view
        // Asked again: the household may have been stopped while the row was signed.
        guard mayRun(), board.put(row, roster: view, now: now) else { return false }
        isUnsaved = true
        return save()
    }
}
