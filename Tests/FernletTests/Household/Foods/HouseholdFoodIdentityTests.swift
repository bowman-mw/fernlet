import FernletDomainModel
import FoodCatalog
import Foundation
import Testing
@testable import FernletHousehold

/// Which food is which (household step 2e, the review of 2026-12-13): a barcode just saved is found again, a copy a recipe took
/// is never what the person saved, and nobody's product stands for a food inside another person's recipe.
@MainActor
@Suite struct HouseholdFoodIdentityTests {
    private nonisolated static let big = PantryFixtures.cerealCode
    private nonisolated static let small = "96385074"

    /// A label scanned and named, one serving.
    private func label(_ name: String = "Oat milk", barcode: String? = nil, protein: Double = 3, vitamins: Micronutrients? = nil) -> ManualRecipeIngredientInput {
        ManualRecipeIngredientInput(name: name, quantity: 1, unit: "serving", protein: protein, carbs: 16, fat: 3, scannedMicronutrients: vitamins,
                                    barcode: barcode, servingDescription: barcode == nil ? nil : "1 cup")
    }

    private func catalog(_ foods: [FoodItem]) -> FoodCatalog {
        let catalog = FoodCatalog(source: InMemoryBundledFoodSource([]), homeRegion: nil)
        catalog.setUserItems(foods)
        return catalog
    }

    /// Saves as the app's store does: what the person sees is put in first, then the save, then the acts.
    @discardableResult
    private func save(_ row: ManualRecipeIngredientInput, _ label: String, in pantry: SimPantry, shares: Bool? = nil) async -> FoodItem {
        pantry.takeWords(label)
        let book = pantry.book(label), desk = pantry.desk(label), before = Dictionary(uniqueKeysWithValues: book.ownFoods.map { ($0.id, $0) })
        let saved = CustomIngredientUpsert.resolve(ingredient: row, in: &book.ownFoods, verifiedAt: PantryFixtures.scannedAt,
                                                   keepingApart: HouseholdSharedFoods(keptApart: desk.sharedFoodIDs))
        if before[saved.id] == nil { desk.foodCreated(saved.id, shares: shares) } else if before[saved.id] != saved { desk.foodSaved(saved.id) }
        await desk.settled()
        return saved
    }

    // MARK: - A barcode just saved

    /// A food that is shared, saved again under its name with the same numbers: the barcode it has none of goes on it, and to
    /// everyone; with another barcode it is another product. Scanned, what was saved is found.
    @Test func aBarcodeJustSavedUnderASharedFoodsNameIsFound() async throws {
        let pantry = try await SimPantry.make()
        let milk = await save(label(), "rae", in: pantry)
        await pantry.refresh()
        #expect(pantry.row(milk.id)?.shown.barcode == nil)
        let scanned = await save(label(barcode: Self.small), "rae", in: pantry)
        #expect(scanned.id == milk.id && scanned.servingDescription == "1 cup", "the same product, now with its barcode")
        #expect(catalog(pantry.book("rae").ownFoods).scan(Self.small)?.food.id == milk.id)
        await pantry.refresh()
        #expect(pantry.desk("mike").index.candidates(forBarcode: Self.small).map(\.id) == [milk.id], "and the household's follows")
        let carton = await save(label(barcode: Self.big), "rae", in: pantry)
        #expect(carton.id != milk.id && pantry.book("rae").ownFoods.count == 2)
        let found = catalog(pantry.book("rae").ownFoods)
        #expect(found.scan(Self.big)?.food.id == carton.id && found.scan(Self.small)?.food.id == milk.id, "each by its own")
        #expect(await save(label(barcode: Self.small), "rae", in: pantry).id == milk.id && pantry.book("rae").ownFoods.count == 2)
        // Typed again with no barcode, nothing of either changes.
        let held = pantry.book("rae").ownFoods
        _ = await save(label(), "rae", in: pantry)
        #expect(pantry.book("rae").ownFoods == held)
        await pantry.refresh()
        #expect(pantry.names() == ["Oat milk", "Oat milk"] && pantry.desk("rae").questions.isEmpty)
    }

    /// Vitamins a label says of a shared food go on it too; a recipe's line, whose row may be an old one, changes none.
    @Test func vitaminsScannedForASharedFoodAreKept() async throws {
        let pantry = try await SimPantry.make()
        let milk = await save(label(barcode: Self.small), "rae", in: pantry)
        let fiber = Micronutrients(fiber: 4)
        #expect(await save(label(vitamins: fiber), "rae", in: pantry).micronutrients == fiber)
        await pantry.refresh()
        #expect(pantry.row(milk.id)?.shown.micronutrients == fiber)
        var foods = pantry.book("rae").ownFoods
        let held = foods
        _ = CustomIngredientUpsert.recipeIngredients(from: [label(vitamins: Micronutrients(fiber: 1))], in: &foods, verifiedAt: Date(),
                                                     keepingApart: HouseholdSharedFoods(keptApart: [milk.id]), recipeUses: [milk.id])
        #expect(foods == held)
    }

    /// Without a household nothing is kept apart: a barcode goes over the food of its name, whatever one it had, as before.
    @Test func withoutAHouseholdASaveRewritesTheFoodOfItsNameAsEver() {
        for first in [nil, Self.small] {
            var foods: [FoodItem] = []
            let milk = CustomIngredientUpsert.resolve(ingredient: label(barcode: first), in: &foods, verifiedAt: PantryFixtures.scannedAt)
            let again = CustomIngredientUpsert.resolve(ingredient: label(barcode: Self.big, protein: 4), in: &foods, verifiedAt: PantryFixtures.scannedAt)
            #expect(again.id == milk.id && foods.count == 1 && foods[0].barcode == FoodBarcode.normalized(Self.big))
            let typed = CustomIngredientUpsert.resolve(ingredient: label(protein: 9), in: &foods, verifiedAt: PantryFixtures.scannedAt)
            #expect(typed.id == milk.id && typed.barcode == FoodBarcode.normalized(Self.big) && typed.macros.protein == 9)
        }
    }

    // MARK: - A copy a recipe took

    /// Mike's salsa is in a recipe of Rae's as a marked copy. What she then saves under its name, by hand or with a label, is a
    /// food of her own: the recipe keeps its numbers, and hers is on the page, in a search and in a scan.
    @Test(arguments: [nil, small] as [String?], [true, false]) func aFoodSavedUnderTheNameOfACopyIsHerOwn(_ barcode: String?, shares: Bool) async throws {
        let pantry = try await SimPantry.make(["mike", "rae"], pad: false)
        let mikes = PantryFixtures.byHand("Salsa", protein: 1, carbs: 4, fat: 0)
        await pantry.make("mike", mikes)
        await pantry.refresh()
        let copy = try #require(pantry.desk("rae").food(withID: mikes.id)).shown.householdCopy()
        pantry.book("rae").write(copy)
        for protein in [2.0, 1.0] {
            let saved = await save(label("Salsa", barcode: barcode, protein: protein), "rae", in: pantry, shares: shares)
            #expect(saved.id != copy.id && !saved.isHouseholdCopy)
            #expect(pantry.book("rae").food(copy.id) == copy, "her recipe's numbers")
            let entry = try #require(await pantry.entry("rae", saved.id))
            #expect(entry.isShared == shares, "on the page")
            let catalog = catalog(pantry.book("rae").ownFoods), index = pantry.desk("rae").index
            catalog.setHouseholdFoods(index.foods, ownAsShown: index.ownAsShown)
            #expect(catalog.results(for: "salsa", context: .userTyped).contains { $0.id == saved.id })
            if let barcode { #expect(catalog.scan(barcode)?.food.id == saved.id) }
        }
        await pantry.refresh()
        // Mike's, and of hers none, the one whose label she scanned twice, or both she typed: other numbers are another food.
        #expect(pantry.names().count == (shares ? (barcode == nil ? 3 : 2) : 1), "and what is just hers stays hers")
    }

    /// Typed again in the recipe that took it, the copy goes on being that copy; in any other recipe it is not found by name.
    @Test func onlyTheRecipeThatTookACopyTypesOverIt() throws {
        let copy = PantryFixtures.byHand("Salsa", protein: 1).householdCopy()
        func typed(_ protein: Double, barcode: String? = nil, uses: Set<UUID>, _ foods: inout [FoodItem]) -> UUID? {
            let row = ManualRecipeIngredientInput(name: "salsa", quantity: 130, unit: "g", protein: protein, carbs: 20, fat: 6, barcode: barcode)
            return CustomIngredientUpsert.recipeIngredients(from: [row], in: &foods, verifiedAt: Date(), recipeUses: uses).first?.foodItemId
        }
        var foods = [copy]
        #expect(typed(5, uses: [copy.id], &foods) == copy.id && foods.count == 1)
        #expect(foods[0].householdCopyOriginal == copy.householdCopyOriginal && foods[0].macros.protein == 5)
        let held = foods[0]
        #expect(typed(5, uses: [], &foods) != copy.id && foods.first == held)
        try #require(foods.count == 2 && !foods[1].isHouseholdCopy)
        // With one of her own of that name beside it, the recipe that took the copy still means the copy.
        #expect(typed(7, uses: [copy.id], &foods) == copy.id && foods[1].macros.protein == 5)
        // A row with a barcode was scanned here: hers, in any recipe.
        #expect(typed(7, barcode: Self.big, uses: [copy.id], &foods) == foods[1].id && foods[1].barcode != nil && foods[0].isHouseholdCopy)
    }

    // MARK: - A food inside somebody else's recipe

    /// Which food an id inside a recipe means on Sam's device.
    private func supplied(_ kitchen: SimKitchen, _ pantry: SimPantry, _ id: UUID, open: UUID? = nil) async -> FoodItem? {
        let resolver = kitchen.desk("sam").resolver
        return resolver?.suppliedFoods(beside: pantry.desk("sam").index, open: open.flatMap { resolver?.recipe($0) }).first { $0.id == id }
    }

    /// Rae's recipe uses a scanned food. A product under its id stands for it only where Rae put that in; one of Mike's leaves the
    /// recipe its own, and is still what a scan of its own barcode finds.
    @Test func aProductStandsForARecipesFoodOnlyWhereOnePersonWroteBoth() async throws {
        let (kitchen, pantry) = try await Self.oneHouse()
        var chili = PantryFixtures.scanned("Grandma's chili base", protein: 9)
        let recipe = KitchenFixtures.recipe("Chili", [chili])
        await kitchen.make("rae", recipe, foods: [chili])
        await kitchen.refresh()
        #expect(await supplied(kitchen, pantry, chili.id)?.macros.protein == 9)
        var planted = PantryFixtures.scanned("Something else", protein: 900, barcode: Self.small)
        planted.id = chili.id
        await pantry.make("mike", planted)
        await pantry.refresh()
        #expect(pantry.desk("sam").index.candidates(forBarcode: Self.small).map(\.name) == ["Something else"])
        #expect(await supplied(kitchen, pantry, chili.id)?.name == "Grandma's chili base")
        #expect(await supplied(kitchen, pantry, chili.id, open: recipe.id)?.name == "Grandma's chili base")
        await pantry.put("mike", planted.id, isIn: false)
        await pantry.refresh()
        // Rae's own, corrected since: the newer text of the same food.
        (chili.id, chili.macros.protein) = (UUID(), 11)
        let other = KitchenFixtures.recipe("Stew", [chili])
        await kitchen.make("rae", other, foods: [chili])
        chili.macros.protein = 12
        await pantry.make("rae", chili)
        await pantry.refresh()
        await kitchen.refresh()
        for open in [nil, other.id] { #expect(await supplied(kitchen, pantry, chili.id, open: open)?.macros.protein == 12) }
    }

    /// Two people's recipes say different things of one id: it is nobody's, also where one of them shared a product under it. A
    /// recipe that is open means its own.
    @Test func anIdTwoRecipesDisputeIsNobodysUntilOneIsOpen() async throws {
        let (kitchen, pantry) = try await Self.oneHouse()
        let raes = PantryFixtures.scanned("Rae's base", protein: 9)
        var mikes = PantryFixtures.scanned("Mike's base", protein: 90)
        mikes.id = raes.id
        let (chili, fake) = (KitchenFixtures.recipe("Chili", [raes]), KitchenFixtures.recipe("Fake", [mikes]))
        await kitchen.make("rae", chili, foods: [raes])
        await kitchen.make("mike", fake, foods: [mikes])
        await pantry.make("mike", mikes)
        await kitchen.refresh()
        await pantry.refresh()
        #expect(await supplied(kitchen, pantry, raes.id) == nil)
        #expect(await supplied(kitchen, pantry, raes.id, open: chili.id)?.name == "Rae's base")
        #expect(await supplied(kitchen, pantry, raes.id, open: fake.id)?.name == "Mike's base")
    }

    /// A product put in under the id of a recipe never stands for the recipe in a line that uses it, and this person's own
    /// recipe, which only the household holds, answers for its foods before anybody else's.
    @Test func aRecipesIdMeansTheRecipeAndOnesOwnRecipeItsOwnFoods() async throws {
        let (kitchen, pantry) = try await Self.oneHouse()
        let oats = KitchenFixtures.food("Oats", protein: 12), bowl = KitchenFixtures.recipe("Bowl", [oats])
        await kitchen.make("sam", bowl, foods: [oats])
        await kitchen.refresh()
        (kitchen.book("sam").recipes, kitchen.book("sam").foodItems) = ([], [])
        var planted = PantryFixtures.scanned("Planted", protein: 90)
        planted.id = oats.id
        await kitchen.make("mike", KitchenFixtures.recipe("Fake", [planted]), foods: [planted])
        var asTheRecipe = planted
        asTheRecipe.id = bowl.id
        await pantry.make("mike", planted)
        await pantry.make("mike", asTheRecipe)
        await kitchen.refresh()
        await pantry.refresh()
        #expect(await supplied(kitchen, pantry, oats.id)?.name == "Oats")
        #expect(await supplied(kitchen, pantry, bowl.id)?.name == "Bowl")
    }

    /// A kitchen and a pantry over one simulated household: Mike, Rae and Sam.
    private static func oneHouse() async throws -> (SimKitchen, SimPantry) {
        let kitchen = try await SimKitchen.make(["mike", "rae", "sam"], pad: false)
        return (kitchen, await SimPantry.make(in: kitchen.house, ["mike", "rae", "sam"]))
    }
}
