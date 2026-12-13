import AppServices
import FernletDomainModel
import FernletUI
import FoodCatalog
import Foundation
import SwiftUI
import Testing
import UIKit
@testable import Fernlet
@testable import FernletHousehold

/// The products and foods screens in a household (step 2e): every drawn state has a scene that draws, the words are the approved
/// ones in all three languages, and what the screens read of the household's foods is what the drawings show. And with no
/// household, with products switched off here and in a decoy, everything is today's.
@MainActor
@Suite struct HouseholdFoodScreensTests {
    typealias Fix = HouseholdFoodFixtures

    // MARK: - Scenes

    @Test(arguments: HouseholdFoodTestScenes.names) func everySceneIsAFixtureWithItsFoodThere(_ name: String) throws {
        let scene = try #require(HouseholdFoodTestScenes.scene(named: name))
        let made = HouseholdFoodSceneStore.make(scene)
        #expect(made.store.household.foods == scene.board && made.store.householdFoods == nil, "a fixture, with nothing real behind it")
        if case .food(let id) = scene.screen { #expect(scene.board.entry(id) != nil) }
    }

    /// On the smallest phone, at the default size and at AX3, every scene's screen comes up and nothing on it is wider than the
    /// screen: a page that scrolls has to scroll one way only.
    @Test(arguments: HouseholdFoodTestScenes.names) func everySceneFitsAcrossTheSmallestPhone(_ name: String) async throws {
        let phone = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        for size in [DynamicTypeSize.large, .accessibility3] {
            let window = UIWindow(windowScene: phone)
            window.frame = CGRect(x: 0, y: 0, width: 375, height: 667)
            window.rootViewController = UIHostingController(rootView: HouseholdFoodTestSceneHost(name: name).environment(\.dynamicTypeSize, size))
            window.isHidden = false
            defer { window.isHidden = true }
            let isUp = await HouseholdAppRig.wait { Self.pages(in: window).contains { $0.contentSize.height > 100 } }
            #expect(isUp, "\(size): the screen never came up")
            window.layoutIfNeeded()
            for page in Self.pages(in: window) {
                #expect(page.contentSize.width <= page.bounds.width + 1 && page.bounds.width <= 375, "\(size): \(page.contentSize.width) pt in \(page.bounds.width)")
            }
            window.rootViewController?.dismiss(animated: false)
        }
    }

    /// Every scroll view in `window`, those of a sheet over it included.
    private static func pages(in window: UIWindow) -> [UIScrollView] {
        var found: [UIScrollView] = [], waiting: [UIView] = [window]
        // R2: each view of the window once.
        while let view = waiting.popLast() {
            if let page = view as? UIScrollView, !(page is UITextView), page.bounds.width > 0 { found.append(page) }
            waiting += view.subviews
        }
        return found
    }

    @Test func thereIsNoOtherScene() {
        #expect(HouseholdFoodTestScenes.scene(named: "no such scene") == nil)
        let names = HouseholdFoodTestScenes.names
        #expect(Set(names).count == names.count)
        #expect(Set(names).isDisjoint(with: HouseholdTestScenes.names + HouseholdJoinTestScenes.names + HouseholdRecipeTestScenes.names))
    }

    // MARK: - Words

    /// What the catalog holds for `key` in `language`, as it is committed.
    private static func catalog() throws -> [String: Any] {
        let data = try Data(contentsOf: RepoRoot.url.appendingPathComponent("App/Fernlet/Localizable.xcstrings"))
        let file = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        return try #require(file["strings"] as? [String: Any])
    }

    private static func said(_ key: String, _ language: String, in catalog: [String: Any]) -> (value: String, state: String)? {
        let entry = catalog["household.foods." + key] as? [String: Any], all = entry?["localizations"] as? [String: Any]
        guard let unit = (all?[language] as? [String: Any])?["stringUnit"] as? [String: Any],
              let value = unit["value"] as? String, let state = unit["state"] as? String else { return nil }
        return (value, state)
    }

    /// The owner approved these on 2026-12-12 (`words_2e.txt`).
    @Test func theWordsAreTheApprovedOnes() throws {
        let catalog = try Self.catalog()
        let approved: [(key: String, en: String, es: String, mx: String)] = [
            ("book.row.line", "What you've scanned and made by hand", "Lo que has escaneado y hecho a mano", "Lo que escaneaste e hiciste a mano"),
            ("page.empty", "Nothing here yet. Scan a product, or add a food by hand.", "Todavía no hay nada. Escanea un producto o añade un alimento a mano.",
             "Todavía no hay nada. Escanea un producto o agrega un alimento a mano."),
            ("share.on", "Anyone here can log it. Only you can change it.", "Cualquiera de aquí puede registrarlo. Solo tú puedes cambiarlo.",
             "Cualquiera de aquí puede registrarlo. Solo tú puedes cambiarlo."),
            ("page.nobody", "Nobody can change this now. You can make your own version.", "Ya nadie puede cambiarlo. Puedes hacer tu propia versión.",
             "Ya nadie puede cambiarlo. Puedes hacer tu propia versión."),
            ("amount.onlyYou", "Only you see how much you had.", "Solo tú ves cuánto has tomado.", "Solo tú ves cuánto comiste."),
            ("takeOut.line", "It goes for everyone here, and stays in your foods. Versions others made stay. So do recipes that use it and meals already logged.",
             "Desaparece para todos los de aquí, y sigue en tus alimentos. Las versiones de los demás se quedan. Las recetas que lo usan y las comidas ya registradas, también.",
             "Desaparece para todos los de aquí, y sigue en tus alimentos. Las versiones de los demás se quedan. Las recetas que lo usan y las comidas ya registradas, también."),
            ("delete.mine.line", "It goes from your foods. Recipes that use it keep its numbers, and meals already logged stay. Fernlet can't undo this.",
             "Desaparece de tus alimentos. Las recetas que lo usan conservan sus valores, y las comidas ya registradas se quedan. Fernlet no puede deshacer esto.",
             "Desaparece de tus alimentos. Las recetas que lo usan conservan sus valores, y las comidas ya registradas se quedan. Fernlet no puede deshacer esto.")
        ]
        for line in approved {
            #expect(Self.said(line.key, "en", in: catalog)?.value == line.en, "\(line.key)")
            #expect(Self.said(line.key, "es", in: catalog)?.value == line.es, "\(line.key)")
            #expect(Self.said(line.key, "es-MX", in: catalog)?.value == line.mx, "\(line.key)")
        }
        // Every Spanish line of the step waits for the Spanish review.
        for key in catalog.keys where key.hasPrefix("household.foods.") {
            let short = String(key.dropFirst("household.foods.".count))
            for language in ["es", "es-MX", "es-419"] { #expect(Self.said(short, language, in: catalog)?.state == "needs_review", "\(key) \(language)") }
        }
    }

    private func plain(_ line: LocalizedStringResource) -> String { String(localized: line) }

    @Test func sentencesSayTheirNamesAndNumbers() {
        #expect(plain(HouseholdFoodCopy.bookRow(38)) == "Products and foods · 38")
        #expect(plain(HouseholdFoodCopy.inHousehold("Maple Street", count: 31)) == "Maple Street · 31")
        #expect(plain(HouseholdFoodCopy.takeOutTitle("Oat crunch cereal", household: "Maple Street")) == "Take Oat crunch cereal out of Maple Street?")
        #expect(plain(HouseholdFoodCopy.deleteLine("Maple Street"))
            == "It goes for everyone in Maple Street, not just for you. Versions others made stay. So do recipes that use it and meals already logged. Fernlet can't undo this.")
        #expect(HouseholdFoodRow.spoken(Fix.entry(Fix.cereal, by: Fix.rae)) == "Oat crunch cereal, added by Rae, Serving: 40 g")
        #expect(HouseholdFoodRow.spoken(Fix.just(Fix.skyr)) == "Skyr, plain, Serving: 170 g")
        let report = PeerReportSubject.householdFood(Fix.rae.member, displayName: "Rae", household: "Maple Street")
        #expect(report.titleText == Text(HouseholdFoodCopy.reportTitle) && report.content == .householdFood)
    }

    // MARK: - The page's chips and the book

    @Test func theChipsCountWhatTheyList() {
        let board = Fix.board()
        #expect(board.entries(.all).count == 14 && board.entries(.household).count == 10 && board.entries(.justMine).count == 4)
        #expect(plain(HouseholdFoodChips.title(.justMine, count: 7, household: "Maple Street")) == "Just you · 7")
        #expect(board.entries(.household, kind: .byHand).map(\.food.name) == ["Grandma's chili base", "Sourdough, our loaf"])
        #expect(board.entries(.all, matching: "crunch cereal").count == 2, "two people's are two rows")
        #expect(board.countsToPutIn == [.scanned: 3, .byHand: 1])
    }

    /// Somebody put a food in under the id of Rae's, with a name that sorts after hers: each has its own page, and the id, as a
    /// scan, a tile and a tag hold it, goes on meaning hers.
    @Test func oneUnderAnothersIdHasAPageAndTakesNothingOver() {
        var planted = Fix.samsCereal
        planted.id = Fix.webCereal.id
        planted.name = "Zzz crackers"
        planted.tags = ["web-import"]
        var theirs = Fix.entry(planted, by: Fix.sam)
        theirs.answersForItsID = false
        let hers = Fix.entry(Fix.webCereal, by: Fix.rae)
        for all in [[hers, theirs], [theirs, hers]] {
            let board = Fix.board(all)
            #expect(board.entry(planted.id) == hers && board.tag(planted.id)?.name == "Rae")
            #expect(hers.address != theirs.address && board.entry(hers.address) == hers && board.entry(theirs.address) == theirs)
            #expect(board.othersImportedProducts == [hers] && board.bookAuthors.map(\.name) == ["Rae"])
            #expect(catalog(board).entries.filter { $0.itemID == planted.id }.map(\.name) == [Fix.webCereal.name])
        }
        #expect(Fix.board([theirs]).entry(planted.id) == nil, "also once hers is gone")
        // The person's own come before anybody's, whoever claims to answer.
        var claims = theirs
        claims.answersForItsID = true
        let mine = Fix.just(Fix.webCereal)
        for all in [[mine, claims], [claims, mine]] { #expect(Fix.board(all).entry(planted.id) == mine && Fix.board(all).entry(mine.address) == mine) }
    }

    private func catalog(_ foods: HouseholdFoodBoard) -> RecipeBookCatalog {
        RecipeBookCatalog(recipes: HouseholdRecipeFixtures.own, savedRecipes: [], products: [Fix.webBar, Fix.webMine], foodItems: HouseholdRecipeFixtures.foods,
                          household: foods.isOn ? HouseholdRecipeFixtures.board() : HouseholdRecipeBoard(), sharedFoods: foods)
    }

    @Test func importedProductsCarryTagsAndTheFilterFindsThem() {
        let board = Fix.board(), entries = catalog(board).entries
        func names(_ addedBy: RecipeBookAddedBy) -> [String] {
            RecipeBookFilter(show: .products, sort: .alphabetical, addedBy: addedBy).groups(of: entries, query: "").flatMap(\.entries).map(\.name)
        }
        #expect(names(.anyone) == ["Date and nut bar", "Protein granola", "Seed crackers"], "the person's two and Rae's")
        #expect(names(.people([.member(Fix.rae.member)])) == ["Seed crackers"] && names(.people([.member(Fix.mike.member)])) == ["Date and nut bar"])
        #expect(names(.justMe) == ["Protein granola"])
        #expect(board.tileTag(Fix.webCereal.id)?.line == "Rae" && board.tileTag(Fix.webBar.id)?.line == "You" && board.tileTag(Fix.webMine.id) == nil)
        #expect(board.tileTag(Fix.webCereal.id)?.spokenLine == "added by Rae")
        #expect(board.bookAuthors.map(\.name) == ["You", "Rae"])
        // People with products alone join the filter's list, nobody twice.
        #expect([RecipeBookAuthorChoice].merged([], board.bookAuthors).count == 2)
        #expect([RecipeBookAuthorChoice].merged(HouseholdRecipeFixtures.board().authors, board.bookAuthors).map(\.name) == ["You", "Rae", "Sam"])
    }

    @Test func aHiddenNameIsHiddenOnEveryScreen() {
        var entry = Fix.entry(Fix.webCereal, by: Fix.rae)
        entry.nameIsScreened = true
        let board = Fix.board([entry])
        #expect(HouseholdFoodWording.name(entry) == "Hidden name")
        #expect(catalog(board).entries.contains { $0.itemID == Fix.webCereal.id && $0.name == "Hidden name" })
        #expect(HouseholdFoodWording.from(entry) == "From Rae's food")
    }

    // MARK: - Without a household

    /// No household, products switched off here, and the duress code all hand the screens the same empty board.
    @Test func withoutAHouseholdEverythingIsTodays() {
        let none = HouseholdFoodBoard()
        #expect(!none.isOn && none.bookAuthors.isEmpty && none.othersImportedProducts.isEmpty && none.tileTag(Fix.webCereal.id) == nil)
        var off = HouseholdFoodBoard()
        off.listing.isSwitchedOffHere = true
        off.listing.sharedWhileOff = [Fix.webBar.id]
        #expect(!off.isOn && off.tag(Fix.webBar.id) == nil)
        for board in [none, off] {
            let entries = catalog(board).entries
            let today = RecipeBookCatalog(recipes: HouseholdRecipeFixtures.own, savedRecipes: [], products: [Fix.webBar, Fix.webMine], foodItems: HouseholdRecipeFixtures.foods).entries
            #expect(entries == today && entries.allSatisfy { $0.author == nil && !$0.isAHouseholdsProduct })
            #expect(RecipeBookFilter(show: .products, addedBy: .justMe).groups(of: entries, query: "").isEmpty, "as before this step")
        }
        // A search row says the food's own source, with no household and in one for what is not somebody else's.
        #expect(HouseholdState?.none.sourceLabel(Fix.cereal) == Fix.cereal.dataSourceLabel)
        let state = HouseholdState()
        #expect(Optional(state).sourceLabel(Fix.cereal) == Fix.cereal.dataSourceLabel)
        state.stage(HouseholdTestScenes.page(now: Date()), foods: Fix.board())
        #expect(Optional(state).sourceLabel(Fix.cereal) == "Added by Rae" && Optional(state).sourceLabel(Fix.peanut) == Fix.peanut.dataSourceLabel)
        #expect(!HouseholdBuild.isSwitchedOn, "and an ordinary build has no household")
    }

    // MARK: - After a scan

    @Test func pickingAnotherOnesSwitchesAndTheRowNamesTheOneBefore() {
        let first = FoodScan(food: Fix.cereal, place: .household, others: [Fix.samsCereal, Fix.myCereal])
        let second = HouseholdFoodScanStep.scan(first, pickingAt: 0)
        #expect(second.food.id == Fix.samsCereal.id && second.others.map(\.id) == [Fix.cereal.id, Fix.myCereal.id])
        #expect(HouseholdFoodScanStep.scan(second, pickingAt: 0) == first, "and back")
        #expect(HouseholdFoodScanStep.scan(first, pickingAt: 5) == first)
    }

    @Test func afterSavingAVersionTheAmountGoesOnWithIt() {
        let scan = FoodScan(food: Fix.cereal, place: .household, others: [Fix.samsCereal])
        let mine = HouseholdFoodScanStep.scan(scan, after: Fix.myCereal, found: nil)
        #expect(mine.food.id == Fix.myCereal.id && mine.place == .own && mine.others.map(\.id) == [Fix.cereal.id, Fix.samsCereal.id])
        let found = FoodScan(food: Fix.myCereal, place: .own, others: [Fix.cereal])
        #expect(HouseholdFoodScanStep.scan(scan, after: Fix.myCereal, found: found) == found)
        #expect(HouseholdFoodScanStep.scan(scan, after: Fix.myCereal, found: FoodScan(food: Fix.cereal, place: .household)).food.id == Fix.myCereal.id,
                "a just yours one is still the one on the sheet")
    }

    // MARK: - The switch's line

    @Test func theSwitchSaysWhatWaitsFirst() {
        func line(_ entry: HouseholdFoodEntry, isOn: Bool = true) -> String {
            plain(HouseholdFoodWording.switchLine(entry, isOn: isOn, household: "Maple Street", device: "iPhone"))
        }
        var entry = Fix.entry(Fix.peanut, by: Fix.mike)
        #expect(line(entry) == "Anyone here can log it. Only you can change it.")
        #expect(line(Fix.just(Fix.skyr), isOn: false) == "Only you can see it.")
        #expect(line(Fix.version()) == "Off keeps this version just for you.")
        let waits: [(HouseholdRecipeWait, String)] = [
            (.offline, "Goes in when this iPhone is online."), (.noICloud, "Goes in when you sign in to iCloud."), (.iCloudFull, "Waits: your iCloud is full."),
            (.noRoomToShare, "Waits: iCloud has no room for it right now."), (.paused, "Goes in when Maple Street isn't paused."),
            (.ownThingsGone, "Waits until you share again on the household page.")
        ]
        for (wait, words) in waits {
            entry.waits = wait
            #expect(line(entry) == words)
        }
        var out = Fix.just(Fix.peanut)
        (out.isStillOutThere, out.waits) = (true, .offline)
        #expect(line(out, isOn: false) == "The others see it until this iPhone is online." && out.goesForEveryone)
        entry.outcome = .tooLarge
        #expect(line(entry) == "Too big to share now. The others still have the one from before.")
    }

    @Test func onlyTheOwnerChangesOneAndNobodyOnceTheyLeft() {
        #expect(plain(HouseholdFoodPage.whoChangesIt(Fix.rae)) == "Only Rae can change this.")
        let gone = HouseholdAddedBy(member: Fix.sam.member, name: "Sam", isMe: false, hasLeft: true)
        #expect(plain(HouseholdFoodPage.whoChangesIt(gone)) == "Nobody can change this now. You can make your own version.")
        let unknown = HouseholdAddedBy(member: Fix.sam.member, name: nil, isMe: false, hasLeft: false)
        #expect(plain(HouseholdFoodPage.whoChangesIt(unknown)) == "Only the person who shared it can change this.")
    }

    // MARK: - What changed

    @Test func oneChangeIsASentenceAndSeveralAreAList() throws {
        let one = HouseholdFoodWording.changes(try #require(Fix.version(changed: [.protein]).originalChanged))
        #expect(HouseholdFoodWording.changed(one) == "Protein went from 4 g to 6 g. Yours hasn't changed.")
        let several = HouseholdFoodWording.changes(try #require(Fix.version(changed: [.name, .protein, .carbs, .alcohol, .nutrients]).originalChanged))
        #expect(several.map(\.title) == ["Name", "Protein", "Carbs", "Nutrition"], "alcohol is never named")
        #expect(HouseholdFoodWording.changed(several) == "4 things changed. Yours hasn't changed.")
        #expect(HouseholdFoodWording.detail(several[1]) == "Was 4 g, now 6 g")
        #expect(HouseholdFoodWording.detail(several[2]) == "Was 28 g, now 30 g. Yours is different, so it stays.")
        let stays = HouseholdFoodWording.changes(try #require(Fix.version(changed: [.carbs]).originalChanged))
        #expect(!HouseholdFoodWording.bringsAnything(stays) && HouseholdFoodWording.changed(stays) == "Carbs went from 28 g to 30 g. Yours is different, so it stays.")
    }

    // MARK: - Saving a new one

    /// What the switch under the name says is what the save does, on the naming screen and for a web product.
    @Test func aNewFoodStartsAsItsSwitchSays() async throws {
        let on = Fix.board(), off = HouseholdFoodBoard()
        #expect(HouseholdNewFoodShareRow.start(true, on: on) == .shared(true) && HouseholdNewFoodShareRow.start(false, on: on) == .shared(false))
        #expect(HouseholdNewFoodShareRow.start(false, on: off) == .shared(nil), "no switch was shown: it said nothing")
        let asked = "HouseholdNewFoodShareRow.start(sharesIt, on: store.household.foods)"
        for file in ["BarcodeScanView.swift", "FoodView.swift"] {
            let source = try RepoRoot.source("App/Fernlet/" + file)
            #expect(source.contains(asked) && !source.contains("start: .shared("), "\(file)")
        }
        // On the real store: switched off, it stays the person's own.
        let pantry = try await HouseholdStoreFoodsTests.pantry(), app = pantry.app
        let curd = ManualRecipeIngredientInput(name: "Lemon curd", quantity: 1, unit: "serving", protein: 1, carbs: 12, fat: 3)
        let saved = try #require(app.saveCustomIngredient(curd, start: HouseholdNewFoodShareRow.start(false, on: app.household.foods)))
        #expect(app.household.foods.entry(saved.id)?.isShared == false)
    }

    // MARK: - The editor

    @Test func theEditorStartsWhereTheFoodStands() {
        let own = HouseholdFoodEditing.own(Fix.just(Fix.skyr), HouseholdFoodDraft(Fix.skyr)), version = HouseholdFoodEditing.version(Fix.draft())
        #expect(own.isOwn && !own.startsShared && !version.isOwn && version.startsShared)
        #expect(HouseholdGramsRow.kept(-1) == 0 && HouseholdGramsRow.kept(3.44) == 3.4 && HouseholdGramsRow.kept(5_000) == HouseholdGramsRow.most)
        var flour = HouseholdFoodDraft(PantryFixtures.byHand("Flour"))
        #expect(!flour.servingIsNoAmount && flour.food != nil)
        flour.serving = "a handful"
        #expect(flour.servingIsNoAmount && flour.food == nil, "Save waits, and the hint says why")
        flour.serving = "125 g"
        #expect(!flour.servingIsNoAmount)
    }

    @Test func aBrandTheAppWroteIsNoBrand() {
        #expect(HouseholdFoodWording.brand(Fix.cereal) == "Northfield Mills" && HouseholdFoodWording.brand(Fix.peanut) == nil)
        #expect(HouseholdFoodWording.serving(Fix.cereal) == "40 g" && HouseholdFoodWording.serving(PantryFixtures.byHand("Stew")) == "130 g")
    }

    // MARK: - On the real store

    /// The page's own scan finds the person's and the others' foods, and none of them after the duress code.
    @Test func aScanOnThePageOpensWhatAnyoneHereSaved() async throws {
        let pantry = try await HouseholdStoreFoodsTests.pantry(), app = pantry.app
        let cereal = PantryFixtures.scanned("Oat crunch cereal")
        let key = try await pantry.mikePuts(cereal)
        #expect(app.householdFood(scanned: PantryFixtures.cerealCode) == .theirs(key))
        #expect(app.householdFood(scanned: "96385074") == nil, "nobody has met it: it gets a name first")
        app.duressSessionActive = true
        #expect(app.householdFood(scanned: PantryFixtures.cerealCode) == nil && !app.household.foods.isOn)
        app.duressSessionActive = false
    }

    /// The put-in sheet's two switches put in what their counts say.
    @Test func theTwoSwitchesPutInWhatTheyCount() async throws {
        let pantry = try await HouseholdStoreFoodsTests.pantry(), app = pantry.app
        app.setBookForTesting(foodItems: [PantryFixtures.scanned("Cereal"), PantryFixtures.byHand("Stew"), PantryFixtures.byHand("Salsa")])
        #expect(app.household.foods.countsToPutIn == [.scanned: 1, .byHand: 2])
        app.household.foodActions.putInAll([.byHand])
        #expect(app.household.foods.countsToPutIn == [.scanned: 1, .byHand: 0])
        #expect(app.household.foods.entries(.household).map(\.food.name) == ["Salsa", "Stew"])
    }
}
