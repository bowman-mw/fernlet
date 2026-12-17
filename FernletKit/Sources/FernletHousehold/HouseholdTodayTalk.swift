// HouseholdTodayTalk.swift
// FernletHousehold
//
// One catch-up between two devices that met (household step 3a), as one of them sees it: a message in, what
// to do out. It has no clock, no radio and no storage; whoever drives it hands it what this device knows at
// that moment (`HouseholdTodaySide`) and does what it says (`HouseholdTodayStep`).
//
//   1. who         each says which household and which roster statements it holds
//   2. statements  each hands over what the other lacks; somebody who is out, only that they are
//      BOTH READ THE ROSTER AGAIN. Where either is not in, or the roster did not fit, each says `done`, and the
//      talk is over once both have: neither hangs up before its last word has arrived. Nothing else is sent.
//   3. have        each says which key wraps and which rows it holds. Two devices of the same person each send their
//                  `blocks` just before it: whom this person blocked and unblocked, taken in without waiting
//   4. rows        each hands over what the other lacks, the newest first, in parts
//   5. done        each says that what came is written down, and whether it is an iPhone: only here, where both are in
//
// Both send each step and wait for the other's. One may be a step ahead while the other still writes down
// what came, so what arrives meanwhile waits in a short queue. Anything out of turn, too large or malformed
// ends the talk; what was taken before it stays. A swap that is cut loses nothing: the next one compares
// again.

import Foundation

/// A device to look for when devices are near each other, and whose it is.
public nonisolated struct HouseholdTodayPartner: Hashable, Sendable {
    /// Its two public keys.
    public let keys: HouseholdDeviceKeys
    /// The person it is, or was, a device of.
    public let member: HouseholdMemberID
    /// Whether it is another device of this person's own.
    public let isOwn: Bool
    /// Whether it is in. One that went in the last days is handed the roster and nothing else.
    public let isIn: Bool

    /// A device to look for.
    public init(keys: HouseholdDeviceKeys, member: HouseholdMemberID, isOwn: Bool, isIn: Bool) {
        self.keys = keys
        self.member = member
        self.isOwn = isOwn
        self.isIn = isIn
    }
}

/// What a talk has to know at the moment it is asked.
public nonisolated struct HouseholdTodaySide: Sendable {
    /// The household as this device holds it now.
    public let replica: HouseholdReplica
    /// The board as it is now.
    public let board: HouseholdTodayBoard
    /// The time, by this device's clock.
    public let now: Date
    /// The rows of whom this person blocked and unblocked, as their blocks zone holds them here: handed to their own other
    /// devices only.
    public let ownBlocks: [Data]

    /// What this device knows now.
    public init(replica: HouseholdReplica, board: HouseholdTodayBoard, now: Date, ownBlocks: [Data] = []) {
        self.replica = replica
        self.board = board
        self.now = now
        self.ownBlocks = ownBlocks
    }

    /// Whether `partner` is another device of this person's own that is in.
    func isOwnDevice(_ partner: Data) -> Bool {
        partner != replica.device.signing && replica.roster.view.isCurrent(device: partner, of: replica.me)
    }

    /// The rows of ``ownBlocks`` that a `blocks` may carry.
    var ownBlocksToSend: [Data] {
        Array(ownBlocks.filter { $0.count <= HouseholdTodayBounds.maxOwnBlockRowBytes }.prefix(HouseholdTodayBounds.maxOwnBlocks))
    }

    /// The devices to look for and to answer: one's own others, then everybody's that are in, in the order the people
    /// came in (`HouseholdTodayRoster`: nobody can put made-up devices before those of people who were here first),
    /// then, as far as there is room, those that went in the last days, who are told that they are out and nothing
    /// else. While this person is leaving, all of them for that alone. Nobody's who is blocked, and none where this device
    /// may not take part.
    public var partners: [HouseholdDeviceKeys] {
        let view = replica.roster.view
        let today = HouseholdTodayRoster(view)
        let isMine: (HouseholdDeviceKeys) -> Bool = { view.isCurrent(device: $0.signing, of: replica.me) }
        let current = today.devices.filter { reach(with: $0.signing) != .nothing }
        var went: [HouseholdDeviceKeys] = []
        // R2: bounded by the roster's statements (HouseholdBounds.maxRosterStatements).
        for person in today.inOrder(Set(view.memberships.map(\.member))) {
            for time in view.memberships where time.member == person && !view.isCurrent(device: time.keys.signing)
                && !went.contains(time.keys) && reach(with: time.keys.signing) != .nothing { went.append(time.keys) }
        }
        return Array((current.filter(isMine) + current.filter { !isMine($0) } + went).prefix(HouseholdTodayBounds.maxPartners))
    }

    /// ``partners``, each with the person it belongs to: the person it is in for, or else the last it was.
    public var partnersAndPeople: [HouseholdTodayPartner] {
        let memberships = replica.roster.view.memberships
        return partners.compactMap { keys in
            let ofThisDevice = memberships.filter { $0.keys == keys }
            let current = ofThisDevice.filter { $0.endedAt == nil }.map(\.member).min()
            let last = ofThisDevice.max { ($0.endedAt?.date ?? .distantFuture) < ($1.endedAt?.date ?? .distantFuture) }?.member
            guard let member = current ?? last else { return nil }
            return HouseholdTodayPartner(keys: keys, member: member, isOwn: member == replica.me, isIn: current != nil)
        }
    }

    /// How far a talk between two devices may go.
    enum Reach: Int {
        /// Not at all.
        case nothing
        /// One of the two is going, or went in the last days: the roster and nothing else.
        case rosterOnly
        /// Both are in.
        case everything
    }

    /// How far a talk with the device `partner` may go, by the roster as it is now.
    func reach(with partner: Data) -> Reach {
        guard board.isOn, partner != replica.device.signing else { return .nothing }
        let theirs = partnerReach(partner)
        return theirs.rawValue < ownReach.rawValue ? theirs : ownReach
    }

    private var ownReach: Reach {
        switch replica.status {
        case .active, .ownShelfGone, .suspended, .askingToLeave:
            return replica.roster.view.isCurrent(device: replica.device.signing, of: replica.me) ? .everything : .nothing
        case .leaving:
            return goodbye(since: replica.leavingSince)
        case .left(let at):
            // Somebody with no iCloud has left a day after they chose to, and may have met nobody since.
            return goodbye(since: replica.leavingSince ?? at)
        case .takenOut:
            return .nothing
        }
    }

    private func goodbye(since: Date?) -> Reach {
        since.map { now.timeIntervalSince($0) < HouseholdTodayBounds.goodbyeSeconds } == true ? .rosterOnly : .nothing
    }

    private func partnerReach(_ partner: Data) -> Reach {
        let memberships = replica.roster.view.memberships.filter { $0.keys.signing == partner }
        guard !memberships.contains(where: { replica.blocked.contains($0.member) }) else { return .nothing }
        if memberships.contains(where: { $0.endedAt == nil }) { return .everything }
        let went = memberships.compactMap { $0.endedAt?.date }.max()
        return went.map { now.timeIntervalSince($0) < HouseholdTodayBounds.goodbyeSeconds } == true ? .rosterOnly : .nothing
    }
}

/// How a talk came to its end.
public nonisolated enum HouseholdTodayEnding: Equatable, Sendable {
    /// Both have written down what the other handed over. `again`: not everything fit, so another swap should
    /// follow soon.
    case finished(again: Bool)
    /// The roster did not fit into one swap. Another should follow soon; nothing else was sent.
    case moreRoster
    /// One of the two is not in. They told each other so, and nothing else.
    case onlyTheRoster
    /// This device and that one have nothing to say to each other: off, blocked, unknown, or gone too long.
    case notAllowed
    /// It is a device of another household.
    case otherHousehold
    /// Its Fernlet is newer than this one can talk to.
    case newerFernlet
    /// It sent something that was not its turn to send.
    case outOfTurn
    /// It sent something that is no message.
    case malformed
    /// It sent more than a swap may hold.
    case tooMuch
    /// What came could not be written down here.
    case notWritten
    /// The household was stopped, or the connection was cut.
    case stopped

    /// Whether the two have met: what there was to say was said, as far as it fit. Anything else counts as a
    /// failure, after which a longer wait follows.
    public var isMet: Bool {
        switch self {
        case .finished, .moreRoster, .onlyTheRoster: return true
        case .notAllowed, .otherHousehold, .newerFernlet, .outOfTurn, .malformed, .tooMuch, .notWritten, .stopped: return false
        }
    }

    /// Whether another catch-up should follow soon, since not everything fit.
    public var isCutShort: Bool { self == .finished(again: true) || self == .moreRoster }
}

/// What whoever drives a talk does next, in order.
public nonisolated enum HouseholdTodayStep: Equatable, Sendable {
    /// Send this, sealed, to the partner.
    case send(Data)
    /// Take these roster statements in (`HouseholdSession.takeInPerson`), then say so with ``HouseholdTodayTalk/kept(written:side:)``.
    case keepStatements([Data])
    /// Take these key wraps in the same way and these rows onto the board, then say so. With the last part the board
    /// has to be written down first, everything that came before it too: `done` follows.
    case keepRows(wraps: [Data], rows: [Data], isLast: Bool)
    /// Take these rows of whom this person blocked into their blocks zone here. From another device of their own only;
    /// nothing waits for it, and nothing is said of it.
    case keepBlocks([Data])
    /// It is over.
    case end(HouseholdTodayEnding)
}

/// One catch-up, as one of its two devices sees it.
public nonisolated struct HouseholdTodayTalk: Sendable {
    /// Which message of the partner's is awaited, or what is being written down meanwhile.
    private enum Phase: Sendable {
        case notBegun
        case who
        case statements
        /// What came with the statements is being written down.
        case keepingStatements
        case have
        case rows
        case keepingRows(isLast: Bool)
        case done
        /// Nothing more than the roster is said, and this side has said `done`: the partner's is awaited.
        case lastWord(HouseholdTodayEnding)
        case over
    }

    /// The signing key of the one device this talk is with.
    public let partner: Data
    private var phase: Phase = .notBegun
    private var queue: [Data] = []
    /// Whether either side could not send the whole roster.
    private var rosterIsCut = false
    /// Whether either side had more rows than a swap holds.
    private var someLeft = false
    /// Whether the partner, another device of this person's own, has handed over its blocks.
    private var blocksTaken = false
    private var bytesTaken = 0
    private var partsTaken = 0
    private var rowsTaken = 0
    private var wrapsTaken = 0
    /// Whether this device tells a partner that is in that it is an iPhone.
    private let isPhone: Bool
    /// Whether the partner said so, at the end of a whole talk. Its word and no more: for who a screen says is here. Kept here only.
    public private(set) var partnerIsPhone = false

    /// A talk with the device that signs with `partner`. Whoever drives it has made sure that every message
    /// it hands over came from that device. `isPhone` is whether this device is an iPhone; without it none is said.
    public init(partner: Data, isPhone: Bool = false) {
        self.partner = Data(partner)
        self.isPhone = isPhone
    }

    /// Whether the talk is over.
    public var isOver: Bool {
        if case .over = phase { return true }
        return false
    }

    /// Begins: the same on both sides, whoever dialled.
    public mutating func begin(_ side: HouseholdTodaySide) -> [HouseholdTodayStep] {
        guard case .notBegun = phase else { return end(.outOfTurn) }
        guard side.reach(with: partner) != .nothing else { return end(.notAllowed) }
        phase = .who
        let ids = side.replica.statementsToName(to: partner)
        return [.send(HouseholdTodayMessage.who(version: HouseholdTodayMessage.version, reader: HouseholdTodayMessage.reader,
                                                household: side.replica.household,
                                                statements: Array(ids.prefix(HouseholdBounds.maxRosterStatements))).encoded)]
    }

    /// Takes the partner's next message.
    public mutating func receive(_ message: Data, _ side: HouseholdTodaySide) -> [HouseholdTodayStep] {
        switch phase {
        case .over:
            return []
        case .notBegun:
            return end(.outOfTurn)
        case .keepingStatements, .keepingRows:
            let bytes = queue.reduce(message.count) { $0 + $1.count }
            guard queue.count < HouseholdTodayBounds.maxQueuedMessages, bytes <= HouseholdTodayBounds.maxQueuedBytes else {
                return end(.tooMuch)
            }
            queue.append(message)
            return []
        case .who, .statements, .have, .rows, .done, .lastWord:
            return answer(message, side)
        }
    }

    /// Says that what the last step handed over was taken, and whether what had to be is written down. `side` is what this
    /// device knows afterwards.
    public mutating func kept(written: Bool, side: HouseholdTodaySide) -> [HouseholdTodayStep] {
        guard written else { return end(.notWritten) }
        var steps: [HouseholdTodayStep]
        switch phase {
        case .keepingStatements:
            steps = afterTheRoster(side)
        case .keepingRows(let isLast):
            phase = isLast ? .done : .rows
            steps = isLast ? [.send(lastWord(side).encoded)] : []
        case .notBegun, .who, .statements, .have, .rows, .done, .lastWord, .over:
            return isOver ? [] : end(.outOfTurn)
        }
        // R2: bounded by the queue (maxQueuedMessages), which nothing here adds to.
        while !queue.isEmpty, mayAnswer {
            steps += answer(queue.removeFirst(), side)
        }
        return steps
    }

    /// `done` after the rows. Somebody may have gone or been blocked while they were written down: nothing is then said of this
    /// device.
    private func lastWord(_ side: HouseholdTodaySide) -> HouseholdTodayMessage {
        side.reach(with: partner) == .everything ? .doneBetweenMembers(isPhone: isPhone) : .done
    }

    /// Whether the next message can be looked at now.
    private var mayAnswer: Bool {
        switch phase {
        case .who, .statements, .have, .rows, .done, .lastWord: return true
        case .notBegun, .keepingStatements, .keepingRows, .over: return false
        }
    }

    private mutating func end(_ ending: HouseholdTodayEnding) -> [HouseholdTodayStep] {
        phase = .over
        queue = []
        return [.end(ending)]
    }

    // MARK: - Each message in its turn

    private mutating func answer(_ bytes: Data, _ side: HouseholdTodaySide) -> [HouseholdTodayStep] {
        let message: HouseholdTodayMessage
        do {
            message = try HouseholdTodayMessage.decode(bytes)
        } catch {
            return end(error == .overLimit ? .tooMuch : .malformed)
        }
        switch (phase, message) {
        case (.who, .who(_, let reader, let household, let statements)):
            return answerWho(reader: reader, household: household, statements: statements, side)
        case (.statements, .statements(let rows, let more)):
            return takeStatements(rows, more: more, side)
        case (.have, .have(let wraps, let entries)):
            return answerHave(wraps: wraps, entries: entries, side)
        case (.rows, .rows(let wraps, let rows, let place)):
            return takeRows(wraps: wraps, rows: rows, place: place, side)
        case (.done, .done):
            return end(.finished(again: someLeft))
        case (.done, .doneBetweenMembers(let isPhone)):
            partnerIsPhone = isPhone && side.reach(with: partner) == .everything
            return end(.finished(again: someLeft))
        case (.have, .blocks(let rows)):
            return takeBlocks(rows, side)
        case (.lastWord(let ending), .done), (.lastWord(let ending), .doneBetweenMembers), (.lastWord(let ending), .have),
             (.lastWord(let ending), .blocks):
            // Where the partner still takes both for in, its list says the same: it has taken the statements.
            return end(ending)
        case (.have, .done), (.have, .doneBetweenMembers):
            // The partner knows by now that one of the two is not in, and says nothing more.
            return end(.onlyTheRoster)
        default:
            return end(.outOfTurn)
        }
    }

    private mutating func answerWho(reader: UInt16, household: HouseholdID, statements: [HouseholdItemID],
                                    _ side: HouseholdTodaySide) -> [HouseholdTodayStep] {
        guard household == side.replica.household else { return end(.otherHousehold) }
        guard reader <= HouseholdTodayMessage.version else { return end(.newerFernlet) }
        guard side.reach(with: partner) != .nothing else { return end(.notAllowed) }
        let lacked = side.replica.statementsLacked(by: statements, partner: partner)
        rosterIsCut = lacked.more
        phase = .statements
        return [.send(HouseholdTodayMessage.statements(lacked.rows, more: lacked.more).encoded)]
    }

    private mutating func takeStatements(_ rows: [Data], more: Bool, _ side: HouseholdTodaySide) -> [HouseholdTodayStep] {
        if more { rosterIsCut = true }
        guard side.reach(with: partner) != .nothing else { return end(.notAllowed) }
        guard !rows.isEmpty else { return afterTheRoster(side) }
        phase = .keepingStatements
        return [.keepStatements(rows)]
    }

    /// The roster is read again, with what the other side knew in it. From here on both have to be in.
    private mutating func afterTheRoster(_ side: HouseholdTodaySide) -> [HouseholdTodayStep] {
        if rosterIsCut { return sayDone(.moreRoster) }
        if let stop = stopUnlessBothAreIn(side) {
            // A last word to a partner that is out or to whom this side says goodbye, and from a device that has just
            // learned that it is out itself. To somebody blocked meanwhile there is none.
            if case .takenOut = side.replica.status { return sayDone(.onlyTheRoster) }
            return side.reach(with: partner) == .rosterOnly ? sayDone(.onlyTheRoster) : stop
        }
        phase = .have
        let wraps = side.replica.wrapsToPassOn().keys.sorted()
        let entries = side.board.list(for: partner, roster: side.replica.roster.view, now: side.now)
        let have = HouseholdTodayStep.send(HouseholdTodayMessage.have(wraps: wraps, entries: entries).encoded)
        guard side.isOwnDevice(partner) else { return [have] }
        return [.send(HouseholdTodayMessage.blocks(side.ownBlocksToSend).encoded), have]
    }

    /// The partner's blocks, before its `have`: once, from another device of this person's own that is in, and from nobody else.
    private mutating func takeBlocks(_ rows: [Data], _ side: HouseholdTodaySide) -> [HouseholdTodayStep] {
        if let stop = stopUnlessBothAreIn(side) { return stop }
        guard side.isOwnDevice(partner), !blocksTaken else { return end(.outOfTurn) }
        blocksTaken = true
        return rows.isEmpty ? [] : [.keepBlocks(rows)]
    }

    /// The last word where nothing but the roster is said: what came of it is written down here.
    private mutating func sayDone(_ ending: HouseholdTodayEnding) -> [HouseholdTodayStep] {
        phase = .lastWord(ending)
        return [.send(HouseholdTodayMessage.done.encoded)]
    }

    /// Asked again before anything is sent or taken after the lists: either may have gone meanwhile.
    private mutating func stopUnlessBothAreIn(_ side: HouseholdTodaySide) -> [HouseholdTodayStep]? {
        switch side.reach(with: partner) {
        case .everything: return nil
        case .rosterOnly: return end(.onlyTheRoster)
        // A device that has just learned that it is out itself ends here too.
        case .nothing: return end(side.board.isOn ? .onlyTheRoster : .notAllowed)
        }
    }

    private mutating func answerHave(wraps: [HouseholdItemID], entries: [HouseholdTodayEntry],
                                     _ side: HouseholdTodaySide) -> [HouseholdTodayStep] {
        if let stop = stopUnlessBothAreIn(side) { return stop }
        let listed = Set(wraps)
        let passedOn = side.replica.wrapsToPassOn()
        let lackedWraps = passedOn.keys.sorted().filter { !listed.contains($0) }.compactMap { passedOn[$0] }
        let left = HouseholdTodayBounds.maxSwapBytes - lackedWraps.reduce(0) { $0 + $1.count }
        let (rows, leftSome) = side.board.rows(lackedBy: entries, partner: partner, roster: side.replica.roster.view,
                                               byteLimit: max(0, left), now: side.now)
        someLeft = leftSome
        phase = .rows
        return HouseholdTodayMessage.parts(wraps: lackedWraps, rows: rows.map(\.bytes), leftSome: leftSome)
            .map { .send($0.encoded) }
    }

    private mutating func takeRows(wraps: [Data], rows: [Data], place: HouseholdTodayMessage.Place,
                                   _ side: HouseholdTodaySide) -> [HouseholdTodayStep] {
        if let stop = stopUnlessBothAreIn(side) { return stop }
        partsTaken += 1
        bytesTaken += (wraps + rows).reduce(0) { $0 + $1.count }
        wrapsTaken += wraps.count
        rowsTaken += rows.count
        guard partsTaken <= HouseholdTodayBounds.maxParts, bytesTaken <= HouseholdTodayBounds.maxSwapBytes,
              wrapsTaken <= HouseholdTodayBounds.maxWraps, rowsTaken <= HouseholdTodayBounds.maxEntries else {
            return end(.tooMuch)
        }
        if place == .lastAndSomeLeft { someLeft = true }
        let isLast = place != .moreParts
        phase = .keepingRows(isLast: isLast)
        return [.keepRows(wraps: wraps, rows: rows, isLast: isLast)]
    }
}
