import FernletDomainModel
import FoodCatalog
import Foundation
import Testing
@testable import FernletHousehold

/// What a scan and a search by name find of the household's (the owner's picks of 2026-12-12), and what never looks there.
@MainActor
@Suite struct HouseholdFoodCatalogTests {
    private static let code = PantryFixtures.cerealCode

    /// Hands a device's index to a catalog, as the app does.
    private func catalog(_ pantry: SimPantry, _ label: String, bundled: [FoodItem] = []) -> FoodCatalog {
        let catalog = FoodCatalog(source: InMemoryBundledFoodSource(bundled), homeRegion: nil), index = pantry.desk(label).index
        catalog.setUserItems(pantry.book(label).ownFoods)
        catalog.setHouseholdFoods(index.foods, ownAsShown: index.ownAsShown)
        return catalog
    }

    private func bundledCereal() -> FoodItem {
        FoodItem(name: "Cereal, from the list", servingSize: 100, servingUnit: "g", macros: Macros(protein: 1, carbs: 1, fat: 1), micronutrients: Micronutrients(),
                 category: "Cereal", source: .usda, dataType: .branded, tags: [], barcode: FoodBarcode.normalized(Self.code))
    }

    // MARK: - By barcode

    /// Mike's own first; with none of his, an original before anybody's version however new, then the one changed last; then
    /// Fernlet's list. The others are offered only where their numbers differ, each number once.
    @Test func aScanFindsOnesOwnThenTheOriginalsNewestFirstThenVersionsThenTheList() async throws {
        let pantry = try await SimPantry.make(["mike", "rae", "sam"], pad: false)
        let older = await pantry.make("rae", PantryFixtures.scanned("Rae's", protein: 4))
        await pantry.advance(600)
        let newer = await pantry.make("sam", PantryFixtures.scanned("Sam's", protein: 5))
        await pantry.refresh()
        let key = try #require(pantry.row(older, "sam")?.key)
        await pantry.advance(600)
        let start = try #require(pantry.desk("sam").version(of: key))
        var version = start.food
        (version.name, version.macros.protein) = ("Sam's version", 6)
        await pantry.make("sam", version, link: start.link)
        await pantry.advance(600)
        // Saved by two people with the same numbers: one of them is enough.
        await pantry.make("sam", PantryFixtures.scanned("Sam's other box", protein: 4))
        await pantry.refresh()
        #expect(pantry.desk("mike").index.foods.map(\.name) == ["Sam's other box", "Sam's", "Rae's", "Sam's version"])
        let list = bundledCereal()
        let scan = try #require(catalog(pantry, "mike", bundled: [list]).scan("012345678905"), "as a UPC-A scanner says it")
        #expect(scan.place == .household && scan.food.name == "Sam's other box")
        #expect(scan.others.map(\.name) == ["Sam's", "Sam's version"], "Rae's says the same as the first")
        #expect(catalog(pantry, "mike", bundled: [list]).item(forBarcode: Self.code)?.name == "Sam's other box")

        // Rae corrects hers: changed last, it comes first.
        await pantry.advance(600)
        await pantry.save("rae", older) { $0.macros.protein = 9 }
        await pantry.refresh()
        #expect(catalog(pantry, "mike").scan(Self.code)?.food.name == "Rae's")
        #expect(catalog(pantry, "mike").scan(Self.code)?.others.map(\.name) == ["Sam's other box", "Sam's", "Sam's version"])

        // Mike's own, once he has one, and the others one tap away.
        await pantry.make("mike", PantryFixtures.scanned("Mike's", protein: 5), shares: false)
        let mine = try #require(catalog(pantry, "mike", bundled: [list]).scan(Self.code))
        #expect(mine.place == .own && mine.food.name == "Mike's")
        #expect(mine.others.map(\.name) == ["Rae's", "Sam's other box", "Sam's version"], "not Sam's, which says the same as his")
        _ = newer
    }

    @Test func withNobodysTheListAnswersAndWithTheHouseholdGoneNothingOfItIsLeft() async throws {
        let pantry = try await SimPantry.make()
        let id = await pantry.make("rae", PantryFixtures.scanned("Rae's"))
        await pantry.refresh()
        let catalog = catalog(pantry, "mike", bundled: [bundledCereal()])
        #expect(catalog.scan(Self.code)?.food.id == id)
        catalog.setHouseholdFoods([])
        #expect(catalog.scan(Self.code)?.place == .catalog)
        #expect(catalog.scan("not a code") == nil && catalog.scan("99999999") == nil)
        #expect(catalog.results(for: "Rae's", context: .userTyped).isEmpty)
    }

    /// A date no clock of theirs can have written does not put a food first for good.
    @Test func aDateFromTheFutureCountsAsTheOldest() async throws {
        let pantry = try await SimPantry.make(["mike", "rae", "sam"], pad: false)
        await pantry.make("rae", PantryFixtures.scanned("Rae's"))
        await pantry.refresh()
        var body = HouseholdFoodBody()
        try body.take(PantryFixtures.scanned("From 2090", protein: 50), at: pantry.now.addingTimeInterval(60 * 365 * 86_400))
        try await pantry.plant("sam", .product, HouseholdItemID(uuid: UUID()), body: try body.encoded())
        await pantry.refresh()
        #expect(pantry.desk("mike").index.foods.map(\.name) == ["Rae's", "From 2090"])
    }

    /// The person's own copy is an older one than the household's: scanned and searched, it says what its page does.
    @Test func anOwnFoodTheHouseholdHasNewerScansAsItIsShown() async throws {
        let pantry = try await SimPantry.make()
        let id = await pantry.make("rae", PantryFixtures.scanned("Cereal"))
        await pantry.refresh()
        pantry.sync("rae", to: "pad")
        await pantry.save("rae", id) { $0.macros.protein = 8 }
        await pantry.refresh()
        #expect(pantry.book("pad").food(id)?.macros.protein == 4)
        let catalog = catalog(pantry, "pad")
        let scan = try #require(catalog.scan(Self.code))
        #expect(scan.place == .own && scan.food.id == id && scan.food.macros.protein == 8 && scan.others.isEmpty)
        #expect(catalog.results(for: "cereal", context: .userTyped).map(\.macros.protein) == [8])
    }

    // MARK: - The copy a recipe took

    /// Rae's cereal in a recipe of Mike's is a copy of his with its numbers. Scanned, the cereal is still Rae's; the copy never
    /// answers, is not on his page, and never starts shared. The mark is a tag, so his synced foods and an older Fernlet keep it.
    @Test func aCopyARecipeTookAnswersNoScanAndIsNotListed() async throws {
        let pantry = try await SimPantry.make()
        let id = await pantry.make("rae", PantryFixtures.scanned("Rae's"))
        await pantry.refresh()
        let copy = try #require(pantry.desk("mike").index.foods.first).householdCopy()
        #expect(copy.id != id && copy.isHouseholdCopy && copy.householdCopyOriginal == id)
        #expect(copy.householdCopy().householdCopyOriginal == id && !copy.withoutHouseholdCopyMark().isHouseholdCopy)
        let synced = try JSONDecoder().decode(FoodItem.self, from: JSONEncoder().encode(copy))
        #expect(synced.householdCopyOriginal == id)
        await pantry.make("mike", synced)
        await pantry.refresh()
        #expect(!pantry.desk("mike").isShared(copy.id))
        #expect(pantry.names() == ["Rae's"])
        #expect(catalog(pantry, "mike").scan(Self.code)?.food.id == id)
        #expect(await pantry.listing("mike").entries.map(\.food.id) == [id])
        await pantry.put("rae", id, isIn: false)
        await pantry.refresh()
        #expect(catalog(pantry, "mike").scan(Self.code) == nil, "also once Rae's is gone")
        #expect(catalog(pantry, "mike").item(id: copy.id)?.macros == copy.macros, "and the recipe's line still has its numbers")
    }

    /// Typing an ingredient under the copy's name in the recipe that took it makes it no product he saved; scanning its label
    /// there makes one, beside the copy.
    @Test func theMarkNeverComesOffTheCopyARecipeTook() {
        var copy = PantryFixtures.scanned("Cereal").householdCopy()
        copy.source = .manual
        func saved(_ barcode: String?) -> (food: FoodItem, all: [FoodItem]) {
            var foods = [copy], row = ManualRecipeIngredientInput(name: "Cereal", quantity: 40, unit: "g", protein: 9, carbs: 28, fat: 3)
            row.barcode = barcode
            let food = CustomIngredientUpsert.resolve(ingredient: row, in: &foods, verifiedAt: PantryFixtures.scannedAt, as: .recipeLine(using: [copy.id]))
            return (food, foods)
        }
        let typed = saved(nil).food
        #expect(typed.id == copy.id && typed.householdCopyOriginal == copy.householdCopyOriginal && copy.householdCopyOriginal != nil && typed.barcode == copy.barcode)
        #expect(!saved(Self.code).food.isHouseholdCopy && saved(Self.code).all.first == copy)
    }

    // MARK: - By name

    /// The copy a recipe of Mike's took is not shown beside Rae's, whatever either is called or says by now; with hers not to be
    /// found, it is: taken out, its author blocked, in a decoy, or under another name.
    @Test func aCopyIsFoundByNameOnlyWhereItsOriginalIsNot() async throws {
        let pantry = try await SimPantry.make()
        let id = await pantry.make("rae", PantryFixtures.scanned("Zorb cereal"))
        await pantry.refresh()
        let copy = try #require(pantry.desk("mike").index.foods.first).householdCopy()
        await pantry.make("mike", copy)
        func found(_ query: String = "zorb cereal", limit: Int = 6) -> [UUID] {
            catalog(pantry, "mike", bundled: [bundledCereal()]).results(for: query, limit: limit, context: .userTyped).map(\.id)
        }
        #expect(found() == [id] && found(limit: 1) == [id])
        await pantry.save("rae", id) { ($0.name, $0.macros.protein) = ("Zorb cereal, new recipe", 9) }
        await pantry.refresh()
        #expect(found() == [id], "also once hers says something else")
        await pantry.save("rae", id) { $0.name = "Crunch" }
        await pantry.refresh()
        #expect(found() == [copy.id], "and by the name his recipe knows, only his")
        await pantry.save("rae", id) { $0.name = "Zorb cereal" }
        await pantry.refresh()
        // A decoy: no household at all.
        let decoy = catalog(pantry, "mike")
        decoy.setHouseholdFoods([])
        #expect(decoy.results(for: "zorb cereal", context: .userTyped).map(\.id) == [copy.id])
        let rae = await pantry.member("rae")
        try await pantry.house.phone("mike").session.edit { $0.setBlocked(rae, true) }
        await pantry.refresh(["mike"])
        #expect(found() == [copy.id])
        try await pantry.house.phone("mike").session.edit { $0.setBlocked(rae, false) }
        await pantry.refresh(["mike"])
        #expect(found() == [id])
        await pantry.put("rae", id, isIn: false)
        await pantry.refresh()
        #expect(found() == [copy.id])
    }

    @Test func aTypedSearchFindsTheOthersBesideOnesOwn() async throws {
        let pantry = try await SimPantry.make(["mike", "rae", "sam"], pad: false)
        await pantry.make("rae", PantryFixtures.scanned("Oat crunch cereal"))
        let same = PantryFixtures.scanned("Crunchy peanut butter", protein: 7, barcode: "96385074")
        await pantry.make("sam", same)
        await pantry.refresh()
        var his = same
        his.id = UUID()
        await pantry.make("mike", his, shares: false)
        await pantry.make("mike", PantryFixtures.scanned("Oat crunch cereal", protein: 9), shares: false)
        let catalog = catalog(pantry, "mike", bundled: [bundledCereal()])
        let oats = catalog.results(for: "oat crunch", context: .userTyped)
        #expect(oats.map(\.macros.protein) == [9, 4], "his first, and Rae's of the same name beside it")
        #expect(catalog.results(for: "crunchy peanut", context: .userTyped).map(\.id) == [his.id], "one that says the same as his is the same row")
        #expect(catalog.results(for: "cereal", context: .userTyped, ranking: .ingredientIdentity).contains { $0.name == "Oat crunch cereal" && $0.macros.protein == 4 })
    }

    /// Everything that reads a whole meal, a recipe or a photo asks these, and none of them finds a household food; nor is one
    /// the person's own, or found by id unless it was supplied.
    @Test func nothingButATypedSearchAndAScanLooksThere() async throws {
        let pantry = try await SimPantry.make()
        let id = await pantry.make("rae", PantryFixtures.byHand("Zorblatt stew"))
        await pantry.refresh()
        let catalog = catalog(pantry, "mike", bundled: [bundledCereal()])
        #expect(catalog.results(for: "zorblatt stew", context: .userTyped).map(\.id) == [id], "there to be found")
        #expect(catalog.results(for: "zorblatt stew", context: .machineGenerated).isEmpty)
        #expect(catalog.results(for: "zorblatt", stripsStopwords: false, context: .machineGenerated, ranking: .ingredientIdentity).isEmpty)
        #expect(catalog.candidates(for: "zorblatt stew and toast").isEmpty)
        #expect(catalog.candidates(for: "zorblatt stew", ranking: .ingredientIdentity).isEmpty)
        #expect(catalog.scoredResults(for: "zorblatt stew").isEmpty)
        #expect(catalog.exactNameMatch(forNormalized: FoodItemSearch.normalized("Zorblatt stew")) == nil)
        #expect(catalog.ownFoods().isEmpty && !catalog.packagedFoods(for: "zorblatt", maxNameCharacters: 80, limit: 5).contains { $0.id == id })
        #expect(catalog.rememberedRecipeFood(for: "zorblatt stew") == nil)
        #expect(catalog.item(id: id) == nil && catalog.items(ids: [id]).isEmpty && !catalog.isOnlySupplied(id))
        catalog.setSuppliedItems(pantry.desk("mike").index.foods)
        #expect(catalog.items(ids: [id]).map(\.name) == ["Zorblatt stew"] && catalog.isOnlySupplied(id))
        #expect(pantry.book("mike").ownFoods.isEmpty, "and nothing of it became his")
    }

    /// A food under the id of one of Fernlet's own list would answer for that one wherever it is pointed at.
    @Test func aFoodUnderABundledIdIsNotTaken() async throws {
        let pantry = try await SimPantry.make()
        let list = bundledCereal()
        var food = PantryFixtures.scanned("Passing as oats", protein: 99)
        food.id = list.id
        await pantry.make("rae", food)
        await pantry.refresh()
        #expect(pantry.desk("mike").index.foods.count == 1)
        let catalog = catalog(pantry, "mike", bundled: [list])
        #expect(catalog.scan(Self.code)?.food.name == list.name)
        #expect(catalog.results(for: "passing as oats", context: .userTyped).isEmpty)
    }
}
