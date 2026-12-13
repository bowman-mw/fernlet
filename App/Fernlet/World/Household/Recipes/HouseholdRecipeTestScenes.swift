// HouseholdRecipeTestScenes.swift
// Fernlet
//
// DEBUG test scenes for the recipe screens in a household (step 2d, spec section 16), one a drawing, so each can be drawn on
// a simulator without a second phone. `FERNLET_UI_TEST_HOUSEHOLD_RECIPES=<scene>` names one; ``HouseholdRecipeTestSceneHost``
// opens the app's own screen on a store in memory, with the drawing's recipes in it and the household staged
// (`HouseholdState.stage`). Nothing real is read, asked or kept, and the buttons of the household do nothing.
//
// Scenes, by the drawings' ids: `book1`, `twins`, `food`, `mine`, `rae`, `justme`, `gonesam`, `new0`, `arrive`, `putin`,
// `putmore`, `ver1`, `ver2`, `ver3`, `verweb`, `chg1`, `chg2`, `own`, `gone1`, `gone2`, `gone3`, `ph3`, `leave`, `leaveoff`,
// `left1`, `wait1`, `wait2`, `wait3`, `pause`, `nw2`, `nw3`, `plan`, `list`, `off`. The prompts and the sheets behind a
// button (`un`, `de1`, `de2`, `ph4`, `chg3`, `gone4`, `nw1`, `rep`, the filter panel) open with a tap on these.
//
// The whole file is DEBUG only: none of it is in a shipping build.

#if DEBUG
import FernletDomainModel
import FernletHousehold
import FernletUI
import SwiftUI

/// What a scene opens.
enum HouseholdRecipeSceneScreen {
    case book, food, planner, list
    case page(UUID)
    case newRecipe
    case version(HouseholdVersionDraft)
    case putIn(HouseholdPutInSheet.Kind)
    case leave
}

/// One scene: the screen, the household behind it, and the book it needs.
struct HouseholdRecipeScene {
    let screen: HouseholdRecipeSceneScreen
    let model: HouseholdScreenModel
    let board: HouseholdRecipeBoard
    /// The person's own recipes.
    let book: [RecipeDefinition]
    /// Their saved web recipes.
    let saved: [RecipeDefinition]
    /// Recipes planned for today that are not on this device.
    var planned: [PlannedMealEntry] = []
}

/// The recipe screens' DEBUG test scenes.
enum HouseholdRecipeTestScenes {
    /// The scene asked for at launch, if any (`UITestSupport.householdRecipeScene`).
    static var requested: String? { UITestSupport.householdRecipeScene.flatMap { names.contains($0) ? $0 : nil } }

    /// Every scene's name.
    nonisolated static let names = [
        "book1", "twins", "food", "mine", "rae", "justme", "gonesam", "new0", "arrive", "putin", "putmore", "ver1", "ver2", "ver3",
        "verweb", "chg1", "chg2", "own", "gone1", "gone2", "gone3", "ph3", "leave", "leaveoff", "left1", "wait1", "wait2", "wait3",
        "pause", "nw2", "nw3", "plan", "list", "off"
    ]

    typealias Fix = HouseholdRecipeFixtures

    /// The scene `name`, or nil for a name no scene has.
    static func scene(named name: String) -> HouseholdRecipeScene? {
        guard names.contains(name) else { return nil }
        let model = HouseholdTestScenes.page(now: Date())
        return bookScene(name, model: model) ?? pageScene(name, model: model) ?? makingScene(name, model: model) ?? elsewhereScene(name, model: model)
    }

    private static func make(_ screen: HouseholdRecipeSceneScreen, _ model: HouseholdScreenModel, _ board: HouseholdRecipeBoard,
                             planned: [PlannedMealEntry] = []) -> HouseholdRecipeScene {
        HouseholdRecipeScene(screen: screen, model: model, board: board, book: Fix.own, saved: [Fix.matcha], planned: planned)
    }

    /// The scenes of the recipe book.
    private static func bookScene(_ name: String, model: HouseholdScreenModel) -> HouseholdRecipeScene? {
        var board = Fix.board()
        switch name {
        case "book1": break
        case "food": return make(.food, model, board)
        case "twins": board = Fix.board(extra: [Fix.entry(Fix.twin, by: Fix.sam)])
        case "arrive": board.listing.cameIn = [HouseholdCameIn(id: Fix.oats.id, name: Fix.oats.name, isShared: true)]
        case "gone1": board.listing.goneFromTheBook = Fix.gone(["Banana bread"], deleted: false)
        case "gone2": board.listing.goneFromTheBook = Fix.gone(["Banana bread"], deleted: true)
        case "gone3": board.listing.goneFromTheBook = Fix.gone(["Banana bread", "Chicken rice bowl", "Pesto pasta"], deleted: false)
        case "nw3": board.listing.unreadable = [Fix.rae]
        case "left1": return afterLeaving()
        case "off": board = HouseholdRecipeBoard()
        default: return nil
        }
        return make(.book, model, board)
    }

    /// The scenes of the recipe page.
    private static func pageScene(_ name: String, model: HouseholdScreenModel) -> HouseholdRecipeScene? {
        var board = Fix.board()
        let rice = Fix.rice.id, milder = Fix.milder.id
        switch name {
        case "mine": return make(.page(rice), model, board)
        case "rae": return make(.page(Fix.chili.id), model, board)
        case "justme": return make(.page(Fix.oats.id), model, board)
        case "gonesam": return make(.page(Fix.banana.id), model, Fix.board(samHasLeft: true))
        case "ph3": return make(.page(Fix.lentil.id), model, board)
        case "pause":
            board.isPaused = true
            return make(.page(Fix.chili.id), model, board)
        case "ver2": return make(.page(milder), model, board)
        case "ver3": board.listing.own[milder]?.versionOf = Fix.original(isThere: false)
        case "chg1": board.listing.own[milder]?.originalChanged = Fix.offer(one: true)
        case "chg2": board.listing.own[milder]?.originalChanged = Fix.offer(one: false)
        default:
            guard let standing = standing(name) else { return nil }
            board.listing.own[rice] = standing
            return make(.page(rice), model, board)
        }
        return make(.page(milder), model, board)
    }

    /// Where the person's own recipe stands in the scenes about one's own.
    private static func standing(_ name: String) -> HouseholdOwnRecipeStanding? {
        var own = HouseholdOwnRecipeStanding()
        own.isShared = true
        own.isWaiting = true
        switch name {
        case "wait1": own.waits = .offline
        case "wait2": own.waits = .noICloud
        case "wait3": own.waits = .iCloudFull
        case "nw2": own.needsUpdate = true
        case "own":
            own.isWaiting = false
            own.question = HouseholdRecipeQuestion(item: HouseholdItemID(uuid: Fix.rice.id), bookID: Fix.rice.id, name: Fix.rice.name,
                                                   kind: .changedOnAnotherDevice(HouseholdTextDigest(full: HouseholdRecipeContent(recipe: Fix.rice))))
        default: return nil
        }
        return own
    }

    /// The scenes of the editor, the put-in sheets and leaving.
    private static func makingScene(_ name: String, model: HouseholdScreenModel) -> HouseholdRecipeScene? {
        let board = Fix.board()
        switch name {
        case "new0": return make(.newRecipe, model, board)
        case "ver1": return make(.version(Fix.draft(isPage: false)), model, board)
        case "verweb": return make(.version(Fix.draft(isPage: true)), model, board)
        case "putin": return make(.putIn(.afterJoining(sharing: .mostMeals)), model, board)
        case "putmore": return make(.putIn(.more), model, board)
        case "leave": return make(.leave, model, board)
        case "leaveoff":
            var model = model
            model.parts = HouseholdPart.allCases.map { HouseholdPartSwitch(part: $0, isOn: $0 != .recipes) }
            model.counts.recipesHere = model.counts.recipesPutIn + model.counts.versionsPutIn
            return make(.leave, model, HouseholdRecipeBoard())
        default: return nil
        }
    }

    /// The scenes where a planned recipe is somewhere else.
    private static func elsewhereScene(_ name: String, model: HouseholdScreenModel) -> HouseholdRecipeScene? {
        let planned = [PlannedMealEntry(recipeID: UUID(), mealType: .dinner, householdRecipeName: "Turkey chili"),
                       PlannedMealEntry(recipeID: Fix.rice.id, mealType: .dinner)]
        let outside = HouseholdScreenModel.notInOne(device: .iPad, canMeetPeople: false)
        switch name {
        case "plan": return make(.planner, outside, HouseholdRecipeBoard(), planned: planned)
        case "list": return make(.list, outside, HouseholdRecipeBoard(), planned: planned)
        default: return nil
        }
    }

    /// The book after leaving: the copies in their own group, with who added each.
    private static func afterLeaving() -> HouseholdRecipeScene {
        let copies = [(Fix.banana, "Sam"), (Fix.garlic, "Rae"), (Fix.chili, "Rae")]
        var board = HouseholdRecipeBoard()
        board.listing.copyGroups = [HouseholdCopyGroup(household: "Maple Street", madeAt: Date(),
                                                       copies: copies.map { HouseholdCopyGroup.Copy(id: $0.0.id, addedBy: $0.1) })]
        return HouseholdRecipeScene(screen: .book, model: .notInOne(device: .iPhone, canMeetPeople: true), board: board,
                                    book: Fix.own + copies.map(\.0), saved: [Fix.matcha])
    }
}

/// Opens one scene on a store of its own.
struct HouseholdRecipeTestSceneHost: View {
    /// The scene's name.
    let name: String
    @State private var store: FernletStore?
    @State private var scene: HouseholdRecipeScene?
    @State private var editing: RecipeDefinition?
    @State private var editingSaved: RecipeDefinition?
    @State private var showsSheet = true

    var body: some View {
        Group {
            if let store, let scene { screen(scene, store: store) } else { FernletDottedPage().ignoresSafeArea() }
        }
        .task {
            guard store == nil, let wanted = HouseholdRecipeTestScenes.scene(named: name) else { return }
            store = HouseholdRecipeSceneStore.make(wanted)
            scene = wanted
        }
    }

    @ViewBuilder
    private func screen(_ scene: HouseholdRecipeScene, store: FernletStore) -> some View {
        switch scene.screen {
        case .food:
            FoodView(store: store, activeSheet: .constant(nil), isTabBarCompact: .constant(false), tabResetToken: .constant(0))
        case .book: pushed { book(store) }
        case .planner: pushed { WeeklyMealPlannerView(store: store, onMealsLogged: .none) }
        case .list: pushed { ShoppingListBuilderView(store: store, initialSelection: [HouseholdRecipeFixtures.rice.id], missingDinners: 1) }
        case .page(let id): pushed { page(id, store: store) }
        case .newRecipe: over { RecipeSheet(store: store) }
        case .version(let draft): over { RecipeSheet(store: store, version: draft) }
        case .putIn(let kind):
            over {
                HouseholdPutInSheet(kind: kind, household: "Maple Street", candidates: HouseholdRecipeFixtures.toPutIn,
                                    alreadyIn: kind == .more ? HouseholdRecipeFixtures.putInAlready : [],
                                    ticked: kind == .more ? [] : Set(HouseholdRecipeFixtures.toPutIn.prefix(3).map(\.id)), onPutIn: { _, _ in })
            }
        case .leave: over { HouseholdLeaveSheet(model: scene.model, leave: {}) }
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

    private func book(_ store: FernletStore) -> some View {
        RecipeBookSheet(store: store, editingRecipe: $editing, editingSavedRecipe: $editingSaved, isEmbeddedInNavigationStack: true)
            .sheet(item: $editing) { recipe in RecipeSheet(store: store, recipe: recipe).worldDesignLanguage() }
    }

    @ViewBuilder
    private func page(_ id: UUID, store: FernletStore) -> some View {
        if let recipe = store.recipeOnScreen(id, isSaved: false) {
            RecipeDetailView(store: store, recipe: recipe, onEdit: { editing = recipe }, onSaveFork: { _ in }, onLog: { _, _, _ in }, onShare: { _ in })
                .sheet(item: $editing) { recipe in RecipeSheet(store: store, recipe: recipe).worldDesignLanguage() }
        }
    }
}
#endif
