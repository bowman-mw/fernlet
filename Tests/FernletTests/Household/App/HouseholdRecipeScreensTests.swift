import FernletDomainModel
import FernletUI
import Foundation
import SwiftUI
import Testing
import UIKit
@testable import Fernlet
@testable import FernletHousehold

/// The recipe screens in a household (step 2d, spec section 16): every drawn state has a scene that draws, the words are the
/// approved English, and the readings the screens make of the household's recipes are the drawings'. And with no household
/// everything is today's.
@MainActor
@Suite struct HouseholdRecipeScreensTests {
    typealias Fix = HouseholdRecipeFixtures

    // MARK: - Scenes

    @Test(arguments: HouseholdRecipeTestScenes.names) func everySceneDraws(_ name: String) throws {
        let scene = try #require(HouseholdRecipeTestScenes.scene(named: name))
        let store = HouseholdRecipeSceneStore.make(scene)
        #expect(store.household.recipes == scene.board && store.householdRecipes == nil, "a fixture, with nothing real behind it")
        if case .page(let id) = scene.screen { #expect(store.recipeOnScreen(id, isSaved: false) != nil) }
        // It lays out on the smallest phone, at the default size and at AX3.
        for size in [DynamicTypeSize.large, .accessibility3] {
            let host = UIHostingController(rootView: HouseholdRecipeTestSceneHost(name: name).environment(\.dynamicTypeSize, size))
            host.view.frame = CGRect(x: 0, y: 0, width: 375, height: 667)
            host.view.layoutIfNeeded()
            #expect(host.view.bounds.width == 375)
        }
    }

    @Test func thereIsNoOtherScene() {
        #expect(HouseholdRecipeTestScenes.scene(named: "no such scene") == nil)
        #expect(Set(HouseholdRecipeTestScenes.names).count == HouseholdRecipeTestScenes.names.count)
        #expect(Set(HouseholdRecipeTestScenes.names).isDisjoint(with: HouseholdTestScenes.names + HouseholdJoinTestScenes.names))
    }

    // MARK: - Words

    private func said(_ line: LocalizedStringResource) -> String { String(localized: line) }

    @Test func theWordsAreTheApprovedEnglish() {
        #expect(said(HouseholdRecipeCopy.shareWith("Maple Street")) == "Share with Maple Street")
        #expect(said(HouseholdRecipeCopy.shareOn) == "With its photo and the foods it uses. Only you can change it.")
        #expect(said(HouseholdRecipeCopy.waitsOnline("iPhone")) == "Goes in when this iPhone is online.")
        #expect(said(HouseholdRecipeCopy.nobodyCanChange) == "Nobody can change this recipe now. You can make your own version.")
        #expect(said(HouseholdRecipeCopy.takeOutTitle("Turkey chili", household: "Maple Street")) == "Take Turkey chili out of Maple Street?")
        #expect(said(HouseholdRecipeCopy.takeOutLine)
            == "It goes for everyone here, and stays in your book. Versions others made stay. So do meals already logged.")
        #expect(said(HouseholdRecipeCopy.deleteLine("Maple Street"))
            == "It goes for everyone in Maple Street, not just for you. Versions others made stay. So do meals already logged. Fernlet can't undo this.")
        #expect(said(HouseholdRecipeCopy.copiesTitle(15, household: "Maple Street")) == "15 recipes from Maple Street are in your book")
        #expect(said(HouseholdRecipeCopy.copiesTitle(1, household: "Maple Street")) == "1 recipe from Maple Street is in your book")
        #expect(said(HouseholdRecipeCopy.dinnersNotCounted(1, device: "iPad")) == "1 dinner isn't counted: its recipe isn't on this iPad.")
        #expect(said(HouseholdRecipeCopy.dinnersNotCounted(2, device: "iPad")) == "2 dinners aren't counted: their recipes aren't on this iPad.")
        #expect(said(HouseholdRecipeCopy.putInButton(3)) == "Put in 3 recipes" && said(HouseholdRecipeCopy.putInButton(1)) == "Put in 1 recipe")
        #expect(said(HouseholdRecipeCopy.reportLine("Rae", household: "Maple Street"))
            == "It stops showing on your devices, and Rae is blocked, in Maple Street too. The report stays on your device.")
    }

    // MARK: - The editor's switch

    /// Screens H1 of the second review: an untouched switch does nothing at a save, whatever happened while the editor was open.
    @Test func onlyASwitchThePersonMovedDoesAnything() {
        let notReadYet = HouseholdRecipeBoard(), board = Fix.board(), shared = Fix.rice.id, justHers = Fix.oats.id
        #expect(board.standing(shared).isShared && !board.standing(justHers).isShared)
        var control = HouseholdEditorSwitch()
        // Opened before the household was read, saved after: it shows off, then on, and the recipe is not taken out.
        #expect(!control.isOn(for: shared, on: notReadYet) && control.isOn(for: shared, on: board))
        #expect(control.change(of: shared, on: board) == nil && control.change(of: justHers, on: board) == nil)
        // Her other device took it out, or put it in, meanwhile: it stays so.
        var takenOut = board
        takenOut.listing.own[shared]?.isShared = false
        #expect(control.change(of: shared, on: takenOut) == nil && !control.isOn(for: shared, on: takenOut))
        // Moved: what she said, and nothing where it stands so already, or where recipes are off here.
        control.moved = false
        #expect(control.change(of: shared, on: board) == false && control.change(of: justHers, on: board) == nil)
        #expect(control.change(of: shared, on: takenOut) == nil && control.change(of: shared, on: notReadYet) == nil)
        control.moved = true
        #expect(control.change(of: justHers, on: board) == true && control.isOn(for: justHers, on: board))
        // A new one starts as the household's setting says until she moves it.
        var setting = board
        setting.listing.newRecipesStartShared = true
        #expect(HouseholdEditorSwitch().isOn(for: nil, on: setting))
        #expect(!HouseholdEditorSwitch(moved: false).isOn(for: nil, on: setting))
    }

    // MARK: - Tags and the book

    @Test func onlyWhatOthersSeeHasATag() {
        let board = Fix.board()
        #expect(board.tileTag(Fix.oats.id) == nil, "just hers: no tag")
        #expect(board.tileTag(Fix.rice.id)?.line == "You")
        #expect(board.tileTag(Fix.garlic.id)?.line == "Rae" && board.tileTag(Fix.garlic.id)?.spokenLine == "added by Rae")
        #expect(board.tileTag(Fix.chili.id)?.line == "Rae · 2\u{00A0}versions")
        #expect(board.tileTag(Fix.chili.id)?.spokenLine == "added by Rae, 2 versions")
        #expect(HouseholdRecipeBoard().tileTag(Fix.chili.id) == nil)
    }

    private func catalog(_ board: HouseholdRecipeBoard, recipes: [RecipeDefinition]? = nil) -> RecipeBookCatalog {
        RecipeBookCatalog(recipes: recipes ?? Fix.own, savedRecipes: [Fix.matcha], products: [], foodItems: Fix.foods, household: board)
    }

    @Test func everyonesRecipesAreInTheBookAndTheFilterPicksPeople() throws {
        let board = Fix.board(), entries = catalog(board).entries
        let names = { (filter: RecipeBookFilter) in
            filter.groups(of: entries, query: "").flatMap(\.entries).map(\.name)
        }
        #expect(names(RecipeBookFilter()).count == 12, "nine of the household's, two of hers alone, one from the web")
        #expect(board.authors.map(\.name) == ["You", "Rae", "Sam"])
        var filter = RecipeBookFilter(show: .yours, sort: .alphabetical)
        filter.addedBy = RecipeBookAddedBy.anyone.toggling(.member(Fix.mike.member)).toggling(.member(Fix.rae.member))
        #expect(names(filter) == ["Chicken rice bowl", "Garlic bread", "Lentil soup", "Pesto pasta", "Turkey chili", "Turkey chili, milder"])
        filter.addedBy = .justMe
        #expect(names(filter) == ["Iced latte", "Overnight oats"], "only what nobody else can see")
        #expect(filter.isFiltered)
        // Taking the last person off is Anyone again, and somebody who is gone from the list drops out.
        #expect(RecipeBookAddedBy.people([.member(Fix.rae.member)]).toggling(.member(Fix.rae.member)) == .anyone)
        #expect(RecipeBookAddedBy.people([.copied("Nobody")]).keeping(board.authors) == .anyone)
    }

    @Test func withoutAHouseholdTheBookIsExactlyTodays() {
        let plain = catalog(HouseholdRecipeBoard()).entries
        let today = RecipeBookCatalog(recipes: Fix.own, savedRecipes: [Fix.matcha], products: [], foodItems: Fix.foods).entries
        #expect(plain == today && plain.allSatisfy { $0.author == nil && $0.copyGroup == nil })
        #expect(RecipeBookFilter().groups(of: plain, query: "").map(\.kind) == [.yours, .web])
        #expect(HouseholdRecipeBoard().authors.isEmpty, "no Added by in the filter")
        #expect(HouseholdRecipeBoard().page(Fix.rice.id, isOwn: true) == nil && HouseholdRecipeBoard().deletion(Fix.rice.id) == nil)
        #expect(HouseholdRecipeBoard().photoDeletion(Fix.rice.id) == nil)
        #expect(!HouseholdBuild.isSwitchedOn, "and an ordinary build has no household")
    }

    @Test func copiesAreAGroupOfTheirOwnThatFolds() throws {
        let scene = try #require(HouseholdRecipeTestScenes.scene(named: "left1"))
        let groups = RecipeBookFilter().groups(of: catalog(scene.board, recipes: scene.book).entries, query: "")
        #expect(groups.map(\.id) == ["yours", "copies-0", "web"])
        #expect(groups[1].entries.map(\.name) == ["Banana bread", "Garlic bread", "Turkey chili"])
        #expect(scene.board.tileTag(Fix.banana.id)?.line == "Sam")
        #expect(scene.board.authors.map(\.name) == ["Rae", "Sam"], "Added by finds who added each, after leaving too")
        let stored = RecipeBookFilter.storedFolds([.web], copies: true)
        #expect(RecipeBookFilter.foldsCopies(stored) && RecipeBookFilter.foldedKinds(from: stored) == [.web])
        #expect(!RecipeBookFilter.foldsCopies(RecipeBookFilter.storedFolds([.web], copies: false)))
    }

    // MARK: - The page

    @Test func whoMayDoWhatOnAPage() throws {
        let board = Fix.board()
        let mine = try #require(board.page(Fix.rice.id, isOwn: true)), hers = try #require(board.page(Fix.chili.id, isOwn: false))
        #expect(mine.mayEdit && !mine.isOthers && mine.tagLine.map(said) == "You" && mine.whoChangesIt == nil)
        #expect(hers.isOthers && !hers.mayEdit && hers.tagLine.map(said) == "Added by Rae")
        #expect(hers.whoChangesIt.map(said) == "Only Rae can change this recipe.")
        #expect(hers.versions.map(\.name) == ["Turkey chili, milder", "Turkey chili, no beans"])
        #expect(hers.versions.map { said(HouseholdVersionsCard.whose($0.addedBy)) } == ["Your version", "Sam's version"])
        let alone = try #require(board.page(Fix.oats.id, isOwn: true))
        #expect(alone.tagLine == nil && alone.standing?.isShared == false, "just yours: the switch, off, and no tag")
        let left = try #require(Fix.board(samHasLeft: true).page(Fix.banana.id, isOwn: false))
        #expect(left.whoChangesIt.map(said) == "Nobody can change this recipe now. You can make your own version.")
        let version = try #require(board.page(Fix.milder.id, isOwn: true))
        #expect(version.tagLine.map(said) == "Your version" && version.versionOf?.addedBy.name == "Rae")
    }

    @Test(arguments: [("mine", "With its photo and the foods it uses. Only you can change it."),
                      ("wait1", "Goes in when this iPhone is online."), ("wait2", "Goes in when you sign in to iCloud."),
                      ("wait3", "Waits: your iCloud is full."), ("ver2", "Off keeps this version just for you."), ("justme", "Only you can see it.")])
    func theSwitchSaysWhatItMeansOrWhyItWaits(_ scene: String, _ line: String) throws {
        let drawn = try #require(HouseholdRecipeTestScenes.scene(named: scene))
        guard case .page(let id) = drawn.screen, let page = drawn.board.page(id, isOwn: true), let standing = page.standing else {
            Issue.record("not a page of one's own")
            return
        }
        #expect(said(HouseholdRecipeWording.switchLine(standing, isOn: standing.isShared, isAVersion: page.versionOf != nil,
                                                       household: "Maple Street", device: "iPhone")) == line)
    }

    @Test func deletingSaysWhoseItGoesFrom() throws {
        let store = HouseholdRecipeSceneStore.make(try #require(HouseholdRecipeTestScenes.scene(named: "mine")))
        var board = Fix.board()
        #expect(store.householdDeletion(of: Fix.rice, perform: {}) != nil)
        #expect(board.deletion(Fix.rice.id).map { said($0.button) } == "Delete for everyone")
        #expect(store.householdDeletion(of: Fix.oats, perform: {}) == nil, "just hers: today's question")
        let inside = try #require(board.deletion(Fix.rice.id, isUsedByAnother: true))
        #expect(inside.message.hasSuffix("\n\nYour shared recipes that use it keep a copy of it."))
        #expect(board.photoDeletion(Fix.rice.id) == "It goes for everyone in Maple Street too. Fernlet can't undo this.")
        // With recipes off on this device it goes from the book only, and the question says so.
        board = HouseholdRecipeBoard()
        board.listing.sharedWhileOff = [Fix.rice.id]
        board.household = "Maple Street"
        board.device = "iPhone"
        let off = try #require(board.deletion(Fix.rice.id))
        #expect(off.message == "It goes from your book. Recipes are off on this iPhone, so it stays in Maple Street.")
        #expect(said(off.button) == "Delete from my book")
    }

    // MARK: - Versions

    @Test func whatChangedIsSaidInWords() {
        #expect(HouseholdRecipeWording.changed(Fix.offer(one: true).changes) == "Cumin went from 1 tsp to 2 tsp. Yours hasn't changed.")
        #expect(HouseholdRecipeWording.changed(Fix.offer(one: false).changes) == "3 things changed. Yours hasn't changed.")
        let rows = Fix.offer(one: false).changes.map(HouseholdRecipeWording.row)
        #expect(rows.map(\.title) == ["Cumin", "Lime", "Kidney beans"])
        #expect(rows[0].detail == "Was 1 tsp, now 2 tsp")
        #expect(rows[2].detail == "Was 1 can, now 2 can. You use black beans, so yours stays.")
    }

    @Test func theEditorMarksWhatIsNotTheOriginals() {
        let draft = Fix.draft(isPage: false)
        let marks = HouseholdRecipeWording.marks(draft.seed.ingredients, beside: draft.link.kept)
        let byName = Dictionary(draft.seed.ingredients.map { ($0.name, marks[$0.id]) }, uniquingKeysWith: { first, _ in first })
        #expect(byName["Black beans"] == "Was kidney beans" && byName["Carrot"] == "New in yours")
        #expect(byName["Cumin"] == .some(nil) && byName["Ground turkey"] == .some(nil))
        #expect(HouseholdRecipeWording.from(draft.source) == "From Rae's Turkey chili")
    }

    // MARK: - Planning

    @Test func aPlannedRecipeThatIsElsewhereIsOnePlainRow() throws {
        let store = HouseholdRecipeSceneStore.make(try #require(HouseholdRecipeTestScenes.scene(named: "plan")))
        #expect(store.plannedElsewhere(on: store.todayKey).map(\.name) == ["Turkey chili"])
        #expect(store.missingDinnerCount(on: [store.todayKey]) == 1)
        #expect(store.recipesToPlan.map(\.name) == (Fix.own + [Fix.matcha]).map(\.name).sorted())
        let inside = HouseholdRecipeSceneStore.make(try #require(HouseholdRecipeTestScenes.scene(named: "book1")))
        #expect(inside.recipesToPlan.contains { $0.id == Fix.garlic.id }, "in the household, everyone's can be planned")
        let list = inside.groceryListText(for: [FernletStore.GrocerySelection(recipe: Fix.chili, yieldOverride: nil,
                                                                             foods: inside.household.recipes.foods(of: Fix.chili.id))])
        #expect(list.localizedCaseInsensitiveContains("kidney beans"), "and bought for, from the foods it came with")
    }

    @Test func aHiddenNameIsNotShown() throws {
        let store = HouseholdRecipeSceneStore.make(try #require(HouseholdRecipeTestScenes.scene(named: "book1")))
        var board = Fix.board()
        let bad = HouseholdRecipeEntry(key: Fix.key(Fix.garlic, by: Fix.rae), recipeID: Fix.garlic.id, name: "a bad word", nameIsScreened: true,
                                       addedBy: Fix.rae, mayEdit: false, isInTheBook: false, mayRemoveForEveryone: false)
        board.listing.entries = board.listing.entries.map { $0.recipeID == bad.recipeID ? bad : $0 }
        store.household.stage(store.household.model, recipes: board)
        #expect(store.recipeOnScreen(Fix.garlic.id, isSaved: false)?.name == "Hidden name")
        #expect(catalog(board).entries.contains { $0.name == "Hidden name" } && !catalog(board).entries.contains { $0.name == "a bad word" })
        #expect(store.recipesToPlan.allSatisfy { $0.name != "a bad word" })
    }

    // MARK: - Leaving

    @Test func leavingWithRecipesOffSaysSoFirst() throws {
        let off = try #require(HouseholdRecipeTestScenes.scene(named: "leaveoff")), on = try #require(HouseholdRecipeTestScenes.scene(named: "leave"))
        #expect(off.model.othersRecipesAreNotHere && !on.model.othersRecipesAreNotHere)
        #expect(said(HouseholdPageCopy.leaveRecipesOff("iPhone"))
            == "Recipes are off on this iPhone, so the others' recipes aren't copied. To keep them, turn on Recipes first.")
    }
}
