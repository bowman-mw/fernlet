// HouseholdGroceryTestScenes.swift
// Fernlet
//
// DEBUG test scenes for the groceries screens in a household (step 3c), one a drawing, so each can be drawn on a simulator
// without a second phone. `FERNLET_UI_TEST_HOUSEHOLD_GROCERIES=<scene>` names one; ``HouseholdGroceryTestSceneHost`` opens the
// app's own screen on a store in memory, with the drawing's lists staged. Nothing real is read, asked or kept. The buttons act
// on the staged lists (`HouseholdGrocerySceneKitchen`).
//
// Scenes: `g_book`, `g_swl` (the book with groceries off), `g_plan0` (the planner with them off), `g_plan1`, `g_empty`,
// `g_list`, `g_tick` (one line in the air), `g_back`, `g_done`, `g_stuck`, `g_carry`, `g_carried`, `g_share`, `g_pick`,
// `g_again`, `g_noplan`, `g_line`, `g_two1`, `g_two2`, `g_bset`, `g_b0`, `g_b1`, `g_bpick`, `g_blist`, `g_me2`, `g_me3`,
// `g_off`, `g_noic`, `g_full`, `g_newer`, `g_pause`, `g_leave`, `g_del`, and `g_nomore` (Just you takes nothing more). The question when a dinner is ticked again
// (`g_twice`) opens with a tap in `g_again`.
//
// The whole file is DEBUG only: none of it is in a shipping build.

#if DEBUG
import FernletDomainModel
import FernletHousehold
import FernletUI
import SwiftUI

/// What a scene opens.
enum HouseholdGrocerySceneScreen {
    case book, planner, sharing, leave, deleteEverything
    case page(HouseholdGrocerySheet?)
}

/// One scene: the screen, the groceries behind it, the plan, and what happens once it is up.
struct HouseholdGroceryScene {
    let screen: HouseholdGrocerySceneScreen
    let board: HouseholdGroceryBoard
    var week = HouseholdGroceryFixtures.week
    /// Whether a ticked line hangs in the air, for its picture.
    var holdsDrops = false
    /// Whether Just you takes nothing more on this device.
    var mineIsFull = false
    /// Somebody does this a moment after the screen opened.
    var after: (@MainActor (HouseholdGrocerySceneKitchen, HouseholdGroceryActions) -> Void)?
}

/// The groceries screens' DEBUG test scenes.
enum HouseholdGroceryTestScenes {
    /// The scene asked for at launch, if any (`UITestSupport.householdGroceryScene`).
    static var requested: String? { UITestSupport.householdGroceryScene.flatMap { names.contains($0) ? $0 : nil } }

    /// Every scene's name.
    nonisolated static let names = [
        "g_book", "g_swl", "g_plan0", "g_plan1", "g_empty", "g_list", "g_tick", "g_back", "g_done", "g_stuck", "g_carry", "g_carried", "g_share", "g_pick", "g_again",
        "g_noplan", "g_line", "g_two1", "g_two2", "g_bset", "g_b0", "g_b1", "g_bpick", "g_blist", "g_me2", "g_me3", "g_off", "g_noic", "g_full", "g_newer", "g_pause",
        "g_leave", "g_del", "g_nomore"
    ]

    typealias Fix = HouseholdGroceryFixtures
    private static let list = Fix.everyones + [Fix.cookies]

    /// The scene `name`, or nil for a name no scene has.
    static func scene(named name: String) -> HouseholdGroceryScene? {
        guard names.contains(name) else { return nil }
        return doorScene(name) ?? listScene(name) ?? basketScene(name) ?? addingScene(name) ?? basicsScene(name) ?? noticeScene(name)
    }

    /// The doors elsewhere.
    private static func doorScene(_ name: String) -> HouseholdGroceryScene? {
        let board = Fix.board(list)
        return switch name {
        case "g_book": HouseholdGroceryScene(screen: .book, board: board)
        case "g_swl": HouseholdGroceryScene(screen: .book, board: HouseholdGroceryBoard())
        case "g_plan0": HouseholdGroceryScene(screen: .planner, board: HouseholdGroceryBoard())
        case "g_plan1": HouseholdGroceryScene(screen: .planner, board: board)
        case "g_leave": HouseholdGroceryScene(screen: .leave, board: board)
        case "g_del": HouseholdGroceryScene(screen: .deleteEverything, board: board)
        default: nil
        }
    }

    /// The list itself, and one line of it.
    private static func listScene(_ name: String) -> HouseholdGroceryScene? {
        let board = Fix.board(list)
        return switch name {
        case "g_empty": HouseholdGroceryScene(screen: .page(nil), board: Fix.board([]))
        case "g_list": HouseholdGroceryScene(screen: .page(nil), board: board)
        case "g_tick": HouseholdGroceryScene(screen: .page(nil), board: Fix.board(list + Fix.inBasket), holdsDrops: true) { kitchen, _ in kitchen.tick(Fix.turkey) }
        case "g_line": HouseholdGroceryScene(screen: .page(.line(Fix.onions)), board: board)
        case "g_two1": HouseholdGroceryScene(screen: .page(.line(Fix.milk)), board: board) { kitchen, _ in kitchen.tick(Fix.milk) }
        case "g_two2": HouseholdGroceryScene(screen: .page(.line(Fix.milk)), board: board) { kitchen, _ in kitchen.remove(Fix.milk) }
        case "g_share": HouseholdGroceryScene(screen: .page(.share), board: board)
        default: nil
        }
    }

    /// The baskets, and what is left after them.
    private static func basketScene(_ name: String) -> HouseholdGroceryScene? {
        let stuck = Fix.board([Fix.saffron] + Fix.fullBasket)
        switch name {
        case "g_back": return HouseholdGroceryScene(screen: .page(.basket(.everyones)), board: Fix.board(list + Fix.fullBasket.prefix(5)))
        case "g_stuck": return HouseholdGroceryScene(screen: .page(nil), board: stuck)
        case "g_carry": return HouseholdGroceryScene(screen: .page(.basket(.everyones)), board: stuck)
        case "g_carried":
            var board = Fix.board([Fix.saffron])
            board.carried[.everyones] = HouseholdGroceryCarried(lines: Fix.fullBasket, wasEverything: false)
            board.lastCarried = .everyones
            return HouseholdGroceryScene(screen: .page(nil), board: board)
        case "g_done":
            var board = Fix.board([Fix.cookies])
            board.carried[.everyones] = HouseholdGroceryCarried(lines: Fix.fullBasket, wasEverything: true)
            board.lastCarried = .everyones
            return HouseholdGroceryScene(screen: .page(nil), board: board)
        default: return nil
        }
    }

    /// Which dinners?
    private static func addingScene(_ name: String) -> HouseholdGroceryScene? {
        switch name {
        case "g_pick": HouseholdGroceryScene(screen: .page(.dinners), board: Fix.board([]))
        case "g_again": HouseholdGroceryScene(screen: .page(.dinners), board: Fix.board(list), week: Fix.weekWithOneOn)
        case "g_noplan": HouseholdGroceryScene(screen: .page(.dinners), board: Fix.board([]), week: HouseholdGroceryWeek())
        case "g_bpick": HouseholdGroceryScene(screen: .page(.dinners), board: Fix.board([], basics: Fix.basics, sharing: .basics), week: Fix.roommatesWeek)
        default: nil
        }
    }

    /// A household that shares the basics.
    private static func basicsScene(_ name: String) -> HouseholdGroceryScene? {
        let board = Fix.board(Fix.roommates, basics: Fix.basics, sharing: .basics)
        return switch name {
        case "g_bset": HouseholdGroceryScene(screen: .sharing, board: board)
        case "g_b0": HouseholdGroceryScene(screen: .page(.basics), board: Fix.board([], sharing: .basics))
        case "g_b1": HouseholdGroceryScene(screen: .page(.basics), board: board)
        case "g_blist": HouseholdGroceryScene(screen: .page(nil), board: board)
        case "g_nomore": HouseholdGroceryScene(screen: .page(nil), board: board, week: Fix.roommatesWeek, mineIsFull: true)
        default: nil
        }
    }

    /// Sync off, offline, no iCloud, paused.
    private static func noticeScene(_ name: String) -> HouseholdGroceryScene? {
        var board = Fix.board(list)
        var after: (@MainActor (HouseholdGrocerySceneKitchen, HouseholdGroceryActions) -> Void)?
        switch name {
        case "g_me2", "g_me3": board.syncIsOff = true
        case "g_off": board.notice = .changesWaiting(3)
        case "g_noic": board.notice = .noICloud
        case "g_full": board.notice = .iCloudFull
        case "g_newer": board.notice = .updateFernlet
        case "g_pause":
            board.isPaused = true
            after = nil
        default: return nil
        }
        return HouseholdGroceryScene(screen: .page(nil), board: board, after: after)
    }
}

/// Opens one scene on a store of its own.
struct HouseholdGroceryTestSceneHost: View {
    /// The scene's name.
    let name: String
    @State private var made: (store: FernletStore, kitchen: HouseholdGrocerySceneKitchen, scene: HouseholdGroceryScene)?
    @State private var editing: RecipeDefinition?
    @State private var editingSaved: RecipeDefinition?
    @State private var showsSheet = true
    @State private var showsBasics = false
    /// What was done last, for a UI test to read.
    @State private var said = ""

    var body: some View {
        Group {
            if let made { screen(made.scene, store: made.store) } else { FernletDottedPage().ignoresSafeArea() }
        }
        .overlay(alignment: .bottom) {
            if !said.isEmpty { Text(verbatim: said).font(.caption2).accessibilityIdentifier("scene.said") }
        }
        .task {
            guard made == nil, let scene = HouseholdGroceryTestScenes.scene(named: name) else { return }
            let store = HouseholdGrocerySceneStore.make(scene)
            let kitchen = HouseholdGrocerySceneKitchen(store, board: scene.board, week: scene.week)
            kitchen.said = { said = $0 }
            kitchen.mineIsFull = scene.mineIsFull
            let actions = kitchen.actions()
            store.household.groceryActions = actions
            made = (store, kitchen, scene)
            guard let after = scene.after else { return }
            do { try await Task.sleep(for: .seconds(1.5)) } catch { return }
            after(kitchen, actions)
        }
    }

    @ViewBuilder
    private func screen(_ scene: HouseholdGroceryScene, store: FernletStore) -> some View {
        switch scene.screen {
        case .book: pushed { RecipeBookSheet(store: store, editingRecipe: $editing, editingSavedRecipe: $editingSaved, isEmbeddedInNavigationStack: true, onMealsLogged: .none) }
        case .planner: pushed { WeeklyMealPlannerView(store: store) }
        case .page(let sheet): pushed { HouseholdGroceryPage(store: store, opening: sheet, holdsDrops: scene.holdsDrops) }
        case .sharing:
            over {
                HouseholdShareFoodSheet(householdName: "Maple Street", sharing: .basics, basics: (store.household.groceries.shelf.basics, { showsBasics = true }),
                                        onCancel: { showsSheet = false }, onDone: { _ in showsSheet = false })
                    .sheet(isPresented: $showsBasics) { HouseholdGroceryBasicsSheet(store: store).worldDesignLanguage() }
            }
        case .leave:
            over { HouseholdLeaveSheet(model: store.household.model, leave: {}, justYouList: HouseholdGroceryWording.justYouList(store.household.groceries)) }
        case .deleteEverything:
            over {
                DeleteEverythingSheet(offer: .nothingAuthored, hasICloudDayCopy: false, hasSealedBackup: false, household: HouseholdDeleteStays(model: store.household.model)) { _ in }
            }
        }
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

/// A store in memory with the recipes' fixtures, and the household staged over it.
enum HouseholdGrocerySceneStore {
    @MainActor
    static func make(_ scene: HouseholdGroceryScene) -> FernletStore {
        let isOn = scene.board.isOn
        var model = isOn ? HouseholdTestScenes.page(now: Date()) : HouseholdScreenModel.notInOne(device: .iPhone, canMeetPeople: true)
        model.sharing = scene.board.sharing
        let recipes = isOn ? HouseholdRecipeFixtures.board() : HouseholdRecipeBoard()
        let store = HouseholdRecipeSceneStore.make(HouseholdRecipeScene(screen: .book, model: model, board: recipes, book: HouseholdRecipeFixtures.own,
                                                                        saved: [HouseholdRecipeFixtures.matcha],
                                                                        planned: [PlannedMealEntry(recipeID: HouseholdRecipeFixtures.pesto.id, mealType: .dinner)]))
        store.household.stage(model, recipes: recipes, groceries: scene.board)
        return store
    }
}
#endif
