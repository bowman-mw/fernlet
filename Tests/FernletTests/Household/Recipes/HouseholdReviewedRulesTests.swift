import FernletDomainModel
import Foundation
import Testing
@testable import FernletHousehold

/// What the independent review of 12 December 2026 broke in the recipe rules, each as a test of the rule it broke. Rae has a
/// phone and an iPad in the household; Mike reads. "Stale" is an iPad whose own book iCloud has not brought up to date.
@MainActor
@Suite struct HouseholdReviewedRulesTests {
    private let flour = KitchenFixtures.food("Flour")
    private var correctedFlour: FoodItem {
        var food = flour
        food.macros = Macros(protein: 12, carbs: 70, fat: 1)
        return food
    }

    /// Bread, renamed on the phone after the iPad's book last heard of it.
    private func stalePad() async throws -> (SimKitchen, UUID) {
        let kitchen = try await SimKitchen.make()
        let bread = KitchenFixtures.recipe("Bread", [flour], notes: "n")
        await kitchen.make("rae", bread, foods: [flour])
        await kitchen.refresh()
        kitchen.sync("rae", to: "pad")
        await kitchen.refresh()
        await kitchen.save("rae", bread.id) { $0.name = "Better bread"; $0.servings = 9 }
        await kitchen.refresh()
        #expect(kitchen.name("pad", bread.id) == "Better bread")
        #expect(kitchen.book("pad").ownRecipe(bread.id)?.name == "Bread", "its own book is old")
        return (kitchen, bread.id)
    }

    /// Pasta that uses a sauce nobody shared, renamed on the phone after the iPad's book last heard of it.
    private func stalePadWithASauce() async throws -> (SimKitchen, pasta: UUID, sauce: UUID) {
        let kitchen = try await SimKitchen.make()
        let sauce = KitchenFixtures.recipe("Sauce", [flour], steps: ["Whisk."])
        await kitchen.make("rae", sauce, foods: [flour], shares: false)
        var pasta = KitchenFixtures.recipe("Pasta", [], steps: ["Boil."])
        pasta.ingredients = [RecipeFood.line(using: sauce, servings: 4)]
        await kitchen.make("rae", pasta)
        await kitchen.refresh()
        kitchen.sync("rae", to: "pad")
        await kitchen.refresh()
        await kitchen.save("rae", pasta.id) { $0.name = "Best pasta"; $0.steps = [RecipeStep(text: "Boil well.")] }
        await kitchen.refresh()
        #expect(kitchen.name("pad", pasta.id) == "Best pasta")
        return (kitchen, pasta.id, sauce.id)
    }

    private func nobodySeesTheOldText(_ kitchen: SimKitchen, _ id: UUID, _ name: String) async {
        await kitchen.refresh()
        #expect(kitchen.householdNames() == [name])
        for device in ["rae", "pad"] { #expect(kitchen.name(device, id) == name, "on \(device)") }
        #expect(kitchen.desk("rae").bookBeforeSaving(id).map(\.recipe.name) ?? name == name, "nothing old comes to the phone's book")
        // The next save of something else brings nothing old back either.
        await kitchen.save("pad", id) { $0.makes = nil }
        await kitchen.refresh()
        #expect(kitchen.householdNames() == [name])
        #expect(kitchen.book("pad").ownRecipe(id)?.name == name)
    }

    // MARK: - 1. An act starts from what the person saw, whatever their own book holds

    @Test func aFoodCorrectedOverAnOldBookPublishesNoOldText() async throws {
        let (kitchen, id) = try await stalePad()
        await kitchen.correct("pad", correctedFlour)
        await nobodySeesTheOldText(kitchen, id, "Better bread")
        #expect(kitchen.row(id)?.content.foods.first?.macros.protein == 12, "and the correction went up")
        #expect(kitchen.row(id)?.content.recipe.servings == 9)
    }

    @Test func aRecipeDeletedInsideAnotherPublishesNoOldText() async throws {
        let (kitchen, pasta, sauce) = try await stalePadWithASauce()
        await kitchen.delete("pad", sauce)
        await nobodySeesTheOldText(kitchen, pasta, "Best pasta")
        let steps = kitchen.row(pasta)?.content.recipe.steps?.map(\.text)
        #expect(steps == ["Sauce: Whisk.", "Boil well."], "the sauce's steps, and the newer ones of the pasta")
    }

    @Test func switchedOffAndOnOverAnOldBookItComesBackAsItWas() async throws {
        let (kitchen, id) = try await stalePad()
        await kitchen.stopSharing("pad", id)
        kitchen.desk("pad").share([id])
        await kitchen.desk("pad").settled()
        await nobodySeesTheOldText(kitchen, id, "Better bread")
    }

    @Test func takenOutOnThePhoneAndSharedFromAnOldBookItComesBackAsItLastWas() async throws {
        let (kitchen, id) = try await stalePad()
        await kitchen.stopSharing("rae", id)
        await kitchen.refresh()
        #expect(kitchen.householdNames().isEmpty)
        kitchen.book("pad").recipes[0].notes = "a note that makes the old copy look newer"
        kitchen.book("pad").recipes[0].updatedAt = kitchen.now.addingTimeInterval(9_999)
        kitchen.desk("pad").share([id])
        await kitchen.desk("pad").settled()
        await kitchen.refresh()
        #expect(kitchen.householdNames() == ["Better bread"])
    }

    @Test func savedInsideAnotherTwiceOfflinePublishesNoOldText() async throws {
        let (kitchen, pasta, sauce) = try await stalePadWithASauce()
        kitchen.desk("pad").cameToFront()
        for (count, word) in ["Whisk well.", "Whisk more.", "Whisk most."].enumerated() {
            await kitchen.save("pad", sauce) { $0.steps = [RecipeStep(text: word)]; $0.name = "Sauce \(count)" }
            #expect(kitchen.name("pad", pasta) == "Best pasta", "what waits is what the person sees")
        }
        await kitchen.save("pad", pasta) { $0.servings = 7 }
        await nobodySeesTheOldText(kitchen, pasta, "Best pasta")
        let row = try #require(kitchen.row(pasta))
        #expect(row.content.recipe.servings == 7)
        #expect(row.content.blocks.map(\.name) == ["Sauce 2"])
        #expect(row.content.blocks.first?.steps?.map(\.text) == ["Whisk most."])
    }

    /// Found beside the four: the parent is saved on the iPad, and the recipe inside it is the one that is old there.
    @Test func aSaveOverAnOldRecipeInsideKeepsTheNewerOne() async throws {
        let (kitchen, pasta, sauce) = try await stalePadWithASauce()
        await kitchen.save("rae", sauce) { $0.name = "Better sauce"; $0.steps = [RecipeStep(text: "Simmer.")] }
        await kitchen.refresh()
        kitchen.book("pad").recipes = kitchen.book("pad").recipes.map { recipe in
            var recipe = recipe
            recipe.updatedAt = kitchen.now.addingTimeInterval(9_999)
            return recipe
        }
        await kitchen.save("pad", pasta) { $0.servings = 8 }
        await kitchen.refresh()
        let row = try #require(kitchen.row(pasta))
        #expect(row.content.recipe.servings == 8)
        #expect(row.content.blocks.map(\.name) == ["Better sauce"], "the iPad's old sauce is not what went up")
        #expect(row.content.blocks.first?.steps?.map(\.text) == ["Simmer."])
        // A change made here to the recipe inside is this person's, and goes up.
        await kitchen.save("pad", sauce) { $0.steps = [RecipeStep(text: "Simmer longer.")] }
        await kitchen.refresh()
        #expect(kitchen.row(pasta)?.content.blocks.first?.steps?.map(\.text) == ["Simmer longer."])
    }

    /// With recipes off on the iPad too: what is done there waits, and starts from what it shows.
    @Test func aFoodCorrectedOverAnOldBookWhileRecipesAreOffPublishesNoOldText() async throws {
        let (kitchen, id) = try await stalePad()
        try await kitchen.house.phone("pad").session.edit { $0.setPart(.recipes, on: false) }
        kitchen.desk("pad").householdChanged()
        await kitchen.desk("pad").settled()
        await kitchen.correct("pad", correctedFlour)
        await kitchen.refresh()
        try await kitchen.house.phone("pad").session.edit { $0.setPart(.recipes, on: true) }
        await nobodySeesTheOldText(kitchen, id, "Better bread")
        #expect(kitchen.row(id)?.content.foods.first?.macros.protein == 12)
    }

    @Test func takingTheHouseholdsWordsKeepsWhatNeverTravels() async throws {
        let (kitchen, id) = try await stalePad()
        let scanned = kitchen.book("pad").foodItems.firstIndex { $0.id == flour.id }
        kitchen.book("pad").foodItems[try #require(scanned)].tags += ["web-query:flour"]
        await kitchen.save("pad", id) { $0.servings = 3 }
        let held = try #require(kitchen.book("pad").foods([flour.id])[flour.id])
        #expect(held.lastVerified == KitchenFixtures.date && held.tags.contains("web-query:flour"))
        #expect(kitchen.book("pad").ownRecipe(id)?.notes == "n")
        #expect(kitchen.desk("pad").bookBeforeAnySave().isEmpty, "nothing to take, as a rule")
    }

    // MARK: - 2. Recipes off on this device

    private func switched(_ kitchen: SimKitchen, _ label: String, on isOn: Bool) async throws {
        try await kitchen.house.phone(label).session.edit { $0.setPart(.recipes, on: isOn) }
        kitchen.desk(label).householdChanged()
        await kitchen.desk(label).settled()
    }

    @Test func madeAndDeletedWhileRecipesAreOffNeverGoesUp() async throws {
        let (kitchen, _) = try await stalePad()
        kitchen.desk("rae").newRecipesStartShared = true
        // Put in by hand, offline, then recipes switched off, then deleted: the household never had it.
        kitchen.desk("rae").cameToFront()
        let surprise = KitchenFixtures.recipe("Deleted surprise", [flour])
        await kitchen.make("rae", surprise, shares: true)
        try await switched(kitchen, "rae", on: false)
        await kitchen.delete("rae", surprise.id)
        await kitchen.refresh()
        try await switched(kitchen, "rae", on: true)
        await kitchen.refresh()
        #expect(kitchen.householdNames() == ["Better bread"])
        #expect(kitchen.desk("rae").ledger.waiting.isEmpty)
    }

    @Test func madeWhileRecipesAreOffStartsJustYoursAndStaysSo() async throws {
        let (kitchen, _) = try await stalePad()
        kitchen.desk("rae").newRecipesStartShared = true
        kitchen.desk("rae").cameToFront()
        await kitchen.make("rae", KitchenFixtures.recipe("Put in before", [flour]), shares: true)
        try await switched(kitchen, "rae", on: false)
        let mine = KitchenFixtures.recipe("Made while off", [flour])
        await kitchen.make("rae", mine, shares: nil)
        let page = KitchenFixtures.webRecipe("Came in while off")
        kitchen.book("rae").saved = [page]
        kitchen.desk("rae").recipeCameIn(page.id)
        await kitchen.refresh()
        #expect(kitchen.householdNames() == ["Better bread"])
        try await switched(kitchen, "rae", on: true)
        await kitchen.refresh()
        #expect(kitchen.householdNames() == ["Better bread", "Put in before"], "only what was put in before they were switched off")
        #expect(!kitchen.desk("rae").isShared(mine.id) && !kitchen.desk("rae").isShared(page.id))
    }

    // MARK: - 8. Taken out, and put in again later

    @Test func anOldRemovalGivesWayToALaterSharing() async throws {
        let (kitchen, id) = try await stalePad()
        kitchen.desk("pad").cameToFront()
        await kitchen.stopSharing("pad", id)
        await kitchen.advance(3_600)
        await kitchen.stopSharing("rae", id)
        await kitchen.refresh(["rae"])
        await kitchen.advance(3_600)
        kitchen.desk("rae").share([id])
        await kitchen.desk("rae").settled()
        await kitchen.refresh(["rae", "mike"])
        #expect(kitchen.householdNames() == ["Better bread"])
        await kitchen.advance(3_600)
        await kitchen.refresh(["pad"])
        await kitchen.refresh()
        #expect(kitchen.householdNames() == ["Better bread"], "the later decision stands")
    }

    @Test func aRemovalStillStandsAgainstALaterEditMadeWithoutKnowing() async throws {
        let (kitchen, id) = try await stalePad()
        kitchen.desk("pad").cameToFront()
        await kitchen.stopSharing("pad", id)
        await kitchen.advance(3_600)
        await kitchen.save("rae", id) { $0.name = "Edited later" }
        await kitchen.refresh(["rae", "mike"])
        #expect(kitchen.householdNames() == ["Edited later"])
        await kitchen.refresh()
        #expect(kitchen.householdNames().isEmpty)
        #expect(kitchen.book("rae").ownRecipe(id)?.name == "Edited later", "and stays in the book")
    }

    // MARK: - 9. A share that waits is looked at too

    @Test func aFoodCorrectedBeforeTheFirstUploadGoesUpCorrected() async throws {
        let kitchen = try await SimKitchen.make(pad: false)
        kitchen.desk("rae").cameToFront()
        let bread = KitchenFixtures.recipe("Bread", [flour])
        await kitchen.make("rae", bread, foods: [flour])
        await kitchen.correct("rae", correctedFlour)
        await kitchen.refresh()
        #expect(kitchen.row(bread.id)?.content.foods.first?.macros.protein == 12)
    }
}
