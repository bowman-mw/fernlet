import FernletDomainModel
import Foundation
import Testing
@testable import FernletHousehold

/// Household step 2d: what the second review of the rules found (12 December 2026), each by the test that showed it. All of
/// it is one question, which copy of a recipe stands: `HouseholdRecipeMerge` answers it for every one of these.
@MainActor
@Suite struct HouseholdSecondReviewTests {
    private let flour = KitchenFixtures.food("Flour")

    private func shared() async throws -> (SimKitchen, UUID) {
        let k = try await SimKitchen.make()
        let bread = KitchenFixtures.recipe("Bread", [flour], steps: ["Old step."])
        await k.make("rae", bread, foods: [flour]); await k.refresh()
        k.sync("rae", to: "pad"); await k.refresh()
        return (k, bread.id)
    }

    /// steps changed on the person's device outside the household (or while no act could be noted), then ANY save here.
    @Test func stepsChangedOutsideSurviveAnUnrelatedSave() async throws {
        let (k, id) = try await shared()
        k.sync("rae", to: "out")
        var edited = try #require(k.book("out").ownRecipe(id))
        edited.steps = [RecipeStep(text: "New step from the other device.")]
        edited.makes = RecipeYield(quantity: 9, unit: "cup")
        k.book("out").write(edited)
        k.sync("out", to: "rae"); await k.refresh()
        await k.advance(2 * 86_400); await k.refresh()
        #expect(k.desk("rae").questions.count == 1, "nobody is asked")
        #expect(k.desk("rae").resolver?.recipe(id)?.recipe.steps?.map(\.text) == ["New step from the other device."], "her edit is not shown")
        await k.make("rae", KitchenFixtures.recipe("Unrelated", [flour]), shares: false)
        #expect(k.book("rae").ownRecipe(id)?.steps?.map(\.text) == ["New step from the other device."], "HER BOOK LOST THE STEPS")
        #expect(k.book("rae").ownRecipe(id)?.makes?.quantity == 9, "and what it makes")
    }

    /// the same for a food's portions, barcode, micronutrients.
    @Test func aFoodsBarcodeChangedOutsideSurvivesAnUnrelatedSave() async throws {
        let (k, _) = try await shared()
        var food = flour
        food.micronutrients = Micronutrients(sodium: 55)
        food.barcode = "00000000000017"
        k.book("rae").write(food: food)   // her sync brought it
        await k.refresh()
        await k.make("rae", KitchenFixtures.recipe("Unrelated", [flour]), shares: false)
        let held = try #require(k.book("rae").foods([flour.id])[flour.id])
        #expect(held.barcode == "00000000000017" && held.micronutrients.sodium == 55, "LOST")
    }

    /// recipes off on the phone; an edit waits there; a LATER edit on the iPad comes by the person's own sync.
    @Test func aWaitingActDoesNotOverwriteALaterEditInTheBook() async throws {
        let (k, id) = try await shared()
        try await k.house.phone("rae").session.edit { $0.setPart(.recipes, on: false) }
        k.desk("rae").householdChanged(); await k.desk("rae").settled()
        await k.save("rae", id) { $0.name = "Phone bread"; $0.updatedAt = k.now }
        await k.advance(3_600)
        k.sync("rae", to: "pad"); await k.refresh()
        await k.save("pad", id) { $0.name = "Pad bread" }
        await k.refresh()
        #expect(k.householdNames() == ["Pad bread"])
        k.sync("pad", to: "rae"); await k.refresh()
        #expect(k.name("rae", id) == "Pad bread", "the phone shows its older edit")
        await k.make("rae", KitchenFixtures.recipe("Unrelated", [flour]), shares: false)
        #expect(k.book("rae").ownRecipe(id)?.name == "Pad bread", "THE LATER EDIT IS OVERWRITTEN IN HER BOOK")
        k.sync("rae", to: "pad"); await k.refresh()
        #expect(k.name("pad", id) == "Pad bread", "and on the iPad")
    }

    /// the switch turned off on the iPad right after a refresh (so carried out), and the send failed; the phone took it out and shared
    /// it again later.
    @Test func aCarriedOutButUnsentRemovalGivesWayToALaterSharing() async throws {
        let (k, id) = try await shared()
        await k.stopSharing("pad", id)
        #expect(k.desk("pad").ledger.waiting.isEmpty, "carried out here, not sent")
        await k.advance(3_600)
        await k.stopSharing("rae", id); await k.refresh(["rae"])
        await k.advance(3_600)
        k.desk("rae").share([id]); await k.desk("rae").settled(); await k.refresh(["rae", "mike"])
        #expect(k.householdNames() == ["Bread"])
        await k.advance(3_600)
        await k.refresh(["pad"]); await k.refresh()
        #expect(k.householdNames() == ["Bread"], "THE OLD UNSENT REMOVAL WON")
    }

    /// between carrying an act out and reading the shelf again.
    @Test func nothingOldShowsBetweenCarryingOutAndReading() async throws {
        let (k, id) = try await shared()
        let desk = k.desk("rae"), item = HouseholdItemID(uuid: id)
        for other in 0 ..< 30 { await k.make("rae", KitchenFixtures.recipe("R\(other)", [flour])) }
        await k.refresh()
        k.takeWords("rae")
        var edited = try #require(k.book("rae").ownRecipe(id))
        edited.steps = [RecipeStep(text: "Just typed.")]
        k.book("rae").write(edited)
        desk.recipeSaved(id)
        for _ in 0 ..< 100_000 where desk.ledger.waiting(for: item) != nil { await Task.yield() }
        let shown = desk.resolver?.recipe(id)?.recipe.steps?.map(\.text)
        #expect(shown == ["Just typed."], "the page goes back to the old steps for a moment")
        k.takeWords("rae")
        #expect(k.book("rae").ownRecipe(id)?.steps?.map(\.text) == ["Just typed."], "AND A SAVE THEN PUTS THEM IN THE BOOK")
        // a second act on the same recipe now
        edited = try #require(k.book("rae").ownRecipe(id)); edited.name = "Renamed"
        k.book("rae").write(edited); desk.recipeSaved(id)
        await desk.settled(); await k.refresh()
        #expect(k.row(id)?.content.recipe.steps?.map(\.text) == ["Just typed."], "AND PUBLISHES THEM")
    }

    /// only the steps are newer on the phone; it takes the recipe out; the iPad with the old book shares it again.
    @Test func sharedAgainFromABookWithOldStepsItHasTheNewerOnes() async throws {
        let (k, id) = try await shared()
        await k.save("rae", id) { $0.steps = [RecipeStep(text: "Newer step.")] }
        await k.refresh()
        await k.stopSharing("rae", id); await k.refresh()
        k.takeWords("pad")
        k.desk("pad").share([id]); await k.desk("pad").settled(); await k.refresh()
        #expect(k.row(id)?.content.recipe.steps?.map(\.text) == ["Newer step."], "OLD STEPS PUBLISHED")
        await k.make("rae", KitchenFixtures.recipe("Unrelated", [flour]), shares: false)
        #expect(k.book("rae").ownRecipe(id)?.steps?.map(\.text) == ["Newer step."], "AND TAKEN INTO THE PHONE'S BOOK")
    }

    /// a food corrected offline on the iPad, one of its two recipes renamed later on the phone.
    @Test func aCorrectionStandsBesideALaterRename() async throws {
        let (k, id) = try await shared()
        let cake = KitchenFixtures.recipe("Cake", [flour])
        await k.make("rae", cake); await k.refresh(); k.sync("rae", to: "pad"); await k.refresh()
        k.desk("pad").cameToFront()
        var better = flour; better.macros = Macros(protein: 12, carbs: 70, fat: 1)
        await k.correct("pad", better)
        await k.advance(3_600)
        await k.save("rae", id) { $0.name = "Renamed bread" }
        await k.refresh(["rae"]); await k.advance(60); await k.refresh()
        var seen: [Int] = []
        for turn in 0 ..< 4 {
            await k.make("pad", KitchenFixtures.recipe("Unrelated \(turn)", []), shares: false)
            seen.append(k.book("pad").foods([flour.id])[flour.id]?.macros.protein ?? -1)
            await k.refresh()
        }
        #expect(Set(seen) == [12], "HER CORRECTION IS TAKEN OFF HER OWN BOOK")
    }

    /// changed, then deleted, while recipes are off here.
    @Test func changedThenDeletedWhileOffNothingGoesUp() async throws {
        let (k, id) = try await shared()
        try await k.house.phone("rae").session.edit { $0.setPart(.recipes, on: false) }
        k.desk("rae").householdChanged(); await k.desk("rae").settled()
        await k.save("rae", id) { $0.name = "Typed while off" }
        await k.delete("rae", id); await k.refresh()
        try await k.house.phone("rae").session.edit { $0.setPart(.recipes, on: true) }
        k.desk("rae").householdChanged(); await k.refresh()
        #expect(k.householdNames() == ["Bread"], "WORDS OF A DELETED RECIPE WENT UP")
    }

    /// a hostile recipe that uses one of hers, with no food for it, copied on leaving.
    @Test func noCopyComesToUseItselfThroughHerOwnRecipe() async throws {
        let k = try await SimKitchen.make(pad: false)
        var broth = KitchenFixtures.recipe("Her broth", [flour]), soup = KitchenFixtures.recipe("Soup", [flour])
        soup.ingredients.append(RecipeFood.line(using: broth, servings: 50))
        var body = HouseholdRecipeBody()
        try body.take(HouseholdRecipeContent(recipe: soup, foods: [flour]), at: k.now)
        let bytes = try body.encoded(), now = k.now, item = HouseholdItemID(uuid: soup.id)
        try await k.house.phone("mike").session.put(.recipe, item: item, body: bytes, photo: HouseholdPhotoEdit.none, now: now)
        await k.refresh()
        broth.ingredients.append(RecipeFood.line(using: soup, servings: 50))
        await k.make("rae", broth, foods: [flour], shares: false)
        try await k.house.phone("rae").session.leave(now: k.now)
        k.book("rae").keep(await k.desk("rae").leavingCopies())
        let book = k.book("rae"), graph = RecipeNestingGraph(recipes: book.recipes)
        for recipe in book.recipes { #expect(!graph.descendants(of: recipe.id).contains(recipe.id), "LOOP IN HER BOOK: \(recipe.name)") }
        var numbers: [Int] = []
        for _ in 0 ..< 6 { book.syncRecipeFoods(); numbers.append(book.foodItems.filter(\.isRecipeFood).map(\.macros.carbs).max() ?? 0) }
    }

    /// a recipe saved in parts and shared, then split by the migration at the next launch.
    @Test func aRecipeSplitAfterItWasSharedStaysSplitAndItsPartsGoUp() async throws {
        let k = try await SimKitchen.make(pad: false)
        let oil = KitchenFixtures.food("Oil", fat: 14), leaf = KitchenFixtures.food("Leaf")
        var salad = KitchenFixtures.recipe("Salad", [oil, leaf], steps: ["Shake.", "Toss."])
        let steps = salad.steps ?? []
        salad.components = [
            RecipeComponent(id: UUID(), name: "Dressing", ingredientIDs: [salad.ingredients[0].id], stepIDs: [steps[0].id]),
            RecipeComponent(id: UUID(), name: "Salad", ingredientIDs: [salad.ingredients[1].id], stepIDs: [steps[1].id])
        ]
        await k.make("rae", salad, foods: [oil, leaf]); await k.refresh()
        let book = k.book("rae")
        // The next launch.
        book.recipes = RecipePartsMigration.migrated(book.recipes).recipes; book.syncRecipeFoods()
        #expect(book.recipes.count == 2)
        await k.refresh()
        #expect(k.desk("rae").bookBeforeAnySave().isEmpty, "every save undoes the migration")
        await k.make("rae", KitchenFixtures.recipe("Unrelated", [leaf]), shares: false)
        #expect(book.ownRecipe(salad.id)?.components == nil, "her recipe is in parts again, beside its own split-off dressing")
        book.recipes = RecipePartsMigration.migrated(book.recipes).recipes; book.syncRecipeFoods()
        let dressing = try #require(book.recipes.first { $0.name == "Dressing" })
        await k.save("rae", dressing.id) { $0.steps = [RecipeStep(text: "Whisk instead.")]; $0.ingredients[0].quantity = 50 }
        await k.refresh()
        let row = try #require(k.row(salad.id))
        let words = ([row.content.recipe] + row.content.blocks).flatMap { $0.steps ?? [] }.map(\.text)
        #expect(words.contains("Whisk instead."), "THE CHANGED DRESSING NEVER REACHES THE HOUSEHOLD: \(words)")
    }

    /// somebody else's clock, or bytes: what a date far ahead does to the newest three.
    @Test func aDateFarAheadIsNotTheNewest() async throws {
        let k = try await SimKitchen.make(pad: false)
        for index in 0 ..< 3 {
            var recipe = KitchenFixtures.recipe("Ahead \(index)", [flour])
            recipe.createdAt = Date(timeIntervalSince1970: 1e12)
            await k.make("mike", recipe, foods: [flour])
        }
        await k.make("rae", KitchenFixtures.recipe("Made today", [flour]), foods: [flour]); await k.refresh()
        #expect(k.desk("rae").listing(names: [:]).newest.map(\.name).contains("Made today"), "pinned for good")
    }

    /// what the main actor pays for at every change, with recipes as full as a row may be.
    @Test func manyFullRecipesAreWorkedOutOffTheMainActor() async throws {
        let k = try await SimKitchen.make(pad: false)
        let mike = await k.house.phone("mike"), now = k.now
        let foods = (0 ..< 90).map { index -> FoodItem in
            var food = KitchenFixtures.food("F\(index)"); food.portions = []; food.tags = []; return food
        }
        let count = 150
        for index in 0 ..< count {
            let blocks = (0 ..< SharedRecipeLimits.maxSubRecipes).map { number -> RecipeDefinition in
                var block = KitchenFixtures.recipe("B\(number)", [foods[number % 90], foods[(number + 1) % 90]], steps: []); block.steps = nil; return block
            }
            var top = KitchenFixtures.recipe("T\(index)", [], steps: []); top.steps = nil
            top.ingredients = blocks.map { RecipeFood.line(using: $0, servings: 1) }
            var body = HouseholdRecipeBody()
            try body.take(HouseholdRecipeContent(recipe: top, foods: foods, blocks: blocks), at: now)
            let bytes = try body.encoded()
            try await mike.session.put(.recipe, item: HouseholdItemID(uuid: top.id), body: bytes, photo: HouseholdPhotoEdit.none, now: now)
        }
        await k.refresh()
        let desk = k.desk("rae"), clock = ContinuousClock()
        // Each recipe with its numbers, its stand-in and every food they bring came with the shelf.
        #expect(desk.shelf.others.content.count == count && desk.shelf.others.standIns.count == count)
        #expect(desk.shelf.others.foods.count == SharedRecipeLimits.maxSubRecipes + 1, "those the lines come to")
        let spent = clock.measure {
            _ = desk.resolver?.suppliedFoods()
            for id in desk.shelf.recipes.values.map(\.recipeID) { _ = desk.resolver?.recipe(id) }
        }
        print("household recipes, \(count) full ones, on the main actor at each change:", spent)
        let replica = await k.house.phone("rae").session.replica
        #expect(HouseholdRecipeShelf(replica, previous: desk.shelf, now: now).rowsRead == 0, "and nothing that did not change is read again")
    }

    /// many recipes put in, and a food they use corrected while the first of them are going up.
    @Test func aCorrectionWhileManyArePutInLosesNone() async throws {
        let k = try await SimKitchen.make(pad: false)
        let desk = k.desk("rae")
        desk.cameToFront()
        for index in 0 ..< 30 { await k.make("rae", KitchenFixtures.recipe("R\(index)", [flour]), foods: [flour]) }
        #expect(desk.ledger.waiting.count == 30)
        await k.house.refresh(["rae"])
        desk.refreshFinished()
        for _ in 0 ..< 1_000_000 where desk.ledger.waiting.count == 30 { await Task.yield() }
        var better = flour; better.macros = Macros(protein: 12, carbs: 70, fat: 1)
        k.takeWords("rae"); k.book("rae").write(food: better); desk.foodsCorrected([flour.id])
        await desk.settled(); await k.refresh()
        #expect(k.householdNames().count == 30, "RECIPES SHE PUT IN WERE NEVER SHARED")
        #expect(desk.ledger.waiting.isEmpty)
    }

    /// out (here: taken out by Mike) while recipes are off on her phone.
    @Test func takenOutWithRecipesOffKeepsACopyOfEverything() async throws {
        let k = try await SimKitchen.make(pad: false)
        let soup = KitchenFixtures.recipe("Mike's soup", [flour])
        await k.make("mike", soup, foods: [flour]); await k.refresh()
        var dinner = KitchenFixtures.recipe("Rae's dinner", [flour])
        dinner.ingredients.append(RecipeFood.line(using: soup, servings: 2))
        await k.make("rae", dinner, foods: [flour], shares: false)
        try await k.house.phone("rae").session.edit { $0.setPart(.recipes, on: false) }
        await k.refresh()
        let rae = await k.house.phone("rae").member, now = k.now
        try await k.house.phone("mike").session.takeOut(rae, now: now)
        await k.refresh()
        #expect(await k.desk("rae").copiesDecision(syncIsOn: false, lastImportAt: nil) == .make)
        let copies = await k.desk("rae").leavingCopies()
        k.book("rae").keep(copies)
        let held = try #require(k.book("rae").ownRecipe(dinner.id))
        let known = Set(k.book("rae").foodItems.map(\.id)).union(k.book("rae").ownRecipeIDs)
        #expect(held.ingredients.allSatisfy { known.contains($0.foodItemId) }, "HER LINE POINTS AT NOTHING")
        #expect(copies.copies.count == 1, "no copies, and the app then notes them as made")
    }

    // MARK: - Found while the rule was written

    /// Her phone and her iPad both write before either hears of the other: one row takes the other's place. What the one under
    /// said is done again, and neither edit is gone.
    @Test func twoRowsWrittenAtOnceLoseNeitherEdit() async throws {
        let (k, id) = try await shared()
        // Read and carried out on both, sent by neither.
        await k.save("rae", id) { $0.steps = [RecipeStep(text: "The phone's step.")] }
        await k.advance(60)
        await k.save("pad", id) { $0.name = "The iPad's name" }
        #expect(k.desk("rae").ledger.waiting.isEmpty && !k.desk("rae").ledger.carried.isEmpty, "carried out, and kept until it is there")
        await k.refresh(["rae"]); await k.refresh(["pad"]); await k.refresh()
        for device in ["mike", "rae", "pad"] {
            let recipe = try #require(k.desk(device).resolver?.recipe(id)?.recipe)
            #expect(recipe.name == "The iPad's name" && recipe.steps?.map(\.text) == ["The phone's step."], "on \(device)")
        }
        #expect(k.desk("rae").ledger.carried.isEmpty && k.desk("pad").ledger.carried.isEmpty)
        #expect(k.desk("rae").questions.isEmpty && k.desk("pad").questions.isEmpty)
    }

    /// A change from outside goes up when she says so, never with a save of something else, and not with one she said to leave.
    @Test func aSaveTakesNoChangeFromOutsideAlong() async throws {
        let (k, id) = try await shared()
        k.sync("rae", to: "out")
        var typed = try #require(k.book("out").ownRecipe(id))
        typed.steps = [RecipeStep(text: "Typed outside.")]
        k.book("out").write(typed)
        k.sync("out", to: "rae"); await k.refresh()
        await k.save("rae", id) { $0.name = "Better bread" }
        await k.refresh()
        #expect(k.row(id)?.content.recipe.name == "Better bread")
        #expect(k.row(id)?.content.recipe.steps?.map(\.text) == ["Old step."], "she was not asked yet")
        #expect(k.desk("rae").resolver?.recipe(id)?.recipe.steps?.map(\.text) == ["Typed outside."], "and goes on seeing hers")
        await k.advance(2 * 86_400); await k.refresh()
        k.desk("rae").shareChange(try #require(k.desk("rae").questions.first))
        await k.desk("rae").settled(); await k.refresh()
        #expect(k.row(id)?.content.recipe.steps?.map(\.text) == ["Typed outside."])
        #expect(k.row(id)?.content.recipe.name == "Better bread")
    }

    /// The ledger is read tolerantly: a key a later Fernlet added, one an earlier one had not, and one broken entry cost
    /// nothing else, or every act waiting here would be lost.
    @Test func aLedgerWithSomethingElseInItKeepsItsActs() async throws {
        let (k, id) = try await shared()
        try await k.house.phone("rae").session.edit { $0.setPart(.recipes, on: false) }
        k.desk("rae").householdChanged(); await k.desk("rae").settled()
        await k.save("rae", id) { $0.name = "Waits" }
        let ledger = k.desk("rae").ledger
        var raw = try JSONDecoder().decode([String: JSONValue].self, from: JSONEncoder().encode(ledger))
        raw["aLaterKey"] = .string("later")
        raw["cameIn"] = nil
        raw["onceHeld"] = .string("not a set")
        guard case .object(var waiting)? = raw["waiting"] else { Issue.record("nothing waits"); return }
        waiting["broken"] = .string("?")
        raw["waiting"] = .object(waiting)
        let read = try JSONDecoder().decode(HouseholdRecipeLedger.self, from: JSONEncoder().encode(raw))
        #expect(read.waiting == ledger.waiting && read.agreed == ledger.agreed && read.household == ledger.household)
    }

    /// Who shared a web link with her is not the household's, and her own link stays as she saved it.
    @Test func aSharedLinkSaysNothingOfWhoSharedIt() async throws {
        let k = try await SimKitchen.make()
        var soup = KitchenFixtures.webRecipe("Soup")
        soup.webImport?.sourceURLString = "https://example.com/soup?igsh=abc123&p=12&page=2&q=low+sodium&utm_source=app#comments"
        k.book("rae").saved = [soup]
        k.desk("rae").share([soup.id]); await k.desk("rae").settled(); await k.refresh()
        #expect(k.row(soup.id)?.content.recipe.webImport?.sourceURLString == "https://example.com/soup?p=12")
        #expect(k.desk("rae").bookBeforeAnySave().isEmpty && k.desk("rae").questions.isEmpty, "to her it is the same link")
        #expect(k.desk("rae").resolver?.recipe(soup.id)?.recipe.webImport?.sourceURLString == soup.webImport?.sourceURLString)
    }
}
