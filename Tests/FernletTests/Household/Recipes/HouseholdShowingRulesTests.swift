import FernletDomainModel
import Foundation
import Testing
@testable import FernletHousehold

/// "What goes up, and when" (plan section 18), rules 6 to 8 and 11 to 13: what a device shows, what is never put back
/// by itself, what a deletion does, and what never enters the person's own data. Each by name, each with a try at
/// breaking it.
@MainActor
@Suite struct HouseholdShowingRulesTests {
    private let flour = KitchenFixtures.food("Flour")

    private func withBread(pad: Bool = true) async throws -> (SimKitchen, UUID) {
        let kitchen = try await SimKitchen.make(pad: pad)
        let bread = KitchenFixtures.recipe("Bread", [flour], notes: "my own note")
        await kitchen.make("rae", bread, foods: [flour])
        await kitchen.refresh()
        if pad { kitchen.sync("rae", to: "pad") }
        await kitchen.refresh()
        return (kitchen, bread.id)
    }

    // MARK: - 6. A refresh never writes the book

    @Test func rule6_aRefreshNeverWritesTheBookAndTheRowIsShownOverAnOldText() async throws {
        let (kitchen, id) = try await withBread()
        kitchen.book("pad").recipes[0].notes = "a note on the iPad"
        await kitchen.save("rae", id) { $0.name = "Rye bread"; $0.ingredients[0].quantity = 300 }
        let writes = kitchen.books.mapValues(\.writes)
        for _ in 0 ..< 4 {
            await kitchen.advance(2 * 86_400)
            await kitchen.refresh()
        }
        #expect(kitchen.books.mapValues(\.writes) == writes, "nobody's book, whatever it holds")
        #expect(kitchen.book("pad").recipes[0].name == "Bread")
        let shown = try #require(kitchen.desk("pad").resolver?.recipe(id))
        #expect(shown.recipe.name == "Rye bread")
        #expect(shown.recipe.notes == "a note on the iPad", "with her own note")
        #expect(shown.place == .book)
        #expect(shown.mayEdit)
        #expect(!shown.isPeerSupplied)
    }

    @Test func rule6_theBookTakesTheRowAtTheNextSaveAsAMerge() async throws {
        let kitchen = try await SimKitchen.make()
        var soup = KitchenFixtures.webRecipe("Leek soup")
        soup.notes = "phone note"
        kitchen.book("rae").saved = [soup]
        kitchen.desk("rae").recipeCreated(soup.id, shares: true)
        await kitchen.desk("rae").settled()
        await kitchen.refresh()
        kitchen.sync("rae", to: "pad")
        kitchen.book("pad").saved[0].webImport?.webImageSuppressed = true
        kitchen.book("pad").saved[0].notes = "iPad note"
        await kitchen.save("rae", soup.id) { $0.webImport?.ingredientLines = ["3 leeks"] }
        await kitchen.refresh()

        // Makes on the iPad is a save of one field: it starts from what Rae sees, not from the iPad's old lines.
        await kitchen.save("pad", soup.id) { $0.makes = RecipeYield(quantity: 1, unit: "l") }
        await kitchen.refresh()
        let book = kitchen.book("pad").saved[0]
        #expect(book.webImport?.ingredientLines == ["3 leeks"])
        #expect(book.notes == "iPad note")
        #expect(book.webImport?.imageURLString == "https://example.com/soup.jpg")
        #expect(book.webImport?.webImageSuppressed == true)
        #expect(book.webImport?.sourceIsPeerSupplied == nil, "nothing of hers becomes somebody else's")
        let row = try #require(kitchen.row(soup.id))
        #expect(row.content.recipe.webImport?.ingredientLines == ["3 leeks"], "the phone's lines were not undone")
        #expect(row.content.recipe.makes?.quantity == 1)
        #expect(row.content.recipe.webImport?.sourceIsPeerSupplied == true, "to Mike it is")
    }

    // MARK: - 7. Nothing missing from the book is rebuilt by itself

    @Test func rule7_aNewDeviceShowsItsPersonsRecipesAndPutsNoneInItsBook() async throws {
        let (kitchen, id) = try await withBread(pad: false)
        try await kitchen.house.join("pad", host: "rae", as: await kitchen.house.phone("rae").member)
        await kitchen.house.refreshAll(rounds: 3)
        await kitchen.open("pad")
        for _ in 0 ..< 4 {
            await kitchen.advance(2 * 86_400)
            await kitchen.refresh()
        }
        #expect(kitchen.book("pad").recipes.isEmpty)
        #expect(kitchen.book("pad").writes == 0)
        #expect(kitchen.desk("pad").questions.isEmpty, "a book that never held it has lost nothing")
        let shown = try #require(kitchen.desk("pad").resolver?.recipe(id))
        #expect(shown.place == .household)
        #expect(shown.mayEdit, "it is hers: editing puts it in the book")
        #expect(kitchen.householdNames() == ["Bread"], "and nothing is read as a removal")

        // Edited from the household's copy: that save puts it in the book, under its own id.
        let copy = try #require(kitchen.desk("pad").recipeToPutBack(HouseholdItemID(uuid: id)))
        #expect(copy.recipe.id == id)
        kitchen.book("pad").add(copy)
        await kitchen.desk("pad").wasPutBack(HouseholdItemID(uuid: id), as: copy.recipe.id)
        await kitchen.save("pad", id) { $0.name = "iPad bread" }
        await kitchen.refresh()
        #expect(kitchen.householdNames() == ["iPad bread"])
        #expect(kitchen.name("rae", id) == "iPad bread")
    }

    // MARK: - 8. Deleted here; and gone any other way

    @Test func rule8_deletedOnADeviceThatIsInItGoesForEveryone() async throws {
        let (kitchen, id) = try await withBread()
        await kitchen.delete("rae", id)
        await kitchen.refresh()
        #expect(kitchen.householdNames().isEmpty)
        #expect(kitchen.name("rae", id) == nil)
        // A stale copy coming back is not shared again, nor asked about.
        kitchen.book("pad").recipes[0].notes = "still here"
        for _ in 0 ..< 3 {
            await kitchen.advance(2 * 86_400)
            await kitchen.refresh()
        }
        #expect(kitchen.householdNames().isEmpty)
        for label in ["rae", "pad"] { #expect(kitchen.desk(label).questions.isEmpty) }
        #expect(!kitchen.desk("pad").isShared(id))
    }

    @Test func rule8_goneAnyOtherWayNothingIsRemovedAndThePersonIsAskedOnceAfterADay() async throws {
        let (kitchen, id) = try await withBread()
        // A stale blob put an empty book over both devices' books.
        for label in ["rae", "pad"] { kitchen.book(label).recipes = [] }
        await kitchen.refresh()
        #expect(kitchen.householdNames() == ["Bread"])
        #expect(kitchen.desk("rae").resolver?.recipe(id)?.place == .household, "shown from the household's copy")
        #expect(kitchen.desk("rae").questions.isEmpty)
        await kitchen.advance(90_000)
        await kitchen.refresh()
        let question = try #require(kitchen.desk("rae").questions.first)
        #expect(question.kind == .goneFromTheBook(personDeletedIt: false))
        for _ in 0 ..< 5 {
            await kitchen.advance(86_400)
            await kitchen.refresh()
        }
        #expect(kitchen.householdNames() == ["Bread"], "unanswered, nothing happens")

        kitchen.desk("rae").removeForEveryone(question)
        await kitchen.desk("rae").settled()
        await kitchen.refresh()
        #expect(kitchen.householdNames().isEmpty)
        #expect(kitchen.desk("pad").questions.isEmpty)
    }

    @Test func rule8_keepSharingIsNotAskedAgain() async throws {
        let (kitchen, _) = try await withBread(pad: false)
        kitchen.book("rae").recipes = []
        await kitchen.refresh()
        await kitchen.advance(90_000)
        await kitchen.refresh()
        await kitchen.desk("rae").keepSharing(try #require(kitchen.desk("rae").questions.first))
        for _ in 0 ..< 3 {
            await kitchen.advance(90_000)
            await kitchen.refresh()
        }
        #expect(kitchen.desk("rae").questions.isEmpty)
        #expect(kitchen.householdNames() == ["Bread"])
    }

    /// Deleted on the device outside: the mark says the person did it, so it is asked at once, and putting it back
    /// uses a new id, the same on every device, while the household's item keeps its own.
    @Test func rule8_aDeletedIdIsNeverUsedAgain() async throws {
        let (kitchen, id) = try await withBread()
        kitchen.sync("rae", to: "out")
        await kitchen.delete("out", id)
        kitchen.sync("out", to: "rae")
        kitchen.sync("out", to: "pad")
        await kitchen.refresh()
        #expect(kitchen.householdNames() == ["Bread"], "a deletion outside removes nothing here")
        let question = try #require(kitchen.desk("rae").questions.first)
        #expect(question.kind == .goneFromTheBook(personDeletedIt: true))
        let item = HouseholdItemID(uuid: id)
        let copy = try #require(kitchen.desk("rae").recipeToPutBack(item))
        #expect(copy.recipe.id != id)
        #expect(kitchen.desk("pad").recipeToPutBack(item)?.recipe.id == copy.recipe.id, "the same on each device")
        kitchen.book("rae").add(copy)
        await kitchen.desk("rae").wasPutBack(item, as: copy.recipe.id)
        await kitchen.refresh()
        let row = try #require(kitchen.row(id))
        #expect(row.key.item == item, "plans, versions and the tag go on pointing at it")
        #expect(row.bookID == copy.recipe.id)
        #expect(kitchen.desk("rae").resolver?.recipe(id)?.place == .book)
        #expect(kitchen.desk("rae").resolver?.recipe(id)?.recipe.id == copy.recipe.id)
        // The next save of the book's recipe goes to the same item.
        await kitchen.save("rae", copy.recipe.id) { $0.name = "Bread, back" }
        await kitchen.refresh()
        #expect(kitchen.householdNames() == ["Bread, back"])
        #expect(kitchen.desk("mike").shelf.recipes.count == 1)
        // Deleted again elsewhere: another mark, another id.
        kitchen.book("rae").recipes = []
        kitchen.book("rae").deletedIDs.insert(copy.recipe.id)
        let again = try #require(kitchen.desk("rae").recipeToPutBack(item))
        #expect(![id, copy.recipe.id].contains(again.recipe.id))
    }

    /// Put back under its own id because no mark was known; the mark arrives later and the copy goes from the book:
    /// asked once more.
    @Test func rule8_aMarkThatArrivesAfterPuttingItBackIsAskedOnceMore() async throws {
        let (kitchen, id) = try await withBread(pad: false)
        let item = HouseholdItemID(uuid: id)
        kitchen.book("rae").recipes = []
        await kitchen.refresh()
        await kitchen.advance(90_000)
        await kitchen.refresh()
        #expect(kitchen.desk("rae").questions.count == 1)
        let copy = try #require(kitchen.desk("rae").recipeToPutBack(item))
        #expect(copy.recipe.id == id, "with no mark known it keeps its id, or turning sync on would make two")
        kitchen.book("rae").add(copy)
        await kitchen.desk("rae").wasPutBack(item, as: id)
        await kitchen.refresh()
        #expect(kitchen.desk("rae").questions.isEmpty)
        kitchen.book("rae").recipes = []
        kitchen.book("rae").deletedIDs = [id]
        await kitchen.refresh()
        #expect(kitchen.desk("rae").questions.first?.kind == .goneFromTheBook(personDeletedIt: true))
        await kitchen.desk("rae").keepSharing(try #require(kitchen.desk("rae").questions.first))
        await kitchen.advance(90_000)
        await kitchen.refresh()
        #expect(kitchen.desk("rae").questions.isEmpty, "and that was the last time")
    }

    @Test func rule8_noneIsAskedWhileTheShelfIsGoneOrWasJustMadeAgain() async throws {
        let (kitchen, _) = try await withBread()
        let rae = await kitchen.house.phone("rae")
        for label in ["rae", "pad"] { kitchen.book(label).recipes = [] }
        await kitchen.refresh()
        await kitchen.house.cloud.deleteShelf(rae.member.bytes)
        await kitchen.advance(90_000)
        await kitchen.refresh(["rae"])
        #expect(await rae.session.replica.status == .ownShelfGone)
        #expect(kitchen.desk("rae").questions.isEmpty, "gone")
        try await rae.session.edit { $0.shareAgain() }
        await kitchen.refresh(["rae"])
        #expect(kitchen.desk("rae").questions.isEmpty, "just made again: the other device may have been wiped")
        await kitchen.advance(90_000)
        await kitchen.refresh(["rae"])
        #expect(kitchen.desk("rae").questions.count == 1)
    }

    // MARK: - 11. A household recipe never enters synced data

    @Test func rule11_anotherMembersRecipeIsReadOnlyAndNeverJoinsTheBook() async throws {
        let kitchen = try await SimKitchen.make()
        var soup = KitchenFixtures.recipe("Mike's soup", [flour])
        soup.notes = "Mike's private note"
        await kitchen.make("mike", soup, foods: [flour])
        for _ in 0 ..< 3 {
            await kitchen.refresh()
            await kitchen.advance(90_000)
        }
        for label in ["rae", "pad"] {
            #expect(kitchen.book(label).writes == 0)
            #expect(kitchen.book(label).ownRecipeIDs.isEmpty)
            #expect(kitchen.desk(label).questions.isEmpty)
        }
        let shown = try #require(kitchen.desk("rae").resolver?.recipe(soup.id))
        #expect(shown.place == .household)
        #expect(!shown.mayEdit)
        #expect(shown.isPeerSupplied)
        #expect(shown.recipe.notes == "")
        #expect(shown.addedBy == (await kitchen.house.phone("mike").member))
        // As an ingredient: its stand-in food is supplied, the way a catalog row is.
        let supplied = try #require(kitchen.desk("rae").resolver?.suppliedFoods())
        #expect(supplied.first { $0.id == soup.id }?.isRecipeFood == true)
        #expect(supplied.contains { $0.id == flour.id })
        #expect(kitchen.desk("rae").resolver?.householdNames([soup.id, UUID()]) == [soup.id: "Mike's soup"])
        #expect(kitchen.desk("mike").resolver?.suppliedFoods().isEmpty == true, "his own are his own")
    }

    /// Rae's act can't be made to write Mike's recipe, whatever it is asked: an own row under the same item is
    /// another recipe.
    @Test func rule11_nobodyWritesAnotherMembersRecipe() async throws {
        let kitchen = try await SimKitchen.make()
        let soup = KitchenFixtures.recipe("Mike's soup", [flour])
        await kitchen.make("mike", soup, foods: [flour])
        await kitchen.refresh()
        kitchen.desk("rae").recipeSaved(soup.id)
        kitchen.desk("rae").photoChanged(soup.id)
        kitchen.desk("rae").stopSharing(soup.id)
        kitchen.desk("rae").recipeDeleted(soup.id, rewritten: [])
        await kitchen.desk("rae").settled()
        #expect(kitchen.desk("rae").ledger.waiting.isEmpty)
        await kitchen.refresh()
        #expect(kitchen.householdNames("rae") == ["Mike's soup"])
        // A book that holds a recipe under Mike's id shares its own, beside his.
        var same = soup
        same.name = "Rae's with the same id"
        kitchen.book("rae").write(same)
        kitchen.desk("rae").share([soup.id])
        await kitchen.desk("rae").settled()
        await kitchen.refresh()
        #expect(kitchen.householdNames() == ["Mike's soup", "Rae's with the same id"])
        #expect(kitchen.name("mike", soup.id) == "Mike's soup", "one's own first")
        #expect(kitchen.name("rae", soup.id) == "Rae's with the same id")
    }

    @Test func aBlockedPersonsRecipesAreNotShownHereAndStayWithTheOthers() async throws {
        let kitchen = try await SimKitchen.make(["mike", "rae", "sam"])
        let soup = KitchenFixtures.recipe("Mike's soup", [flour])
        await kitchen.make("mike", soup, foods: [flour])
        await kitchen.refresh()
        let mike = await kitchen.house.phone("mike").member
        try await kitchen.house.phone("rae").session.edit { $0.setBlocked(mike, true) }
        await kitchen.refresh()
        #expect(kitchen.desk("rae").shelf.recipes.isEmpty)
        #expect(kitchen.name("rae", soup.id) == nil)
        #expect(await kitchen.desk("rae").othersCopies().copies.isEmpty)
        #expect(kitchen.householdNames("sam") == ["Mike's soup"])
    }

    // MARK: - 12. Products keep their own ids

    @Test func rule12_twoFoodsWithOneBarcodeAreTwoAndKeepTheirIds() async throws {
        let mine = KitchenFixtures.food("Oat milk", barcode: "00000000000017")
        let his = KitchenFixtures.food("Oat drink", protein: 9, barcode: "00000000000017")
        let kitchen = try await SimKitchen.make()
        let porridge = KitchenFixtures.recipe("Porridge", [mine]), latte = KitchenFixtures.recipe("Latte", [his])
        await kitchen.make("rae", porridge, foods: [mine])
        await kitchen.make("mike", latte, foods: [his])
        await kitchen.refresh()
        #expect(kitchen.row(porridge.id)?.content.foods.map(\.id) == [mine.id])
        #expect(kitchen.row(latte.id, "rae")?.content.foods.map(\.id) == [his.id])
        #expect(kitchen.row(latte.id, "rae")?.content.foods.first?.macros.protein == 9)
        #expect(kitchen.book("rae").foodItems.map(\.id) == [mine.id], "his never joins hers")
    }

    // MARK: - 13. A dinner planned from a household recipe, on a device outside it

    @Test func rule13_aDinnerOutsideTheHouseholdIsOnePlainRowAndIsCounted() async throws {
        let kitchen = try await SimKitchen.make()
        let soup = KitchenFixtures.recipe("Mike's soup", [flour]), bread = KitchenFixtures.recipe("Bread", [flour])
        await kitchen.make("mike", soup, foods: [flour])
        await kitchen.make("rae", bread, foods: [flour], shares: false)
        await kitchen.refresh()
        kitchen.sync("rae", to: "out")
        let deleted = UUID()
        kitchen.book("out").deletedIDs = [deleted]
        let plan = [PlannedMealEntry(recipeID: soup.id, mealType: .dinner, householdRecipeName: "Mike's soup"),
                    PlannedMealEntry(recipeID: bread.id, mealType: nil), PlannedMealEntry(recipeID: deleted, mealType: .lunch)]
        // In the household it is a recipe like any other.
        let phone = PlannedDinners(isHere: { kitchen.desk("rae").resolver?.recipe($0) != nil }, deletedIDs: [deleted], knowsAHousehold: true)
        #expect(phone.dinners(plan).map(\.place) == [.here, .here])
        // Outside it: one plain row with its name, counted; a deleted one is dropped as before.
        let book = kitchen.book("out")
        let outside = PlannedDinners(isHere: { book.ownRecipe($0) != nil }, deletedIDs: book.deletedIDs, knowsAHousehold: true)
        #expect(outside.dinners(plan).map(\.place) == [.householdElsewhere, .here])
        #expect(outside.dinners(plan).first?.name == "Mike's soup")
        #expect(outside.missingCount(plan + plan) == 1)
        // A name an older build dropped: still one plain row. With no marks kept, nothing can be told.
        let nameless = [PlannedMealEntry(recipeID: soup.id, mealType: .dinner)]
        #expect(outside.dinners(nameless).map(\.name) == [nil])
        #expect(PlannedDinners(isHere: { _ in false }, deletedIDs: nil, knowsAHousehold: true).dinners(nameless).isEmpty)
        // The entry's name is all of the recipe that is in the day, and a day without one is written as before.
        let written = String(decoding: try JSONEncoder().encode(plan), as: UTF8.self)
        #expect(written.components(separatedBy: "householdRecipeName").count == 2)
        #expect(!written.contains("Flour"))
        #expect(try JSONDecoder().decode([PlannedMealEntry].self, from: Data(written.utf8)) == plan)
    }
}
