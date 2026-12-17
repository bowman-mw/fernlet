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
    /// Whether the partner said that it is an iPhone: only with ``ending`` finished, and `false` where it didn't say. For whom a
    /// screen names as here. In memory only: the desk keeps it nowhere.
    public var partnerIsPhone = false
}

/// One device's board at work.
public actor HouseholdTodayDesk {
    /// A catch-up under way. The number tells it from an earlier one with the same device, whose last step may
    /// still be waiting for the session, and `line` is what whoever drives it calls it: a word from an earlier line,
    /// however late, is nothing to this one.
    private struct Running {
        let number: Int
        let line: Int
        var talk: HouseholdTodayTalk
        /// What came and was not looked at yet, in the order it came.
        var inbox: [Data] = []
        /// Whether a step is being carried out. What comes meanwhile waits in the inbox for it, so that two
        /// messages are never looked at in the wrong order, nor one before this side has begun.
        var isBusy = true
    }

    /// Catch-ups that may be under way at once: more than a radio keeps open.
    private static let maxTalks = 8
    /// How often a row is drafted again because more people may not have it than when it was drafted.
    private static let maxDrafts = 3

    /// This person, and this device's signing key.
    public nonisolated let me: HouseholdMemberID, device: Data
    /// The board.
    public internal(set) var board: HouseholdTodayBoard
    private let session: HouseholdSession
    private let store: (any HouseholdTodayStoring)?
    private let mayRun: @Sendable () -> Bool
    /// Whether this device says that it is an iPhone, to a partner that is in.
    private let isPhone: Bool
    /// Whom this person blocked, as their blocks zone holds it here: handed to, and taken from, their own other devices.
    private let blocks: (any HouseholdOwnBlocksKeeping)?
    /// Whether another device of this person's own handed over blocks that were taken, since that was last asked.
    private var blocksArrived = false
    private var running: [Data: Running] = [:]
    private var lastNumber = 0
    /// Whether the board has changed since it was last written down.
    private var isUnsaved = false

    /// A desk over a board read from `store` (``HouseholdTodayBoard/stored(in:household:me:device:)``).
    /// `mayRun` is asked before every step and every write, as the session's is: after a wipe or in a decoy
    /// nothing may be written down. `isPhone` is whether this device is an iPhone, which it tells each member's device it
    /// finishes a catch-up with, and nobody else; without it nothing is said.
    /// `blocks` is the person's blocks zone here, which their own other devices are handed and hand over in turn (spec
    /// section 20); without it nothing of who is blocked passes in person.
    public init(board: HouseholdTodayBoard, session: HouseholdSession, store: (any HouseholdTodayStoring)?, isPhone: Bool = false,
                blocks: (any HouseholdOwnBlocksKeeping)? = nil, mayRun: @escaping @Sendable () -> Bool) {
        self.board = board
        me = board.me
        device = board.device
        self.session = session
        self.store = store
        self.isPhone = isPhone
        self.blocks = blocks
        self.mayRun = mayRun
    }

    /// Whether another device of this person's own handed over blocks that were taken since this was last asked: who is
    /// blocked in the household is then brought in line with them.
    public func takeBlocksArrived() -> Bool {
        defer { blocksArrived = false }
        return blocksArrived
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
    /// was verified. Both devices begin, whoever dialled. One under way with that device ends with it, whatever it
    /// waits for.
    ///
    /// `line` is the caller's number for the connection, and comes with every later word about it.
    public func begin(with partner: Data, line: Int = 0, now: Date) async -> HouseholdTodayReply {
        guard mayRun() else { return HouseholdTodayReply(ending: .stopped) }
        guard running[partner] != nil || running.count < Self.maxTalks else { return HouseholdTodayReply(ending: .notAllowed) }
        lastNumber += 1
        let number = lastNumber
        running[partner] = Running(number: number, line: line, talk: HouseholdTodayTalk(partner: partner, isPhone: isPhone))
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
    /// returns at once with nothing. With no catch-up under way with that device on that line, the message is nothing.
    public func receive(_ message: Data, from partner: Data, line: Int = 0, now: Date) async -> HouseholdTodayReply {
        guard let catchUp = running[partner], catchUp.line == line else { return HouseholdTodayReply() }
        guard mayRun() else { return stop(partner, number: catchUp.number) }
        let bytes = catchUp.inbox.reduce(message.count) { $0 + $1.count }
        guard catchUp.inbox.count < HouseholdTodayBounds.maxQueuedMessages, bytes <= HouseholdTodayBounds.maxQueuedBytes else {
            forget(partner)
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
            let ownBlocks = await blocks?.inPersonBlockRows(now: now) ?? []
            let replica = await session.replica
            guard mayRun(), running[partner]?.number == number, let message = running[partner]?.inbox.removeFirst() else {
                reply.ending = stop(partner, number: number).ending
                return
            }
            // The board as it is now, with nothing awaited between reading it and answering by it.
            let side = HouseholdTodaySide(replica: replica, board: board, now: now, ownBlocks: ownBlocks)
            let steps = running[partner]?.talk.receive(message, side) ?? []
            await carryOut(steps, partner, number: number, now: now, reply: &reply)
        }
        if running[partner]?.number == number { running[partner]?.isBusy = false }
    }

    /// The connection `line` is gone, or is to be dropped. What was taken stays, and is written down. Nothing where a
    /// later line with that device is under way.
    public func cut(_ partner: Data, line: Int = 0) {
        guard running[partner]?.line == line else { return }
        forget(partner)
    }

    /// Ends every catch-up.
    public func cutAll() {
        running = [:]
        keepWhatCame()
    }

    private func stop(_ partner: Data, number: Int) -> HouseholdTodayReply {
        if running[partner]?.number == number { forget(partner) }
        return HouseholdTodayReply(ending: .stopped)
    }

    /// A catch-up is over, however it ended.
    private func forget(_ partner: Data) {
        running[partner] = nil
        keepWhatCame()
    }

    /// Writes down the parts that came before a catch-up ended. Whoever cuts one is often a task that was cancelled,
    /// in which nothing may be written, so it is then left to a task of its own, which asks the gate for itself: after
    /// a wipe or in a decoy that says no.
    private func keepWhatCame() {
        guard isUnsaved, !save(), Task.isCancelled else { return }
        Task { self.save() }
    }

    private func side(now: Date) async -> HouseholdTodaySide {
        let ownBlocks = await blocks?.inPersonBlockRows(now: now) ?? []
        let replica = await session.replica
        return HouseholdTodaySide(replica: replica, board: board, now: now, ownBlocks: ownBlocks)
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
                case .keepRows(let wraps, let rows, let isLast):
                    let isTaken = await keepRows(wraps: wraps, rows: rows, partner, number: number, now: now, reply: &reply)
                    // The whole board is one block: it is written once for all the parts of a swap.
                    isWritten = isTaken && (!isLast || save())
                case .keepBlocks(let rows):
                    await keepBlocks(rows, now: now, reply: &reply)
                case .end(let ending):
                    reply.ending = ending
                    if case .finished = ending, let running = running[partner], running.number == number {
                        reply.partnerIsPhone = running.talk.partnerIsPhone
                    }
                }
            }
            if reply.ending != nil {
                if running[partner]?.number == number { forget(partner) }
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

    /// Takes another of this person's own devices' blocks into their blocks zone here. Nothing waits for it: where it could
    /// not be written, the next meeting hands them over again.
    private func keepBlocks(_ rows: [Data], now: Date, reply: inout HouseholdTodayReply) async {
        guard mayRun(), let blocks, await blocks.takeInPerson(rows, now: now) else { return }
        blocksArrived = true
        reply.learnedSomething = true
    }

    /// Takes a part onto the board. Returns `false` where it could not, or the wraps could not be written down.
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
        return true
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

    /// Writes down what an earlier call could not, if there is any. Returns whether nothing is left unwritten.
    public func writeDown() -> Bool { mayRun() && save() }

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

    /// Puts something this person made on the board: a dish or a walk. `value` is a walk's open or over. Returns whether it is
    /// there and written down.
    public func put(_ kind: HouseholdTodayKind, item: HouseholdItemID, body: Data, rank: UInt8 = HouseholdTodayRank.plain,
                    value: UInt8 = 0, keepUntil: Date, now: Date) async throws -> Bool {
        try await write(now: now) { board, hasBlockedSomeone throws(HouseholdTodayError) in
            try board.draft(kind, item: item, body: body, rank: rank, value: value, keepUntil: keepUntil,
                            hasBlockedSomeone: hasBlockedSomeone, now: now)
        }
    }

    /// Puts on the board that this person joined `owner`'s walk (household step 4c). Returns whether it is there and written down.
    public func join(_ owner: HouseholdMemberID, item: HouseholdItemID, keepUntil: Date, now: Date) async throws -> Bool {
        try await write(now: now) { board, _ throws(HouseholdTodayError) in
            try board.draftJoin(owner: owner, item: item, keepUntil: keepUntil, now: now)
        }
    }

    /// Says what became of a dish that is here, whoever cooked it, or of a tub (``HouseholdTodayBoard/draftState(_:owner:item:body:keepUntil:hasBlockedSomeone:now:)``).
    public func say(_ state: HouseholdTodayDishState, owner: HouseholdMemberID, item: HouseholdItemID, body: Data = Data(),
                    keepUntil: Date? = nil, now: Date) async throws -> Bool {
        try await write(now: now) { board, hasBlockedSomeone throws(HouseholdTodayError) in
            try board.draftState(state, owner: owner, item: item, body: body, keepUntil: keepUntil, hasBlockedSomeone: hasBlockedSomeone, now: now)
        }
    }

    /// Drafts a row, has it signed and puts it on the board. Signing takes a moment, and in it the person may block
    /// somebody: a row drafted before that would go out open to all, and `applyBlocks` would not see it, since it is
    /// not here yet. Who is blocked is therefore read again behind the signature, and the row drafted once more where it
    /// says too much.
    private func write(now: Date, _ draft: (inout HouseholdTodayBoard, Bool) throws(HouseholdTodayError) -> HouseholdTodayDraft) async throws -> Bool {
        // R2: each time round but the last the row was too open by one more step of three (HouseholdTodayPassing).
        for _ in 0 ..< Self.maxDrafts {
            guard mayRun() else { return false }
            let hasBlockedSomeone = await !session.replica.blocked.isEmpty
            let drafted = try draft(&board, hasBlockedSomeone)
            if let isKept = try await keep(drafted, now: now) { return isKept }
        }
        return false
    }

    /// Writes this person's live rows again once they have somebody blocked, so that nothing of theirs goes on
    /// through a housemate's phone. Asked after every change of who is blocked, also one read from the person's
    /// other device; where nobody is blocked or every row is already so, it does nothing. Returns whether any
    /// row was written.
    public func applyBlocks(now: Date) async throws -> Bool {
        guard await !session.replica.blocked.isEmpty else { return false }
        var any = false
        for draft in board.draftsAfterBlocking(now: now) {
            if try await keep(draft, now: now) == true { any = true }
        }
        return any
    }

    /// Signs a draft and puts it on the board, if it still says no more than it may. Returns whether it is there and
    /// written down, or `nil` where it has to be drafted again.
    private func keep(_ draft: HouseholdTodayDraft, now: Date) async throws -> Bool? {
        guard mayRun() else { return false }
        let row = try await session.codeIdentity.sign(draft)
        let replica = await session.replica
        // Asked again: the household may have been stopped while the row was signed. From here on nothing is awaited.
        guard mayRun() else { return false }
        if board.isTooOpen(draft, hasBlockedSomeone: !replica.blocked.isEmpty) { return nil }
        guard board.put(row, roster: replica.roster.view, now: now) else { return false }
        isUnsaved = true
        return save()
    }
}
