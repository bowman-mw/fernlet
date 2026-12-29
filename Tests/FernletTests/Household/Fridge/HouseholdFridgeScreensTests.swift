import AppServices
import FernletDomainModel
import FernletLook
import FernletUI
import Foundation
import SwiftUI
import Testing
import UIKit
@testable import Fernlet
@testable import FernletHousehold

/// The fridge's screens (household step 4d): every drawn state has a scene that draws, the words are the drawings' in all
/// languages, and what the screens say of a tub (its age, its last day, who cooked it, its tags), which tub and lid it gets, the
/// order the tubs come in, the question Leftovers asks and the two rows on Food are what the drawings show. With no fridge, every
/// one of those places is today's.
@MainActor
@Suite struct HouseholdFridgeScreensTests {
    typealias Fix = HouseholdFridgeFixtures
    typealias Table = HouseholdTableFixtures
    typealias Words = HouseholdFridgeWording

    private static func plain(_ line: LocalizedStringResource) -> String { AddressedCopy.plain(line) }
    private nonisolated static let american = Locale(identifier: "en_US")
    /// Chicago's calendar, which changes its clocks on 8 March and 1 November 2026.
    private static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Chicago") ?? .gmt
        return calendar
    }()
    private static func at(_ month: Int, _ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour, minute: minute)) ?? .distantPast
    }

    // MARK: - Scenes

    @Test(arguments: HouseholdFridgeTestScenes.names) func everySceneIsAFixture(_ name: String) throws {
        let scene = try #require(HouseholdFridgeTestScenes.scene(named: name))
        let store = HouseholdTableSceneStore.make(HouseholdTableTestScene(screen: .food, board: scene.table))
        store.household.showFridge(scene.fridge)
        #expect(store.household.fridge == scene.fridge && store.household.table == scene.table, "a fixture, with nothing real behind it")
    }

    /// On the smallest phone, at the default size and at AX3, every scene's screen comes up and nothing on it is wider than the
    /// screen.
    @Test(arguments: HouseholdFridgeTestScenes.names) func everySceneFitsAcrossTheSmallestPhone(_ name: String) async throws {
        let phone = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        for size in [DynamicTypeSize.large, .accessibility3] {
            let window = UIWindow(windowScene: phone)
            window.frame = CGRect(x: 0, y: 0, width: 375, height: 667)
            window.rootViewController = UIHostingController(rootView: HouseholdFridgeTestSceneHost(name: name).environment(\.dynamicTypeSize, size))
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
        #expect(HouseholdFridgeTestScenes.scene(named: "no such scene") == nil)
        let names = HouseholdFridgeTestScenes.names
        #expect(Set(names).count == names.count && names.count == 25)
        #expect(!names.contains("fr_f4") && !names.contains("fr_g3"), "f4 and g3 were not picked")
        #expect(Set(names).isDisjoint(with: HouseholdTableTestScenes.names + HouseholdTestScenes.names + HouseholdGroceryTestScenes.names))
    }

    // MARK: - No fridge

    /// With no household, in a decoy, and where the table is off, there is no row on Food, no Fridge helper, no Put away and no
    /// Leftovers: every place is today's. A wipe leaves nothing of it.
    @Test func withoutAFridgeEveryScreenIsTodays() throws {
        let state = HouseholdState(), meal = try #require(Table.meal())
        #expect(!state.fridge.isOn && !state.fridge.hasTubs && state.fridge.shown(at: Fix.now).isEmpty)
        #expect(HouseholdFoodRowsShown(table: state.table, fridge: state.fridge).isEmpty)
        #expect(state.fridgeActions.leftoversOffer(meal) == nil)
        #expect(HouseholdTableDishHandlers.over(state, toasts: nil) { _ in }.putAway == nil, "the table's buttons are 3b's")
        // Even with tubs on it, a board that is off shows none.
        #expect(HouseholdFridgeBoard(isOn: false, tubs: Fix.four).shown(at: Fix.now).isEmpty && !HouseholdFridgeBoard(isOn: false, tubs: Fix.four).hasTubs)
        state.stage(HouseholdTestScenes.page(now: Date()), table: Table.board([Table.myChili]), fridge: Fix.board(Fix.four))
        #expect(state.fridge.hasTubs && HouseholdTableDishHandlers.over(state, toasts: nil) { _ in }.putAway != nil)
        state.forget()
        #expect(state.fridge == HouseholdFridgeBoard(), "a decoy and a wipe leave nothing of it")
    }

    // MARK: - Ages

    /// A tub's age is calendar days on this device: past midnight it is a day older, a night with a clock change is one day,
    /// and one cooked a little ahead of the clock is today's.
    @Test func ageCountsCalendarDays() {
        func age(_ cooked: Date, _ now: Date) -> Int { Words.age(cooked, now: now, calendar: Self.calendar) }
        #expect(age(Self.at(12, 14, 23, 50), Self.at(12, 15, 0, 10)) == 1, "past midnight")
        #expect(age(Self.at(12, 15, 0, 5), Self.at(12, 15, 23, 55)) == 0)
        #expect(age(Self.at(12, 15, 18), Self.at(12, 15, 12)) == 0, "a little ahead of the clock")
        #expect(age(Self.at(3, 7, 18), Self.at(3, 9, 8)) == 2, "across the spring change")
        #expect(age(Self.at(3, 8, 0, 30), Self.at(3, 8, 23)) == 0, "the 23-hour day")
        #expect(age(Self.at(10, 31, 18), Self.at(11, 1, 23, 30)) == 1, "across the autumn change, the 25-hour day")
        #expect(age(Self.at(12, 10, 19), Self.at(12, 14, 23, 59)) == 4)
    }

    /// The row says the age in words; day 4 says it is the last day, and the label's digit is the day, none on the first.
    @Test func aTubSaysItsAge() {
        let said = (0 ... 5).map { Self.plain(Words.age(words: $0)) }
        #expect(said == ["Cooked today", "1 day old", "2 days old", "3 days old", "4 days old, last day", "4 days old, last day"])
        #expect((0 ... 4).map { Words.label(days: $0) } == [nil, 1, 2, 3, 4])
        #expect(Words.isLastDay(Self.at(12, 10, 19), now: Self.at(12, 14, 8), calendar: Self.calendar))
        #expect(!Words.isLastDay(Self.at(12, 11, 19), now: Self.at(12, 14, 23, 59), calendar: Self.calendar))
    }

    /// On its last day a tub is there to the last minute; at midnight it has gone, whatever the store has heard.
    @Test func aTubClearsAtTheStartOfItsFifthDay() {
        var soup = Fix.soup
        soup.cookedAt = Self.at(12, 10, 18, 50)
        let board = Fix.board([soup])
        #expect(board.shown(at: Self.at(12, 14, 23, 59), calendar: Self.calendar).map(\.key) == [soup.key])
        #expect(board.shown(at: Self.at(12, 15, 0, 0), calendar: Self.calendar).isEmpty)
        #expect(board.tub(soup.key) != nil, "until the store says so, Eat can still find it")
    }

    // MARK: - The fridge

    /// Newest first, by when it was cooked, then by dish.
    @Test func tubsComeNewestFirst() {
        let board = Fix.board([Fix.soup, Fix.chili, Fix.beef, Fix.pesto])
        #expect(board.ordered.map(\.name) == ["Turkey chili", "Pesto pasta", "Beef stew", "Lentil soup"])
        var twin = Fix.tub(Fix.milder, by: Fix.sam, daysAgo: 1)
        twin.cookedAt = Fix.chili.cookedAt
        let both = Fix.board([twin, Fix.chili]).ordered.map(\.key)
        #expect(both == [Fix.chili.key, twin.key].sorted(), "the same moment: by dish, on every device")
    }

    /// The drawings' dishes get the drawings' tubs, by main ingredient, then by name; a meal with no recipe is Anything else.
    @Test func dishesGetTheirTubs() {
        let kinds = [Fix.chili, Fix.pesto, Fix.beef, Fix.soup, Fix.myRice, Fix.raesStirFry].map { TubArt.kind(of: $0.content) }
        #expect(kinds == [.turkey, .pasta, .beef, .lentils, .rice, .other])
        #expect(TubArt.kind(of: Fix.milder) == .turkey)
        func named(_ name: String) -> TubArt.Kind { TubArt.kind(of: HouseholdRecipeContent(recipe: RecipeDefinition(name: name, servings: 2, ingredients: [], notes: "", source: "manual", createdAt: Fix.now, updatedAt: Fix.now))) }
        #expect(named("Guisado de res") == .beef && named("Sopa de lentejas") == .lentils && named("Arroz con pollo") == .chicken)
        #expect(named("Roasted eggplant") == .other && named("Ricotta toast") == .bread && named("Papaya bowl") == .other, "a word, not the start of another")
        #expect(named("Salmon with greens") == .fish && named("Berry crumble") == .berries && named("Hummus") == .other)
        #expect(Set(TubArt.Kind.allCases).count == 15)
    }

    /// The tubs are the drawing's pixels (`sprites_built.js`, read off its own `TUB`).
    @Test func tubsAreTheDrawingsPixels() {
        #expect(TubArt.sprite(.turkey).rows == [
            "....................", ".......kkkkkk.......", "..kkkkkkkkkkkkkkkk..", "kLLLLLLLLLLLLLLLLLLk", ".kkkkkkkkkkkkkkkkkk.", "..kahaaaaaaaaaaaak..",
            "..kahaaaaabbaaaaak..", "..kshsmmssbbsssssk..", "..kssmmmmssssssssk..", "..ksssmmwsssmmsssk..", "..kssssssssmmmmssk..", "..kssbbsssssmmwssk..",
            "...ksbbssssssssbk...", "...ksssssssssssbk...", "....kkkkkkkkkkkk...."
        ])
        #expect(TubArt.sprite(.fish).rows[10] == "..ksssssssspppsspk..")
        let berries = TubArt.sprite(.berries)
        #expect(berries.rows[12] == "...kssbhssbhssbbk..." && berries.palette["h"] == 0x9AA8E0, "its pieces' colours come last")
        #expect(TubArt.sprite(.turkey).palette["L"] == 0xB4573E && TubArt.sprite(.turkey, lid: 0x5FB8C9).palette["L"] == 0x5FB8C9)
        #expect(TubArt.Kind.allCases.allSatisfy { kind in TubArt.sprite(kind).rows.count == 15 && TubArt.sprite(kind).rows.allSatisfy { $0.count == 20 } })
    }

    /// Two of one kind get different lids: the first in the rows keeps its own, the next take the extra lids in turn, never one
    /// that is the kind's own (`f3`).
    @Test func twoOfAKindGetDifferentLids() {
        let mine = Fix.tub(Table.chili, by: Fix.you, daysAgo: 0, hour: 11, minute: 30), milder = Fix.tub(Fix.milder, by: Fix.rae, daysAgo: 2)
        let board = Fix.board([milder, mine, Fix.pesto])
        #expect(board.lid(of: mine) == nil && board.lid(of: milder) == 0x5FB8C9 && board.lid(of: Fix.pesto) == nil)
        #expect(TubArt.lid(.rice, place: 1) == 0xE8B83A, "rice's own lid is the first extra one")
        #expect((0 ... 5).map { TubArt.lid(.turkey, place: $0) } == [nil, 0x5FB8C9, 0xE8B83A, 0xB67073, 0x72A364, 0x5FB8C9])
        #expect(board.sceneTubs(at: Fix.now).map(\.lid) == [nil, nil, 0x5FB8C9], "the picture has the same lids")
    }

    /// The picture: the rows' order, a label with the day on each tub but today's, three shelves at most.
    @Test func thePictureHasTheTubsAndTheirLabels() {
        let tubs = Fix.board(Fix.four).sceneTubs(at: Fix.now)
        #expect(tubs.map(\.kind) == [.turkey, .pasta, .beef, .lentils] && tubs.map(\.label) == [1, 2, 3, 4])
        #expect(Fix.board([Fix.myRice]).sceneTubs(at: Fix.now).map(\.label) == [nil])
        #expect(HouseholdFridgeScene.rows(for: 0) == 44 && HouseholdFridgeScene.rows(for: 2) == 44 && HouseholdFridgeScene.rows(for: 4) == 80 && HouseholdFridgeScene.rows(for: 6) == 116)
    }

    // MARK: - A tub

    /// A tub is one stop: its name, its age (the last day in words), who cooked it, and its tag. Nothing about who ate some.
    @Test func aTubIsOneStop() {
        #expect(Words.spoken(Fix.soup, now: Fix.now) == "Lentil soup, 4 days old, last day, Cooked by Sam")
        #expect(Words.spoken(Fix.myRice, now: Fix.now) == "Fried rice, Cooked today, Cooked by you, Mine · Only in your fridge")
        var had = Fix.chili
        had.hadSome = true
        #expect(Words.spoken(had, now: Fix.now) == "Turkey chili, 1 day old, Cooked by Mike, You had some")
        var nameless = Fix.pesto
        nameless.cook.name = nil
        #expect(Words.cook(nameless) == "Someone" && Words.cook(Fix.myRice) == "You")
    }

    /// Make it anyone's on a Mine tub, Make it mine on one's own anyone's; neither from Log meal's list.
    @Test func whatATubOffers() {
        #expect(Fix.myRice.canShare && !Fix.myRice.canKeep && Fix.myRice.isMine)
        #expect(!Fix.chili.canShare && !Fix.chili.canKeep && !Fix.chili.isMine)
        #expect(Fix.raesStirFry.fromMeal && !Fix.chili.fromMeal, "no recipe links on a meal with no recipe")
        #expect(Fix.chili.asDish.key == Fix.chili.key && Fix.chili.asDish.yield == 4)
    }

    // MARK: - Leftovers

    /// The question names the dish and when it was cooked; Mine comes first with the basics; the line says where Mine stays.
    @Test func leftoversAsks() {
        func said(_ cooked: Date) -> String {
            var offer = Fix.offer()
            offer.cookedAt = cooked
            return Self.plain(Words.goesIn(offer, now: Self.at(12, 16, 19), calendar: Self.calendar, locale: Self.american)).replacingOccurrences(of: "\u{202F}", with: " ")
        }
        #expect(said(Self.at(12, 16, 18, 10)) == "Turkey chili goes in as a tub, cooked today at 6:10 PM.")
        #expect(said(Self.at(12, 15, 18, 10)) == "Turkey chili goes in as a tub, cooked yesterday at 6:10 PM.")
        #expect(said(Self.at(12, 13, 18, 10)) == "Turkey chili goes in as a tub, cooked Sunday at 6:10 PM.")
        #expect(Words.mineNote(Fix.offer()).map { Self.plain($0) } == "Mine stays only in your fridge.")
        #expect(Words.mineNote(Fix.offer(mineFirst: true)) == nil, "u5 has no line")
        #expect(Words.mineNote(Fix.offer(mineStaysOn: "iPad")).map { Self.plain($0) } == "iCloud sync is off, so Mine stays on this iPad.")
    }

    // MARK: - On Food

    /// Two rows, always there in a household; none with Catch up off and nothing on them; no table row for somebody alone with
    /// nothing on it.
    @Test func theTwoRowsOnFood() {
        func rows(_ table: HouseholdTableBoard, _ fridge: HouseholdFridgeBoard) -> [Int?] {
            let shown = HouseholdFoodRowsShown(table: table, fridge: fridge)
            return [shown.table, shown.fridge]
        }
        #expect(rows(Table.board([Table.myChili, Table.samsBread]), Fix.board(Fix.four)) == [2, 4])
        #expect(rows(Table.board([]), Fix.board([])) == [0, 0], "g2: still there")
        #expect(rows(Table.board([]), Fix.board([], catchUpIsOff: true)) == [nil, nil], "off and empty: Food is today's")
        #expect(rows(Table.board([]), Fix.board([Fix.chili], catchUpIsOff: true)) == [0, 1])
        var alone = Table.board([])
        alone.table.othersAreIn = false
        #expect(rows(alone, Fix.board([])) == [nil, 0], "alone: no table row while nothing is on it")
        #expect(rows(HouseholdTableBoard(), HouseholdFridgeBoard()) == [nil, nil])
        let words = [0, 1, 2].map { Self.plain(Words.dishes($0)) } + [0, 1, 4].map { Self.plain(Words.tubs($0)) }
        #expect(words == ["Nothing on it", "1 dish", "2 dishes", "Empty", "1 tub", "4 tubs"])
    }

    /// Pushed pages with destinations of their own are drawn again only for another store or tub.
    @Test func pushedPagesAreEqualOnWhatTheyShow() {
        let store = HouseholdTableSceneStore.make(HouseholdTableTestScene(screen: .food, board: Table.board([])))
        #expect(HouseholdFridgePage(store: store, reporter: .none) == HouseholdFridgePage(store: store))
        #expect(HouseholdFridgeTubPage(store: store, tub: Fix.chili) != HouseholdFridgeTubPage(store: store, tub: Fix.pesto))
    }

    // MARK: - Words

    private static func catalog() throws -> [String: Any] {
        let data = try Data(contentsOf: RepoRoot.url.appendingPathComponent("App/Fernlet/Localizable.xcstrings"))
        let file = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        return try #require(file["strings"] as? [String: Any])
    }

    /// Every value of `key` in `language`, with its state: one, or one for each plural form.
    private static func said(_ key: String, _ language: String, in catalog: [String: Any]) -> [(value: String, state: String)] {
        let entry = catalog["household.fridge." + key] as? [String: Any], all = entry?["localizations"] as? [String: Any]
        guard let its = all?[language] as? [String: Any] else { return [] }
        let forms = ((its["variations"] as? [String: Any])?["plural"] as? [String: Any])?.sorted { $0.key < $1.key }.compactMap { $0.value as? [String: Any] } ?? [its]
        return forms.compactMap { form in
            guard let unit = form["stringUnit"] as? [String: Any], let value = unit["value"] as? String, let state = unit["state"] as? String else { return nil }
            return (value, state)
        }
    }

    /// The drawings' words (`words_4d.txt`), one of each kind of sentence.
    @Test(arguments: [
        ("title", "Fridge", "Nevera", "Refri"),
        ("putAway.note", "Put away makes it a tub in the fridge.", "Guardar lo convierte en un táper en la nevera.", "Guardar lo convierte en un recipiente en el refri."),
        ("age.lastDay", "4 days old, last day", "De hace 4 días, último día", "De hace 4 días, último día"),
        ("rule", "Newest first. Clears itself after 4 days.", "Lo más nuevo primero. Se retira solo a los 4 días.", "Lo más nuevo primero. Se retira solo a los 4 días."),
        ("tag.mine", "Mine · Only in your fridge", "Mío · Solo en tu nevera", "Mío · Solo en tu refri"),
        ("eat.onlyYou", "Only you see your amount. It stays in the fridge for anyone else.", "Solo tú ves tu cantidad. Sigue en la nevera para los demás.",
         "Solo tú ves tu cantidad. Sigue en el refri para los demás."),
        ("eat.addIngredients", "Add its ingredients to the list", "Añadir sus ingredientes a la lista", "Agregar sus ingredientes a la lista"),
        ("nothing.line", "Put away a dish from the table, or tap Leftovers on a meal in the Food tray.",
         "Guarda un plato de la mesa, o toca Sobras en una comida de la bandeja de Comida.", "Guarda un platillo de la mesa, o toca Sobras en una comida de la charola de Comida."),
        ("alreadyIn.line", "%1$@ put %2$@ away. One pot makes one tub.", "%1$@ ha guardado %2$@. Una olla da un táper.", "%1$@ guardó %2$@. Una olla da un recipiente."),
        ("leftovers.today", "%1$@ goes in as a tub, cooked today at %2$@.", "%1$@ entra como un táper, cocinado hoy a las %2$@.", "%1$@ entra como un recipiente, cocinado hoy a las %2$@."),
        ("switchOff.line", "Leftovers don't come or go on this %@. What's here stays until it's due to leave.",
         "Las sobras no llegan ni salen en este %@. Lo que hay se queda hasta que le toque irse.", "Las sobras no llegan ni salen en este %@. Lo que hay se queda hasta que le toque irse."),
        ("food.empty", "Empty", "Vacía", "Vacío"),
    ])
    func theWordsAreTheDrawingsWords(_ key: String, _ english: String, _ spain: String, _ mexico: String) throws {
        let catalog = try Self.catalog()
        for (language, value) in [("en", english), ("es", spain), ("es-MX", mexico), ("es-419", mexico)] {
            #expect(Self.said(key, language, in: catalog).map(\.value) == [value], "\(language)")
        }
    }

    /// Every line is there in Spanish, and reviewed: the owner approved all Spanish on 2026-12-18.
    @Test func everySpanishLineIsThereAndReviewed() throws {
        let catalog = try Self.catalog()
        let keys = catalog.keys.filter { $0.hasPrefix("household.fridge.") }.map { String($0.dropFirst("household.fridge.".count)) }
        #expect(keys.count == 40)
        for key in keys {
            for language in ["es", "es-MX", "es-419"] {
                let said = Self.said(key, language, in: catalog)
                #expect(!said.isEmpty && said.allSatisfy { !$0.value.isEmpty && $0.state == "translated" }, "\(key) \(language)")
            }
        }
    }

    /// "1 tub", "4 tubs" in every language.
    @Test func countsHaveTheirForms() throws {
        let catalog = try Self.catalog()
        for language in ["en", "es", "es-MX", "es-419"] { #expect(Self.said("food.tubs", language, in: catalog).count == 2, "\(language)") }
    }
}
