// HouseholdTableDesk+Acts.swift
// FernletHousehold
//
// What a person does at the table (household step 3b): putting a dish on and taking it off, saying it's all eaten, and what they
// had of it. The first kind waits until it is written down and says whether it was, since the line on the strip says so; the
// second is noted in its turn and answers nothing.

import FernletFoundation
import Foundation

extension HouseholdTableDesk {
    // MARK: - Dishes

    /// Which dish one of this person's own meals is, whether it was put on or not.
    public func key(of mealID: UUID) -> HouseholdDishKey { HouseholdDishKey(cook: today.me, meal: mealID) }

    /// Where the dish of one of this person's own meals stands, as last read.
    public func standing(of mealID: UUID) -> HouseholdTableStanding { reading.standings[key(of: mealID)] ?? .none }

    /// Puts something this person cooked on the table, once for a meal: asked again it changes nothing, also where the dish was
    /// taken off meanwhile (``putBack(_:)`` brings it back).
    ///
    /// - Parameters:
    ///   - mealID: The id the meal is logged under, or would be. No housemate's device ever sees it.
    ///   - content: The recipe as it was cooked, with every food and every recipe inside it, those that are in the household
    ///     themselves too (`HouseholdRecipeContent.init(gathering:recipes:foods:sharedRecipes:)` with none left out). Its private
    ///     notes are dropped here.
    ///   - cookedAt: When it was finished.
    ///   - yield: How many servings were cooked, where that is known.
    ///   - now: The time.
    public func putOn(mealID: UUID, content: HouseholdRecipeContent, cookedAt: Date, yield: Int?, now: Date) async -> HouseholdTablePut {
        let cookedAt = HouseholdDishBody.wholeSecond(cookedAt), key = key(of: mealID)
        guard !isStopped else { return .notNow }
        guard HouseholdTableReading.isInTime(cookedAt, now: now) else { return .refused }
        await read()
        guard !isStopped, table.isIn, table.othersAreIn else { return .notNow }
        if reading.standings[key] != nil { return await today.writeDown() ? .on(key) : .notNow }
        guard let body = await Self.body(content, key, cookedAt: cookedAt, yield: yield, fromMeal: false) else { return .refused }
        let isOn = await written("put") { try await today.put(.dish, item: key.item, body: body, rank: HouseholdTodayRank.allDone,
                                                              keepUntil: cookedAt.addingTimeInterval(HouseholdTableDish.stays), now: now) }
        return isOn ? .on(key) : .notNow
    }

    /// The bytes of a dish, or `nil` for one that is too large, or that the others could not read.
    static func body(_ content: HouseholdRecipeContent, _ key: HouseholdDishKey, cookedAt: Date, yield: Int?, fromMeal: Bool) async -> Data? {
        await Task.detached(priority: .userInitiated) {
            guard let bytes = try? HouseholdDishBody(content, item: key.item, cookedAt: cookedAt, yield: yield, fromMeal: fromMeal).encoded() else {
                FernletAuditLog.log("household.table.dishRefused", context: ["why": "tooLarge"])
                return nil
            }
            guard HouseholdDishReading(theirs: bytes, item: key.item, hiddenName: "") != nil else {
                FernletAuditLog.log("household.table.dishRefused", context: ["why": "notReadable"])
                return nil
            }
            return bytes
        }.value
    }

    /// Takes a dish of this person's own off: it shouldn't have been there. It goes for everyone, and nobody is asked about it
    /// any more. Nobody else can. Returns whether that is written down.
    public func takeOff(_ key: HouseholdDishKey) async -> Bool {
        guard key.owner == today.me else { return false }
        return await become(.off, key, from: [.on, .gone], isAlready: .off)
    }

    /// Says that a dish is all eaten: anybody may. Returns whether that is written down.
    public func allEaten(_ key: HouseholdDishKey) async -> Bool { await become(.gone, key, from: [.on], isAlready: .gone) }

    /// Puts a dish back on the table: Undo after Take off or All eaten, or Put on the table again. What the cook took off only
    /// the cook brings back. Returns whether that is written down.
    public func putBack(_ key: HouseholdDishKey) async -> Bool {
        await become(.table, key, from: key.owner == today.me ? [.off, .gone] : [.gone], isAlready: .on)
    }

    /// Says what became of a dish that stands at one of `from`.
    private func become(_ state: HouseholdTodayDishState, _ key: HouseholdDishKey, from: Set<HouseholdTableStanding>,
                        isAlready: HouseholdTableStanding) async -> Bool {
        await read()
        guard !isStopped, let standing = reading.standings[key] else { return false }
        if standing == isAlready { return await today.writeDown() }
        guard from.contains(standing) else { return false }
        let at = now()
        return await written("say") { try await today.say(state, owner: key.owner, item: key.item, now: at) }
    }

    /// Writes on the board, tells the radio and reads the table again. Returns whether it is written down.
    func written(_ what: String, _ write: () async throws -> Bool) async -> Bool {
        var isWritten = false
        do {
            isWritten = try await write()
        } catch {
            // Only what went wrong: never a name.
            FernletAuditLog.log("household.table.notWritten", context: ["act": what, "error": "\(error)"])
        }
        if isWritten { onWrote?() }
        await read()
        return isWritten
    }

    // MARK: - What this person had

    /// Notes what this person said of some dishes, without a meal: Not now on the card for all it asked about, or Done in the
    /// sheet with a dish on None. What they had stays had.
    public func answer(_ keys: [HouseholdDishKey], as answer: HouseholdTableAnswer) {
        guard !keys.isEmpty else { return }
        say(.answer(keys, answer))
    }

    /// Notes a meal this person added from a dish, or the new amount of one they had added. `wasAsked` is whether it answered the
    /// card; not for the cook's own log, nor for Have some on the dish's page.
    public func had(_ key: HouseholdDishKey, meal: HouseholdTableMeal, wasAsked: Bool) { say(.had(key, meal, wasAsked: wasAsked)) }

    /// Notes that a meal is no longer in this person's days: undone or deleted, here, whichever device added it. The answer stays,
    /// so they aren't asked again. Any meal may be named: one that came from no dish is nothing here.
    public func mealUndone(_ id: UUID) { say(.undone(id)) }

    /// Notes another amount of a meal that is in this person's days, whichever device added it. One from no dish is nothing here.
    public func mealAdjusted(_ meal: HouseholdTableMeal) { say(.adjusted(meal)) }

    /// Notes that this person did have a dish twice: it isn't asked again, on any device.
    public func keepBoth(_ key: HouseholdDishKey) { say(.both(key)) }
}
