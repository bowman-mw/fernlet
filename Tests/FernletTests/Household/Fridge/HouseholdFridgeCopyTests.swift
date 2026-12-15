import FernletDomainModel
import Foundation
import Testing
@testable import FernletHousehold

/// Owner 2026-12-15, option B: a dish's row stays its 2 days, and a tub lives on its own small copy, which its "fridge" word carries.
/// The four step 3a rules that were loosened for it, the size limit, and a tub that outlives its dish.
@MainActor
@Suite struct HouseholdFridgeCopyTests {
    private let hour = SimTable.hour, day = SimTable.day

    // MARK: - The four rules

    /// Rule 1: a "fridge" state may carry a body; every other state still says only its value.
    @Test func onlyAFridgeWordCarriesABody() async throws {
        let house = try await SimTable.make(["mike", "rae"]), dish = try await house.cook("mike")
        await house.meetAll()
        let rae = await house.room.desk("rae"), mike = await house.member("mike")
        #expect(try await rae.say(.fridge, owner: mike, item: dish.item, body: Data("copy".utf8), now: house.now))
        for state in [HouseholdTodayDishState.table, .off, .gone] {
            await #expect(throws: HouseholdTodayError.malformed) {
                try await rae.say(state, owner: mike, item: dish.item, body: Data("x".utf8), now: house.now)
            }
        }
    }

    /// The size limit: a "fridge" body larger than a state's limit is refused; one as large is taken.
    @Test func aFridgeWordsBodyHasALimit() async throws {
        let house = try await SimTable.make(["mike", "rae"]), dish = try await house.cook("mike")
        await house.meetAll()
        let rae = await house.room.desk("rae"), mike = await house.member("mike"), limit = HouseholdTodayBounds.maxStateBodyBytes
        #expect(try await rae.say(.fridge, owner: mike, item: dish.item, body: Data(count: limit), now: house.now))
        await #expect(throws: HouseholdTodayError.malformed) {
            try await rae.say(.fridge, owner: mike, item: dish.item, body: Data(count: limit + 1), now: house.now)
        }
        #expect(HouseholdDishBody.maxCopyBytes == limit && limit <= 16 * 1024)
    }

    /// Rule 2: a "fridge" word keeps its own time, to the start of day 5 and a margin, not its dish's 2 days and one more.
    @Test func aFridgeWordKeepsItsOwnTime() async throws {
        let house = try await SimTable.make(["mike", "rae"]), dish = try await house.cook("mike")
        await house.meetAll()
        _ = await house.putAway("rae", dish)
        let word = try #require(await house.rows("rae", .dishState).first { $0.header.item == dish.item })
        let cooked = HouseholdDishBody.wholeSecond(house.now)
        let until = HouseholdTableDesk.tubKeepUntil(cooked, calendar: SimTable.calendar)
        #expect(word.header.keepUntil == UInt64(until.timeIntervalSince1970 * 1_000))
        #expect(word.header.keepUntil > UInt64(cooked.addingTimeInterval(72 * hour).timeIntervalSince1970 * 1_000))
        #expect(!word.body.isEmpty, "it carries the copy")
    }

    /// Rule 3: once the dish's row is gone, Gone, its Undo and Make it anyone's are still said; a dish nobody here knows of isn't.
    @Test func wordsOfATubAreSaidAfterItsDishIsGone() async throws {
        let house = try await SimTable.make(), dish = try await house.cook("mike")
        await house.meetAll()
        _ = await house.putAway("rae", dish)
        await house.meetAll()
        await house.advance(3 * day)
        let rows = await house.rows("sam", .dish)
        #expect(rows.isEmpty && house.tubs("sam") == ["Turkey chili"])
        #expect(await house.desk("sam").tubGone(dish))
        #expect(await house.desk("sam").tubBack(dish))
        await house.meetAll()
        #expect(house.tubs("mike") == ["Turkey chili"] && house.tubs("rae") == ["Turkey chili"])
        let unknown = HouseholdItemID.random(), mike = await house.member("mike")
        await #expect(throws: HouseholdTodayError.noSuchDish) {
            try await house.room.desk("rae").say(.gone, owner: mike, item: unknown, now: house.now)
        }
        #expect(try await house.room.desk("mike").say(.fridge, owner: mike, item: unknown, body: Data("copy".utf8),
                                                             keepUntil: house.now + day, now: house.now),
                "the cook may put a dish of their own in with no row")
    }

    /// Rule 3 keeps its rules: the cook's "off" still beats a later "fridge" after the dish's row is gone, and one pot is one tub.
    @Test func afterTheDishTheRulesStillHold() async throws {
        let house = try await SimTable.make(), dish = try await house.cook("mike")
        await house.meetAll()
        _ = await house.putAway("rae", dish)
        await house.meetAll()
        await house.advance(3 * day)
        #expect(await house.putAway("sam", dish) == .alreadyIn(by: await house.member("rae")))
        #expect(await house.desk("mike").makeMine(dish))
        await house.meetAll()
        #expect(house.tubs("rae").isEmpty && house.tub("mike", dish)?.isPrivate == true)
        #expect(await house.desk("rae").tubBack(dish) == false, "off is not gone")
    }

    /// The block rules follow a tub past its dish's row: Rae put Mike's dish away, its row has gone, and Mike blocks Sam, who never had
    /// it. Mike's phone writes a word of its own as strict as his dish would be now; once Rae has it, she hands Sam nothing of the tub.
    @Test func aTubNeverReachesSomebodyItsCookBlocked() async throws {
        let house = try await SimTable.make(), dish = try await house.cook("mike")
        await house.meet("mike", "rae")
        #expect(await house.putAway("rae", dish) == .inFridge(dish))
        await house.meet("mike", "rae")
        await house.advance(3 * day)
        try await house.room.block("sam", by: "mike")
        await house.meet("mike", "rae")
        #expect(house.tubs("rae") == ["Turkey chili"] && house.tubs("mike") == ["Turkey chili"], "the tub stays for everyone else")
        await house.meet("rae", "sam")
        let word = await house.room.state("sam", "mike", dish.item)
        #expect(word == nil && house.tubs("sam").isEmpty)
        let held = await house.room.held("sam")
        let raes = await house.room.held("rae")
        #expect(held.isDisjoint(with: raes.filter { bytes in (try? HouseholdTodayRow.decode(bytes))?.header.item == dish.item }))
    }

    // MARK: - A tub after its dish

    /// The tub still shows, ages, is eaten and goes, read from its copy: the same recipe lines and foods, no steps.
    @Test func aTubLivesOnItsCopyAfterTheDishIsGone() async throws {
        let house = try await SimTable.make(["mike", "rae"]), dish = try await house.cook("mike", yield: 6)
        await house.meetAll()
        _ = await house.putAway("rae", dish)
        await house.meetAll()
        let before = try #require(house.tub("rae", dish))
        #expect(before.hasRecipe && before.content.recipe.steps?.isEmpty == false)
        await house.advance(48 * hour)
        let rows = await house.rows("rae", .dish)
        let after = try #require(house.tub("rae", dish))
        #expect(rows.isEmpty && !after.hasRecipe && after.age == 2 && after.yield == 6 && after.cookedAt == before.cookedAt)
        #expect(after.name == before.name && after.content.recipe.servings == before.content.recipe.servings)
        #expect(after.content.recipe.ingredients.map(\.quantity) == before.content.recipe.ingredients.map(\.quantity))
        #expect(after.content.foods.map(\.macros) == before.content.foods.map(\.macros), "what Eat logs is the same")
        #expect(after.content.recipe.steps?.isEmpty != false)
        #expect(house.tub("mike", dish)?.hasRecipe == false && house.tub("mike", dish)?.isMine == true)
        await house.have("rae", dish, servings: 2)
        #expect(house.tub("rae", dish)?.said == .had)
        await house.advance(house.toMidnight + 2 * day - 1)
        #expect(house.tub("rae", dish)?.isLastDay == true)
        await house.advance(1)
        #expect(house.tubs("rae").isEmpty && house.tubs("mike").isEmpty)
    }

    /// A Mine tub keeps the dish as it was read, with its recipe, whatever became of the dish's row.
    @Test func aMineTubKeepsItsRecipe() async throws {
        let house = try await SimTable.make(["mike", "rae"]), meal = UUID(), dish = try await house.cook("mike", meal: meal)
        _ = await house.leftovers("mike", meal: meal, mine: true)
        await house.advance(3 * day)
        let tub = try #require(house.tub("mike", dish))
        #expect(tub.isPrivate && tub.hasRecipe && tub.content.recipe.steps?.isEmpty == false)
    }

    /// Leftovers of a meal 3 days old: no row is written (it would be over), and the tub is its copy alone.
    @Test func leftoversPastTwoDaysAreTheCopyAlone() async throws {
        let house = try await SimTable.make(["mike", "rae"]), meal = UUID(), key = house.desk("mike").key(of: meal)
        #expect(await house.leftovers("mike", meal: meal, ago: 3 * day) == .inFridge(key))
        let rows = await house.rows("mike", .dish)
        #expect(rows.isEmpty)
        await house.meet("mike", "rae")
        let tub = try #require(house.tub("rae", key))
        #expect(tub.age == 3 && !tub.hasRecipe && tub.fromMeal)
        #expect(await house.desk("mike").undoLeftovers(key))
        await house.meet("mike", "rae")
        #expect(house.tubs("rae").isEmpty)
    }

    /// The copy: no steps, foods without tags or portions, the same keys otherwise, and read as a copy.
    @Test func theCopyIsSmall() throws {
        let body = try HouseholdDishBody(decoding: DishFixtures.body())
        let copy = try #require(body.tubCopy())
        let text = String(decoding: copy, as: UTF8.self)
        #expect(text.contains(#""copy":true"#) && text.contains(#""steps":[]"#) && text.contains(#""tags":[]"#) && !text.contains("Simmer."))
        #expect(text.contains(#""micronutrients":{"#) && copy.count < 2_048)
        let read = try #require(HouseholdDishReading(theirs: copy, item: DishFixtures.item, hiddenName: ""))
        #expect(read.isCopy && read.yield == 4 && read.content.recipe.name == "Turkey chili")
        #expect(try HouseholdDishBody(decoding: copy).tubCopy() != nil && !(try HouseholdDishBody(decoding: DishFixtures.body()).isCopy))
    }
}
