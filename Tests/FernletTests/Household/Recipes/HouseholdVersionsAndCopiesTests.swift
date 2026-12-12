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
        #expect(version.copy.photoDigest == HouseholdSealer.photoDigest(Data("pasta".utf8)))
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
        #expect(kitchen.name("rae", id) == "Pasta")
        #expect(kitchen.desk("mike").shelf.recipes.values.filter { $0.content.recipe.servings == 9 }.count == (versionIsShared ? 2 : 1))
        // Over a restart the link is still there.
        await kitchen.open("rae")
        await kitchen.refresh()
        #expect(kitchen.desk("rae").link(ofBook: id)?.original == key)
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
        for copy in copies.copies + copies.returned { kitchen.book("rae").add(copy) }
        kitchen.desk("rae").copiesWereMade(copies, isLeaving: true)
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
        kitchen.desk("rae").copiesWereMade(copies, isLeaving: false)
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
