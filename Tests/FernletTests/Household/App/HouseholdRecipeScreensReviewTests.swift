import FernletDomainModel
import FoodCatalog
import Foundation
import Testing
@testable import Fernlet
@testable import FernletHousehold

/// What the second review of the recipe screens found (household step 2d, 12 December 2026), as far as it is not drawn: what
/// closes a page, what a page of a recipe only the household has offers, which words a switch and a change card say, and where a
/// hidden name goes.
@MainActor
@Suite struct HouseholdRecipeScreensReviewTests {
    typealias Fix = HouseholdRecipeFixtures

    private func said(_ line: LocalizedStringResource) -> String { String(localized: line) }

    // MARK: - A page whose recipe goes (H3, M5, M6)

    @Test func aPageWithSomethingOpenOverItStaysUntilThatIsClosed() throws {
        let store = HouseholdRecipeSceneStore.make(try #require(HouseholdRecipeTestScenes.scene(named: "book1")))
        let id = Fix.chili.id, page = RecipeBookOpenTarget(id: id, isSaved: false, isHouseholds: true)
        func closes() -> Bool { page.closes(isThere: store.recipeOnScreen(id, isSaved: false) != nil, on: store.household.recipes) }
        #expect(!closes())
        store.household.holdRecipe(id)
        store.household.takeOutForTesting(Fix.key(Fix.chili, by: Fix.rae))
        #expect(!closes() && store.household.recipes.withAPage.contains(id), "my version is being typed, or dinner is half cooked")
        // What is being cooked still adds up, from the foods it came with.
        #expect(Set(store.foods(of: Fix.chili).map(\.id)).isSuperset(of: Fix.chili.ingredients.map(\.foodItemId)))
        #expect(store.recipesForNesting(of: Fix.chili).map(\.id) == [id])
        store.household.letGoOfRecipe(id)
        #expect(closes() && !store.household.recipes.withAPage.contains(id))
        // With nothing open over it, it closes at once; another page's hold does not keep it.
        var gone = store.household.recipes
        gone.held = HouseholdHeldRecipe(id: Fix.garlic.id, recipe: try #require(gone.shown[Fix.garlic.id]))
        #expect(page.closes(isThere: false, on: gone))
    }

    @Test func aHouseholdPageClosesWhenThereIsNoHouseholdLeftToShow() {
        let off = HouseholdRecipeBoard()
        #expect(RecipeBookOpenTarget(id: Fix.chili.id, isSaved: false, isHouseholds: true).closes(isThere: false, on: off),
                "recipes switched off, left, or the duress code")
        #expect(!RecipeBookOpenTarget(id: Fix.oats.id, isSaved: false).closes(isThere: false, on: off), "today's book keeps its page")
    }

    @Test func onlyTheHouseholdsRecipesAreHeldAndADecoyHoldsNone() throws {
        let store = HouseholdRecipeSceneStore.make(try #require(HouseholdRecipeTestScenes.scene(named: "book1")))
        store.household.holdRecipe(Fix.rice.id)
        #expect(store.household.recipes.held == nil, "her own is in her book whatever happens there")
        store.household.holdRecipe(Fix.chili.id)
        #expect(store.household.recipes.held?.id == Fix.chili.id)
        store.household.forget()
        #expect(store.household.recipes.held == nil)
    }

    // MARK: - One's own that the book doesn't hold (H2)

    @Test func ownRecipeOnlyTheHouseholdHasIsSaidToBeShared() throws {
        var board = Fix.board()
        let (entry, _) = Fix.entry(Fix.rice, by: Fix.mike)
        let only = HouseholdRecipeEntry(key: entry.key, recipeID: entry.recipeID, name: entry.name, nameIsScreened: false, addedBy: Fix.mike,
                                        mayEdit: true, isInTheBook: false, mayRemoveForEveryone: false)
        board.listing.entries = board.listing.entries.map { $0.recipeID == only.recipeID ? only : $0 }
        board.listing.own[Fix.rice.id] = nil
        let page = try #require(board.page(Fix.rice.id, isOwn: false))
        #expect(!page.isInTheBook && !page.isOthers && page.mayEdit, "no notes, no photo to take, no switch; Edit puts it back first")
        #expect(page.tagLine.map(said) == "You" && page.whoChangesIt == nil)
        #expect(board.standing(Fix.rice.id).isShared && HouseholdEditorSwitch().isOn(for: Fix.rice.id, on: board), "the editor's switch is on")
        #expect(board.deletion(Fix.rice.id).map { said($0.button) } == "Delete for everyone")
        #expect(board.page(Fix.oats.id, isOwn: true)?.isInTheBook == true && board.page(Fix.chili.id, isOwn: false)?.isInTheBook == false)
    }

    // MARK: - The switch's line (M3, L4)

    @Test func switchedOffItIsOnlyYoursOnceTheOthersHaveItNoMore() {
        func line(_ change: (inout HouseholdOwnRecipeStanding) -> Void) -> String {
            var standing = HouseholdOwnRecipeStanding()
            change(&standing)
            return said(HouseholdRecipeWording.switchLine(standing, isOn: standing.isShared, isAVersion: false, household: "Maple Street", device: "iPhone"))
        }
        func out(_ wait: HouseholdRecipeWait?) -> String { line { $0.isStillOutThere = true; $0.isWaiting = true; $0.waits = wait } }
        #expect(line { _ in } == "Only you can see it.")
        #expect(out(.offline) == "The others see it until this iPhone is online.")
        #expect(out(.noICloud) == "The others see it until you sign in to iCloud.")
        #expect(out(.paused) == "The others see it until Maple Street isn't paused.")
        #expect(out(.iCloudFull) == "The others can still see it for now." && out(.ownThingsGone) == out(.noRoomToShare))
        #expect(out(nil) == "Only you can see it.", "the moment before it goes")
        #expect(line { $0.isTooLarge = true } == "Too big to share, so it's only in your book.")
        #expect(line { $0.isTooLarge = true; $0.isShared = true } == "Too big to share now. The others still have the one from before.")
    }

    // MARK: - Names (M7, L8)

    @Test func aHiddenOrMissingNameIsLeftOutOfTheSentence() {
        func original(_ name: String?, screened: Bool = false, by somebody: HouseholdAddedBy? = nil) -> HouseholdOriginal {
            let person = somebody ?? Fix.rae
            return HouseholdOriginal(key: Fix.key(Fix.chili, by: person), name: name, nameIsScreened: screened, addedBy: person, isThere: true)
        }
        #expect(HouseholdRecipeWording.from(original("a bad word", screened: true)) == "From Rae's recipe")
        #expect(HouseholdRecipeWording.theirs(original("a bad word", screened: true)) == "Rae's recipe")
        #expect(HouseholdRecipeWording.from(original(nil)) == "From Rae's recipe" && HouseholdRecipeWording.from(original(nil, by: Fix.mike)) == "From your recipe")
        #expect(HouseholdRecipeWording.from(original("Chili")) == "From Rae's Chili")
        var board = Fix.board()
        let nobody = HouseholdAddedBy(member: Fix.rae.member, name: nil, isMe: false, hasLeft: false)
        let (entry, _) = Fix.entry(Fix.chili, by: nobody)
        board.listing.entries = board.listing.entries.map { $0.recipeID == entry.recipeID ? entry : $0 }
        #expect(board.page(Fix.chili.id, isOwn: false)?.whoChangesIt.map(said) == "Only the person who shared it can change this recipe.")
    }

    @Test func aHiddenNameIsHiddenWhereverTheRecipeGoes() throws {
        let recipe = try #require(Fix.board().shown[Fix.garlic.id]).named("Hidden name")
        #expect(recipe.recipe.name == "Hidden name" && recipe.content.foods == Fix.foods && recipe.recipe.ingredients == Fix.garlic.ingredients)
    }

    // MARK: - What changed (M8, M9)

    @Test func whereEverythingIsTheirsThereIsNothingToUse() {
        let all = Fix.offer(one: false).changes
        #expect(HouseholdRecipeWording.bringsAnything(all) && HouseholdRecipeWording.bringsAnything([]))
        let beans = all.filter { !$0.comesAlong }
        #expect(beans.count == 1 && !HouseholdRecipeWording.bringsAnything(beans))
        #expect(HouseholdRecipeWording.changed(beans) == "Kidney beans went from 1 can to 2 can. Yours is different, so it stays.")
        #expect(HouseholdRecipeWording.changed(all.filter { $0.yours == nil && $0.comesAlong }.suffix(1)) == "Added: Lime. Yours hasn't changed.")
    }

    @Test func foodsAreNamedInTheAppsLanguage() throws {
        let spanish = try #require(FoodNames(localization: "es"))
        let english = "Egg, whole, raw"
        let drawn = spanish.name(for: english)
        try #require(drawn != english, "a catalog food with a Spanish name")
        FoodNames.$testOverride.withValue(spanish) {
            let line = HouseholdKeptLine(name: english, quantity: 1, unit: "g")
            let row = HouseholdRecipeWording.row(HouseholdOriginalChange(kind: .removed(line), comesAlong: true, yours: nil))
            #expect(row.title == drawn)
            #expect(HouseholdRecipeWording.sentence(.added(line)).contains(drawn))
            #expect(HouseholdRecipeWording.mark(.insteadOf(english))?.contains(drawn.lowercasedFirst) == true)
        }
    }

    // MARK: - The book (L2, L11)

    @Test func theRecipesThisFernletCantReadFollowTheFilter() {
        var board = Fix.board()
        board.listing.unreadable = [Fix.rae, Fix.sam]
        func shown(_ filter: RecipeBookFilter, _ query: String = "") -> [String?] { board.unreadable(under: filter, query: query).map(\.name) }
        #expect(shown(RecipeBookFilter()) == ["Rae", "Sam"])
        #expect(shown(RecipeBookFilter(), "chili").isEmpty)
        #expect(shown(RecipeBookFilter(show: .web)).isEmpty && shown(RecipeBookFilter(show: .products)).isEmpty)
        #expect(shown(RecipeBookFilter(show: .yours, addedBy: .people([.member(Fix.rae.member)]))) == ["Rae"])
        #expect(shown(RecipeBookFilter(addedBy: .justMe)).isEmpty)
    }

    @Test func theIndexSaysWhatTheListingDoes() {
        var board = Fix.board()
        #expect(board.listing.entries.allSatisfy { board.entry($0.recipeID) == $0 })
        #expect(board.versions(of: Fix.key(Fix.chili, by: Fix.rae)).map(\.name) == ["Turkey chili, milder", "Turkey chili, no beans"])
        let twice = HouseholdCopyGroup.Copy(id: Fix.banana.id, addedBy: "Sam")
        board.listing.copyGroups = [HouseholdCopyGroup(household: "Maple Street", madeAt: Date(), copies: [twice]),
                                    HouseholdCopyGroup(household: "Oak Road", madeAt: Date(), copies: [HouseholdCopyGroup.Copy(id: Fix.banana.id, addedBy: "Rae")])]
        #expect(board.copy(Fix.banana.id)?.group == 0 && board.copy(Fix.banana.id)?.addedBy == "Sam" && board.copy(Fix.oats.id) == nil)
        board.listing.entries = []
        #expect(board.entry(Fix.chili.id) == nil)
    }
}
