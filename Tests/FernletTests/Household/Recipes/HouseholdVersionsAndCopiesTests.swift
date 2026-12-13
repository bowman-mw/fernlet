import FernletDomainModel
import Foundation
import Testing
@testable import FernletHousehold

/// Versions (plan section 7, "Tags and versions") and the copies made when a person is out (section 18, "Copies on
/// leaving"; owner's rule: one device out is never the person out).
@MainActor
@Suite struct HouseholdVersionsAndCopiesTests {
    private let flour = KitchenFixtures.food("Flour")
    private let oil = KitchenFixtures.food("Oil")

    /// Mike's pasta, which uses his sauce, shared too.
    private func withPasta(_ labels: [String] = ["mike", "rae"], sauceIsShared: Bool = true) async throws -> (SimKitchen, HouseholdRecipeKey) {
        let kitchen = try await SimKitchen.make(labels)
        let sauce = KitchenFixtures.recipe("Sauce", [oil], steps: ["Warm the oil."])
        await kitchen.make("mike", sauce, foods: [oil], shares: sauceIsShared)
        var pasta = KitchenFixtures.recipe("Pasta", [flour], steps: ["Boil."])
        pasta.ingredients.append(RecipeFood.line(using: sauce, servings: 2))
        kitchen.book("mike").photos[pasta.id] = Data("pasta".utf8)
        await kitchen.make("mike", pasta, foods: [flour])
        await kitchen.refresh()
        return (kitchen, HouseholdRecipeKey(author: await kitchen.house.phone("mike").member, item: HouseholdItemID(uuid: pasta.id)))
    }

    private func macros(_ recipe: RecipeDefinition, _ foods: [FoodItem]) -> Macros? {
        RecipeFood.batchNutrition(of: recipe, foodItems: foods)?.macros
    }

    // MARK: - My version

    @Test(arguments: [true, false])
    func aVersionIsARecipeOfOnesOwnWithEverythingCopied(sauceIsShared: Bool) async throws {
        let (kitchen, key) = try await withPasta(sauceIsShared: sauceIsShared)
        let desk = kitchen.desk("rae")
        let version = try #require(desk.version(of: key))
        #expect(version.copy.recipe.id != key.item.uuid)
        #expect(version.copy.children.map(\.name) == ["Sauce"], "the sauce comes along, as a recipe of her own")
        #expect(version.copy.photoDigest == nil, "the photo isn't copied")
        kitchen.book("rae").add(version.copy)
        let held = try #require(kitchen.book("rae").ownRecipe(version.copy.recipe.id))
        #expect(macros(held, kitchen.book("rae").foodItems) == macros(try #require(kitchen.book("mike").ownRecipe(key.item.uuid)), kitchen.book("mike").foodItems),
                "the numbers match")
        let mikes = Set(kitchen.book("mike").foodItems.map(\.id)), hers = Set(kitchen.book("rae").foodItems.map(\.id))
        #expect(mikes.isDisjoint(with: hers), "no food of his under his id")

        desk.recipeCreated(version.copy.recipe.id, shares: true, link: version.link)
        await desk.settled()
        await kitchen.refresh()
        let row = try #require(kitchen.row(version.copy.recipe.id))
        #expect(row.body.original == key)
        #expect(row.key.author == (await kitchen.house.phone("rae").member), "Added by is the row's signed author")
        #expect(kitchen.desk("mike").shelf.versions(of: key).map(\.recipeID) == [version.copy.recipe.id])
        #expect(kitchen.desk("mike").resolver?.recipe(row.key)?.mayEdit == false)
        // Changing it changes nothing of Mike's.
        await kitchen.save("rae", version.copy.recipe.id) { $0.name = "Rae's pasta" }
        await kitchen.refresh()
        #expect(Set(kitchen.householdNames()).isSuperset(of: ["Pasta", "Rae's pasta"]))
    }

    @Test func versionsOfVersionsPointAtTheFirst() async throws {
        let (kitchen, key) = try await withPasta(["mike", "rae", "sam"])
        let raes = try #require(kitchen.desk("rae").version(of: key))
        kitchen.book("rae").add(raes.copy)
        kitchen.desk("rae").recipeCreated(raes.copy.recipe.id, shares: true, link: raes.link)
        await kitchen.desk("rae").settled()
        await kitchen.refresh()
        let raesKey = try #require(kitchen.row(raes.copy.recipe.id, "sam")).key
        let sams = try #require(kitchen.desk("sam").version(of: raesKey))
        #expect(sams.link.original == key)
    }

    /// The same on a version that was taken out of the household: at once, after a restart, and once it is shared again.
    @Test func keepMineEndsTheOfferOnAVersionThatWasTakenOut() async throws {
        let (kitchen, key) = try await withPasta()
        let version = try #require(kitchen.desk("rae").version(of: key)), id = version.copy.recipe.id
        kitchen.book("rae").add(version.copy)
        kitchen.desk("rae").recipeCreated(id, shares: true, link: version.link)
        await kitchen.desk("rae").settled()
        await kitchen.refresh()
        await kitchen.stopSharing("rae", id)
        await kitchen.refresh()
        await kitchen.save("mike", key.item.uuid) { $0.steps = [RecipeStep(text: "Boil, then rest.")] }
        await kitchen.refresh()
        #expect(kitchen.desk("rae").offer(ofBook: id) != nil)
        kitchen.desk("rae").keepMine(id)
        await kitchen.desk("rae").settled()
        #expect(kitchen.desk("rae").offer(ofBook: id) == nil)
        await kitchen.open("rae")
        await kitchen.refresh()
        #expect(kitchen.desk("rae").offer(ofBook: id) == nil, "after a restart and a refresh")
        kitchen.desk("rae").share([id])
        await kitchen.desk("rae").settled()
        await kitchen.refresh()
        #expect(kitchen.desk("rae").offer(ofBook: id) == nil && kitchen.row(id) != nil, "shared again")
        // Answered offline and then taken out, the answer is kept too.
        await kitchen.save("mike", key.item.uuid) { $0.servings = 9 }
        await kitchen.refresh()
        kitchen.desk("rae").cameToFront()
        kitchen.desk("rae").keepMine(id)
        await kitchen.stopSharing("rae", id)
        await kitchen.refresh()
        #expect(kitchen.desk("rae").offer(ofBook: id) == nil)
    }

    @Test(arguments: [true, false])
    func keepMineAndUseItHereTooEachEndTheOffer(versionIsShared: Bool) async throws {
        let (kitchen, key) = try await withPasta()
        let desk = kitchen.desk("rae")
        let version = try #require(desk.version(of: key))
        let id = version.copy.recipe.id
        kitchen.book("rae").add(version.copy)
        desk.recipeCreated(id, shares: versionIsShared, link: version.link)
        await desk.settled()
        await kitchen.refresh()
        #expect(desk.offer(ofBook: id) == nil)
        await kitchen.save("rae", id) { $0.name = "Rae's pasta"; $0.notes = "for Sunday" }
        await kitchen.refresh()
        #expect(desk.offer(ofBook: id) == nil, "her own change is no change of the original")

        await kitchen.save("mike", key.item.uuid) { $0.steps = [RecipeStep(text: "Boil, then rest.")] }
        await kitchen.refresh()
        #expect(kitchen.book("rae").ownRecipe(id)?.steps?.first?.text == "Boil.", "a change to the original never changes a version")
        #expect(desk.offer(ofBook: id) != nil, "also a change of the steps alone")
        desk.keepMine(id)
        await desk.settled()
        await kitchen.refresh()
        #expect(desk.offer(ofBook: id) == nil)
        #expect(kitchen.name("rae", id) == "Rae's pasta")

        await kitchen.save("mike", key.item.uuid) { $0.servings = 9 }
        await kitchen.refresh()
        #expect(desk.offer(ofBook: id)?.changes == [HouseholdOriginalChange(kind: .servings(was: 4, now: 9), comesAlong: true, yours: nil)],
                "the steps she kept hers over are not offered again")
        let taken = try #require(desk.originalForVersion(id))
        #expect(taken.recipe.id == id)
        #expect(taken.recipe.notes == "for Sunday")
        for food in taken.foods { kitchen.book("rae").write(food: food) }
        for child in taken.children { kitchen.book("rae").write(child) }
        kitchen.book("rae").write(taken.recipe)
        kitchen.book("rae").syncRecipeFoods()
        desk.tookOriginal(id)
        await desk.settled()
        await kitchen.refresh()
        #expect(desk.offer(ofBook: id) == nil)
        #expect(kitchen.name("rae", id) == "Rae's pasta", "what she changed herself stays")
        #expect(kitchen.desk("mike").shelf.recipes.values.filter { $0.content.recipe.servings == 9 }.count == (versionIsShared ? 2 : 1))
        // Over a restart the link is still there.
        await kitchen.open("rae")
        await kitchen.refresh()
        #expect(kitchen.desk("rae").link(ofBook: id)?.original == key)
    }

    // MARK: - What the original changed (spec section 16)

    /// The drawn case: cumin doubled, a lime added, and the beans the person replaced.
    @Test func theChangeIsSaidLineByLineAndWhatThePersonChangedStays() async throws {
        let turkey = KitchenFixtures.food("Ground turkey"), kidney = KitchenFixtures.food("Kidney beans"), cumin = KitchenFixtures.food("Cumin")
        let black = KitchenFixtures.food("Black beans"), lime = KitchenFixtures.food("Lime")
        let kitchen = try await SimKitchen.make()
        var chili = KitchenFixtures.recipe("Turkey chili", [turkey, kidney, cumin])
        chili.ingredients[1] = RecipeIngredient(foodItemId: kidney.id, quantity: 1, unit: "can")
        chili.ingredients[2] = RecipeIngredient(foodItemId: cumin.id, quantity: 2, unit: "g", householdMeasure: RecipeHouseholdMeasure(label: "tsp", gramsPerUnit: 2))
        await kitchen.make("mike", chili, foods: [turkey, kidney, cumin])
        await kitchen.refresh()
        let key = try #require(kitchen.row(chili.id, "rae")).key
        let desk = kitchen.desk("rae")
        let version = try #require(desk.version(of: key))
        kitchen.book("rae").add(version.copy)
        kitchen.book("rae").write(food: black)
        let id = version.copy.recipe.id
        desk.recipeCreated(id, shares: true, link: version.link)
        await kitchen.save("rae", id) { recipe in
            recipe.name = "Turkey chili, milder"
            recipe.ingredients[1] = RecipeIngredient(foodItemId: black.id, quantity: 1, unit: "can")
        }
        await kitchen.refresh()
        let link = try #require(desk.link(ofBook: id))
        let marks = desk.lineMarks(try #require(kitchen.book("rae").content(of: id, sharedRecipes: [])), link: link)
        #expect(marks == [.same, .insteadOf("Kidney beans"), .same])
        #expect(kitchen.row(id, "rae")?.body.kept?.lines.map(\.name) == ["Ground turkey", "Kidney beans", "Cumin"], "kept in the row")

        kitchen.book("mike").write(food: lime)
        await kitchen.save("mike", chili.id) { recipe in
            recipe.ingredients[2] = RecipeIngredient(foodItemId: cumin.id, quantity: 4, unit: "g", householdMeasure: RecipeHouseholdMeasure(label: "tsp", gramsPerUnit: 2))
            recipe.ingredients[1].quantity = 2
            recipe.ingredients.append(RecipeIngredient(foodItemId: lime.id, quantity: 1, unit: "each"))
        }
        await kitchen.refresh()
        let changes = try #require(desk.offer(ofBook: id)).changes
        #expect(changes.count == 3)
        guard case .amount(let wasBeans, let nowBeans) = changes[0].kind, case .amount(let was, let now) = changes[1].kind,
              case .added(let added) = changes[2].kind else { Issue.record("not the three drawn"); return }
        #expect((wasBeans.quantity, nowBeans.quantity) == (1, 2))
        #expect(!changes[0].comesAlong && changes[0].yours == "Black beans", "you use black beans, so yours stays")
        #expect((was.name, was.quantity, was.unit, now.quantity, now.unit) == ("Cumin", 1, "tsp", 2, "tsp"))
        #expect(changes[1].comesAlong)
        #expect((added.name, added.quantity) == ("Lime", 1) && changes[2].comesAlong)

        let taken = try #require(desk.originalForVersion(id))
        kitchen.book("rae").add(HouseholdBookCopy(recipe: taken.recipe, children: taken.children, foods: taken.foods))
        kitchen.book("rae").write(taken.recipe)
        desk.tookOriginal(id)
        await desk.settled()
        await kitchen.refresh()
        let mine = try #require(kitchen.row(id, "rae"))
        #expect(HouseholdKeptOriginal.lines(of: mine.content).map(\.name) == ["Ground turkey", "Black beans", "Cumin", "Lime"])
        #expect(mine.content.recipe.ingredients[2].quantity == 4)
        #expect(mine.content.recipe.name == "Turkey chili, milder")
        #expect(!kitchen.book("rae").foodItems.contains { $0.id == lime.id }, "the lime is a food of her own")
        #expect(desk.offer(ofBook: id) == nil)
        #expect(mine.body.kept?.lines.map(\.quantity) == [200, 2, 2, 1], "the kept lines moved with the digest")
    }

    @Test func comparingIsExactAboutEachKindOfChange() {
        let foods = (0 ..< 3).map { KitchenFixtures.food("Food \($0)") }
        let base = HouseholdRecipeContent(recipe: KitchenFixtures.recipe("Base", foods), foods: foods)
        func kinds(_ change: (inout HouseholdRecipeContent) -> Void) -> [HouseholdOriginalChange.Kind] {
            var now = base
            change(&now)
            return HouseholdOriginalComparison(kept: HouseholdKeptOriginal(base), now: HouseholdKeptOriginal(now), yours: HouseholdKeptOriginal(base))
                .changes.map(\.kind)
        }
        let lines = HouseholdKeptOriginal(base).lines
        #expect(kinds { _ in }.isEmpty)
        #expect(kinds { $0.recipe.ingredients.remove(at: 1) } == [.removed(lines[1])])
        #expect(kinds { $0.recipe.steps = [RecipeStep(text: "Fry.")] } == [.steps])
        #expect(kinds { $0.recipe.name = "Other" } == [.name(was: "Base", now: "Other")])
        #expect(kinds { $0.recipe.makes = nil } == [.makes])
        #expect(kinds { $0.recipe.ingredients.swapAt(0, 2) }.isEmpty, "another order is no change")
        let corrected = kinds { $0.foods[0].macros = Macros(protein: 9, carbs: 9, fat: 9) }
        guard case .numbers(let line)? = corrected.first else { Issue.record("a corrected food is said"); return }
        #expect(line.name == "Food 0" && corrected.count == 1)
        // The same food twice: two lines, told apart.
        var twice = base
        twice.recipe.ingredients.append(RecipeIngredient(foodItemId: foods[0].id, quantity: 5, unit: "g"))
        let pairs = HouseholdOriginalComparison(kept: HouseholdKeptOriginal(twice), now: HouseholdKeptOriginal(base), yours: HouseholdKeptOriginal(twice))
        #expect(pairs.changes.count == 1)
    }

    /// What both changed stays the person's: an amount, a line they dropped, the steps, the servings. The rest comes along.
    @Test func useItHereTooNeverTakesOverWhatThePersonChanged() {
        let foods = (0 ..< 4).map { KitchenFixtures.food("Food \($0)") }
        let base = HouseholdRecipeContent(recipe: KitchenFixtures.recipe("Base", foods), foods: foods)
        var now = base, mine = base
        for index in now.recipe.ingredients.indices { now.recipe.ingredients[index].quantity = 900 }
        now.recipe.steps = [RecipeStep(text: "Theirs.")]
        now.recipe.servings = 9
        (now.recipe.name, mine.recipe.name) = ("Theirs", "Mine")
        mine.recipe.ingredients[0].quantity = 33
        mine.recipe.ingredients.remove(at: 1)
        mine.recipe.steps = [RecipeStep(text: "Mine.")]
        let kept = HouseholdKeptOriginal(base)
        let changes = HouseholdOriginalComparison(kept: kept, now: HouseholdKeptOriginal(now), yours: HouseholdKeptOriginal(mine)).changes
        #expect(changes.map(\.comesAlong) == [false, false, true, true, false, false, true])
        let merged = HouseholdOriginalComparison.merged(now, into: mine, kept: kept)
        #expect(merged.recipe.ingredients.map(\.quantity) == [33, 900, 900])
        #expect(merged.recipe.ingredients.map(\.foodItemId) == [foods[0].id, foods[2].id, foods[3].id])
        #expect(merged.recipe.steps?.map(\.text) == ["Mine."])
        #expect(merged.recipe.servings == 9)
        #expect(merged.recipe.name == "Mine")
    }

    /// A food that comes along with what the original changed is a marked copy, as one picked from the household is.
    @Test func aFoodTheOriginalBroughtIsACopyOnlyTheRecipeAskedFor() throws {
        let mine = KitchenFixtures.food("Flour"), theirs = KitchenFixtures.food("Their cereal", barcode: "0012345678905")
        let held = HouseholdRecipeContent(recipe: KitchenFixtures.recipe("Mine", [mine]), foods: [mine])
        let merged = HouseholdRecipeContent(recipe: KitchenFixtures.recipe("Mine", [mine, theirs]), foods: [mine, theirs])
        let brought = HouseholdRecipeCopies.bringingNew(merged, held: held)
        let food = try #require(brought.foods.first)
        #expect(brought.foods.count == 1 && food.id != theirs.id && food.householdCopyOriginal == theirs.id)
        #expect(brought.recipe.ingredients.map(\.foodItemId) == [mine.id, food.id])
    }

    /// A web recipe's lines are read into amounts by the app, for the editor and for the comparison.
    @Test func aWebRecipesVersionOpensWithItsLinesAsAmounts() async throws {
        let kitchen = try await SimKitchen.make()
        let curry = KitchenFixtures.webRecipe("Thai green curry")
        kitchen.book("mike").saved = [curry]
        kitchen.desk("mike").recipeCreated(curry.id, shares: true)
        await kitchen.desk("mike").settled()
        await kitchen.refresh()
        let desk = kitchen.desk("rae")
        desk.readPage = { content in
            var out = content
            let lines = content.recipe.webImport?.ingredientLines ?? []
            out.foods = lines.map { line in KitchenFixtures.food(line.split(separator: " ").dropFirst().joined(separator: " ")) }
            out.recipe.ingredients = zip(lines, out.foods).map { line, food in
                RecipeIngredient(foodItemId: food.id, quantity: Double(line.split(separator: " ").first ?? "") ?? 0, unit: "each")
            }
            out.recipe.webImport = nil
            return out
        }
        let key = try #require(kitchen.row(curry.id, "rae")).key
        let readable = try #require(desk.readable(key))
        #expect(readable.recipe.ingredients.map(\.quantity) == [1, 2])
        let link = try #require(desk.newLink(to: key))
        #expect(link.kept?.lines.map(\.name) == ["leek", "potatoes"])
        // The person saves their version from the editor: an ordinary recipe, then linked.
        let mine = KitchenFixtures.recipe("My curry", [flour])
        await kitchen.make("rae", mine, foods: [flour])
        desk.versionSaved(mine.id, link: link)
        await desk.settled()
        await kitchen.refresh()
        #expect(kitchen.row(mine.id)?.body.original == key)
        await kitchen.save("mike", curry.id) { $0.webImport?.ingredientLines = ["3 leek", "2 potatoes"] }
        await kitchen.refresh()
        guard case .amount(let was, let now)? = desk.offer(ofBook: mine.id)?.changes.first?.kind else { Issue.record("no amount"); return }
        #expect((was.quantity, now.quantity) == (1, 3))
    }

    @Test func anOriginalThatWasRemovedOffersNothing() async throws {
        let (kitchen, key) = try await withPasta()
        let version = try #require(kitchen.desk("rae").version(of: key))
        kitchen.book("rae").add(version.copy)
        kitchen.desk("rae").recipeCreated(version.copy.recipe.id, shares: true, link: version.link)
        await kitchen.desk("rae").settled()
        await kitchen.delete("mike", key.item.uuid)
        await kitchen.refresh()
        #expect(kitchen.desk("rae").offer(ofBook: version.copy.recipe.id) == nil)
        #expect(kitchen.row(version.copy.recipe.id) != nil)
        #expect(kitchen.desk("rae").link(ofBook: version.copy.recipe.id)?.original == key)
    }

    // MARK: - Copies when the person is out

    @Test func oneDeviceOutMakesNoCopies() async throws {
        let (kitchen, _) = try await withPasta()
        // Only the iPad is taken out; Rae is in on her phone.
        try await kitchen.house.phone("pad").session.removeThisDevice(now: kitchen.now)
        await kitchen.house.refreshAll(rounds: 2)
        kitchen.desk("pad").householdChanged()
        await kitchen.desk("pad").settled()
        #expect(await kitchen.desk("pad").copiesDecision(syncIsOn: false, lastImportAt: nil) == .nothing)
        #expect(await kitchen.desk("pad").leavingCopies() == HouseholdLeavingCopies(), "asked all the same, it makes none")
        #expect(await kitchen.desk("rae").leavingCopies() == HouseholdLeavingCopies(), "nor while in")
        #expect(kitchen.desk("pad").shelf.recipes.isEmpty, "and a device that is out shows none")
        #expect(kitchen.book("pad").writes == 0)
    }

    @Test func leavingCopiesEveryRecipeAlikeOnBothDevices() async throws {
        let (kitchen, key) = try await withPasta()
        let bread = KitchenFixtures.recipe("Bread", [flour])
        await kitchen.make("rae", bread, foods: [flour])
        await kitchen.refresh()
        // Her book lost the bread some other way; she never answered.
        kitchen.book("rae").recipes = []
        try await kitchen.house.phone("rae").session.leave(now: kitchen.now)
        #expect(await kitchen.desk("rae").copiesDecision(syncIsOn: true, lastImportAt: nil) == .make, "she left here")
        let copies = await kitchen.desk("rae").leavingCopies()
        #expect(copies.copies.map(\.recipe.name).sorted() == ["Pasta", "Sauce"])
        #expect(copies.returned.map(\.recipe.id) == [bread.id], "her own one comes back as itself")
        #expect(Set(copies.tags.values) == [key.author])
        // Their foods are the recipes', not products she saved; her own are hers.
        let theirs = copies.copies.flatMap(\.foods), hers = copies.returned.flatMap(\.foods)
        #expect(!theirs.isEmpty && theirs.filter(\.isHouseholdCopy).count == theirs.count)
        #expect(hers.filter(\.isHouseholdCopy).isEmpty)
        for copy in copies.copies + copies.returned { kitchen.book("rae").add(copy) }
        kitchen.desk("rae").leavingCopiesWereMade()
        let pasta = try #require(kitchen.book("rae").recipes.first { $0.name == "Pasta" })
        let sauce = try #require(kitchen.book("rae").recipes.first { $0.name == "Sauce" })
        #expect(kitchen.book("rae").recipes.count == 3, "the sauce once, not once more inside the pasta")
        #expect(pasta.ingredients.contains { $0.foodItemId == sauce.id }, "and the two are linked")
        #expect(pasta.id != key.item.uuid)
        #expect(kitchen.book("rae").foodItems.filter { $0.name == "Flour" }.count <= 2)
        #expect(macros(pasta, kitchen.book("rae").foodItems) == macros(try #require(kitchen.book("mike").ownRecipe(key.item.uuid)), kitchen.book("mike").foodItems))
        #expect(await kitchen.desk("rae").copiesDecision(syncIsOn: true, lastImportAt: nil) == .nothing, "once")

        // Her iPad learns of it at its next reading.
        await kitchen.house.refresh(["rae"])
        await kitchen.refresh(["pad"])
        let pad = kitchen.desk("pad")
        #expect(await pad.copiesDecision(syncIsOn: true, lastImportAt: nil) == .waitForSync)
        #expect(await pad.copiesDecision(syncIsOn: true, lastImportAt: kitchen.now.addingTimeInterval(-3_600)) == .waitForSync)
        #expect(await pad.copiesDecision(syncIsOn: true, lastImportAt: kitchen.now.addingTimeInterval(60)) == .make)
        #expect(await pad.copiesDecision(syncIsOn: false, lastImportAt: nil) == .make, "with sync off it makes its own")
        #expect(await pad.leavingCopies().copyIDs == copies.copyIDs, "the same recipes, so a plan points the same way")
        kitchen.sync("rae", to: "pad")
        #expect(await pad.copiesDecision(syncIsOn: true, lastImportAt: kitchen.now.addingTimeInterval(60)) == .nothing, "they are there")
        // What she left stays with the others.
        await kitchen.refresh(["mike"])
        #expect(kitchen.householdNames() == ["Bread", "Pasta", "Sauce"])
    }

    @Test func leavingBringsTheHouseholdsNewerWordsOfAnOwnRecipe() async throws {
        let kitchen = try await SimKitchen.make()
        let bread = KitchenFixtures.recipe("Bread", [flour], notes: "mine")
        await kitchen.make("rae", bread, foods: [flour])
        await kitchen.refresh()
        kitchen.sync("rae", to: "pad")
        await kitchen.save("rae", bread.id) { $0.name = "Rye bread" }
        await kitchen.refresh()
        try await kitchen.house.phone("pad").session.leave(now: kitchen.now)
        let copies = await kitchen.desk("pad").leavingCopies()
        #expect(copies.brought.map(\.recipe.name) == ["Rye bread"])
        #expect(copies.brought.first?.recipe.notes == "mine")
        #expect(copies.returned.isEmpty)
    }

    @Test func someoneTakenOutWithOneDeviceKeepsACopyOfEverything() async throws {
        let (kitchen, _) = try await withPasta(["mike", "rae", "sam"])
        let sam = await kitchen.house.phone("sam")
        try await kitchen.house.phone("mike").session.takeOut(sam.member, now: kitchen.now)
        await kitchen.refresh()
        let desk = kitchen.desk("sam")
        #expect(await sam.session.replica.personIsOut)
        #expect(await desk.copiesDecision(syncIsOn: true, lastImportAt: nil) == .make, "no other device could have")
        let copies = await desk.leavingCopies()
        #expect(copies.copies.map(\.recipe.name).sorted() == ["Pasta", "Sauce"])
        // Days later, with the keys forgotten, they can still be made.
        await kitchen.advance(3 * 86_400)
        await kitchen.refresh(["sam"])
        #expect(await desk.leavingCopies().copyIDs == copies.copyIDs)
        // One deleted since is not made again.
        kitchen.book("sam").deletedIDs = [copies.copies[0].recipe.id]
        #expect(await desk.leavingCopies().copies.count == 1)
    }

    @Test func theOneLeftAloneCanCopyTheOthersRecipesWhileIn() async throws {
        let (kitchen, _) = try await withPasta()
        try await kitchen.house.phone("mike").session.leave(now: kitchen.now)
        await kitchen.house.refresh(["mike"])
        await kitchen.refresh(["rae"])
        let copies = await kitchen.desk("rae").othersCopies()
        #expect(copies.copies.count == 2)
        for copy in copies.copies { kitchen.book("rae").add(copy) }
        #expect(await kitchen.desk("rae").othersCopies().copies.isEmpty, "a second tap makes none twice")
        #expect(kitchen.householdNames("rae") == ["Pasta", "Sauce"], "and the household's stay")
        #expect(kitchen.desk("rae").shelf.recipes.values.allSatisfy { $0.authorHasLeft })
    }

    // MARK: - The ledger

    @Test func aLedgerOfAnotherHouseholdIsNotUsed() async throws {
        let kitchen = try await SimKitchen.make(pad: false)
        var other = HouseholdRecipeLedger()
        other.household = "0123"
        other.note(.random()) { $0.noteSharing(true, at: .now, startedFrom: nil) }
        _ = kitchen.filings["rae"]?.saveLedger(other)
        await kitchen.open("rae")
        #expect(kitchen.desk("rae").ledger.waiting.isEmpty)
    }

    @Test func wordsThatCannotBeReadBackPublishNothing() async throws {
        let kitchen = try await SimKitchen.make(pad: false)
        kitchen.desk("rae").cameToFront()
        let id = await kitchen.make("rae", KitchenFixtures.recipe("Bread", [flour]), foods: [flour])
        kitchen.filings["rae"]?.removeParts(except: [])
        await kitchen.refresh()
        #expect(kitchen.householdNames().isEmpty)
        #expect(kitchen.desk("rae").outcomes[HouseholdItemID(uuid: id)] == .lost)
        #expect(kitchen.desk("rae").ledger.waiting.isEmpty)
    }

    @Test func aRecipeTooLargeToShareSaysSoAndStaysWhole() async throws {
        let kitchen = try await SimKitchen.make(pad: false)
        let epic = KitchenFixtures.recipe("Epic", [flour], steps: Array(repeating: String(repeating: "é", count: 1_900), count: 30))
        await kitchen.make("rae", epic, foods: [flour])
        await kitchen.refresh()
        #expect(kitchen.householdNames().isEmpty)
        #expect(kitchen.desk("rae").outcomes[HouseholdItemID(uuid: epic.id)] == .tooLarge)
        #expect(kitchen.book("rae").ownRecipe(epic.id)?.steps?.count == 30)
    }
}

/// What the recipe screens read (`HouseholdRecipeListing`).
@MainActor
@Suite struct HouseholdRecipeListingTests {
    private let flour = KitchenFixtures.food("Flour")

    @Test func theListingSaysWhoseWhatStandsAndWhatCanBePutIn() async throws {
        let kitchen = try await SimKitchen.make(["mike", "rae", "sam"])
        let mike = await kitchen.house.phone("mike").member, rae = await kitchen.house.phone("rae").member
        let soup = KitchenFixtures.recipe("Soup", [flour]), bread = KitchenFixtures.recipe("Bread", [flour]), tea = KitchenFixtures.recipe("Tea", [flour])
        await kitchen.make("mike", soup, foods: [flour])
        await kitchen.make("rae", bread, foods: [flour])
        await kitchen.make("rae", tea, shares: false)
        await kitchen.refresh()
        let key = try #require(kitchen.row(soup.id, "rae")).key
        let version = try #require(kitchen.desk("rae").version(of: key))
        kitchen.book("rae").add(version.copy)
        kitchen.desk("rae").recipeCreated(version.copy.recipe.id, shares: true, link: version.link)
        await kitchen.desk("rae").settled()
        await kitchen.refresh()
        let listing = kitchen.desk("rae").listing(names: [mike: "Mike", rae: "Rae"])
        #expect(listing.isOn)
        #expect(listing.entries.map(\.name) == ["Bread", "Soup", "Soup"])
        let his = try #require(listing.entries.first { $0.key == key })
        #expect(his.addedBy == HouseholdAddedBy(member: mike, name: "Mike", isMe: false, hasLeft: false))
        #expect(!his.mayEdit && !his.isInTheBook && !his.mayRemoveForEveryone)
        #expect(listing.entries.first { $0.recipeID == bread.id }?.mayEdit == true)
        #expect(listing.people.map(\.count) == [2, 1], "Rae first")
        #expect(listing.putIn.map(\.name) == ["Tea"], "only what is not in yet")
        #expect(listing.own[bread.id]?.isShared == true)
        #expect(listing.own[tea.id] == nil)
        #expect(listing.own[version.copy.recipe.id]?.versionOf?.addedBy.name == "Mike")
        #expect((listing.recipesPutIn, listing.versionsPutIn) == (1, 1))
        #expect(listing.newest.count == 3)
        #expect(Set(listing.newest.map(\.name)).isSuperset(of: ["Soup"]), "everyone's among the newest")
        // The same recipe from two people is two entries, each with its own tag.
        #expect(Set(listing.entries.filter { $0.name == "Soup" }.map(\.addedBy.member)) == [mike, rae])
        // Offline: Mike's stay to read, and hers says it waits and why.
        kitchen.desk("rae").cameToFront()
        await kitchen.save("rae", bread.id) { $0.servings = 9 }
        let offline = kitchen.desk("rae").listing(names: [:], wait: .offline)
        #expect(offline.own[bread.id]?.waits == .offline)
        #expect(offline.own[version.copy.recipe.id]?.waits == nil, "only what waits")
        #expect(offline.entries.count == 3)
        #expect(kitchen.desk("rae").resolver?.recipe(soup.id)?.recipe.steps?.count == 2, "to read and cook")
        await kitchen.refresh()
        #expect(kitchen.desk("rae").listing(names: [:], wait: .offline).own[bread.id]?.isWaiting == false)
        // Mike leaves: his recipe stays, with his name; anyone may remove it, nobody may change it.
        try await kitchen.house.phone("mike").session.leave(now: kitchen.now)
        await kitchen.house.refresh(["mike"])
        await kitchen.refresh(["rae", "sam"])
        let after = try #require(kitchen.desk("sam").listing(names: [mike: "Mike"]).entries.first { $0.key == key })
        #expect(after.addedBy.hasLeft && after.mayRemoveForEveryone && !after.mayEdit)
        // Switched off here, the book is as without a household.
        try await kitchen.house.phone("rae").session.edit { $0.setPart(.recipes, on: false) }
        kitchen.desk("rae").householdChanged()
        await kitchen.desk("rae").settled()
        let off = kitchen.desk("rae").listing(names: [:])
        #expect(!off.isOn && off.isSwitchedOffHere && off.entries.isEmpty && off.own.isEmpty && off.putIn.isEmpty)
    }
}
