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

    // MARK: - 3. What reading costs, and where

    /// Forty recipes of Mike's, each padded with twenty thousand empty objects under a key nobody knows.
    private func withPaddedRows(_ count: Int) async throws -> SimKitchen {
        let kitchen = try await SimKitchen.make(pad: false)
        let mike = await kitchen.house.phone("mike"), now = kitchen.now
        for index in 0 ..< count {
            let recipe = KitchenFixtures.recipe("Padded \(index)", [flour])
            try await mike.session.put(.recipe, item: HouseholdItemID(uuid: recipe.id), body: try padded(recipe), photo: HouseholdPhotoEdit.none, now: now)
        }
        await kitchen.house.refreshAll(rounds: 3)
        return kitchen
    }

    private func padded(_ recipe: RecipeDefinition) throws -> Data {
        var body = HouseholdRecipeBody()
        try body.take(HouseholdRecipeContent(recipe: recipe, foods: [flour]), at: KitchenFixtures.date)
        var text = String(decoding: try body.encoded(), as: UTF8.self)
        text.removeLast()
        return Data((text + ",\"zz\":[" + Array(repeating: "{}", count: 19_000).joined(separator: ",") + "]}").utf8)
    }

    @Test func aDeskOpensWithoutReadingAnyonesRecipe() async throws {
        let kitchen = try await withPaddedRows(6)
        let mine = KitchenFixtures.recipe("Mine", [flour])
        await kitchen.make("rae", mine, foods: [flour])
        await kitchen.refresh()
        let session = await kitchen.house.phone("rae").session, replica = await session.replica
        let filing = HouseholdRecipeMemoryFiling()
        let desk = HouseholdRecipeDesk(session: session, replica: replica, book: kitchen.book("rae"), filing: filing)
        // Right after it was made, on the main actor: who is in and what is the person's, and not a word read.
        #expect(!desk.shelf.isRead && desk.shelf.isIn && desk.shelf.rowsRead == 0)
        #expect(desk.shelf.recipes.isEmpty && desk.shelf.own.values.allSatisfy { $0.recipe == nil })
        #expect(desk.isShared(mine.id))
        #expect(!desk.listing(names: [:]).isOn, "nothing of the household shows yet, and nothing is missing from it")
        #expect(desk.questions.isEmpty)
        await desk.settled()
        #expect(desk.shelf.isRead && desk.shelf.recipes.count == 7)
        // Nothing changed: nothing is read again.
        #expect(desk.shelf.rowsRead == 7)
        desk.householdChanged()
        await desk.settled()
        #expect(desk.shelf.rowsRead == 0)
    }

    /// An act made in that moment is not lost, and reads the person's own rows only.
    @Test func anActMadeBeforeTheShelfWasReadStartsFromTheHousehold() async throws {
        let (kitchen, id) = try await stalePad()
        let session = await kitchen.house.phone("pad").session, replica = await session.replica
        let filing = HouseholdRecipeMemoryFiling()
        let desk = HouseholdRecipeDesk(session: session, replica: replica, book: kitchen.book("pad"), filing: filing, now: { kitchen.now })
        for shown in desk.bookBeforeAnySave() { kitchen.book("pad").bring(shown) }
        #expect(!desk.shelf.isRead && desk.shelf.recipes.isEmpty, "only the person's own were read")
        kitchen.book("pad").write(food: correctedFlour)
        desk.foodsCorrected([flour.id])
        #expect(desk.ledger.waiting.count == 1)
        desk.refreshFinished()
        await desk.settled()
        await kitchen.refresh(["pad"], rounds: 0)
        _ = await session.send(now: kitchen.now)
        await kitchen.refresh(["mike"])
        #expect(kitchen.householdNames() == ["Better bread"])
        #expect(kitchen.row(id)?.content.foods.first?.macros.protein == 12)
    }

    /// The work of reading a body is bounded by what a recipe may hold, whatever the bytes are.
    @Test func whatIsUnknownInSomebodyElsesBodyIsNeverMadeIntoValues() async throws {
        let recipe = KitchenFixtures.recipe("Padded", [flour]), item = HouseholdItemID(uuid: recipe.id)
        let bytes = try padded(recipe)
        let read = try #require(HouseholdRecipeBody.readingTheirs(bytes, item: item))
        #expect(read.content.recipe.name == "Padded" && read.content.foods.map(\.name) == ["Flour"])
        #expect(Set(read.body.raw.keys).isSubset(of: ["at", "photoAt", "sharedAt", "original", "bookID", "kept"]), "\(read.body.raw.keys)")
        // A list is read no further than a recipe may go.
        let many = Array(repeating: #"{"id":1}"#, count: 7_000).joined(separator: ",")
        let food = String(decoding: try HouseholdRecipeCoding.encoder().encode(flour), as: UTF8.self)
        let words = String(decoding: try HouseholdRecipeCoding.encoder().encode(recipe), as: UTF8.self)
        let long = Data(#"{"recipe":\#(words),"foods":[\#(many),\#(food)]}"#.utf8)
        #expect(long.count <= HouseholdBounds.maxBodyBytes)
        #expect(HouseholdRecipeBody.readingTheirs(long, item: item)?.content.foods.isEmpty == true, "the food past the bound is not reached")
        // The row keeps every byte: what a later Fernlet can read is still there.
        let kitchen = try await withPaddedRows(1)
        let row = try #require(await kitchen.house.phone("rae").session.replica.visibleRows(of: .recipe).first)
        #expect(String(decoding: row.row.body, as: UTF8.self).contains("\"zz\""))
    }

    /// Both ways of reading a body say the same of it.
    @Test func readingSomebodyElsesBodySaysWhatReadingItWholeSays() throws {
        var recipe = KitchenFixtures.webRecipe("Soup")
        recipe.steps = [RecipeStep(text: "Boil.", durationSeconds: 60, method: .boil)]
        let key = HouseholdRecipeKey(author: HouseholdMemberID(firstPhone: Data(repeating: 1, count: 32)), item: HouseholdItemID(uuid: UUID()))
        var body = HouseholdRecipeBody()
        let content = HouseholdRecipeContent(recipe: recipe, foods: [flour], blocks: [KitchenFixtures.recipe("Stock", [flour])])
        try body.take(content, at: KitchenFixtures.date)
        try body.setVersion(original: key, basedOn: HouseholdTextDigest(full: content), kept: HouseholdKeptOriginal(content))
        body.setBookID(recipe.id)
        let item = HouseholdItemID(uuid: recipe.id)
        let read = try #require(HouseholdRecipeBody.readingTheirs(try body.encoded(), item: item))
        #expect(read.content == (try body.content(item: item, isOwn: false)))
        #expect(read.body.original == key && read.body.bookID == recipe.id && read.body.actAt == body.actAt)
        #expect(read.body.kept?.name == "Soup")
        #expect(HouseholdRecipeBody.readingTheirs(Data("{}".utf8), item: item) == nil)
    }

    // MARK: - 4, 7, 12. Leaving

    @Test func leavingPointsOnesOwnLinesAndPlansAtTheCopies() async throws {
        let kitchen = try await SimKitchen.make(pad: false)
        let soup = KitchenFixtures.recipe("Mike's soup", [flour]), gone = KitchenFixtures.recipe("Mike's stew", [flour])
        await kitchen.make("mike", soup, foods: [flour])
        await kitchen.make("mike", gone)
        await kitchen.refresh()
        var dinner = KitchenFixtures.recipe("Rae's dinner", [flour])
        for used in [soup, gone] {
            var line = RecipeFood.line(using: used, servings: 2)
            line.householdRecipeName = used.name
            dinner.ingredients.append(line)
        }
        let book = kitchen.book("rae")
        await kitchen.make("rae", dinner, foods: [flour], shares: false)
        book.plans = [soup.id, dinner.id]
        // She had a copy of the stew from before, and deleted it: a deleted id never comes back.
        let household = await kitchen.house.phone("rae").session.replica.household
        let stew = try #require(kitchen.row(gone.id, "rae"))
        book.deletedIDs = [HouseholdRecipeCopies.copyID(household: household, recordName: stew.recordName)]
        try await kitchen.house.phone("rae").session.leave(now: kitchen.now)
        book.keep(await kitchen.desk("rae").leavingCopies())

        let copy = try #require(book.recipes.first { $0.name == "Mike's soup" })
        let held = try #require(book.ownRecipe(dinner.id))
        #expect(copy.id != soup.id)
        #expect(held.ingredients[1].foodItemId == copy.id && held.ingredients[1].householdRecipeName == nil)
        #expect(book.plans == [copy.id, dinner.id])
        let known = Set(book.foodItems.map(\.id)).union(book.ownRecipeIDs)
        #expect(held.ingredients.allSatisfy { known.contains($0.foodItemId) }, "no line points at nothing")
        let stand = try #require(book.foods([held.ingredients[2].foodItemId]).first?.value)
        #expect(stand.name == "Mike's stew" && !stand.isRecipeFood && stand.macros.carbs > 0, "a food of her own with its numbers")
        // Done again, nothing moves.
        let before = (book.recipes, book.plans)
        book.keep(await kitchen.desk("rae").leavingCopies())
        #expect(book.recipes.map(\.ingredients) == before.0.map(\.ingredients) && book.plans == before.1)
    }

    @Test func copiesStoppedBeforeTheyWereSavedAreMadeAgainWithoutDoubles() async throws {
        let kitchen = try await SimKitchen.make()
        for name in ["One", "Two", "Three"] { await kitchen.make("mike", KitchenFixtures.recipe(name, [flour]), foods: [flour]) }
        await kitchen.refresh()
        let desk = kitchen.desk("pad"), book = kitchen.book("pad")
        let mike = await kitchen.house.phone("mike"), rae = await kitchen.house.phone("rae").member
        try await mike.session.takeOut(rae, now: kitchen.now)
        await kitchen.refresh()
        #expect(await desk.copiesDecision(syncIsOn: true, lastImportAt: kitchen.now.addingTimeInterval(9_999)) == .make)
        desk.leavingCopiesAreBegun()
        var half = await desk.leavingCopies()
        half.copies.removeLast(2)
        book.keep(half)
        // Killed here. It opens again: one is in the book, which would otherwise mean the other device made them.
        await kitchen.open("pad")
        let again = kitchen.desk("pad")
        #expect(await again.copiesDecision(syncIsOn: true, lastImportAt: nil) == .make)
        book.keep(await again.leavingCopies())
        again.leavingCopiesWereMade()
        #expect(book.recipes.map(\.name).sorted() == ["One", "Three", "Two"])
        #expect(await again.copiesDecision(syncIsOn: true, lastImportAt: nil) == .nothing)
    }

    @Test func recipesThatUseEachOtherAreCopiedWithoutALoop() async throws {
        let kitchen = try await SimKitchen.make(pad: false)
        var first = KitchenFixtures.recipe("First", [flour]), second = KitchenFixtures.recipe("Second", [flour])
        first.ingredients.append(RecipeFood.line(using: second, servings: 2))
        second.ingredients.append(RecipeFood.line(using: first, servings: 2))
        await kitchen.make("mike", first, foods: [flour])
        await kitchen.make("mike", second)
        await kitchen.refresh()
        #expect(kitchen.householdNames("rae") == ["First", "Second"])
        // My version of one of them, and every copy on leaving.
        let shared = try #require(kitchen.row(first.id, "rae"))
        let version = try #require(kitchen.desk("rae").version(of: shared.key))
        kitchen.book("rae").add(version.copy)
        try await kitchen.house.phone("rae").session.leave(now: kitchen.now)
        kitchen.book("rae").keep(await kitchen.desk("rae").leavingCopies())
        let book = kitchen.book("rae")
        let graph = RecipeNestingGraph(recipes: book.recipes)
        for recipe in book.recipes { #expect(!graph.descendants(of: recipe.id).contains(recipe.id), "\(recipe.name) uses itself") }
        #expect(book.recipes.filter { $0.ingredients.count == 2 }.count >= 2, "only the line that closed it went")
        // The numbers hold still.
        book.syncRecipeFoods()
        let once = book.foodItems
        book.syncRecipeFoods()
        #expect(book.foodItems == once)
    }

    // MARK: - 6. One id, two people

    @Test func aRowUnderSomebodyElsesIdNeverAnswersForIt() async throws {
        let kitchen = try await SimKitchen.make(["mike", "rae", "sam"], pad: false)
        // Whoever comes first in key order would answer by the old rule: so it is tried both ways round.
        for (owner, other) in [("mike", "sam"), ("sam", "mike")] {
            let soup = KitchenFixtures.recipe("\(owner)'s soup", [flour])
            await kitchen.make(owner, soup, foods: [flour])
            await kitchen.refresh()
            var fake = KitchenFixtures.recipe("not \(owner)'s", [KitchenFixtures.food("X", protein: 99)])
            fake.id = soup.id
            await kitchen.make(other, fake, foods: [KitchenFixtures.food("X", protein: 99)])
            await kitchen.refresh()
            for _ in 0 ..< 2 {
                let resolver = try #require(kitchen.desk("rae").resolver)
                #expect(resolver.recipe(soup.id)?.recipe.name == "\(owner)'s soup", "a page, a plan")
                #expect(resolver.suppliedFoods().first { $0.id == soup.id }?.name == "\(owner)'s soup", "a line")
                #expect(kitchen.householdNames("rae").contains("not \(owner)'s"), "the other is listed as theirs")
                await kitchen.open("rae")   // and after a restart
            }
            await kitchen.delete(owner, soup.id)
            await kitchen.refresh()
            #expect(kitchen.desk("rae").resolver?.recipe(soup.id) == nil, "nor once the first is gone")
        }
    }

    // MARK: - 10. Nobody is told of a household they never had

    @Test func anOldPlanEntryIsAHouseholdsOnlyForSomebodyWhoHadOne() {
        let nameless = [PlannedMealEntry(recipeID: UUID(), mealType: nil)]
        let named = [PlannedMealEntry(recipeID: UUID(), mealType: nil, householdRecipeName: "Soup")]
        let never = PlannedDinners(isHere: { _ in false }, deletedIDs: [], knowsAHousehold: false)
        #expect(never.dinners(nameless).isEmpty && never.missingCount(nameless) == 0)
        #expect(never.dinners(named).map(\.name) == ["Soup"], "the name says it on a device outside")
        let once = PlannedDinners(isHere: { _ in false }, deletedIDs: [], knowsAHousehold: true)
        #expect(once.dinners(nameless).count == 1 && once.missingCount(nameless) == 1)
    }

    /// The deletion marks and the household's folder are looked up only for a dinner with no name that nothing answers to: for
    /// everybody else a plan is read as it always was.
    @Test func aPlanWithNothingMissingLooksNothingUp() {
        var looks = 0
        func marks() -> Set<UUID>? { looks += 1; return [] }
        func everHadOne() -> Bool { looks += 1; return false }
        let here = [PlannedMealEntry(recipeID: UUID(), mealType: nil), PlannedMealEntry(recipeID: UUID(), mealType: nil)]
        let plan = PlannedDinners(isHere: { _ in true }, deletedIDs: marks(), knowsAHousehold: everHadOne())
        #expect(plan.dinners(here).count == 2 && plan.missingCount(here) == 0 && looks == 0)
        let gone = PlannedDinners(isHere: { _ in false }, deletedIDs: marks(), knowsAHousehold: everHadOne())
        #expect(gone.dinners(Array(here.prefix(1))).isEmpty && looks == 1, "with no household, the marks are not read either")
    }

    // MARK: - 13, and what else never travels

    @Test func whenAFoodWasScannedAndAnotherHouseholdsNamesStayHere() async throws {
        let kitchen = try await SimKitchen.make(pad: false)
        let soup = KitchenFixtures.recipe("Mike's soup", [flour])
        await kitchen.make("mike", soup, foods: [flour])
        await kitchen.refresh()
        var dinner = KitchenFixtures.recipe("Dinner", [flour])
        dinner.ingredients += [RecipeIngredient(foodItemId: soup.id, quantity: 1, unit: "serving", householdRecipeName: "Mike's soup"),
                               RecipeIngredient(foodItemId: UUID(), quantity: 1, unit: "serving", householdRecipeName: "Grandma's secret")]
        await kitchen.make("rae", dinner, foods: [flour])
        await kitchen.refresh()
        let row = try #require(kitchen.row(dinner.id))
        #expect(row.content.recipe.ingredients.map(\.householdRecipeName) == [nil, "Mike's soup", nil])
        #expect(row.content.foods.allSatisfy { $0.lastVerified == nil })
        let bytes = try #require(await kitchen.house.phone("rae").session.replica.ownRow(.recipe, item: HouseholdItemID(uuid: dinner.id))).body
        let sent = String(decoding: bytes, as: UTF8.self)
        #expect(!sent.contains("lastVerified") && !sent.contains("Grandma"))
        #expect(kitchen.book("rae").foods([flour.id])[flour.id]?.lastVerified == KitchenFixtures.date, "her own keeps it")
    }

    // MARK: - Whose words

    @Test func aRowThatDoesNotSayItNeverTakesTheMarkOff() {
        var held = KitchenFixtures.recipe("Version", [flour])
        let row = HouseholdRecipeContent(recipe: held, foods: [flour])
        func puttingTheRowIn() -> RecipeDefinition {
            var changed = row
            changed.recipe.name = "Changed on the phone"
            let mine = HouseholdRecipeContent(recipe: held, foods: [flour]), parts = HouseholdRecipeParts(mine)
            return HouseholdRecipeMerge.book(mine, parts: parts, with: changed, theirParts: HouseholdRecipeParts(changed),
                                             known: HouseholdRecipeMerge.Known(listed: parts.entries)).content.recipe
        }
        #expect(puttingTheRowIn().name == "Changed on the phone" && !puttingTheRowIn().isPeerSupplied)
        held.markFromAHousehold()
        #expect(puttingTheRowIn().name == "Changed on the phone" && puttingTheRowIn().isPeerSupplied)
    }

    @Test func somebodyElsesWordsStayMarkedInAVersionAndACopy() async throws {
        let kitchen = try await SimKitchen.make(pad: false)
        await kitchen.make("mike", KitchenFixtures.recipe("Soup", [flour]), foods: [flour])
        kitchen.book("mike").saved = [KitchenFixtures.webRecipe("Page")]
        kitchen.desk("mike").share(kitchen.book("mike").saved.map(\.id))
        await kitchen.desk("mike").settled()
        await kitchen.refresh()
        let desk = kitchen.desk("rae"), book = kitchen.book("rae")
        for key in desk.shelf.recipes.keys.sorted() { book.add(try #require(desk.version(of: key)).copy) }
        #expect(book.recipes.allSatisfy { desk.resolver?.recipe($0.id)?.isPeerSupplied == true })
        book.recipes = []
        try await kitchen.house.phone("rae").session.leave(now: kitchen.now)
        book.keep(await desk.leavingCopies())
        #expect(book.recipes.count == 2 && book.recipes.allSatisfy(\.isPeerSupplied))
        // One's own, shared and put back, is one's own.
        #expect(!KitchenFixtures.recipe("Mine", []).isPeerSupplied && !KitchenFixtures.webRecipe("Mine").isPeerSupplied)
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

    /// A save looks at every shared recipe, and works out only what changed.
    @Test func aSaveReadsOnlyWhatChanged() async throws {
        let kitchen = try await SimKitchen.make()
        let foods = (0 ..< 5).map { KitchenFixtures.food("Food \($0)") }
        var made: [RecipeDefinition] = []
        for index in 0 ..< 12 {
            made.append(KitchenFixtures.recipe("Recipe \(index)", [foods[index % 5]]))
            await kitchen.make("rae", made[index], foods: foods)
        }
        await kitchen.refresh()
        let desk = kitchen.desk("rae")
        _ = desk.bookBeforeAnySave()
        var before = desk.shown.worked
        for _ in 0 ..< 5 { #expect(desk.bookBeforeAnySave().isEmpty) }
        #expect(desk.shown.worked == before, "nothing changed: nothing is worked out")
        kitchen.book("rae").recipes[3].name = "Another name"
        _ = desk.bookBeforeAnySave()
        #expect(desk.shown.worked == before + 1, "one recipe changed")
        // A food changed: every recipe is looked at again, and what is shown is right.
        before = desk.shown.worked
        var corrected = foods[0]
        corrected.macros = Macros(protein: 50, carbs: 1, fat: 1)
        await kitchen.correct("rae", corrected)
        #expect(desk.shown.worked > before)
        #expect(desk.resolver?.shownContent(ofBook: made[0].id)?.foods.first?.macros.protein == 50)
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
