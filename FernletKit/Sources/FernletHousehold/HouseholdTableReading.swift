// HouseholdTableReading.swift
// FernletHousehold
//
// Makes the table out of the board, the roster and what this person said (household step 3b). Worked out off the main actor,
// from copies of all three, so that every device that holds the same rows shows the same table.
//
// WHEN A DISH IS ON THE TABLE. Its body is here and can be read, it was cooked less than 2 days ago and no more than a day
// ahead of this device's clock, its cook isn't blocked, and the newest word that counts is "table", or there is none
// (`HouseholdTodayBoard.wordsThatCount`: "off" is the cook's alone). Who may say what is asked here, where rows are read, and
// not only where they are written: somebody's app can be changed.

import Foundation

/// What a reading needs beside the rows.
nonisolated struct HouseholdTableAtHand: Sendable {
    /// What stands in for a name Fernlet doesn't show.
    let hiddenName: String
    /// Answers the drawer would not take.
    let unwritten: [HouseholdItemID: Data]
    /// Which day is today.
    let calendar: Calendar
    /// The time.
    let now: Date
    /// The dishes that were read before, by their rows' signatures.
    let known: [Data: HouseholdDishReading?]
}

/// The table, and what the desk keeps of one reading.
nonisolated struct HouseholdTableReading: Sendable {
    /// How far ahead of this device's clock a dish may have been cooked: as far as a row may be dated (`HouseholdBounds`).
    static let aheadSeconds = HouseholdBounds.stampHoldSeconds

    /// What a screen shows.
    private(set) var table = HouseholdTable()
    /// Where each dish stands whose 2 days aren't up, whoever cooked it.
    private(set) var standings: [HouseholdDishKey: HouseholdTableStanding] = [:]
    /// The dishes that were read, by their rows' signatures: a body is made into a recipe once.
    private(set) var known: [Data: HouseholdDishReading?] = [:]
    /// The drawer's rows that are over.
    private(set) var over: [HouseholdItemID] = []

    /// Whether something cooked at `cookedAt` is on the table at `now`, as far as the time goes: to the second.
    static func isInTime(_ cookedAt: Date, now: Date) -> Bool {
        now < cookedAt.addingTimeInterval(HouseholdTableDish.stays) && cookedAt <= now.addingTimeInterval(aheadSeconds)
    }

    /// Nothing read yet.
    init() {}

    /// Reads the table.
    init(board: HouseholdTodayBoard, replica: HouseholdReplica, drawer: HouseholdDrawer?, atHand: HouseholdTableAtHand) {
        let view = replica.roster.view, now = atHand.now
        table.isOn = board.isOn
        table.isIn = replica.status.isIn
        table.othersAreIn = table.isIn && view.currentMembers.contains { $0 != board.me }
        let answers = HouseholdDishAnswers(drawer, unwritten: atHand.unwritten, now: now)
        over = answers.over
        guard table.isIn else { return }
        let mine = view.memberships.filter { $0.member == board.me }.map(\.keys.signing)
        let words = Dictionary(board.wordsThatCount(blocked: replica.blocked, now: now).map { (Self.key($0), $0.header.dishState) },
                               uniquingKeysWith: { first, _ in first })
        var seen: [Seen] = []
        // R2: bounded by the dishes one board holds (HouseholdTodayBounds).
        for row in board.shown(.dish, blocked: replica.blocked, now: now) {
            let key = Self.key(row), isMine = key.owner == board.me
            let read = atHand.known[row.signature] ?? (isMine ? HouseholdDishReading(own: row.body, item: key.item)
                : HouseholdDishReading(theirs: row.body, item: key.item, hiddenName: atHand.hiddenName))
            known[row.signature] = .some(read)
            guard let read, Self.isInTime(read.cookedAt, now: now) else { continue }
            let standing = Self.standing(words[key] ?? nil)
            standings[key] = standing
            seen.append(Seen(dish: HouseholdTableDish(key: key, isMine: isMine, content: read.content, cookedAt: read.cookedAt, yield: read.yield,
                                            said: answers.said(of: key, devices: mine), twice: answers.twice(key, on: board.device)),
                             standing: standing, wasTakenBack: answers.tookItBack(key)))
        }
        sort(seen, today: atHand.calendar.startOfDay(for: now), maySay: drawer != nil)
    }

    /// A dish that was read, where it stands, and whether this person took back all they had added of it.
    private struct Seen {
        let dish: HouseholdTableDish
        let standing: HouseholdTableStanding
        let wasTakenBack: Bool
    }

    private static func key(_ row: HouseholdTodayRow) -> HouseholdDishKey {
        HouseholdDishKey(owner: row.header.owner, item: row.header.item)
    }

    private static func standing(_ word: HouseholdTodayDishState?) -> HouseholdTableStanding {
        switch word {
        case nil, .table: return .on
        case .gone: return .gone
        // In the fridge it is off the table; what is in the fridge is step 4d's.
        case .off, .fridge: return .off
        }
    }

    /// Puts the dishes where a screen shows them. `maySay` is whether an answer can be kept at all: where it can't, nobody is
    /// asked, or they would be asked again and again.
    private mutating func sort(_ seen: [Seen], today: Date, maySay: Bool) {
        let inOrder = seen.sorted { ($0.dish.cookedAt, $0.dish.key) < ($1.dish.cookedAt, $1.dish.key) }
        let on = inOrder.filter { $0.standing == .on }.map(\.dish)
        table.dishes = on.filter { $0.cookedAt >= today } + on.filter { $0.cookedAt < today }
        guard maySay else { return }
        // One that is in the person's days twice waits there too: both devices asked, and by then it is often all eaten.
        // So does one they took back again: what they had of it is still to be said, though nobody asks. A cook's own waits there
        // like anybody's, if they said Not now when it was done; only the others are ever asked.
        table.cleared = inOrder.filter { seen in
            seen.standing == .gone && (seen.dish.said == .nothing || seen.dish.said == .later || seen.dish.twice != nil || seen.wasTakenBack)
        }.map(\.dish)
        table.toAsk = inOrder.filter { !$0.dish.isMine && $0.standing != .off && $0.dish.said == .nothing }.map(\.dish)
    }
}
