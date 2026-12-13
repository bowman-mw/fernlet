import FernletDomainModel
import Foundation
import Testing
@testable import FernletHousehold

/// "The label looks different": one's own version of somebody else's product, and what is offered when that one changes. And
/// the one question about a change that came from a device outside the household.
@MainActor
@Suite struct HouseholdFoodVersionsAndQuestionsTests {
    /// Rae's cereal, and Mike's version of it with one gram more protein.
    private func withVersion(shares: Bool? = nil) async throws -> (pantry: SimPantry, original: UUID, version: UUID) {
        let pantry = try await SimPantry.make()
        let original = await pantry.make("rae", PantryFixtures.scanned("Cereal"))
        await pantry.refresh()
        let key = try #require(pantry.row(original)?.key)
        let start = try #require(pantry.desk("mike").version(of: key))
        #expect(start.food.id != original && start.food.macros == Macros(protein: 4, carbs: 28, fat: 3) && start.food.barcode != nil, "everything filled in")
        var mine = start.food
        mine.macros.protein = 5
        await pantry.make("mike", mine, shares: shares, link: start.link)
        await pantry.refresh()
        return (pantry, original, mine.id)
    }

    @Test func aVersionSaysWhatItCameFromAndTheOriginalListsIt() async throws {
        let (pantry, original, version) = try await withVersion()
        for label in ["mike", "rae"] {
            let entry = try #require(await pantry.entry(label, version), "\(label)")
            #expect(entry.versionOf?.name == "Cereal" && entry.versionOf?.addedBy.name == "Rae" && entry.versionOf?.isThere == true)
            #expect(entry.versionOf?.food?.id == original)
            #expect(await pantry.entry(label, original)?.versions == [entry.key].compactMap { $0 })
        }
        // A version of the version points at the same first one.
        let key = try #require(pantry.row(version, "rae")?.key)
        #expect(pantry.desk("rae").version(of: key)?.link.original == pantry.row(original)?.key)
        // The original taken out: the version says so, by the name it had.
        await pantry.put("rae", original, isIn: false)
        await pantry.refresh()
        let entry = try #require(await pantry.entry("mike", version))
        #expect(entry.versionOf?.isThere == false && entry.versionOf?.name == "Cereal")
        await pantry.put("rae", original, isIn: true)
        await pantry.refresh()
        #expect(await pantry.entry("mike", version)?.versionOf?.isThere == true, "and finds it again")
    }

    @Test(arguments: [true, false]) func useItHereTooTakesOnlyWhatTheOriginalChangedAndThePersonDidNot(isShared: Bool) async throws {
        let (pantry, original, version) = try await withVersion(shares: isShared)
        #expect(pantry.desk("mike").offer(ofBook: version) == nil)
        await pantry.save("rae", original) { $0.macros = Macros(protein: 6, carbs: 33, fat: 3); $0.name = "Cereal, new recipe" }
        await pantry.refresh()
        let offer = try #require(await pantry.entry("mike", version)?.originalChanged)
        #expect(offer.changes == [HouseholdFoodChange(field: .name, comesAlong: true), HouseholdFoodChange(field: .protein, comesAlong: false),
                                  HouseholdFoodChange(field: .carbs, comesAlong: true)])
        #expect(offer.was?.macros.protein == 4 && offer.now.macros.protein == 6, "protein went from 4 g to 6 g")
        pantry.takeWords("mike")
        let merged = try #require(pantry.desk("mike").originalForVersion(version))
        #expect(merged.id == version && merged.name == "Cereal, new recipe" && merged.macros == Macros(protein: 5, carbs: 33, fat: 3))
        pantry.book("mike").write(merged)
        pantry.desk("mike").tookOriginal(version)
        await pantry.desk("mike").settled()
        await pantry.refresh()
        #expect(pantry.desk("mike").offer(ofBook: version) == nil)
        #expect(pantry.row(version, "rae")?.shown.macros == (isShared ? Macros(protein: 5, carbs: 33, fat: 3) : nil))
        #expect(pantry.row(original)?.shown.macros.protein == 6, "Rae's stays as it is")
    }

    @Test func keepMineEndsThisOfferAndNotTheNext() async throws {
        let (pantry, original, version) = try await withVersion()
        await pantry.save("rae", original) { $0.macros.carbs = 33 }
        await pantry.refresh()
        #expect(pantry.desk("mike").offer(ofBook: version) != nil)
        pantry.desk("mike").keepMine(version)
        await pantry.desk("mike").settled()
        await pantry.refresh()
        #expect(pantry.desk("mike").offer(ofBook: version) == nil)
        #expect(pantry.row(version)?.shown.macros == Macros(protein: 5, carbs: 28, fat: 3))
        await pantry.save("rae", original) { $0.macros.fat = 8 }
        await pantry.refresh()
        #expect(pantry.desk("mike").offer(ofBook: version)?.changes == [HouseholdFoodChange(field: .fat, comesAlong: true)], "only what changed since")
    }

    /// A version that was taken out of the household is asked about like any of the person's own, and each answer ends it: at
    /// once, after a refresh, after a restart, and once it is shared again.
    @Test(arguments: [true, false]) func eachAnswerEndsTheOfferOnAVersionThatWasTakenOut(keepsMine: Bool) async throws {
        let (pantry, original, version) = try await withVersion()
        await pantry.put("mike", version, isIn: false)
        await pantry.refresh()
        await pantry.save("rae", original) { $0.macros.carbs = 33 }
        await pantry.refresh()
        #expect(pantry.desk("mike").offer(ofBook: version)?.changes == [HouseholdFoodChange(field: .carbs, comesAlong: true)])
        await answer(pantry, version, keepsMine: keepsMine)
        func isOver(_ when: String) { #expect(pantry.desk("mike").offer(ofBook: version) == nil, "\(when)") }
        isOver("at once")
        await pantry.refresh()
        isOver("after a refresh")
        await pantry.open("mike")
        isOver("after a restart")
        await pantry.put("mike", version, isIn: true)
        isOver("on its way in again")
        await pantry.refresh()
        isOver("shared again")
        #expect(pantry.row(version, "rae")?.shown.macros == Macros(protein: 5, carbs: keepsMine ? 28 : 33, fat: 3))
        #expect(await pantry.entry("mike", version)?.versionOf?.isThere == true)
        await pantry.save("rae", original) { $0.macros.fat = 8 }
        await pantry.refresh()
        #expect(pantry.desk("mike").offer(ofBook: version)?.changes == [HouseholdFoodChange(field: .fat, comesAlong: true)], "and the next is asked about")
    }

    /// Answered while offline, and taken out before the answer went up: it is not asked again, here or once it is in again.
    @Test func anAnswerThatHadNotGoneUpOutlivesTheTakingOut() async throws {
        let (pantry, original, version) = try await withVersion()
        await pantry.save("rae", original) { $0.macros.carbs = 33 }
        await pantry.refresh()
        pantry.desk("mike").cameToFront()
        await answer(pantry, version, keepsMine: true)
        await pantry.put("mike", version, isIn: false)
        #expect(pantry.desk("mike").offer(ofBook: version) == nil)
        // Something else goes up with it.
        await pantry.make("mike", PantryFixtures.byHand("Dip"))
        await pantry.refresh()
        #expect(pantry.desk("mike").offer(ofBook: version) == nil)
        await pantry.put("mike", version, isIn: true)
        await pantry.refresh()
        #expect(pantry.desk("mike").offer(ofBook: version) == nil && pantry.row(version, "rae") != nil)
    }

    private func answer(_ pantry: SimPantry, _ version: UUID, keepsMine: Bool) async {
        pantry.takeWords("mike")
        if keepsMine {
            pantry.desk("mike").keepMine(version)
        } else if let merged = pantry.desk("mike").originalForVersion(version) {
            pantry.book("mike").write(merged)
            pantry.desk("mike").tookOriginal(version)
        }
        await pantry.desk("mike").settled()
    }

    /// Numbers belong to their serving: with another serving on either side, one is never taken without the others.
    @Test func numbersNeverComeWithoutTheirServing() {
        let kept = PantryFixtures.scanned("Cereal"), bigger = PantryFixtures.scanned("Cereal", protein: 5, carbs: 35, fat: 4, serving: 50)
        var mine = kept
        mine.macros.protein = 6
        #expect(HouseholdFoodComparison.merged(bigger, into: mine, kept: kept).macros == mine.macros)
        #expect(HouseholdFoodComparison.merged(bigger, into: mine, kept: kept).servingSize == 40)
        #expect(HouseholdFoodComparison.changes(kept: kept, now: bigger, mine: mine).allSatisfy { !$0.comesAlong })
        var renamed = kept
        renamed.name = "My cereal"
        let merged = HouseholdFoodComparison.merged(bigger, into: renamed, kept: kept)
        #expect(merged.name == "My cereal" && merged.servingSize == 50 && merged.macros == bigger.macros)
        // The other way round: theirs is another serving, and the original's one number is for the old one.
        var corrected = kept
        corrected.macros.fat = 1
        #expect(HouseholdFoodComparison.merged(corrected, into: bigger, kept: kept).macros == bigger.macros)
    }

    @Test func tenthsOfAGramComeAlong() {
        func food(_ protein: Double, _ fat: Double) -> FoodItem {
            FoodItem(name: "Bar", servingSize: 40, servingUnit: "g", macros: PreciseMacros(protein: protein, carbs: 20, fat: fat).rounded,
                     micronutrients: Micronutrients(), category: "", source: .manual, tags: [], preciseMacros: PreciseMacros(protein: protein, carbs: 20, fat: fat))
        }
        let merged = HouseholdFoodComparison.merged(food(3.4, 2.2), into: food(5.1, 1), kept: food(4, 1))
        #expect(merged.exactMacros == PreciseMacros(protein: 5.1, carbs: 20, fat: 2.2))
    }

    // MARK: - The question

    /// A change typed on the device outside arrives by sync: it is hers, it is never sent by itself, and after a day and a
    /// refresh she is asked.
    @Test func aChangeFromADeviceOutsideIsAskedAboutAfterADayAndSentOnlyWhenSaidSo() async throws {
        let pantry = try await SimPantry.make()
        let id = await pantry.make("rae", PantryFixtures.scanned("Cereal"))
        await pantry.refresh()
        pantry.sync("rae", to: "out")
        pantry.book("out").ownFoods[0].name = "Typed outside"
        for label in ["rae", "pad"] { pantry.sync("out", to: label) }
        await pantry.refresh()
        #expect(pantry.names() == ["Cereal"] && pantry.shownName("rae", id) == "Typed outside")
        #expect(pantry.desk("rae").questions.isEmpty, "not before a day has passed")
        await pantry.advance(23 * 3_600)
        await pantry.refresh()
        #expect(pantry.desk("rae").questions.isEmpty)
        await pantry.advance(2 * 3_600)
        #expect(pantry.desk("rae").questions.isEmpty, "nor before a refresh has finished")
        await pantry.refresh()
        let question = try #require(await pantry.entry("rae", id)?.question)
        #expect(question.theirs.name == "Cereal" && question.mine.name == "Typed outside")
        #expect(pantry.names() == ["Cereal"], "and nothing went by itself")
        // A save of another food does not take it along; nor does one of this that changes nothing.
        await pantry.make("rae", PantryFixtures.byHand("Dip"))
        await pantry.save("rae", id) { _ in }
        await pantry.refresh()
        #expect(pantry.names() == ["Cereal", "Dip"])
        pantry.desk("rae").shareChange(question)
        await pantry.desk("rae").settled()
        await pantry.refresh()
        #expect(pantry.names() == ["Dip", "Typed outside"])
        #expect(pantry.desk("rae").questions.isEmpty && pantry.desk("pad").questions.isEmpty)
    }

    /// Answered on the phone, it is asked on the iPad no more: the answer is the person's, in their drawer. Another change is
    /// another question, and the answers of a food that is no longer shared go, the recipes' left alone.
    @Test func theAnswerHoldsForThePersonsOtherDevice() async throws {
        let cloud = HouseholdDrawerFakeCloud()
        let drawers = ["rae": try HouseholdDrawerDevice(cloud), "pad": try HouseholdDrawerDevice(cloud)]
        let pantry = try await SimPantry.make()
        for (label, drawer) in drawers { await pantry.open(label, drawer: drawer.session) }
        func refresh() async {
            // As the app: the recipe desk reads the drawer, and then this one is told.
            for label in ["rae", "pad"] { _ = await drawers[label]?.session.refresh(now: pantry.now) }
            await pantry.refresh()
        }
        let id = await pantry.make("rae", PantryFixtures.scanned("Cereal"))
        await refresh()
        func typeOutside(_ name: String) async {
            pantry.sync("rae", to: "out")
            pantry.book("out").ownFoods[0].name = name
            for label in ["rae", "pad"] { pantry.sync("out", to: label) }
            await refresh()
            await pantry.advance(86_400 + 60)
            await refresh()
        }
        await typeOutside("Typed outside")
        #expect(pantry.desk("pad").questions.count == 1)
        let recipes = HouseholdRecipeAnswer.leave.body(for: HouseholdItemID(uuid: UUID()))
        try await drawers["rae"]?.session.put(.answer, item: HouseholdItemID(uuid: UUID()), body: recipes, now: pantry.now)
        await pantry.desk("rae").leaveChange(try #require(pantry.desk("rae").questions.first))
        #expect(pantry.desk("rae").questions.isEmpty)
        await refresh()
        #expect(pantry.desk("pad").questions.isEmpty, "asked once")
        #expect(pantry.names() == ["Cereal"] && pantry.shownName("rae", id) == "Typed outside")
        await pantry.open("rae", drawer: drawers["rae"]?.session)
        await refresh()
        #expect(pantry.desk("rae").questions.isEmpty, "also after a restart")
        await typeOutside("Typed outside again")
        #expect(pantry.desk("rae").questions.count == 1 && pantry.desk("pad").questions.count == 1)
        await pantry.put("rae", id, isIn: false)
        await refresh()
        #expect(await drawers["rae"]?.bodies(.answer) == [String(decoding: recipes, as: UTF8.self)])
    }

    /// One missing from her own foods is never asked about: the household's copy stays.
    @Test func nothingIsAskedAboutAFoodThatIsMissing() async throws {
        let pantry = try await SimPantry.make()
        await pantry.make("rae", PantryFixtures.scanned("Cereal"))
        await pantry.refresh()
        pantry.book("rae").ownFoods = []
        for _ in 0 ..< 3 {
            await pantry.advance(3 * 86_400)
            await pantry.refresh()
        }
        #expect(pantry.names() == ["Cereal"] && pantry.desk("rae").questions.isEmpty)
    }

    /// An older Fernlet of hers wrote her foods back without what it does not know: no change, and nothing to ask.
    @Test func whatAnOlderFernletDropsIsNoChange() async throws {
        let pantry = try await SimPantry.make()
        let id = await pantry.make("rae", PantryFixtures.scanned("Cereal"))
        await pantry.refresh()
        let food = try #require(pantry.book("rae").food(id))
        pantry.book("rae").write(FoodItem(id: id, name: food.name, brandSource: food.brandSource, servingSize: 40, servingUnit: "g", macros: food.macros,
                                          micronutrients: food.micronutrients, category: food.category, source: food.source, tags: food.tags))
        await pantry.refresh()
        await pantry.advance(3 * 86_400)
        await pantry.refresh()
        #expect(pantry.desk("rae").questions.isEmpty)
        #expect(await pantry.entry("rae", id)?.food.barcode != nil, "shown whole")
    }
}
