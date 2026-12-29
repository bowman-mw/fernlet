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

/// The shared table's screens (step 3b): every drawn state has a scene that draws, the words are the approved ones in all
/// languages, and what the screens say of a dish, of who is here, of the line on the strip and of an amount is what the
/// drawings show. With no table, every one of those places is today's.
@MainActor
@Suite struct HouseholdTableScreensTests {
    typealias Fix = HouseholdTableFixtures
    typealias Words = HouseholdTableWording

    private static func plain(_ line: LocalizedStringResource) -> String { AddressedCopy.plain(line) }
    private nonisolated static let american = Locale(identifier: "en_US")
    /// Wednesday the 16th of December 2026, a quarter to seven in the evening, in a calendar of its own.
    private static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Chicago") ?? .gmt
        return calendar
    }()
    private static func at(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute)) ?? .distantPast
    }
    private static let now = at(16, 18, 45)

    // MARK: - Scenes

    @Test(arguments: HouseholdTableTestScenes.names) func everySceneIsAFixture(_ name: String) throws {
        let scene = try #require(HouseholdTableTestScenes.scene(named: name))
        #expect(HouseholdTableSceneStore.make(scene).household.table == scene.board, "a fixture, with nothing real behind it")
    }

    /// On the smallest phone, at the default size and at AX3, every scene's screen comes up and nothing on it is wider than the
    /// screen: a page that scrolls has to scroll one way only.
    @Test(arguments: HouseholdTableTestScenes.names) func everySceneFitsAcrossTheSmallestPhone(_ name: String) async throws {
        let phone = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        for size in [DynamicTypeSize.large, .accessibility3] {
            let window = UIWindow(windowScene: phone)
            window.frame = CGRect(x: 0, y: 0, width: 375, height: 667)
            window.rootViewController = UIHostingController(rootView: HouseholdTableTestSceneHost(name: name).environment(\.dynamicTypeSize, size))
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
        #expect(HouseholdTableTestScenes.scene(named: "no such scene") == nil)
        let names = HouseholdTableTestScenes.names
        #expect(Set(names).count == names.count)
        #expect(Set(names).isDisjoint(with: HouseholdTestScenes.names + HouseholdGroceryTestScenes.names + HouseholdRecipeTestScenes.names + HouseholdFoodTestScenes.names))
    }

    // MARK: - No table

    /// With no household, in a decoy and while nothing can pass there is no card, no line and no row.
    @Test func withoutATableEveryScreenIsTodays() throws {
        let state = HouseholdState(), meal = try #require(Fix.meal())
        let notNow = HouseholdTableNotNow(mealID: meal.id, dish: "Turkey chili", icon: .soup)
        #expect(!state.table.isOn && !state.table.showsCard && !state.table.showsAsk && !state.table.hasOwnDish)
        #expect(state.tableToastLine(meal: meal.id, type: .dinner) == nil && state.tableCookLine(recipe: UUID()) == nil)
        #expect(state.tableNotNowStrip(notNow) == nil && state.spokenTableLine(meal: meal.id, type: .dinner) == nil)
        // Even where something answers: the board decides.
        state.tableActions.line = { meal, type in HouseholdTableLine(mealID: meal, isOn: true, meal: type) }
        #expect(state.tableToastLine(meal: meal.id, type: .dinner) == nil && state.tableNotNowStrip(notNow) == nil)
        state.stage(HouseholdTestScenes.page(now: Date()), table: Fix.asking())
        #expect(state.table.showsAsk && state.table.showsCard && state.tableToastLine(meal: meal.id, type: .dinner) != nil)
        #expect(state.tableNotNowStrip(notNow) != nil)
        (state.tableAskWasSaid, state.tableNotNow) = (true, notNow)
        state.forget()
        #expect(state.table == HouseholdTableBoard() && !state.tableAskWasSaid && state.tableNotNow == nil, "a decoy and a wipe leave nothing of it")
    }

    /// The household page's row is there always, but for somebody alone with nothing on the table (owner, 2026-12-14).
    @Test func aloneWithNothingOnItThereIsNoRow() {
        var board = Fix.board([])
        #expect(board.rowCount == 0)
        board.table.othersAreIn = false
        #expect(board.rowCount == nil)
        board.table.cleared = [Fix.breadToRae]
        #expect(board.rowCount == 0, "there is still something to say of it")
        (board.table.cleared, board.table.dishes) = ([], [Fix.mikesChili])
        #expect(board.rowCount == 1, "what is still here can be opened")
        #expect(HouseholdTableBoard().rowCount == nil)
    }

    /// Once the card has gone, the next one is said again; while it is up, another dish is not.
    @Test func theCardIsSaidOnceWhileItIsUp() {
        let state = HouseholdState()
        state.showTable(Fix.asking())
        state.tableAskWasSaid = true
        state.showTable(Fix.asking(["Mike", "Sam"]))
        #expect(state.tableAskWasSaid)
        state.showTable(Fix.board([Fix.mikesChili], me: Fix.rae))
        #expect(!state.tableAskWasSaid)
    }

    // MARK: - A dish

    @Test func aDishSaysWhenItWasCooked() {
        func said(_ date: Date, _ locale: Locale = Self.american) -> String {
            Words.cooked(date, now: Self.now, calendar: Self.calendar, locale: locale).replacingOccurrences(of: "\u{202F}", with: " ")
        }
        #expect(said(Self.at(16, 18, 10)) == "Cooked today, 6:10 PM")
        #expect(said(Self.at(15, 18, 10)) == "Cooked yesterday, 6:10 PM" && said(Self.at(15, 0, 1)) == "Cooked yesterday, 12:01 AM")
        #expect(said(Self.at(14, 19, 30)) == "Cooked Monday, 7:30 PM")
        #expect(said(Self.at(16, 0)) == "Cooked today, 12:00 AM")
        #expect(said(Self.at(16, 18, 10), Locale(identifier: "es_ES")).hasSuffix("18:10"))
    }

    /// It leaves two days after it was cooked: tomorrow for yesterday's, today for the day before's, and nothing of today's.
    @Test func aDishSaysWhenItLeaves() {
        func leaves(_ cooked: Date) -> String? {
            Words.leaves(cooked.addingTimeInterval(HouseholdTableDish.stays), now: Self.now, calendar: Self.calendar).map { Self.plain($0) }
        }
        #expect(leaves(Self.at(16, 18, 10)) == nil)
        #expect(leaves(Self.at(15, 18, 10)) == "Leaves tomorrow" && leaves(Self.at(14, 18, 50)) == "Leaves today")
    }

    @Test func aDishIsOneStop() {
        let board = Fix.board([Fix.myChili, Fix.samsBread])
        func said(_ dish: HouseholdTableDish) -> String {
            Words.spoken(dish, in: board, now: Fix.now, locale: Self.american).replacingOccurrences(of: "\u{202F}", with: " ")
        }
        #expect(said(Fix.samsBread) == "Garlic bread, Cooked today, 6:20 PM, Cooked by Sam")
        #expect(said(Fix.myChili) == "Turkey chili, Cooked today, 6:10 PM, Cooked by you, You had some")
        #expect(Words.cook(Fix.myChili, in: board) == "You" && Words.cook(Fix.samsBread, in: board) == "Sam")
    }

    /// A cook whose name never arrived, or who has left, still has a line under the dish.
    @Test func aCookWhoHasLeftIsNamedWhileTheDishIsHere() {
        var board = Fix.board([Fix.samsBread])
        board.people.removeAll { $0.member == Fix.sam }
        #expect(Words.cook(Fix.samsBread, in: board) == "Someone")
        board.formerCooks = [HouseholdTablePerson(member: Fix.sam, name: "Sam")]
        #expect(Words.cook(Fix.samsBread, in: board) == "Sam")
    }

    @Test func dishesHaveTheirPictures() {
        #expect(Words.icon(Fix.myChili) == .soup && Words.icon(Fix.samsBread) == .bakery)
        #expect(HouseholdTableSprites.dish(.bakery) == HouseholdTableSprites.bread && HouseholdTableSprites.dish(.noodles) == HouseholdJoinSprites.pot)
    }

    /// A dish's page shows its recipe for what was cooked, and its steps.
    @Test func aDishShowsItsRecipe() {
        let lines = HouseholdTableDishLines.ingredients(of: Fix.samsBread)
        #expect(lines.map(\.name) == ["Bread", "Garlic", "Butter"] && lines.first?.amount == "1" && lines.last?.amount.contains("2") == true)
        #expect(HouseholdTableDishLines.steps(of: Fix.myChili).count == 2 && HouseholdTableDishLines.steps(of: Fix.samsBread).isEmpty)
        let double = HouseholdTableDish(key: Fix.samsBread.key, isMine: false, content: Fix.bread, cookedAt: Fix.now, yield: 8)
        #expect(HouseholdTableDishLines.ingredients(of: double).last?.amount.contains("4") == true)
    }

    // MARK: - Asking

    @Test func theCardNamesWhoIsHere() {
        #expect(Words.here([]) == nil && Words.here(["Mike"]) == "Mike is here")
        #expect(Words.here(["Mike", "Sam"], locale: Self.american) == "Mike and Sam are here" && Words.here(["Mike", "Sam", "Ana"]) == "Mike and 2 others are here")
    }

    @Test func theCardSaysWhatIsOnTheTable() throws {
        let two = [Fix.mikesChili, Fix.breadToRae]
        let here = try #require(Words.ask(two, here: ["Mike"])), nobody = try #require(Words.ask(two, here: [], locale: Self.american))
        #expect(here == ("Mike is here", "2 dishes are on the table"))
        #expect(nobody == ("2 dishes are on the table", "Turkey chili and Garlic bread"))
        let one = try #require(Words.ask([Fix.mikesChili], here: ["Mike"]))
        #expect(one.detail == "Turkey chili is on the table" && Words.ask([], here: ["Mike"]) == nil)
        #expect(Words.ask([Fix.mikesChili], here: [])?.title == "1 dish is on the table")
    }

    // MARK: - The line

    @Test func theLineSaysWhereTheDishStands() {
        var board = Fix.board([Fix.myChili])
        func said(_ line: HouseholdTableLine) -> [String?] {
            let words = Words.line(line, in: board)
            return [Self.plain(words.text), words.detail.map { Self.plain($0) }, words.action.map { Self.plain($0) }]
        }
        let on = HouseholdTableLine(mealID: UUID(), isOn: true, meal: .dinner)
        #expect(said(on) == ["On the table for Maple Street", nil, "Take off"])
        #expect(said(HouseholdTableLine(mealID: UUID(), isOn: false, meal: .dinner)) == ["Just your dinner", nil, "Put on the table"])
        #expect(said(HouseholdTableLine(mealID: UUID(), isOn: false, meal: .breakfast)).first == "Just your breakfast")
        #expect(said(HouseholdTableLine(mealID: UUID(), isOn: false, meal: nil)) == ["Just yours", nil, "Put on the table"])
        #expect(said(HouseholdTableLine(mealID: UUID(), isOn: false, meal: .dinner, isTooLong: true)) == ["Just your dinner", "This recipe is too long for the table.", nil])
        board.lineNotice = .switchIsOff
        #expect(said(on) == ["On the table, on this iPhone only", "Catch up in person is off.", "Take off"])
        (board.lineNotice, board.device) = (.localNetworkIsOff, "iPad")
        #expect(said(on) == ["On the table, on this iPad only", "Local Network is off for Fernlet.", "Take off"])
    }

    /// Off and on again from the same line.
    /// After the duress code no strip says that there is a table; one about anything else stays.
    @Test func aDecoyTakesTheTablesStripDown() throws {
        let presenter = FernletToastPresenter(), household = HouseholdState()
        presenter.show(household.tableStrip(HouseholdTableCopy.takenOff, dish: HouseholdTableFixtures.samsBread))
        #expect(presenter.current != nil)
        presenter.takeDownTableStrip()
        #expect(presenter.current == nil)
        presenter.show(FernletToastItem(title: Text(verbatim: "Saved"), spoken: "Saved", identifier: "another", landing: nil) { EmptyView() })
        presenter.takeDownTableStrip()
        #expect(presenter.current?.identifier == "another")
        let root = try #require(HouseholdUnitRepoRoot.swiftSources(under: "App").first { $0.key.hasSuffix("/ContentView.swift") }?.value)
        let edge = try #require(root.range(of: "private func handleDuressSessionChange")).lowerBound
        #expect(root[edge...].prefix(400).contains("if active { toastPresenter.takeDownTableStrip() }"))
    }

    @Test func theLineTurns() async {
        let state = HouseholdState(), mine = Fix.myChili, meal = Fix.chiliMeal
        state.stage(HouseholdTestScenes.page(now: Date()), table: Fix.board([mine]))
        let kitchen = HouseholdTableSceneKitchen(state, board: state.table)
        kitchen.lineDish = mine
        state.tableActions = kitchen.actions()
        // R2: off, on, off.
        for isOn in [true, false, true] {
            let line = state.tableActions.line(meal, .dinner)
            #expect(line?.isOn == isOn)
            if let line { #expect(await state.tableActions.turn(line)) }
        }
        #expect(state.table.table.dishes.isEmpty)
    }

    // MARK: - Amounts

    @Test func anAmountStartsAtNone() {
        let draft = HouseholdTableDraft()
        #expect(draft.isNone && draft.helping(of: Fix.mikesChili, now: Fix.now) == nil)
        #expect(Words.goesIn([]) == nil)
    }

    /// Today's dish goes in when it was cooked, under that time's meal; yesterday's where the person says; an older one today.
    @Test func aHelpingGoesInAtItsTime() throws {
        let some = HouseholdTableDraft(choice: ChosenAmount(quantity: 1.5, unit: .servings), isNone: false)
        var today = some
        today.isToday = true
        func dish(_ date: Date) -> HouseholdTableDish { Fix.dish(Fix.chili, by: Fix.mike, at: date, on: Fix.rae) }
        func goes(_ draft: HouseholdTableDraft, _ date: Date) throws -> HouseholdTableHelping {
            try #require(draft.helping(of: dish(date), now: Self.now, calendar: Self.calendar))
        }
        let dinner = try goes(some, Self.at(16, 18, 10))
        #expect(dinner.time == Self.at(16, 18, 10) && dinner.meal == .dinner && dinner.amount.servings == 1.5 && dinner.amount.dishServings == 4)
        #expect(try goes(some, Self.at(15, 12, 30)).time == Self.at(15, 12, 30) && goes(some, Self.at(15, 12, 30)).meal == .lunch)
        #expect(try goes(today, Self.at(15, 12, 30)).time == Self.now && goes(today, Self.at(15, 12, 30)).meal == .dinner)
        #expect(try goes(some, Self.at(14, 19)).time == Self.now, "not asked, and not two days back")
        #expect(try goes(some, Self.at(16, 18, 50)).time == Self.now, "a cook whose clock is ahead")
        #expect(HouseholdTableDraft.asksWhen(dish(Self.at(15, 23, 59)), now: Self.now, calendar: Self.calendar))
        #expect(!HouseholdTableDraft.asksWhen(dish(Self.at(16, 0, 1)), now: Self.now, calendar: Self.calendar))
    }

    @Test func theFootLineSaysWhereItGoes() throws {
        let some = HouseholdTableDraft(isNone: false)
        let chili = try #require(some.helping(of: Fix.mikesChili, now: Fix.now)), bread = try #require(some.helping(of: Fix.breadToRae, now: Fix.now))
        func said(_ helpings: [HouseholdTableHelping]) -> String? {
            Words.goesIn(helpings, locale: Self.american).map { Self.plain($0).replacingOccurrences(of: "\u{202F}", with: " ") }
        }
        #expect(said([chili]) == "Goes in your day as dinner at 6:10 PM. Change it any time in Food.")
        #expect(said([chili, bread]) == "They go in your day, each at its own time. Change them any time in Food.")
        #expect(Words.yesterdays(.dinner) == "Yesterday's dinner")
    }

    /// What an amount adds comes from the foods that came with the dish.
    @Test func anAmountAddsWhatTheRecipeSays() {
        #expect(Fix.mikesChili.macros(servings: 1) == Macros(protein: 30, carbs: 28, fat: 10))
        #expect(Fix.mikesChili.macros(servings: 1.5) == Macros(protein: 45, carbs: 42, fat: 15))
        #expect(Fix.mikesChili.macros(servings: 0) == Macros(protein: 0, carbs: 0, fat: 0))
    }

    /// Two different amounts have a button each, two like ones have one.
    @Test func whatIsThereTwiceCanBeRemoved() throws {
        let twice = try #require(Fix.breadTwice.twice)
        #expect(Words.removable(twice).map(\.words) == ["1 serving", "2 servings"])
        let alike = HouseholdTableTwice(meals: [HouseholdTableMeal(id: UUID(), dayKey: "", servings: 1), HouseholdTableMeal(id: UUID(), dayKey: "", servings: 1)])
        #expect(Words.removable(alike).map(\.words) == ["1 serving"])
        #expect(Words.amount(HouseholdTableMeal(id: UUID(), dayKey: "", amount: "200 g")) == "200 g")
    }

    // MARK: - The picture

    /// Up to three sit where the drawing has them, and everybody fits however many there are.
    @Test func everybodyFitsAtTheTable() {
        #expect(HouseholdTablePlaces(people: 3).centres == [19, 50, 81] && HouseholdTablePlaces(people: 2).centres == [19, 50] && HouseholdTablePlaces(people: 1).centres == [50])
        for count in 1 ... HouseholdTablePlaces.most {
            let places = HouseholdTablePlaces(people: count)
            #expect(places.centres.count == count && places.centres == places.centres.sorted() && places.centres.allSatisfy { (5 ... 95).contains($0) })
            #expect(places.dishes.count == 2 && places.dishes.allSatisfy { (5 ... 95).contains($0) })
        }
        #expect(HouseholdTablePlaces(people: 30).centres.count == HouseholdTablePlaces.most)
    }

    /// A pushed page with a destination of its own is drawn again only for another store or dish, whatever closures it came with.
    @Test func pushedPagesAreEqualOnWhatTheyShow() throws {
        let store = HouseholdTableSceneStore.make(try #require(HouseholdTableTestScenes.scene(named: "t_p1")))
        #expect(HouseholdTablePage(store: store, openRecipeBook: {}) == HouseholdTablePage(store: store))
        #expect(HouseholdTableDishPage(store: store, dish: Fix.samsBread) != HouseholdTableDishPage(store: store, dish: Fix.myChili))
    }

    // MARK: - Words

    private static func catalog() throws -> [String: Any] {
        let data = try Data(contentsOf: RepoRoot.url.appendingPathComponent("App/Fernlet/Localizable.xcstrings"))
        let file = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        return try #require(file["strings"] as? [String: Any])
    }

    /// Every value of `key` in `language`, with its state: one, or one for each plural form.
    private static func said(_ key: String, _ language: String, in catalog: [String: Any]) -> [(value: String, state: String)] {
        let entry = catalog["household.table." + key] as? [String: Any], all = entry?["localizations"] as? [String: Any]
        guard let its = all?[language] as? [String: Any] else { return [] }
        let forms = ((its["variations"] as? [String: Any])?["plural"] as? [String: Any])?.sorted { $0.key < $1.key }.compactMap { $0.value as? [String: Any] } ?? [its]
        return forms.compactMap { form in
            guard let unit = form["stringUnit"] as? [String: Any], let value = unit["value"] as? String, let state = unit["state"] as? String else { return nil }
            return (value, state)
        }
    }

    /// A sample of the approved words, one for each kind of sentence, as the owner read them.
    @Test(arguments: [
        ("page.title", "The table", "La mesa", "La mesa"),
        ("page.nothing.basics", "After you cook something, tap Put on the table to share it.", "Después de cocinar algo, toca Poner en la mesa para compartirlo.",
         "Después de cocinar algo, toca Poner en la mesa para compartirlo."),
        ("page.rule", "A dish stays for 2 days. Meals you've added stay in your day.", "Un plato se queda 2 días. Las comidas que has añadido siguen en tu día.",
         "Un platillo se queda 2 días. Las comidas que agregaste siguen en tu día."),
        ("line.on", "On the table for %@", "En la mesa de %@", "En la mesa de %@"),
        ("dish.youHadSome", "You had some", "Has tomado", "Ya comiste"),
        ("amounts.noneIsFine", "None is fine.", "Ninguna también vale.", "Ninguna también está bien."),
        ("report.line", "It stops showing on your devices, and %1$@ is blocked, in %2$@ too. The report stays on your device.",
         "Deja de verse en tus dispositivos y bloqueas a %1$@, también en %2$@. La denuncia se queda en tu dispositivo.",
         "Deja de verse en tus dispositivos y bloqueas a %1$@, también en %2$@. El reporte se queda en tu dispositivo."),
        ("notice.switchOff.line", "Dishes don't come or go on this %@. What's here stays until it's due to leave.",
         "En este %@ no llegan ni salen platos. Lo que hay se queda hasta que le toque irse.", "En este %@ no llegan ni salen platillos. Lo que hay se queda hasta que le toque irse.")
    ])
    func theWordsAreTheApprovedOnes(_ key: String, _ english: String, _ spain: String, _ mexico: String) throws {
        let catalog = try Self.catalog()
        for (language, value) in [("en", english), ("es", spain), ("es-MX", mexico), ("es-419", mexico)] {
            #expect(Self.said(key, language, in: catalog).map(\.value) == [value], "\(language)")
        }
    }

    /// The owner approved the Spanish on 2026-12-14: every line is there, and none waits for a review.
    @Test func everySpanishLineIsThereAndApproved() throws {
        let catalog = try Self.catalog()
        let keys = catalog.keys.filter { $0.hasPrefix("household.table.") }.map { String($0.dropFirst("household.table.".count)) }
        #expect(keys.count > 60)
        for key in keys {
            for language in ["es", "es-MX", "es-419"] {
                let said = Self.said(key, language, in: catalog)
                #expect(!said.isEmpty && said.allSatisfy { !$0.value.isEmpty && $0.state == "translated" }, "\(key) \(language)")
            }
        }
    }

    /// A count in a sentence agrees with its noun in every language.
    @Test(arguments: ["dishes", "ask.dishesAreOn", "ask.othersAreHere"]) func countsHaveTheirForms(_ key: String) throws {
        let catalog = try Self.catalog()
        for language in ["en", "es", "es-MX", "es-419"] { #expect(Self.said(key, language, in: catalog).count == 2, "\(language)") }
    }
}
