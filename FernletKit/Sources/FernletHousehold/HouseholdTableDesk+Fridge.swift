// HouseholdTableDesk+Fridge.swift
// FernletHousehold
//
// What a person does with leftovers (household step 4d): Put away from the table, Leftovers on a meal of their own, Gone, Make it
// anyone's or mine, and the Undo of each. A shared tub is a dish whose newest word is "fridge", on the board; a Mine tub is a row in
// the person's own drawer and NEVER a today row: making one writes, on the board, at most "gone" (it was on the table) or "off"
// (the cook's own tub), and nothing of the tub itself.
//
// WHO MAY SAY WHAT. "fridge" anybody, of a dish on the table or one whose tub was said to be gone (its Undo). "gone" anybody, of a
// dish on the table or in the fridge. "table" again anybody, of a dish they put away (its Undo). "off" the cook alone, and it
// still beats every later word of anybody else's (`HouseholdTodayBoard.wordsThatCount`). ONE POT, ONE TUB: what is in the fridge
// already is never put in again, and whoever tries is told who put it there.

import FernletFoundation
import Foundation

/// What Undo of Leftovers puts back.
nonisolated enum HouseholdFridgeUndo: Sendable {
    /// Leftovers wrote the dish's row: the cook takes it off again.
    case wroteDish
    /// The dish stood here before.
    case was(HouseholdTableStanding)
    /// It became a Mine tub, and said the dish was gone where it was on the table.
    case mine(wroteGone: Bool)
}

extension HouseholdTableDesk {
    /// The most Undos held at once: more than anybody taps in one go.
    static let maxUndos = 64

    /// The fridge as last read.
    public var fridge: HouseholdFridge { reading.fridge }

    // MARK: - Putting in

    /// Put away: a dish on the table becomes a tub in the fridge, for everyone. One that is in already is not put in again
    /// (``HouseholdFridgePut/alreadyIn(by:)``).
    public func putAway(_ key: HouseholdDishKey) async -> HouseholdFridgePut {
        guard !isStopped else { return .notNow }
        await read()
        guard !isStopped, let stand = reading.stands[key] else { return .notNow }
        if stand.standing == .fridge { return alreadyIn(stand) }
        guard stand.isInTime, stand.standing == .on else { return .notNow }
        return await word(.fridge, key) ? .inFridge(key) : .notNow
    }

    /// Undo of Put away: the dish is on the table again. Returns whether that is written down.
    public func undoPutAway(_ key: HouseholdDishKey) async -> Bool {
        await turn(key, to: .table, from: [.fridge], isAlready: .on, onTheTableOnly: true)
    }

    /// Leftovers on a meal in this person's own day. The tub is the dish the meal was a helping of, on any of their devices, or else
    /// the dish they cooked as that meal; where there is no row of that one, this device writes it, as a body that counts less than
    /// one written on All done.
    ///
    /// - Parameters:
    ///   - mealID: The meal's id in the person's day.
    ///   - content: The recipe as it was logged, or a one-line recipe of the meal's name and foods, with every food and recipe in it.
    ///     Read only where the dish has no row here.
    ///   - cookedAt: When the meal was had: the tub's age counts from it, where the dish has no row here.
    ///   - fromMeal: Whether `content` is no recipe of the book's, only the meal: its tub offers no recipe page.
    ///   - mine: A Mine tub, in this person's own fridge only; else Anyone's.
    ///   - now: The time.
    public func leftovers(mealID: UUID, content: HouseholdRecipeContent, cookedAt: Date, fromMeal: Bool, mine: Bool,
                          now: Date) async -> HouseholdFridgePut {
        let cookedAt = HouseholdDishBody.wholeSecond(cookedAt)
        guard !isStopped else { return .notNow }
        await read()
        guard !isStopped, table.isIn else { return .notNow }
        let key = await dish(ofMeal: mealID), stand = reading.stands[key]
        if let stand, stand.standing == .fridge { return alreadyIn(stand) }
        if fridge.tub(key)?.isPrivate == true { return .alreadyIn(by: nil) }
        let made = Made(content: content, cookedAt: cookedAt, fromMeal: fromMeal, now: now)
        return mine ? await keepMine(key, stand, made) : await share(key, stand, made)
    }

    /// Undo of Leftovers: what the dish was is put back, and a Mine tub taken out. Returns whether that is written down.
    public func undoLeftovers(_ key: HouseholdDishKey) async -> Bool {
        guard let undo = fridgeUndo.removeValue(forKey: key) else { return false }
        switch undo {
        case .wroteDish: return await turn(key, to: .off, from: [.fridge], isAlready: .off, onTheTableOnly: false)
        case .was(let standing): return await back(key, to: standing)
        case .mine(let wroteGone):
            guard await takeOutMine(key, keeping: false) else { return false }
            if wroteGone { _ = await turn(key, to: .table, from: [.gone], isAlready: .on, onTheTableOnly: true) }
            return true
        }
    }

    // MARK: - Out again

    /// Gone: a shared tub is gone for everyone; a Mine tub leaves this person's fridge. Returns whether that is written down.
    public func tubGone(_ key: HouseholdDishKey) async -> Bool {
        if fridge.tub(key)?.isPrivate == true { return await takeOutMine(key, keeping: true) }
        return await turn(key, to: .gone, from: [.fridge], isAlready: .gone, onTheTableOnly: false)
    }

    /// Undo of Gone: the tub is in the fridge again. Returns whether that is written down.
    public func tubBack(_ key: HouseholdDishKey) async -> Bool {
        if let body = goneMine[key] {
            goneMine[key] = nil
            return await putMine(key, row: body)
        }
        return await turn(key, to: .fridge, from: [.gone], isAlready: .fridge, onTheTableOnly: false)
    }

    // MARK: - Mine or anyone's, later

    /// Make it anyone's, on a Mine tub that ``HouseholdTub/canShare``: it goes into everybody's fridge. Where this person cooked it
    /// and the dish has no row here any more, the row is written again from the tub first. Returns whether that is written down.
    public func makeAnyones(_ key: HouseholdDishKey) async -> Bool {
        guard let tub = fridge.tub(key), tub.isPrivate, tub.canShare, let drawer,
              let row = await drawer.drawer.visible(.mineTub, item: key.item),
              let dish = HouseholdMineTubBody(decoding: row.body)?.dish else { return false }
        if reading.stands[key] == nil {
            guard key.owner == today.me, await putDish(key, body: dish, cookedAt: tub.cookedAt, now: now()) else { return false }
        }
        guard await turn(key, to: .fridge, from: [.on, .gone, .off], isAlready: .fridge, onTheTableOnly: false) else { return false }
        return await takeOutMine(key, keeping: false)
    }

    /// Make it mine, on a shared tub this person cooked (``HouseholdTub/canKeep``): it is in their own fridge alone, and the cook's
    /// "off" takes it out of everybody else's. Returns whether that is written down.
    public func makeMine(_ key: HouseholdDishKey) async -> Bool {
        guard let tub = fridge.tub(key), !tub.isPrivate, tub.canKeep, let stand = reading.stands[key], stand.standing == .fridge,
              await putMine(key, row: Self.mine(key, dish: stand.body)) else { return false }
        guard await turn(key, to: .off, from: [.fridge], isAlready: .off, onTheTableOnly: false) else {
            _ = await takeOutMine(key, keeping: false)
            return false
        }
        return true
    }

    // MARK: - Pieces

    /// What Leftovers was handed to make a dish of.
    private struct Made {
        let content: HouseholdRecipeContent
        let cookedAt: Date
        let fromMeal: Bool
        let now: Date
    }

    private func alreadyIn(_ stand: HouseholdDishStand) -> HouseholdFridgePut {
        .alreadyIn(by: stand.saidBy == today.me ? nil : stand.saidBy)
    }

    /// The dish a meal of this person's is: a helping of somebody's (or of their own), or else the one they cooked as it.
    private func dish(ofMeal mealID: UUID) async -> HouseholdDishKey {
        guard let drawer else { return key(of: mealID) }
        let answers = HouseholdDishAnswers(await drawer.drawer, unwritten: unwritten, now: now())
        return answers.dish(had: mealID) ?? key(of: mealID)
    }

    /// Leftovers, Anyone's.
    private func share(_ key: HouseholdDishKey, _ stand: HouseholdDishStand?, _ made: Made) async -> HouseholdFridgePut {
        let undo: HouseholdFridgeUndo
        if let stand {
            // Of a dish its cook took off nobody else's word counts.
            guard stand.standing != .off || key.owner == today.me else { return .notNow }
            undo = .was(stand.standing)
        } else {
            guard key.owner == today.me, let body = await body(key, made), await putDish(key, body: body, cookedAt: made.cookedAt, now: made.now)
            else { return .notNow }
            undo = .wroteDish
        }
        guard await word(.fridge, key) else { return .notNow }
        remember(undo, key)
        return .inFridge(key)
    }

    /// Leftovers, Mine: a row in this person's drawer, and on the board only "gone" where the dish is on the table.
    private func keepMine(_ key: HouseholdDishKey, _ stand: HouseholdDishStand?, _ made: Made) async -> HouseholdFridgePut {
        guard drawer != nil else { return .notNow }
        var dish = stand?.body
        if dish == nil { dish = await body(key, made) }
        guard let dish, await putMine(key, row: Self.mine(key, dish: dish)) else { return .notNow }
        var wroteGone = false
        if let stand, stand.isInTime, stand.standing == .on { wroteGone = await word(.gone, key) }
        remember(.mine(wroteGone: wroteGone), key)
        return .inFridge(key)
    }

    /// The body of a dish made from a meal, or `nil` for one past its last day, too large or nobody could read.
    private func body(_ key: HouseholdDishKey, _ made: Made) async -> Data? {
        guard HouseholdFridgeDays.age(of: made.cookedAt, now: made.now, calendar: calendar()) != nil else { return nil }
        return await Self.body(made.content, key, cookedAt: made.cookedAt, yield: nil, fromMeal: made.fromMeal)
    }

    /// Writes the row of a dish of this person's own, as one that counts less than All done's.
    private func putDish(_ key: HouseholdDishKey, body: Data, cookedAt: Date, now: Date) async -> Bool {
        guard key.owner == today.me, HouseholdDishReading(theirs: body, item: key.item, hiddenName: "") != nil else { return false }
        return await written("leftovers") {
            try await today.put(.dish, item: key.item, body: body, rank: HouseholdTodayRank.loggedMeal,
                                keepUntil: cookedAt.addingTimeInterval(HouseholdTub.rowKeeps), now: now)
        }
    }

    /// The row of a Mine tub of a dish's body; `nil` for one the drawer won't take.
    private static func mine(_ key: HouseholdDishKey, dish: Data) -> Data? {
        HouseholdMineTubBody(owner: key.owner, dish: dish)?.encoded()
    }

    /// Puts a Mine tub's row into the drawer.
    private func putMine(_ key: HouseholdDishKey, row body: Data?) async -> Bool {
        guard let drawer, !isStopped, let body else { return false }
        do {
            try await drawer.put(.mineTub, item: key.item, body: body, now: now())
        } catch {
            FernletAuditLog.log("household.fridge.mineNotWritten", context: ["error": "\(error)"])
            return false
        }
        drawerWritten()
        await read()
        return true
    }

    /// Takes a Mine tub out of the drawer; `keeping` holds its body for Undo of Gone.
    private func takeOutMine(_ key: HouseholdDishKey, keeping: Bool) async -> Bool {
        guard let drawer, !isStopped, let row = await drawer.drawer.visible(.mineTub, item: key.item) else { return false }
        do {
            try await drawer.remove(.mineTub, item: key.item, now: now())
        } catch {
            FernletAuditLog.log("household.fridge.mineNotRemoved", context: ["error": "\(error)"])
            return false
        }
        if keeping {
            if goneMine.count >= Self.maxUndos { goneMine = [:] }
            goneMine[key] = row.body
        }
        drawerWritten()
        await read()
        return true
    }

    /// Puts back the word that stood before Leftovers.
    private func back(_ key: HouseholdDishKey, to standing: HouseholdTableStanding) async -> Bool {
        switch standing {
        case .on: return await turn(key, to: .table, from: [.fridge], isAlready: .on, onTheTableOnly: false)
        case .gone: return await turn(key, to: .gone, from: [.fridge], isAlready: .gone, onTheTableOnly: false)
        case .off: return await turn(key, to: .off, from: [.fridge], isAlready: .off, onTheTableOnly: false)
        case .none, .fridge: return false
        }
    }

    private func remember(_ undo: HouseholdFridgeUndo, _ key: HouseholdDishKey) {
        if fridgeUndo.count >= Self.maxUndos { fridgeUndo = [:] }
        fridgeUndo[key] = undo
    }

    /// Says what became of a dish that stands at one of `from`, on the table or in reach of the fridge.
    private func turn(_ key: HouseholdDishKey, to state: HouseholdTodayDishState, from: Set<HouseholdTableStanding>,
                      isAlready: HouseholdTableStanding, onTheTableOnly: Bool) async -> Bool {
        await read()
        guard !isStopped, let stand = reading.stands[key], stand.isInTime || !onTheTableOnly else { return false }
        if stand.standing == isAlready { return await today.writeDown() }
        guard from.contains(stand.standing), state != .off || key.owner == today.me else { return false }
        return await word(state, key)
    }

    /// Writes a word about a dish on the board.
    private func word(_ state: HouseholdTodayDishState, _ key: HouseholdDishKey) async -> Bool {
        let at = now()
        return await written("fridge") { try await today.say(state, owner: key.owner, item: key.item, now: at) }
    }
}
