// HouseholdTodayWalks.swift
// FernletHousehold
//
// Walks together (household step 4c): a walk somebody is on, that housemates close by may join, over the board of what
// passes only in person. Each phone records its own walk; this only says that one is under way and who joined it.
//
// THE ROWS. A `walk` row: the walker's, written by the device that records the walk, value 1 while others may join and 2
// once it is over (any other value reads as over), kept until 15 minutes after the start. It never goes to another device of
// the walker's own (`HouseholdTodayRoster.mayPass`). A `walk-join` row: the joiner's word that they joined, owner the walker,
// kept 15 minutes, handed out only by the joiner's device and only to a device of the walker's. Both bodies are `{"v":1}`:
// no place, route, distance or kind of walk, nothing but that a person is walking and when it began.

import FernletFoundation
import Foundation

/// The rules of a walk others may join (household step 4c).
public nonisolated enum HouseholdTodayWalk {
    /// A walk's value while others may join it.
    public static let open: UInt8 = 1
    /// A walk's value once it is over, or full. Any value but ``open`` reads as this.
    public static let over: UInt8 = 2
    /// How long after its start a walk may be joined, and how long a join is kept: 15 minutes.
    public static let joinable: TimeInterval = 15 * 60
    /// How many may join one walk: eight walk together at most.
    public static let maxJoiners = 7
    /// The body of a walk and of a join: its version, and nothing else.
    public static let body = Data(#"{"v":1}"#.utf8)
}

/// A walk somebody close by is on, which this person may join.
public nonisolated struct HouseholdWalkOffer: Hashable, Sendable {
    /// The walker.
    public let owner: HouseholdMemberID
    /// The signing key of the walker's device that recorded the walk.
    public let device: Data
    /// Which walk it is.
    public let item: HouseholdItemID
    /// When it began, as its row says, never later than the row was written.
    public let started: Date

    /// Makes an offer.
    public init(owner: HouseholdMemberID, device: Data, item: HouseholdItemID, started: Date) {
        self.owner = owner
        self.device = Data(device)
        self.item = item
        self.started = started
    }
}

extension HouseholdTodayBoard {
    /// The walks this person may join: open, somebody else's, by a device that is in as the walker's, neither by nor of
    /// somebody blocked, and within 15 minutes of when they were written whatever their keep-until says. The earliest first.
    public func walksToJoin(roster view: HouseholdRosterView, blocked: Set<HouseholdMemberID>, now: Date) -> [HouseholdWalkOffer] {
        let roster = HouseholdTodayRoster(view)
        let offers = shown(.walk, blocked: blocked, now: now).compactMap { row -> HouseholdWalkOffer? in
            let header = row.header
            guard header.owner != me, header.value == HouseholdTodayWalk.open, roster.isCurrent(row.device, of: header.owner),
                  now < header.stamp.date.addingTimeInterval(HouseholdTodayWalk.joinable) else { return nil }
            let begun = Self.date(header.keepUntil).addingTimeInterval(-HouseholdTodayWalk.joinable)
            return HouseholdWalkOffer(owner: header.owner, device: row.device, item: header.item, started: min(header.stamp.date, begun))
        }
        return offers.sorted { one, other in
            if one.started != other.started { return one.started < other.started }
            if one.owner != other.owner { return one.owner < other.owner }
            return one.device.lexicographicallyPrecedes(other.device)
        }
    }

    /// Who joined this person's walk `item`: by a device that is in as theirs, not blocked, never this person, each once, in the
    /// order they joined, at most ``HouseholdTodayWalk/maxJoiners``.
    public func joiners(of item: HouseholdItemID, roster view: HouseholdRosterView, blocked: Set<HouseholdMemberID>,
                        now: Date) -> [HouseholdMemberID] {
        let roster = HouseholdTodayRoster(view)
        let rows = shown(.walkJoin, blocked: blocked, now: now).filter {
            $0.header.owner == me && $0.header.item == item && $0.author != me && roster.isCurrent($0.device, of: $0.author)
        }.sorted { ($0.header.stamp, $0.author) < ($1.header.stamp, $1.author) }
        var people: [HouseholdMemberID] = []
        // R2: bounded by the rows held (HouseholdTodayBounds.maxStoredRows).
        for row in rows where !people.contains(row.author) {
            guard people.count < HouseholdTodayWalk.maxJoiners else { break }
            people.append(row.author)
        }
        return people
    }

    /// The walk `item` of `owner`'s, as held here.
    func walk(of owner: HouseholdMemberID, _ item: HouseholdItemID) -> HouseholdTodayRow? {
        held[HouseholdTodayName(household: household, kind: HouseholdRowKind(.walk), owner: owner, item: item, author: owner)]?.row
    }

    /// This person's word that they joined `owner`'s walk `item`, as held here.
    func join(of owner: HouseholdMemberID, _ item: HouseholdItemID) -> HouseholdTodayRow? {
        held[HouseholdTodayName(household: household, kind: HouseholdRowKind(.walkJoin), owner: owner, item: item, author: me)]?.row
    }

    fileprivate static func date(_ milliseconds: UInt64) -> Date {
        Date(timeIntervalSince1970: Double(milliseconds) / 1000)
    }
}

/// Walks together on one device (household step 4c), over the desk of what passes only in person and the household's session.
/// Whether a walk may be offered at all (the switch, catching up in person, the gate) is the app's to say before it asks.
@MainActor
public final class HouseholdTodayWalkDesk {
    /// Called after something was written that passes from device to device: the radio tells those nearby.
    public var onWrote: (@MainActor () -> Void)?
    /// The desk of what passes only in person.
    public let today: HouseholdTodayDesk
    private let session: HouseholdSession
    private var isStopped = false

    /// Makes a desk over an open household's desk of what passes only in person.
    public init(today: HouseholdTodayDesk, session: HouseholdSession) {
        self.today = today
        self.session = session
    }

    /// Stops for good: the household closes here, or this is a decoy. Nothing is written or read from then on.
    public func stop() {
        isStopped = true
        onWrote = nil
    }

    /// Offers this person's walk `item`, begun at `startedAt`, to housemates close by: open until 15 minutes after the start.
    /// Returns whether it is on the board and written down.
    public func offerWalk(_ item: HouseholdItemID, startedAt: Date, now: Date) async -> Bool {
        let keepUntil = min(startedAt, now).addingTimeInterval(HouseholdTodayWalk.joinable)
        return await written("offer") {
            try await today.put(.walk, item: item, body: HouseholdTodayWalk.body, value: HouseholdTodayWalk.open, keepUntil: keepUntil, now: now)
        }
    }

    /// Says that this person's walk `item` is over, or full: nobody is offered it any more. Returns whether that was written; `false`
    /// also where there is no open walk of that item to close.
    public func closeWalk(_ item: HouseholdItemID, now: Date) async -> Bool {
        let board = await today.board
        guard let walk = board.walk(of: board.me, item), walk.author == board.me, walk.device == board.device,
              walk.header.value == HouseholdTodayWalk.open, !walk.header.isExpired(at: now) else { return false }
        let keepUntil = HouseholdTodayBoard.date(walk.header.keepUntil)
        return await written("close") {
            try await today.put(.walk, item: item, body: HouseholdTodayWalk.body, value: HouseholdTodayWalk.over, keepUntil: keepUntil, now: now)
        }
    }

    /// Joins `owner`'s walk `item`, which has to be one ``walksToJoin(now:)`` offers. Once is enough: asked again it writes
    /// nothing. Returns whether the join is on the board and written down.
    public func joinWalk(of owner: HouseholdMemberID, item: HouseholdItemID, now: Date) async -> Bool {
        guard owner != today.me else { return false }
        let offers = await walksToJoin(now: now)
        guard offers.contains(where: { $0.owner == owner && $0.item == item }) else { return false }
        if let joined = await today.board.join(of: owner, item), !joined.header.isExpired(at: now) { return await today.writeDown() }
        return await written("join") {
            try await today.join(owner, item: item, keepUntil: now.addingTimeInterval(HouseholdTodayWalk.joinable), now: now)
        }
    }

    /// The walks this person may join now (``HouseholdTodayBoard/walksToJoin(roster:blocked:now:)``). Who is close by is the radio's.
    public func walksToJoin(now: Date) async -> [HouseholdWalkOffer] {
        guard !isStopped else { return [] }
        let replica = await session.replica
        let board = await today.board
        return isStopped ? [] : board.walksToJoin(roster: replica.roster.view, blocked: replica.blocked, now: now)
    }

    /// Who joined this person's walk `item` (``HouseholdTodayBoard/joiners(of:roster:blocked:now:)``).
    public func joiners(of item: HouseholdItemID, now: Date) async -> [HouseholdMemberID] {
        guard !isStopped else { return [] }
        let replica = await session.replica
        let board = await today.board
        return isStopped ? [] : board.joiners(of: item, roster: replica.roster.view, blocked: replica.blocked, now: now)
    }

    /// Writes on the board and tells the radio. Returns whether it is written down.
    private func written(_ what: String, _ write: () async throws -> Bool) async -> Bool {
        guard !isStopped else { return false }
        var isWritten = false
        do {
            isWritten = try await write()
        } catch {
            // Only what went wrong: never a name.
            FernletAuditLog.log("household.walks.notWritten", context: ["act": what, "error": "\(error)"])
        }
        if isWritten, !isStopped { onWrote?() }
        return isWritten
    }
}
