// HouseholdTableReading.swift
// FernletHousehold
//
// Makes the table out of the board, the roster and what this person said (household step 3b). Worked out off the main actor,
// from copies of all three, so that every device that holds the same rows shows the same table.
//
// WHEN A DISH IS A TUB (step 4d). Its body is here and can be read, its cook isn't blocked, the newest word that counts is "fridge",
// it was cooked no more than a day ahead of this device's clock, and this device's calendar day now is 0 to 4 days after the one
// it was cooked on. It leaves at the start of day 5, whatever its row's keep-until says. Mine tubs are read from the drawer
// (`HouseholdFridgeReading.swift`).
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

/// Where a dish stands that is on the table or in reach of the fridge, as the acts need it.
nonisolated struct HouseholdDishStand: Sendable {
    /// What became of it.
    let standing: HouseholdTableStanding
    /// Whether its 2 days on the table aren't up.
    let isInTime: Bool
    /// Who said the word that counts, `nil` where there is none.
    let saidBy: HouseholdMemberID?
    /// Its body as it is on the board.
    let body: Data
    /// When it was cooked.
    let cookedAt: Date
}

/// The table and the fridge, and what the desk keeps of one reading.
nonisolated struct HouseholdTableReading: Sendable {
    /// How far ahead of this device's clock a dish may have been cooked: as far as a row may be dated (`HouseholdBounds`).
    static let aheadSeconds = HouseholdBounds.stampHoldSeconds

    /// What a screen shows.
    private(set) var table = HouseholdTable()
    /// What a screen of the fridge shows.
    var fridge = HouseholdFridge()
    /// Where each dish stands whose 2 days aren't up, whoever cooked it.
    private(set) var standings: [HouseholdDishKey: HouseholdTableStanding] = [:]
    /// Where each dish stands whose 2 days aren't up, or that is in reach of the fridge: cooked no more than 4 days ago.
    private(set) var stands: [HouseholdDishKey: HouseholdDishStand] = [:]
    /// The dishes that were read, by their rows' signatures: a body is made into a recipe once.
    private(set) var known: [Data: HouseholdDishReading?] = [:]
    /// The drawer's rows that are over.
    private(set) var over: [HouseholdItemID] = []
    /// The Mine tubs that are past their last day.
    var overTubs: [HouseholdItemID] = []

    /// Whether something cooked at `cookedAt` is on the table at `now`, as far as the time goes: to the second.
    static func isInTime(_ cookedAt: Date, now: Date) -> Bool {
        now < cookedAt.addingTimeInterval(HouseholdTableDish.stays) && cookedAt <= now.addingTimeInterval(aheadSeconds)
    }

    /// Nothing read yet.
    init() {}

    /// Reads the table and the fridge.
    init(board: HouseholdTodayBoard, replica: HouseholdReplica, drawer: HouseholdDrawer?, atHand: HouseholdTableAtHand) {
        let view = replica.roster.view, now = atHand.now
        table.isOn = board.isOn
        table.isIn = replica.status.isIn
        table.othersAreIn = table.isIn && view.currentMembers.contains { $0 != board.me }
        (fridge.isIn, fridge.othersAreIn, fridge.isOn) = (table.isIn, table.othersAreIn, table.isOn)
        let answers = HouseholdDishAnswers(drawer, unwritten: atHand.unwritten, now: now)
        over = answers.over
        guard table.isIn else { return }
        let looking = Looking(me: board.me, devices: view.memberships.filter { $0.member == board.me }.map(\.keys.signing),
                              device: board.device, answers: answers, maySay: drawer != nil, atHand: atHand)
        let words = Dictionary(board.wordsThatCount(blocked: replica.blocked, now: now).map { (Self.key($0), $0) },
                               uniquingKeysWith: { first, _ in first })
        var seen: [Seen] = [], tubs: [HouseholdTub] = []
        let dishes = board.shown(.dish, blocked: replica.blocked, now: now)
        // R2: bounded by the dishes one board holds (HouseholdTodayBounds).
        for row in dishes {
            let key = Self.key(row)
            guard let read = read(row, key, looking) else { continue }
            let word = words[key], standing = Self.standing(word?.header.dishState)
            let isInTime = Self.isInTime(read.cookedAt, now: now), age = HouseholdFridgeDays.age(of: read.cookedAt, now: now, calendar: atHand.calendar)
            guard isInTime || age != nil else { continue }
            stands[key] = HouseholdDishStand(standing: standing, isInTime: isInTime, saidBy: word?.author, body: row.body, cookedAt: read.cookedAt)
            if standing == .fridge, let age { tubs.append(looking.tub(key, read, age: age, isPrivate: false, canShare: false)) }
            guard isInTime else { continue }
            standings[key] = standing
            // Leftovers of a logged meal never are on the table, whatever stands: nobody is asked about them, nor shown them under All
            // eaten, also where the word that was to follow the row could not be written.
            guard row.header.rank != HouseholdTodayRank.loggedMeal else { continue }
            let dish = HouseholdTableDish(key: key, isMine: key.owner == board.me, content: read.content, cookedAt: read.cookedAt, yield: read.yield,
                                          said: answers.said(of: key, devices: looking.devices), twice: answers.twice(key, on: board.device))
            seen.append(Seen(dish: dish, standing: standing, wasTakenBack: answers.tookItBack(key)))
        }
        tubs += readCopies(board, words: words, blocked: replica.blocked, looking, without: Set(dishes.map { Self.key($0) }))
        let mine = readMine(drawer, blocked: replica.blocked, looking, shared: Set(tubs.map(\.key)))
        // What this person keeps as Mine is no longer on their own table: somebody else's Mine says nothing on the board.
        let kept = Set(mine.map(\.key))
        sort(seen.filter { !kept.contains($0.dish.key) }, today: atHand.calendar.startOfDay(for: now), maySay: drawer != nil)
        tubs += mine
        fridge.tubs = tubs.sorted { $0.cookedAt != $1.cookedAt ? $0.cookedAt > $1.cookedAt : $0.key < $1.key }
    }

    /// Reads a dish's body, or takes what was read of the same row before.
    private mutating func read(_ row: HouseholdTodayRow, _ key: HouseholdDishKey, _ looking: Looking) -> HouseholdDishReading? {
        let read = looking.atHand.known[row.signature] ?? (key.owner == looking.me ? HouseholdDishReading(own: row.body, item: key.item)
            : HouseholdDishReading(theirs: row.body, item: key.item, hiddenName: looking.atHand.hiddenName))
        known[row.signature] = .some(read)
        return read
    }

    /// The tubs whose dish's row is gone (2 days after it was cooked), read from the copy a "fridge" state carries (step 4d). They
    /// stand, and can be said Gone of, until the start of day 5.
    private mutating func readCopies(_ board: HouseholdTodayBoard, words: [HouseholdDishKey: HouseholdTodayRow], blocked: Set<HouseholdMemberID>,
                                     _ looking: Looking, without dishes: Set<HouseholdDishKey>) -> [HouseholdTub] {
        let now = looking.atHand.now
        var tubs: [HouseholdTub] = []
        // R2: bounded by the states one board holds (HouseholdTodayBounds.maxStoredRows).
        for (key, word) in words where !dishes.contains(key) {
            guard let copy = board.tubCopy(owner: key.owner, item: key.item, blocked: blocked, now: now), let read = read(copy, key, looking),
                  let age = HouseholdFridgeDays.age(of: read.cookedAt, now: now, calendar: looking.atHand.calendar) else { continue }
            let standing = Self.standing(word.header.dishState)
            stands[key] = HouseholdDishStand(standing: standing, isInTime: false, saidBy: word.author, body: copy.body, cookedAt: read.cookedAt)
            if standing == .fridge { tubs.append(looking.tub(key, read, age: age, isPrivate: false, canShare: false)) }
        }
        return tubs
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
        case .off: return .off
        // In the fridge it is off the table, and a tub (step 4d).
        case .fridge: return .fridge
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
