import AppServices
import FernletDomainModel
import FernletUI
import Foundation
import SwiftUI
import Testing
import UIKit
@testable import Fernlet
@testable import FernletHousehold

/// The groceries screens in a household (step 3c): every drawn state has a scene that draws, the words are the approved ones in
/// all three languages, and what the screens say of a line, an amount, a dinner and a basic is what the drawings show.
@MainActor
@Suite struct HouseholdGroceryScreensTests {
    typealias Fix = HouseholdGroceryFixtures
    typealias Words = HouseholdGroceryWording

    private static func plain(_ line: LocalizedStringResource) -> String { AddressedCopy.plain(line) }

    // MARK: - Scenes

    @Test(arguments: HouseholdGroceryTestScenes.names) func everySceneIsAFixture(_ name: String) throws {
        let scene = try #require(HouseholdGroceryTestScenes.scene(named: name))
        let store = HouseholdGrocerySceneStore.make(scene)
        #expect(store.household.groceries == scene.board, "a fixture, with nothing real behind it")
    }

    /// On the smallest phone, at the default size and at AX3, every scene's screen comes up and nothing on it is wider than the
    /// screen: a page that scrolls has to scroll one way only.
    @Test(arguments: HouseholdGroceryTestScenes.names) func everySceneFitsAcrossTheSmallestPhone(_ name: String) async throws {
        let phone = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        for size in [DynamicTypeSize.large, .accessibility3] {
            let window = UIWindow(windowScene: phone)
            window.frame = CGRect(x: 0, y: 0, width: 375, height: 667)
            window.rootViewController = UIHostingController(rootView: HouseholdGroceryTestSceneHost(name: name).environment(\.dynamicTypeSize, size))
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
        #expect(HouseholdGroceryTestScenes.scene(named: "no such scene") == nil)
        let names = HouseholdGroceryTestScenes.names
        #expect(Set(names).count == names.count)
        #expect(Set(names).isDisjoint(with: HouseholdTestScenes.names + HouseholdJoinTestScenes.names + HouseholdRecipeTestScenes.names + HouseholdFoodTestScenes.names))
    }

    /// With no household, with groceries switched off here and in a decoy there is nothing to open.
    @Test func anEmptyBoardIsOff() {
        let board = HouseholdGroceryBoard()
        #expect(!board.isOn && !board.mayWrite && board.isEmpty && Words.justYouList(board) == nil)
        let state = HouseholdState()
        state.stage(HouseholdTestScenes.page(now: Date()), groceries: Fix.board(Fix.everyones))
        #expect(state.groceries.isOn)
        state.forget()
        #expect(state.groceries == board, "a decoy and a wipe leave nothing of it")
    }

    // MARK: - A line and its amount

    @Test func aLineSaysItsAmountAndItsDinners() {
        #expect(Words.spoken(Fix.onions) == "Onions, 3, Turkey chili, Lentil soup")
        #expect(Words.spoken(Fix.turkey) == "Ground turkey, 1 lb, Turkey chili")
        #expect(Words.spoken(Fix.cookies) == "Birthday cookies, 1 box")
        #expect(Words.dinners(Fix.milk) == nil)
        let hidden = Fix.line("Olive oil", .measure(2, unit: "tbsp"), for: [(Fix.chili, .measure(2, unit: "tbsp"))], at: 1, isNamed: false)
        #expect(Words.spoken(hidden) == "Olive oil, 2 tbsp", "no dinner's name on a line everyone sees, unless the recipe is shared")
    }

    @Test(arguments: [
        (HouseholdGroceryAmount.none, nil), (.text("  "), nil), (.text("1 pinch"), "1 pinch"), (.measure(3, unit: "each"), "3"), (.measure(0.5, unit: "each"), "½"),
        (.measure(1, unit: "lb"), "1 lb"), (.measure(2, unit: "cup"), "2 cups"), (.measure(1, unit: "cup"), "1 cup"), (.measure(1.5, unit: "cup"), "1½ cups"),
        (.measure(2, unit: "tbsp"), "2 tbsp"), (.measure(400, unit: "g"), "400 g"), (.measure(1, unit: "slice"), "1 slice"), (.measure(2, unit: "glass"), "2 glass"),
        (.measure(1, unit: "medium", grams: 118), "1 medium (118 g)"), (.measure(2, unit: "clove"), "2 clove")
    ] as [(HouseholdGroceryAmount, String?)])
    func amountsAreWorded(_ amount: HouseholdGroceryAmount, _ said: String?) { #expect(Words.amount(amount) == said) }

    @Test(arguments: [
        ("", HouseholdGroceryAmount.none), ("5", .measure(5, unit: "each")), ("1½", .measure(1.5, unit: "each")), ("2 cups", .measure(2, unit: "cup")),
        ("1 lb", .measure(1, unit: "lb")), ("1 box", .text("1 box")), ("a few", .text("a few")), ("1 1/2 cups", .measure(1.5, unit: "cup")), ("2 fl oz", .measure(2, unit: "fl oz"))
    ] as [(String, HouseholdGroceryAmount)])
    func aTypedAmountIsRead(_ typed: String, _ amount: HouseholdGroceryAmount) { #expect(Words.amount(from: typed) == amount) }

    @Test(arguments: [
        ("Milk", "Milk", HouseholdGroceryAmount.none), ("2 cups milk", "Milk", .measure(2, unit: "cup")), ("3 onions", "Onions", .measure(3, unit: "each")),
        ("1 box birthday cookies", "Birthday cookies", .text("1 box")), ("2% milk", "2% milk", .none), ("7up", "7up", .none), ("12", "12", .none),
        ("1 kg de patatas", "Patatas", .measure(1, unit: "kg")), ("2 latas de atún", "Atún", .text("2 latas")), ("6 eggs", "Eggs", .measure(6, unit: "each")),
        ("1 1/2 cups flour", "Flour", .measure(1.5, unit: "cup")), ("1½ cups flour", "Flour", .measure(1.5, unit: "cup")), ("1 1/2 onions", "Onions", .measure(1.5, unit: "each")),
        ("2 fl oz vanilla", "Vanilla", .measure(2, unit: "fl oz")), ("2 fl oz of milk", "Milk", .measure(2, unit: "fl oz")), ("1 1/2 fl oz rum", "Rum", .measure(1.5, unit: "fl oz")),
        ("3 cloves garlic", "Garlic", .text("3 cloves")), ("2 dientes de ajo", "Ajo", .text("2 dientes")), ("1 1/2 boxes crackers", "Crackers", .text("1 1/2 boxes")),
        ("1 1/2", "1 1/2", .none), ("2 cups", "Cups", .measure(2, unit: "each")), ("3 cloves", "Cloves", .measure(3, unit: "each"))
    ] as [(String, String, HouseholdGroceryAmount)])
    func whatIsTypedIsANameAndAnAmount(_ text: String, _ name: String, _ amount: HouseholdGroceryAmount) throws {
        let read = try #require(Words.typed(text))
        #expect(read.name == name && read.amount == amount)
    }

    @Test func nothingTypedIsNothing() { #expect(Words.typed("   ") == nil && Words.basicNames(inField: "  ").isEmpty) }

    /// What is typed is looked for among the basics as it stands too: the matching may know an amount that the field doesn't.
    @Test(arguments: [("3 cloves garlic", "Garlic"), ("1 1/2 cups flour", "Flour"), ("a pinch of salt", "Salt"), ("1 head garlic", "Garlic"), ("2 sticks butter", "Butter")])
    func aTypedBasicIsFoundBehindItsAmount(_ text: String, _ basic: String) {
        #expect(HouseholdGroceryNames.matches(Words.basicNames(inField: text), basics: [basic]), "\(text)")
    }

    // MARK: - Which dinners?

    @Test func aDinnerSaysItsDayAndHowManyThings() {
        let english = Locale(identifier: "en_US")
        #expect(Words.detail(Fix.dinner("Turkey chili", day: 0, things: 5), locale: english) == "Monday · 5 things")
        #expect(Words.detail(Fix.dinner("Pesto pasta", day: 4, things: 1), locale: english) == "Friday · 1 thing")
        #expect(Words.detail(Fix.dinner("Overnight oats", day: 3, meal: .breakfast, things: 3), locale: english) == "Thursday, breakfast · 3 things")
        #expect(Words.detail(Fix.dinner("Banana bread", day: nil, things: 2), locale: english) == "2 things")
    }

    /// The line under the title says which week is offered: this one, the next one, or the days of any other.
    @Test func theSheetSaysWhichWeekItOffers() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.firstWeekday = 1
        calendar.timeZone = .current
        let now = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 16, hour: 9)))
        func said(_ weeks: Int, isEmpty: Bool = false) -> [String] {
            let shown = calendar.date(byAdding: .weekOfYear, value: weeks, to: now)
            return Words.planned(shown, isEmpty: isEmpty, now: now, calendar: calendar, locale: Locale(identifier: "en_US")).map { $0.replacingOccurrences(of: "\u{2009}", with: " ") }
        }
        #expect(said(0) == ["From the planner, this week."] && said(0, isEmpty: true) == ["Nothing planned this week."])
        #expect(Words.planned(nil, isEmpty: false, now: now) == said(0))
        #expect(said(1) == ["From the planner, next week."] && said(1, isEmpty: true) == ["From the planner, next week.", "Nothing planned."])
        #expect(said(-1) == ["From the planner, Dec 6 \u{2013} 12."] && said(2) == ["From the planner, Dec 27, 2026 \u{2013} Jan 2, 2027."])
        let store = HouseholdGrocerySceneStore.make(try #require(HouseholdGroceryTestScenes.scene(named: "g_list")))
        #expect(HouseholdGroceryPage(store: store, plannerWeek: now) != HouseholdGroceryPage(store: store), "the page is drawn again for another week")
    }

    @Test func theButtonCountsDinnersUnlessAnotherMealIsAmongThem() {
        let week = Fix.weekWithOneOn.dinners
        #expect(Self.plain(Words.addButton(Fix.week.dinners)) == "Add 3 dinners")
        #expect(Self.plain(Words.addButton([week[1]])) == "Add 1 dinner")
        #expect(Self.plain(Words.addButton([week[1], week[2]])) == "Add 2")
    }

    @Test func theQuestionSaysForHowManyOnlyWhereItKnows() {
        let item = Fix.chili.recipe
        #expect(Self.plain(Words.again(HouseholdGroceryDinner(recipe: item, times: 1, cookFor: 4))) == "It's there once, for 4. Add it again only if you're making it twice.")
        #expect(Self.plain(Words.again(HouseholdGroceryDinner(recipe: item, times: 1, cookFor: nil))) == Self.plain(HouseholdGroceryCopy.thereAlready))
        #expect(Self.plain(Words.again(HouseholdGroceryDinner(recipe: item, times: 2, cookFor: 4))) == Self.plain(HouseholdGroceryCopy.thereAlready))
    }

    // MARK: - The basics

    @Test func aBasicFromTheSheetIsItsFrozenName() {
        #expect(Words.list(Fix.basics) == "Milk, olive oil, paper towels" && Words.list([]) == nil)
        #expect(Words.suggestions(beside: Fix.basics).map(\.token) == Array(HouseholdGrocerySuggestions.all.map(\.token).dropFirst(3)))
        #expect(Words.suggestions(beside: []).count == 16)
        #expect(Words.basicNames("MILK").last == "Milk", "typed by hand, it is the same basic")
        #expect(Words.basicNames("Oat flakes") == ["Oat flakes"])
        #expect(Set(HouseholdGrocerySuggestions.all.map(\.token)).count == 16)
    }

    // MARK: - Where a line stands

    @Test func aLineIsFoundByItsRowsWhateverBecameOfIt() {
        #expect(Fix.board(Fix.everyones).standing(of: Fix.milk) == .open(Fix.milk))
        let ticked = HouseholdGroceryLine(list: .everyones, name: "Milk", amount: Fix.count(1), isTicked: true, parts: Fix.milk.parts, addedKey: Fix.milk.addedKey)
        #expect(Fix.board([Fix.onions, ticked]).standing(of: Fix.milk) == .inBasket(ticked))
        #expect(Fix.board([Fix.onions]).standing(of: Fix.milk) == .gone)
        let moved = HouseholdGroceryLine(list: .mine, name: "Milk", amount: Fix.count(1), parts: Fix.milk.parts, addedKey: Fix.milk.addedKey)
        #expect(Fix.board([moved]).standing(of: Fix.milk) == .gone, "on somebody's own list it is off this one")
    }

    /// What happened meanwhile is somebody else's doing: never what the person's own Take it off or Save did as the sheet goes.
    @Test func theSheetBlamesNobodyForWhatThePersonDid() {
        typealias Sheet = HouseholdGroceryLineSheet
        #expect(Sheet.meanwhile(answer: .done, standing: .gone, closedAs: nil) == .goneMeanwhile)
        #expect(Sheet.meanwhile(answer: .done, standing: .inBasket(Fix.milk), closedAs: nil) == .tickedMeanwhile)
        #expect(Sheet.meanwhile(answer: .tickedMeanwhile, standing: .open(Fix.milk), closedAs: nil) == .tickedMeanwhile)
        #expect(Sheet.meanwhile(answer: .done, standing: .gone, closedAs: .done) == .done)
        #expect(Sheet.meanwhile(answer: .done, standing: .open(Fix.milk), closedAs: .goneMeanwhile) == .goneMeanwhile, "and the sheet doesn't change as it goes")
    }

    /// The second of two quick taps on Add does nothing.
    @Test func onlyTheFirstTapCounts() {
        var once = HouseholdGroceryOnce()
        #expect(!once.isDone && once.first() && once.isDone && !once.first() && !once.first())
    }

    // MARK: - Text and notices

    /// A basket that can't be emptied by itself says why: a newer Fernlet's row on either list is enough, whatever else is noticed.
    @Test func aNewerFernletsRowIsSaid() {
        var shelf = HouseholdGroceryShelf(lines: [Fix.milk])
        #expect(HouseholdGroceryBoard.notice(of: [], shelf: shelf) == nil && HouseholdGroceryBoard.notice(of: [.syncOff], shelf: shelf) == nil)
        for list in HouseholdGroceryList.allCases {
            shelf.newerRows = [list: 1]
            #expect(HouseholdGroceryBoard.notice(of: [.syncOff], shelf: shelf) == .updateFernlet)
            #expect(HouseholdGroceryBoard.notice(of: [.noICloud], shelf: shelf) == .noICloud)
        }
    }

    @Test func theTextHasNoDinnerInIt() {
        #expect(Words.text(Fix.everyones) == "Shopping list\n\n- Onions (3)\n- Ground turkey (1 lb)\n- Carrots (3)\n- Milk (1)")
        #expect(Words.justYouList(Fix.board(Fix.everyones + [Fix.cookies])) == "Shopping list\n\n- Birthday cookies (1 box)")
        #expect(Words.justYouList(Fix.board(Fix.everyones)) == nil)
    }

    @Test(arguments: [("Onions", "Onions are on this iPhone's list only"), ("Milk", "Milk is on this iPhone's list only"), ("Hummus", "Hummus is on this iPhone's list only"),
                      ("Lemon grass", "Lemon grass is on this iPhone's list only")])
    func theSyncNoteAgreesWithTheName(_ name: String, _ said: String) { #expect(Self.plain(Words.onThisOnly(name, device: "iPhone")) == said) }

    @Test func thingsHaveTheirPictures() {
        typealias Art = HouseholdGrocerySprites
        #expect(Art.sprite(named: "Milk") == Art.carton && Art.sprite(named: "Carrots") == Art.carrot && Art.sprite(named: "Kidney beans") == Art.can)
        #expect(Art.sprite(named: "Onions") == WorldSprites.onion && Art.sprite(named: "Olive oil") == WorldSprites.fatDrop && Art.sprite(named: "Paper towels") == WorldSprites.box)
        #expect(Art.sprite(named: "Salad") != Art.jar, "not salt")
    }

    // MARK: - Words

    private static func catalog() throws -> [String: Any] {
        let data = try Data(contentsOf: RepoRoot.url.appendingPathComponent("App/Fernlet/Localizable.xcstrings"))
        let file = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        return try #require(file["strings"] as? [String: Any])
    }

    /// Every value of `key` in `language`, with its state: one, or one for each plural form.
    private static func said(_ key: String, _ language: String, in catalog: [String: Any]) -> [(value: String, state: String)] {
        let entry = catalog["household.groceries." + key] as? [String: Any], all = entry?["localizations"] as? [String: Any]
        guard let its = all?[language] as? [String: Any] else { return [] }
        let forms = ((its["variations"] as? [String: Any])?["plural"] as? [String: Any])?.sorted { $0.key < $1.key }.compactMap { $0.value as? [String: Any] } ?? [its]
        return forms.compactMap { form in
            guard let unit = form["stringUnit"] as? [String: Any], let value = unit["value"] as? String, let state = unit["state"] as? String else { return nil }
            return (value, state)
        }
    }

    /// A sample of the approved words, one for each kind of sentence, as the owner read them.
    @Test(arguments: [
        ("page.tip", "Tick it if you have it or just got it.", "Márcalo si ya lo tienes o lo acabas de coger.", "Márcalo si ya lo tienes o lo acabas de agarrar."),
        ("page.inBasket", "%lld in the basket", "%lld en la cesta", "%lld en la canasta"),
        ("basket.carry", "Carry it in now", "Meterla en casa ya", "Meterla a la casa ya"),
        ("done.line", "Sprout's carrying it in. The list is clear.", "Sprout lo está metiendo en casa. La lista está vacía.", "Sprout lo está metiendo en casa. La lista está vacía."),
        ("pick.note.basics", "Its basics go on everyone's list. The rest goes on yours.", "Lo básico va a la lista de todos. Lo demás, a la tuya.",
         "Lo básico va a la lista de todos. Lo demás, a la tuya."),
        ("planner.add", "Add to Groceries", "Añadir a la compra", "Agregar a las compras"),
        ("leave.copied", "Copied. Paste it in Notes before you copy anything else.", "Copiada. Pégala en Notas antes de copiar otra cosa.",
         "Copiada. Pégala en Notas antes de copiar otra cosa."),
        ("sync.line", "iCloud sync is off here, so your %@ doesn't get your Just you list.",
         "La sincronización con iCloud está desactivada aquí, así que tu lista Solo tú no llega a tu %@.",
         "La sincronización con iCloud está desactivada aquí, así que tu lista Solo tú no llega a tu %@.")
    ])
    func theWordsAreTheApprovedOnes(_ key: String, _ english: String, _ spain: String, _ mexico: String) throws {
        let catalog = try Self.catalog()
        for (language, value) in [("en", english), ("es", spain), ("es-MX", mexico), ("es-419", mexico)] {
            #expect(Self.said(key, language, in: catalog).map(\.value) == [value], "\(language)")
        }
    }

    /// Nobody who speaks Spanish has read these yet: every Spanish line says so, and none is missing. But for the two the
    /// owner approved on 2026-12-14.
    @Test func everySpanishLineIsThereAndMarkedForReview() throws {
        let catalog = try Self.catalog()
        let keys = catalog.keys.filter { $0.hasPrefix("household.groceries.") }.map { String($0.dropFirst("household.groceries.".count)) }
        #expect(keys.count > 100)
        let approved: Set<String> = ["pick.planner.next", "pick.planner.days"]
        for key in keys {
            for language in ["es", "es-MX", "es-419"] {
                let said = Self.said(key, language, in: catalog)
                #expect(!said.isEmpty && said.allSatisfy { !$0.value.isEmpty && $0.state == (approved.contains(key) ? "translated" : "needs_review") }, "\(key) \(language)")
            }
        }
    }

    /// A count in a sentence agrees with its noun in every language.
    @Test(arguments: ["carried.line", "pick.dayAndThings", "pick.things", "pick.addDinners"]) func countsHaveTheirForms(_ key: String) throws {
        let catalog = try Self.catalog()
        for language in ["en", "es", "es-MX", "es-419"] { #expect(Self.said(key, language, in: catalog).count == 2, "\(language)") }
    }
}
