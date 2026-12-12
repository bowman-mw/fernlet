import FernletDomainModel
import Foundation
import Testing
@testable import FernletHousehold

/// "What goes up, and when" (plan section 18), rules 1 to 5, 9 and 10, each by name and each with a try at breaking
/// it. Rae has a phone and an iPad in the household; Mike reads; `out` is a device of Rae's outside the household,
/// which only has her book.
@MainActor
@Suite struct HouseholdPublishingRulesTests {
    private let flour = KitchenFixtures.food("Flour")

    /// Bread, shared from Rae's phone and in both of her books.
    private func withBread(_ labels: [String] = ["mike", "rae"]) async throws -> (SimKitchen, UUID) {
        let kitchen = try await SimKitchen.make(labels)
        let bread = KitchenFixtures.recipe("Bread", [flour], notes: "my own note")
        await kitchen.make("rae", bread, foods: [flour])
        await kitchen.refresh()
        kitchen.sync("rae", to: "pad")
        await kitchen.refresh()
        #expect(kitchen.householdNames() == ["Bread"])
        return (kitchen, bread.id)
    }

    // MARK: - 1. A device publishes what the person did on that device

    @Test func rule1_aSaveGoesUpAndADifferenceDoesNot() async throws {
        let (kitchen, id) = try await withBread()
        await kitchen.save("rae", id) { $0.name = "Better bread" }
        await kitchen.refresh()
        #expect(kitchen.householdNames() == ["Better bread"])

        // The iPad's book still holds the old text, and its note makes it look newer: opened again and again, it
        // sends nothing.
        kitchen.book("pad").recipes[0].notes = "a private note on the old copy"
        kitchen.book("pad").recipes[0].updatedAt = kitchen.now.addingTimeInterval(9_999)
        let before = kitchen.row(id)?.rowDigest
        for _ in 0 ..< 4 {
            await kitchen.advance(2 * 86_400)
            await kitchen.refresh(["pad", "rae", "mike"], rounds: 1)
        }
        #expect(kitchen.householdNames() == ["Better bread"])
        #expect(kitchen.row(id)?.rowDigest == before, "not one write")
    }

    @Test func rule1_aPrivateNoteIsNoAct() async throws {
        let (kitchen, id) = try await withBread()
        let before = kitchen.row(id)?.rowDigest
        // The store's notes path calls nothing of the desk's.
        kitchen.book("rae").recipes[0].notes = "Dad is allergic"
        await kitchen.refresh()
        #expect(kitchen.row(id)?.rowDigest == before)
        #expect(kitchen.row(id)?.content.recipe.notes == "")
        // And when the next act goes up, the note still does not.
        await kitchen.save("rae", id) { $0.servings = 8 }
        await kitchen.refresh()
        #expect(kitchen.row(id)?.content.recipe.servings == 8)
        #expect(kitchen.row(id)?.content.recipe.notes == "")
    }

    @Test func rule1_anActWaitsForTheOpeningsRefreshAndSurvivesARestart() async throws {
        let (kitchen, id) = try await withBread()
        kitchen.desk("rae").cameToFront()
        await kitchen.save("rae", id) { $0.name = "Offline bread" }
        #expect(kitchen.desk("rae").ledger.waiting.count == 1, "read, put, send: nothing is put before the reading")
        #expect(await kitchen.house.phone("rae").session.replica.ownRow(.recipe, item: HouseholdItemID(uuid: id))
            .flatMap { try? HouseholdRecipeBody(decoding: $0.body).content(item: $0.header.item, isOwn: true).recipe.name } == "Bread")
        // Fernlet is shut and opened again: the act, its words and its time are still there.
        await kitchen.open("rae")
        #expect(kitchen.desk("rae").ledger.waiting.count == 1)
        await kitchen.refresh()
        #expect(kitchen.householdNames() == ["Offline bread"])
        #expect(kitchen.desk("rae").ledger.waiting.isEmpty)
        #expect(kitchen.filings["rae"]?.parts.isEmpty == true, "and what it needed is gone")
    }

    @Test func rule1_whatSyncBringsOverAWaitingActDoesNotReplaceIt() async throws {
        let (kitchen, id) = try await withBread()
        kitchen.desk("rae").cameToFront()
        await kitchen.save("rae", id) { $0.name = "Phone bread" }
        // Before the refresh, sync puts the iPad's old book over the phone's whole.
        kitchen.sync("pad", to: "rae")
        await kitchen.refresh()
        #expect(kitchen.householdNames() == ["Phone bread"], "the act carries its own words, never the book's of the moment")
    }

    @Test func rule1_correctingAFoodIsAnActOnEverySharedRecipeThatUsesIt() async throws {
        let (kitchen, id) = try await withBread()
        let rice = KitchenFixtures.food("Rice")
        let bowl = KitchenFixtures.recipe("Rice bowl", [rice])
        await kitchen.make("rae", bowl, foods: [rice])
        await kitchen.refresh()
        let bowlRow = kitchen.row(bowl.id)?.rowDigest
        var corrected = flour
        corrected.macros = Macros(protein: 12, carbs: 70, fat: 1)
        kitchen.book("rae").write(food: corrected)
        kitchen.desk("rae").foodsCorrected([flour.id])
        await kitchen.refresh()
        #expect(kitchen.row(id)?.content.foods.first { $0.id == flour.id }?.macros.protein == 12)
        #expect(kitchen.row(bowl.id)?.rowDigest == bowlRow, "a recipe without it is left alone")
    }

    @Test func rule1_aRecipeInsideAnotherThatIsNotSharedItselfIsAnActToo() async throws {
        let kitchen = try await SimKitchen.make()
        let sauce = KitchenFixtures.recipe("Sauce", [flour], steps: ["Whisk."])
        await kitchen.make("rae", sauce, foods: [flour], shares: false)
        var pasta = KitchenFixtures.recipe("Pasta", [], steps: ["Boil."])
        pasta.ingredients = [RecipeFood.line(using: sauce, servings: 4)]
        await kitchen.make("rae", pasta)
        await kitchen.refresh()
        #expect(kitchen.householdNames() == ["Pasta"], "the sauce is just hers")
        #expect(kitchen.row(pasta.id)?.content.blocks.map(\.name) == ["Sauce"], "and travels inside")

        await kitchen.save("rae", sauce.id) { $0.steps = [RecipeStep(text: "Whisk slowly.")]; $0.ingredients[0].quantity = 400 }
        await kitchen.refresh()
        let row = try #require(kitchen.row(pasta.id))
        #expect(row.content.blocks.first?.steps?.first?.text == "Whisk slowly.")
        #expect(row.content.foods.first { $0.id == sauce.id }?.macros == kitchen.book("rae").foodItems.first { $0.id == sauce.id }?.macros,
                "and the numbers match")

        // Shared itself, it is an item of its own; taken out again, it goes back inside.
        kitchen.desk("rae").share([sauce.id])
        await kitchen.desk("rae").settled()
        await kitchen.save("rae", pasta.id) { $0.servings = 6 }
        await kitchen.refresh()
        #expect(kitchen.householdNames() == ["Pasta", "Sauce"])
        #expect(kitchen.row(pasta.id)?.content.blocks.isEmpty == true)
        let shown = try #require(kitchen.desk("mike").resolver?.recipe(pasta.id))
        #expect(shown.content.blocks.map(\.name) == ["Sauce"], "read with the sauce all the same")
        kitchen.desk("rae").stopSharing(sauce.id)
        await kitchen.desk("rae").settled()
        await kitchen.refresh()
        #expect(kitchen.householdNames() == ["Pasta"])
        #expect(kitchen.row(pasta.id)?.content.blocks.map(\.name) == ["Sauce"])
    }

    // MARK: - 2. An act starts from what the person saw

    /// The same recipe changed on both devices before they meet: the later one, whichever goes up first, and neither
    /// device goes on showing the other text.
    @Test(arguments: [true, false], [true, false])
    func rule2_theActMadeLaterWins(phoneIsLater: Bool, phoneGoesFirst: Bool) async throws {
        let (kitchen, id) = try await withBread()
        for desk in ["rae", "pad"] { kitchen.desk(desk).cameToFront() }
        let order = phoneIsLater ? ["pad", "rae"] : ["rae", "pad"]
        for label in order {
            await kitchen.advance(60)
            await kitchen.save(label, id) { $0.name = "Bread from \(label)" }
        }
        await kitchen.refresh(phoneGoesFirst ? ["rae", "pad"] : ["pad", "rae"])
        await kitchen.refresh()
        let winner = phoneIsLater ? "Bread from rae" : "Bread from pad"
        for label in ["mike", "rae", "pad"] { #expect(kitchen.name(label, id) == winner, "\(label)") }
        let loser = phoneIsLater ? "pad" : "rae"
        #expect(kitchen.book(loser).recipes[0].name == "Bread from \(loser)", "its book was not touched")
        // Sync then puts either book over the other: still the winner, and nothing to ask.
        kitchen.sync(loser, to: phoneIsLater ? "rae" : "pad")
        await kitchen.advance(3 * 86_400)
        await kitchen.refresh()
        for label in ["mike", "rae", "pad"] { #expect(kitchen.name(label, id) == winner, "\(label), after sync") }
        for label in ["rae", "pad"] { #expect(kitchen.desk(label).questions.isEmpty, "\(label)") }
    }

    @Test func rule2_atTheSameSecondTheActWins() async throws {
        let (kitchen, id) = try await withBread()
        for desk in ["rae", "pad"] { kitchen.desk(desk).cameToFront() }
        await kitchen.save("rae", id) { $0.name = "From the phone" }
        await kitchen.save("pad", id) { $0.name = "From the iPad" }
        await kitchen.refresh(["rae"], rounds: 1)
        await kitchen.refresh(["pad"], rounds: 1)
        await kitchen.refresh()
        #expect(kitchen.householdNames() == ["From the iPad"], "the one that is written over the other")
    }

    /// A photo on one device and words on the other: both stand.
    @Test func rule2_aPhotoActChangesOnlyItsOwnPart() async throws {
        let (kitchen, id) = try await withBread()
        for desk in ["rae", "pad"] { kitchen.desk(desk).cameToFront() }
        kitchen.book("rae").photos[id] = Data("crust".utf8)
        kitchen.desk("rae").photoChanged(id)
        await kitchen.advance(60)
        await kitchen.save("pad", id) { $0.name = "iPad bread" }
        await kitchen.refresh(["pad"], rounds: 1)
        await kitchen.refresh()
        let row = try #require(kitchen.row(id))
        #expect(row.content.recipe.name == "iPad bread")
        #expect(row.photoDigest == HouseholdSealer.photoDigest(Data("crust".utf8)))
    }

    /// Taken out on one device, changed on the other without knowing: it stays out, in either order, and the change
    /// stays in the book.
    @Test(arguments: [true, false], [true, false])
    func rule2_anEditGivesWayToARemovalItDidNotKnowOf(editIsLater: Bool, editGoesFirst: Bool) async throws {
        let (kitchen, id) = try await withBread()
        for desk in ["rae", "pad"] { kitchen.desk(desk).cameToFront() }
        func edit() async { await kitchen.save("pad", id) { $0.name = "iPad bread" } }
        func stop() async {
            kitchen.desk("rae").stopSharing(id)
            await kitchen.desk("rae").settled()
        }
        if editIsLater { await stop() } else { await edit() }
        await kitchen.advance(60)
        if editIsLater { await edit() } else { await stop() }
        await kitchen.refresh(editGoesFirst ? ["pad", "rae"] : ["rae", "pad"])
        await kitchen.refresh()
        #expect(kitchen.householdNames().isEmpty)
        #expect(kitchen.book("pad").recipes[0].name == "iPad bread")
        // Sharing it again, knowing, is an act like any other.
        kitchen.desk("pad").share([id])
        await kitchen.desk("pad").settled()
        await kitchen.refresh()
        #expect(kitchen.householdNames() == ["iPad bread"])
    }

    // MARK: - 3. A copy that arrives by the person's own sync is never published by itself

    @Test func rule3_aChangeFromADeviceOutsideIsOfferedAfterADayAndSentOnlyWhenSaidSo() async throws {
        let (kitchen, id) = try await withBread()
        kitchen.sync("rae", to: "out")
        kitchen.book("out").recipes[0].name = "Typed where no household is shown"
        kitchen.sync("out", to: "rae")
        kitchen.sync("out", to: "pad")
        await kitchen.refresh()
        #expect(kitchen.householdNames() == ["Bread"])
        #expect(kitchen.desk("rae").questions.isEmpty, "not before a day has passed")
        #expect(kitchen.name("rae", id) == "Typed where no household is shown", "Rae sees her own book's words")
        await kitchen.advance(86_400 + 60)
        #expect(kitchen.desk("rae").questions.isEmpty, "nor before a refresh has finished")
        await kitchen.refresh()
        let question = try #require(kitchen.desk("rae").questions.first)
        guard case .changedOnAnotherDevice = question.kind else { Issue.record("another question"); return }
        #expect(kitchen.desk("pad").questions.count == 1)
        for _ in 0 ..< 5 {
            await kitchen.advance(86_400)
            await kitchen.refresh()
        }
        #expect(kitchen.householdNames() == ["Bread"], "however long it waits")
        kitchen.desk("rae").shareChange(question)
        await kitchen.desk("rae").settled()
        await kitchen.refresh()
        #expect(kitchen.householdNames() == ["Typed where no household is shown"])
        #expect(kitchen.desk("rae").questions.isEmpty)
        #expect(kitchen.desk("pad").questions.isEmpty, "her other device has nothing left to ask")
    }

    @Test func rule3_aStaleCopyDoesNothingHoweverOftenItComes() async throws {
        let (kitchen, id) = try await withBread()
        kitchen.sync("rae", to: "out")
        for round in 1 ... 20 {
            await kitchen.advance(60)
            await kitchen.save("rae", id) { $0.name = "Bread \(round)" }
            await kitchen.refresh()
        }
        // Twenty texts on, the first one is no longer among the row's sixteen; the phone, which saw it there,
        // remembers.
        #expect(kitchen.row(id, "rae")?.body.earlier.filter { $0.key == .name }.count == 16)
        kitchen.book("out").recipes[0].notes = "a note makes it look new"
        kitchen.sync("out", to: "rae")
        for _ in 0 ..< 3 {
            await kitchen.advance(2 * 86_400)
            await kitchen.refresh()
        }
        #expect(kitchen.householdNames() == ["Bread 20"])
        #expect(kitchen.name("rae", id) == "Bread 20")
        #expect(kitchen.desk("rae").questions.isEmpty)
        // Over a restart too.
        await kitchen.open("rae")
        await kitchen.desk("rae").settled()
        await kitchen.refresh()
        #expect(kitchen.desk("rae").questions.isEmpty)
        #expect(kitchen.name("rae", id) == "Bread 20")
    }

    @Test func rule3_theAnswerToLeaveItHoldsForThatTextOnly() async throws {
        let (kitchen, id) = try await withBread()
        kitchen.book("rae").recipes[0].name = "Arrived"
        await kitchen.refresh()
        await kitchen.advance(90_000)
        await kitchen.refresh()
        await kitchen.desk("rae").leaveChange(try #require(kitchen.desk("rae").questions.first))
        await kitchen.advance(90_000)
        await kitchen.refresh()
        #expect(kitchen.desk("rae").questions.isEmpty)
        #expect(kitchen.householdNames() == ["Bread"])
        #expect(kitchen.name("rae", id) == "Arrived")
        kitchen.book("rae").recipes[0].name = "Arrived again, differently"
        await kitchen.refresh()
        await kitchen.advance(90_000)
        await kitchen.refresh()
        #expect(kitchen.desk("rae").questions.count == 1)
    }

    @Test func rule3_savedWebRecipesAreReadAgainAtEachRefresh() async throws {
        let (kitchen, _) = try await withBread()
        let before = kitchen.book("rae").savedRecipesWereReadAgain
        await kitchen.refresh(["rae"], rounds: 1)
        #expect(kitchen.book("rae").savedRecipesWereReadAgain == before + 1)
    }

    // MARK: - 4. An act may clear a field its build knows; a copy that arrives may not

    @Test func rule4_anActClearsTheStepsAndAnOlderFernletsCopyDoesNot() async throws {
        let (kitchen, id) = try await withBread()
        // An older Fernlet on another device writes the book back without the steps and what it makes.
        kitchen.syncFromAnOlderFernlet("rae", to: "rae")
        #expect(kitchen.book("rae").recipes[0].steps == nil)
        await kitchen.advance(3 * 86_400)
        await kitchen.refresh()
        #expect(kitchen.desk("rae").questions.isEmpty, "nothing anyone typed")
        #expect(kitchen.row(id)?.content.recipe.steps?.count == 2)
        #expect(kitchen.desk("rae").resolver?.recipe(id)?.recipe.steps?.count == 2, "Rae still cooks from them")
        // Her next save starts from what she saw: the steps come back to her book too.
        await kitchen.save("rae", id) { $0.name = "Bread, again" }
        await kitchen.refresh()
        #expect(kitchen.row(id)?.content.recipe.steps?.count == 2)
        #expect(kitchen.book("rae").recipes[0].steps?.count == 2)
        #expect(kitchen.book("rae").recipes[0].notes == "my own note")
        // And clearing them herself clears them for everyone.
        await kitchen.save("rae", id) { $0.steps = nil; $0.makes = nil }
        await kitchen.refresh()
        #expect(kitchen.row(id)?.content.recipe.steps == nil)
        #expect(kitchen.row(id)?.content.recipe.makes == nil)
    }

    @Test func rule4_sharingAnOlderFernletsChangeKeepsWhatItDropped() async throws {
        let wine = KitchenFixtures.food("Wine", protein: 0, carbs: 3, fat: 0, alcohol: 11, barcode: "00000000000017")
        let kitchen = try await SimKitchen.make()
        var stew = KitchenFixtures.recipe("Stew", [wine])
        stew.ingredients[0].householdMeasure = RecipeHouseholdMeasure(label: "glass", gramsPerUnit: 200)
        await kitchen.make("rae", stew, foods: [wine])
        await kitchen.refresh()
        kitchen.syncFromAnOlderFernlet("rae", to: "rae")
        kitchen.book("rae").recipes[0].name = "Stew, typed on the old one"
        await kitchen.refresh()
        await kitchen.advance(90_000)
        await kitchen.refresh()
        kitchen.desk("rae").shareChange(try #require(kitchen.desk("rae").questions.first))
        await kitchen.desk("rae").settled()
        await kitchen.refresh()
        let row = try #require(kitchen.row(stew.id))
        #expect(row.content.recipe.name == "Stew, typed on the old one")
        #expect(row.content.recipe.steps?.map(\.method) == [.mix, .mix])
        #expect(row.content.recipe.makes == stew.makes)
        #expect(row.content.recipe.ingredients[0].householdMeasure == stew.ingredients[0].householdMeasure)
        #expect(row.content.foods.first?.macros.alcohol == 11)
        #expect(row.content.foods.first?.barcode == "00000000000017")
        #expect(row.content.foods.first?.portions == wine.portions)
    }

    @Test func rule4_aDeviceBehindKeepsItsEditAndSaysToUpdate() async throws {
        let (kitchen, id) = try await withBread()
        // The iPad's Fernlet is newer and wrote the row in a newer form.
        let item = HouseholdItemID(uuid: id)
        let pad = await kitchen.house.phone("pad")
        let held = try #require(await pad.session.replica.ownRow(.recipe, item: item))
        let at = kitchen.now.addingTimeInterval(1)
        let header = try await pad.session.edit { replica in
            HouseholdRowHeader(format: HouseholdFormat.body + 1, household: replica.household, kind: HouseholdRowKind(.recipe), item: item,
                               stamp: replica.clock.tick(now: at))
        }
        let draft = try HouseholdAuthoredDraft(header: header, author: pad.member, device: pad.identity.keys.signing, body: held.body)
        let row = try await pad.identity.sign(draft)
        try await pad.session.edit { try $0.commit(row) }
        await kitchen.refresh()
        await kitchen.save("rae", id) { $0.name = "From a device behind" }
        await kitchen.refresh()
        #expect(kitchen.householdNames() == ["Bread"])
        #expect(kitchen.desk("rae").outcomes[item] == .needsUpdate)
        #expect(kitchen.desk("rae").ledger.waiting.count == 1, "the act waits")
        #expect(kitchen.book("rae").recipes[0].name == "From a device behind", "and the save is hers")
        #expect(kitchen.desk("rae").resolver?.recipe(id)?.mayEdit == false)
        let listing = kitchen.desk("rae").listing(names: [:])
        #expect(listing.entries.map(\.mayEdit) == [false] && listing.own[id]?.needsUpdate == true, "Edit is refused, and says why")
        // Taking it out stays possible.
        kitchen.desk("rae").stopSharing(id)
        await kitchen.desk("rae").settled()
        await kitchen.refresh()
        #expect(kitchen.householdNames().isEmpty)
    }

    // MARK: - 5. The photo, the original and where it was last looked at come from the newest own row

    @Test func rule5_thePhotoChangesOnlyByAPhotoAct() async throws {
        let (kitchen, id) = try await withBread()
        kitchen.book("rae").photos[id] = Data("crust".utf8)
        kitchen.desk("rae").photoChanged(id)
        await kitchen.desk("rae").settled()
        await kitchen.refresh()
        let digest = HouseholdSealer.photoDigest(Data("crust".utf8))
        #expect(kitchen.row(id)?.photoDigest == digest)
        // The iPad has no photo of it and fetched another from the page: its save sends neither.
        kitchen.book("pad").photos[id] = Data("a picture from the page".utf8)
        await kitchen.save("pad", id) { $0.servings = 2 }
        await kitchen.refresh()
        #expect(kitchen.row(id)?.photoDigest == digest)
        #expect(kitchen.desk("pad").resolver?.recipe(id)?.photo == .household(digest))
        // Deleting the photo is an act.
        kitchen.book("rae").photos[id] = nil
        kitchen.desk("rae").photoChanged(id)
        await kitchen.desk("rae").settled()
        await kitchen.refresh()
        #expect(kitchen.row(id)?.photoDigest == nil)
    }

    @Test func rule5_sharedAgainFromEitherDeviceItHasItsPhotoAndItsOriginal() async throws {
        let kitchen = try await SimKitchen.make()
        let soup = KitchenFixtures.recipe("Mike's soup", [flour])
        await kitchen.make("mike", soup, foods: [flour])
        await kitchen.refresh()
        let key = try #require(kitchen.row(soup.id, "rae")).key
        let version = try #require(kitchen.desk("rae").version(of: key))
        kitchen.book("rae").add(version.copy)
        let id = version.copy.recipe.id
        kitchen.book("rae").photos[id] = Data("my bowl".utf8)
        kitchen.desk("rae").recipeCreated(id, shares: true, link: version.link)
        await kitchen.desk("rae").settled()
        await kitchen.refresh()
        kitchen.desk("rae").stopSharing(id)
        await kitchen.desk("rae").settled()
        await kitchen.refresh()
        kitchen.sync("rae", to: "pad")
        #expect(kitchen.householdNames() == ["Mike's soup"])
        // The iPad never made the version, and has no photo of it: it held the row.
        kitchen.desk("pad").share([id])
        await kitchen.desk("pad").settled()
        await kitchen.refresh()
        let row = try #require(kitchen.row(id))
        #expect(row.body.original == key)
        #expect(row.photoDigest == HouseholdSealer.photoDigest(Data("my bowl".utf8)))
    }

    // MARK: - 9. What arrives by sync starts just yours

    @Test func rule9_whatArrivesStartsJustYoursAndWhatIsMadeHereFollowsTheSetting() async throws {
        let (kitchen, _) = try await withBread()
        for label in ["rae", "pad"] { kitchen.desk(label).newRecipesStartShared = true }
        // Made on the device outside, with most meals shared.
        let tea = KitchenFixtures.recipe("Made outside", [flour])
        kitchen.book("out").write(tea)
        for recipe in [tea] { kitchen.book("rae").write(recipe) }
        await kitchen.advance(5 * 86_400)
        await kitchen.refresh()
        #expect(kitchen.householdNames() == ["Bread"])
        #expect(kitchen.desk("rae").questions.isEmpty, "nor is it asked about")
        #expect(!kitchen.desk("rae").isShared(tea.id))
        // Made here, it follows the setting; and the switch beats the setting.
        await kitchen.make("rae", KitchenFixtures.recipe("Made here", [flour]), shares: nil)
        await kitchen.make("rae", KitchenFixtures.recipe("Made here, switched off", [flour]), shares: false)
        kitchen.desk("rae").newRecipesStartShared = false
        await kitchen.make("rae", KitchenFixtures.recipe("With the basics", [flour]), shares: nil)
        await kitchen.make("rae", KitchenFixtures.recipe("With the basics, switched on", [flour]), shares: true)
        await kitchen.refresh()
        #expect(kitchen.householdNames() == ["Bread", "Made here", "With the basics, switched on"])
    }

    // MARK: - 10. Own switches differ on purpose

    @Test func rule10_withRecipesOffNothingIsPublishedRemovedOrAsked() async throws {
        let (kitchen, id) = try await withBread()
        try await kitchen.house.phone("rae").session.edit { $0.setPart(.recipes, on: false) }
        kitchen.desk("rae").householdChanged()
        await kitchen.desk("rae").settled()
        #expect(kitchen.desk("rae").shelf.recipes.isEmpty)
        await kitchen.save("rae", id) { $0.name = "Changed while off" }
        await kitchen.refresh()
        #expect(kitchen.householdNames() == ["Bread"])
        #expect(kitchen.desk("rae").ledger.waiting.count == 1, "it waits")
        // On again: what was done goes.
        try await kitchen.house.phone("rae").session.edit { $0.setPart(.recipes, on: true) }
        await kitchen.refresh()
        #expect(kitchen.householdNames() == ["Changed while off"])
    }

    /// "It goes from your book. Recipes are off on this iPhone, so it stays in Maple Street." (spec section 16): now and
    /// when they are switched on again, when the person is asked instead.
    @Test func rule10_deletedWhileRecipesAreOffItStaysInTheHousehold() async throws {
        let (kitchen, id) = try await withBread()
        try await kitchen.house.phone("rae").session.edit { $0.setPart(.recipes, on: false) }
        kitchen.desk("rae").householdChanged()
        await kitchen.desk("rae").settled()
        await kitchen.delete("rae", id)
        await kitchen.advance(5 * 86_400)
        await kitchen.refresh()
        #expect(kitchen.householdNames() == ["Bread"])
        #expect(kitchen.desk("rae").questions.isEmpty, "nothing is asked where they are off")
        try await kitchen.house.phone("rae").session.edit { $0.setPart(.recipes, on: true) }
        await kitchen.refresh()
        #expect(kitchen.householdNames() == ["Bread"])
        #expect(kitchen.desk("rae").questions.first?.kind == .goneFromTheBook(personDeletedIt: true))
    }

    /// Spec section 16: a recipe that came in without the editor follows the setting, and its line says which.
    @Test func rule9_aRecipeThatCameInFollowsTheSettingAndCanBeKeptJustMine() async throws {
        let (kitchen, _) = try await withBread()
        kitchen.desk("rae").newRecipesStartShared = true
        let oats = KitchenFixtures.recipe("Overnight oats", [flour])
        kitchen.book("rae").write(oats)
        kitchen.desk("rae").recipeCameIn(oats.id)
        await kitchen.desk("rae").settled()
        #expect(kitchen.desk("rae").listing(names: [:]).cameIn == [HouseholdCameIn(id: oats.id, name: "Overnight oats", isShared: true)])
        // Keep it just mine.
        kitchen.desk("rae").stopSharing(oats.id)
        kitchen.desk("rae").arrivalWasRead(oats.id)
        await kitchen.desk("rae").settled()
        await kitchen.refresh()
        #expect(kitchen.householdNames() == ["Bread"])
        #expect(kitchen.desk("rae").listing(names: [:]).cameIn.isEmpty)
        // With the basics it starts just hers, and the line says that.
        kitchen.desk("rae").newRecipesStartShared = false
        let tea = KitchenFixtures.recipe("Tea", [flour])
        kitchen.book("rae").write(tea)
        kitchen.desk("rae").recipeCameIn(tea.id)
        #expect(kitchen.desk("rae").listing(names: [:]).cameIn.first?.isShared == false)
        await kitchen.open("rae")
        #expect(kitchen.desk("rae").listing(names: [:]).cameIn.count == 1, "until read, also after a restart")
    }

    @Test func rule10_shareAgainFromADeviceWithRecipesOffPutsNoneUp() async throws {
        let (kitchen, _) = try await withBread()
        let rae = await kitchen.house.phone("rae")
        try await rae.session.edit { $0.setPart(.recipes, on: false) }
        await kitchen.house.cloud.deleteShelf(rae.member.bytes)
        await kitchen.house.refresh(["rae"])
        #expect(await rae.session.replica.status == .ownShelfGone)
        // The iPad hears it too, as 2b's carrier says it once.
        await kitchen.house.refresh(["pad"])
        try await rae.session.edit { $0.shareAgain() }
        await kitchen.house.refresh(["rae"], rounds: 3)
        let onShelf = await kitchen.house.rows(onShelfOf: rae.member, reader: "rae")
        #expect(!onShelf.isEmpty)
        #expect(onShelf.values.allSatisfy { $0.header.kind.known != .recipe })
        // Her iPad, with recipes on, puts them back.
        await kitchen.refresh(["pad"], rounds: 3)
        #expect(await kitchen.house.rows(onShelfOf: rae.member, reader: "pad").values.contains { $0.header.kind.known == .recipe })
    }
}
