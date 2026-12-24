// HouseholdTableTestScenes.swift
// Fernlet
//
// DEBUG test scenes for the shared table's screens (step 3b), one a drawing, so each can be drawn on a simulator without a
// second phone. `FERNLET_UI_TEST_HOUSEHOLD_TABLE=<scene>` names one; ``HouseholdTableTestSceneHost`` opens the app's own screen
// on a store in memory, with the drawing's dishes staged. Nothing real is read, asked or kept. The buttons act on the staged
// table (`HouseholdTableSceneKitchen`).
//
// Scenes, by the drawings' ids with `t_` before them: `t_c0` … `t_c6` (finishing a cook), `t_l0` … `t_l2` (the card on Food),
// `t_a2` … `t_a4` (asking; `t_a1` is the app itself, `FERNLET_UI_TEST_HOUSEHOLD=table`), `t_h1` … `t_h4` (amounts), `t_p1` …
// `t_p6` (the page, the ways in, a dish), `t_o1` … `t_o3` (all eaten), `t_e1`, `t_e2` (ages), `t_d1` … `t_d4` (two devices),
// `t_s1`, `t_s3`, `t_s4`, `t_s6` (Local Network), `t_s6w` (Wi-Fi), `t_s7`, `t_s8` (when it can't pass), `t_b1` … `t_b4`
// (blocking, reporting, leaving, the duress code); and `t_long`, a recipe that is too long for the table, with no drawing.
//
// The whole file is DEBUG only: none of it is in a shipping build.

#if DEBUG
import FernletDomainModel
import FernletHousehold
import FernletLook
import FernletUI
import SwiftUI

/// What a scene opens.
enum HouseholdTableSceneScreen {
    /// Cooking mode's All done page.
    case allDone
    /// The strip over the recipe's page, or over the bare page.
    case strip(overRecipe: Bool, servings: Double)
    /// The strip after Not now.
    case notNowStrip
    /// Food.
    case food
    /// The card that asks, once for each of these.
    case asks([(title: String, detail: String)])
    /// The sheet for amounts, with these on amounts already.
    case amounts([HouseholdTableDish], [HouseholdDishKey: HouseholdTableDraft])
    /// The table's page, with a dish's page and what opens on it.
    case page(dish: HouseholdTableDish?, HouseholdTableOpening?)
    /// The household's page, for this model.
    case household(HouseholdScreenModel)
    /// The Leave sheet.
    case leave
}

/// One scene: the screen, the table behind it, the dish its line is about, and what happens once it is up.
struct HouseholdTableTestScene {
    let screen: HouseholdTableSceneScreen
    let board: HouseholdTableBoard
    /// The dish the line is about.
    var lineDish: HouseholdTableDish?
    /// Whether the line about a finished cook shows.
    var showsCookLine = true
    /// Whether a finished cook of the chili waits.
    var hasFinishedCook = false
    /// Somebody does this a moment after the screen opened.
    var after: (@MainActor (HouseholdTableSceneKitchen) -> Void)?
}

/// The table's DEBUG test scenes.
enum HouseholdTableTestScenes {
    /// The scene asked for at launch, if any (`UITestSupport.householdTableScene`).
    static var requested: String? { UITestSupport.householdTableScene.flatMap { names.contains($0) ? $0 : nil } }

    /// Every scene's name.
    nonisolated static let names = [
        "t_c0", "t_c1", "t_c2", "t_c3", "t_c4", "t_c5", "t_c6", "t_l0", "t_l1", "t_l2", "t_a2", "t_a3", "t_a4", "t_h1", "t_h2", "t_h3", "t_h4", "t_p1", "t_p2", "t_p3", "t_p4",
        "t_p5", "t_p6", "t_o1", "t_o2", "t_o3", "t_e1", "t_e2", "t_d1", "t_d2", "t_d3", "t_d4", "t_s1", "t_s3", "t_s4", "t_s6", "t_s6w", "t_s7", "t_s8", "t_b1", "t_b2", "t_b3",
        "t_b4", "t_long"
    ]

    typealias Fix = HouseholdTableFixtures

    /// The scene `name`, or nil for a name no scene has.
    static func scene(named name: String) -> HouseholdTableTestScene? {
        guard names.contains(name) else { return nil }
        return cookScene(name) ?? cardScene(name) ?? askScene(name) ?? amountScene(name) ?? pageScene(name) ?? clearedScene(name) ?? deviceScene(name) ?? noticeScene(name)
            ?? safetyScene(name)
    }

    private static let mine = Fix.dish(Fix.chili, by: Fix.mike, at: Fix.tenPastSix)

    /// Finishing a cook, and the line on the strip.
    private static func cookScene(_ name: String) -> HouseholdTableTestScene? {
        let on = Fix.board([mine]), off = Fix.board([], sharing: .basics)
        switch name {
        case "t_c0": return HouseholdTableTestScene(screen: .allDone, board: on, lineDish: mine, showsCookLine: false, hasFinishedCook: true)
        case "t_c4": return HouseholdTableTestScene(screen: .allDone, board: on, lineDish: mine, hasFinishedCook: true)
        case "t_c1": return HouseholdTableTestScene(screen: .strip(overRecipe: true, servings: 1), board: on, lineDish: mine)
        case "t_c2": return HouseholdTableTestScene(screen: .strip(overRecipe: false, servings: 1), board: Fix.board([]), lineDish: mine)
        case "t_c5": return HouseholdTableTestScene(screen: .strip(overRecipe: true, servings: 1), board: off, lineDish: mine)
        case "t_c3": return HouseholdTableTestScene(screen: .notNowStrip, board: on, lineDish: mine)
        case "t_c6": return HouseholdTableTestScene(screen: .notNowStrip, board: off, lineDish: mine)
        case "t_long": return HouseholdTableTestScene(screen: .strip(overRecipe: false, servings: 1), board: Fix.board([]))
        default: return nil
        }
    }

    /// The finished cook's card on Food.
    private static func cardScene(_ name: String) -> HouseholdTableTestScene? {
        switch name {
        case "t_l0": HouseholdTableTestScene(screen: .food, board: HouseholdTableBoard(), hasFinishedCook: true)
        case "t_l1": HouseholdTableTestScene(screen: .food, board: Fix.board([mine]), lineDish: mine, hasFinishedCook: true)
        case "t_l2": HouseholdTableTestScene(screen: .food, board: Fix.board([], sharing: .basics), lineDish: mine, hasFinishedCook: true)
        default: nil
        }
    }

    /// When people are together.
    private static func askScene(_ name: String) -> HouseholdTableTestScene? {
        let two = [Fix.mikesChili, Fix.breadToRae], three = two + [Fix.dish(Fix.pesto, by: Fix.mike, at: Fix.tenPastSix, on: Fix.rae)]
        func asks(_ cards: [([HouseholdTableDish], [String])]) -> HouseholdTableTestScene {
            HouseholdTableTestScene(screen: .asks(cards.compactMap { HouseholdTableWording.ask($0.0, here: $0.1) }), board: Fix.asking())
        }
        switch name {
        case "t_a2": return HouseholdTableTestScene(screen: .food, board: Fix.asking())
        case "t_a3": return asks([(two, [])])
        case "t_a4": return asks([([Fix.mikesChili], ["Mike", "Sam"]), (three, ["Mike", "Sam", "Ana"])])
        default: return nil
        }
    }

    /// How much.
    private static func amountScene(_ name: String) -> HouseholdTableTestScene? {
        let chili = Fix.mikesChili, bread = Fix.breadToRae, board = Fix.board([chili, bread], me: Fix.rae)
        let some = HouseholdTableDraft(choice: ChosenAmount(quantity: 1.5, unit: .servings), isNone: false), one = HouseholdTableDraft(isNone: false)
        switch name {
        case "t_h1": return HouseholdTableTestScene(screen: .amounts([chili, bread], [:]), board: board)
        case "t_h2": return HouseholdTableTestScene(screen: .amounts([chili, bread], [chili.key: some]), board: board)
        case "t_h3":
            let old = Fix.dish(Fix.chili, by: Fix.mike, at: Fix.moment(daysAgo: 1, hour: 18, minute: 10), on: Fix.rae)
            return HouseholdTableTestScene(screen: .amounts([old], [old.key: one]), board: Fix.board([old], me: Fix.rae))
        case "t_h4": return HouseholdTableTestScene(screen: .strip(overRecipe: false, servings: 1.5), board: board)
        case "t_d3":
            var board = board
            board.alsoAsking = "iPad"
            return HouseholdTableTestScene(screen: .amounts([chili], [chili.key: one]), board: board)
        case "t_o3":
            return HouseholdTableTestScene(screen: .amounts([bread], [bread.key: one]), board: Fix.board([bread], me: Fix.rae)) { $0.clear(bread.key) }
        default: return nil
        }
    }

    /// The table's own page, the ways in, and a dish.
    private static func pageScene(_ name: String) -> HouseholdTableTestScene? {
        let board = Fix.board([Fix.myChili, Fix.samsBread]), page = HouseholdTestScenes.page(now: Fix.now)
        switch name {
        case "t_p1": return HouseholdTableTestScene(screen: .page(dish: nil, nil), board: board)
        case "t_p2": return HouseholdTableTestScene(screen: .page(dish: nil, nil), board: Fix.board([]))
        case "t_p3": return HouseholdTableTestScene(screen: .page(dish: nil, nil), board: Fix.board([], sharing: .basics))
        case "t_p4": return HouseholdTableTestScene(screen: .food, board: board)
        case "t_p5": return HouseholdTableTestScene(screen: .household(page), board: board)
        case "t_p6": return HouseholdTableTestScene(screen: .page(dish: Fix.samsBread, nil), board: board)
        case "t_b2": return HouseholdTableTestScene(screen: .page(dish: Fix.samsBread, .report), board: board)
        case "t_e1":
            let pesto = Fix.dish(Fix.pesto, by: Fix.rae, at: Fix.moment(daysAgo: 1, hour: 19, minute: 0)), soup = Fix.dish(Fix.lentil, by: Fix.sam, at: Fix.moment(daysAgo: 2, hour: 18, minute: 50))
            return HouseholdTableTestScene(screen: .page(dish: nil, nil), board: Fix.board([mine, pesto, soup]))
        case "t_e2":
            return HouseholdTableTestScene(screen: .page(dish: nil, nil), board: Fix.board([mine, Fix.dish(Fix.chili, by: Fix.rae, at: Fix.twentyPastSix)]))
        default: return nil
        }
    }

    /// All eaten.
    private static func clearedScene(_ name: String) -> HouseholdTableTestScene? {
        switch name {
        case "t_o1": HouseholdTableTestScene(screen: .page(dish: nil, nil), board: Fix.board([Fix.myChili, Fix.dish(Fix.bread, by: Fix.sam, at: Fix.twentyPastSix, said: .none)]))
        case "t_o2": HouseholdTableTestScene(screen: .page(dish: nil, nil), board: Fix.board([Fix.mikesChili], cleared: [Fix.breadToRae], me: Fix.rae))
        default: nil
        }
    }

    /// One's own iPhone and iPad.
    private static func deviceScene(_ name: String) -> HouseholdTableTestScene? {
        switch name {
        case "t_d1": return HouseholdTableTestScene(screen: .page(dish: nil, nil), board: Fix.board([Fix.dish(Fix.bread, by: Fix.sam, at: Fix.twentyPastSix, said: .had)]))
        case "t_d2": return HouseholdTableTestScene(screen: .page(dish: nil, nil), board: Fix.board([Fix.breadTwice]))
        case "t_d4":
            var alone = HouseholdTestScenes.page(now: Fix.now)
            alone.people = Array(alone.people.prefix(1))
            alone.catchUpIsOn = true
            return HouseholdTableTestScene(screen: .household(alone), board: HouseholdTableBoard())
        case "t_s1":
            var page = HouseholdTestScenes.page(now: Fix.now)
            page.catchUpIsOn = true
            return HouseholdTableTestScene(screen: .household(page), board: Fix.board([]))
        default: return nil
        }
    }

    /// The switch, the permission, and clocks.
    private static func noticeScene(_ name: String) -> HouseholdTableTestScene? {
        var board = Fix.board([Fix.myChili]), line = Fix.board([mine])
        switch name {
        case "t_s3": board.notice = .switchIsOff
        case "t_s6": board.notice = .localNetworkIsOff
        case "t_s6w": board.notice = .wifiIsOff
        case "t_s7": board.notice = .cantCatchUp("Sam")
        case "t_s4", "t_s8":
            line.lineNotice = name == "t_s4" ? .switchIsOff : .localNetworkIsOff
            return HouseholdTableTestScene(screen: .strip(overRecipe: false, servings: 1), board: line, lineDish: mine)
        default: return nil
        }
        return HouseholdTableTestScene(screen: .page(dish: nil, nil), board: board)
    }

    /// Blocked, leaving, and the duress code.
    private static func safetyScene(_ name: String) -> HouseholdTableTestScene? {
        switch name {
        case "t_b1":
            var board = Fix.board([Fix.myChili])
            board.people.removeAll { $0.member == Fix.sam }
            return HouseholdTableTestScene(screen: .page(dish: nil, nil), board: board)
        case "t_b3": return HouseholdTableTestScene(screen: .leave, board: Fix.board([Fix.myChili]))
        case "t_b4": return HouseholdTableTestScene(screen: .strip(overRecipe: false, servings: 1), board: HouseholdTableBoard(), lineDish: mine)
        default: return nil
        }
    }
}

/// Opens one scene on a store of its own.
struct HouseholdTableTestSceneHost: View {
    /// The scene's name.
    let name: String
    @State private var made: (store: FernletStore, kitchen: HouseholdTableSceneKitchen, scene: HouseholdTableTestScene)?
    @State private var toasts = FernletToastPresenter()
    @State private var showsSheet = true
    @State private var foodSheet: FernletSheet?
    /// What was done last, for a UI test to read.
    @State private var said = ""

    var body: some View {
        Group {
            if let made { screen(made.scene, store: made.store) } else { FernletDottedPage().ignoresSafeArea() }
        }
        .overlay(alignment: .bottom) { FernletToastHost(toasts).padding(.horizontal, 16).padding(.bottom, 8) }
        .environment(\.fernletToastPresenter, toasts)
        .overlay(alignment: .topLeading) {
            if !said.isEmpty { Text(verbatim: said).font(.system(size: 4)).opacity(0.1).accessibilityIdentifier("scene.said") }
        }
        .task {
            guard made == nil, let scene = HouseholdTableTestScenes.scene(named: name) else { return }
            let store = HouseholdTableSceneStore.make(scene)
            let kitchen = HouseholdTableSceneKitchen(store.household, board: scene.board)
            (kitchen.lineDish, kitchen.showsCookLine) = (scene.lineDish, scene.showsCookLine)
            kitchen.said = { said = $0 }
            store.household.tableActions = kitchen.actions()
            if name == "t_long" { store.household.tableActions.line = { meal, type in HouseholdTableLine(mealID: meal, isOn: false, meal: type, isTooLong: true) } }
            made = (store, kitchen, scene)
            guard let after = scene.after else { return }
            do { try await Task.sleep(for: .seconds(1.5)) } catch { return }
            after(kitchen)
        }
    }

    @ViewBuilder
    private func screen(_ scene: HouseholdTableTestScene, store: FernletStore) -> some View {
        switch scene.screen {
        case .allDone: CookingModeView(store: store, recipe: HouseholdTableFixtures.chili.recipe, resuming: true) { _, _, _ in }
        case .strip(let isOverRecipe, let servings): strip(store, isOverRecipe: isOverRecipe, servings: servings)
        case .notNowStrip: board { if let item = store.household.tableNotNowStrip(HouseholdTableNotNow(mealID: HouseholdTableFixtures.chiliMeal, dish: "Turkey chili", icon: .soup)) { FernletToast(item) } }
        case .food:
            FoodView(store: store, activeSheet: $foodSheet, isTabBarCompact: .constant(false), tabResetToken: .constant(0))
                .sheet(item: $foodSheet) { sheet in
                    if case .householdTable(let dishes) = sheet { HouseholdTableAmountsSheet(household: store.household, dishes: dishes).worldDesignLanguage() }
                }
        case .asks(let cards):
            board {
                ForEach(Array(cards.enumerated()), id: \.offset) { _, card in HouseholdTableAskCard(title: card.title, detail: card.detail, notNow: {}, see: {}) }
            }
        case .amounts(let dishes, let drafts):
            over { HouseholdTableAmountsSheet(household: store.household, dishes: dishes, now: HouseholdTableFixtures.now, drafts: drafts) }
        case .page(let dish, let opening):
            pushed { HouseholdTablePage(store: store, openRecipeBook: {}, opening: opening, openingDish: dish?.key, fixedNow: HouseholdTableFixtures.now).equatable() }
        case .household(let model):
            pushed {
                HouseholdPage(model: model, companion: .standard, offersPutInMore: true, tableDishes: store.household.table.rowCount)
                    .equatable()
            }
        case .leave: over { HouseholdLeaveSheet(model: store.household.model, leave: {}, hasOwnDish: store.household.table.hasOwnDish) }
        }
    }

    /// The logged strip over the recipe's page, or over nothing.
    @ViewBuilder
    private func strip(_ store: FernletStore, isOverRecipe: Bool, servings: Double) -> some View {
        let today = store.todayKey
        let logged = MealLogNotification(meals: [HouseholdTableFixtures.meal(servings: servings)].compactMap { $0 }, dayKey: today, todayKey: today)
        let view = MealLogNotificationView(notification: logged, isUnderCursor: .constant(false), onUndo: { said = "undone" }, onAdjust: { said = "adjust" },
                                           tableLine: { logged.singleMeal.flatMap { store.household.tableToastLine(meal: $0.id, type: $0.mealType) } })
        if isOverRecipe {
            pushed {
                RecipeDetailView(store: store, recipe: HouseholdTableFixtures.chili.recipe, onEdit: {}, onLog: { _, _, _ in }, onShare: { _ in })
            }
            .overlay(alignment: .bottom) { view.padding(.horizontal, 16).padding(.bottom, 8) }
        } else {
            board { view }
        }
    }

    private func board(@ViewBuilder _ content: @escaping () -> some View) -> some View {
        ScrollView { VStack(spacing: 14) { content() }.padding(18) }.fernletPageBackground()
    }

    private func pushed(@ViewBuilder _ content: @escaping () -> some View) -> some View {
        NavigationStack(path: .constant([0])) {
            FernletDottedPage().ignoresSafeArea().navigationDestination(for: Int.self) { _ in content() }
        }
    }

    private func over(@ViewBuilder _ content: @escaping () -> some View) -> some View {
        FernletDottedPage().ignoresSafeArea().sheet(isPresented: $showsSheet) { content().worldDesignLanguage() }
    }
}

/// A store in memory with the chili in its book, and the household staged over it.
enum HouseholdTableSceneStore {
    @MainActor
    static func make(_ scene: HouseholdTableTestScene) -> FernletStore {
        let isOn = scene.board.isOn
        var model = isOn ? HouseholdTestScenes.page(now: Date()) : HouseholdScreenModel.notInOne(device: .iPhone, canMeetPeople: true)
        model.sharing = scene.board.sharing
        let chili = HouseholdTableFixtures.chili
        let store = HouseholdRecipeSceneStore.make(HouseholdRecipeScene(screen: .book, model: model, board: HouseholdRecipeBoard(), book: [chili.recipe], saved: []))
        store.setBookForTesting(recipes: [chili.recipe], foodItems: chili.foods)
        if scene.hasFinishedCook { finishACook(of: chili.recipe, in: store) }
        // On Food the fridge is there wherever the table is (step 4d): its row stands beside the table's. Elsewhere none, as drawn.
        var fridge = HouseholdFridgeBoard()
        if case .food = scene.screen { fridge = HouseholdFridgeBoard(isOn: isOn, device: "iPhone") }
        store.household.stage(model, table: scene.board, fridge: fridge)
        return store
    }

    /// Walks the recipe to its end, as the Lock Screen does.
    @MainActor
    private static func finishACook(of recipe: RecipeDefinition, in store: FernletStore) {
        guard let run = store.startCookingRun(recipe) else { return }
        // R2: one for each step.
        for _ in run.steps { store.cookingAdvanceStep() }
    }
}
#endif
