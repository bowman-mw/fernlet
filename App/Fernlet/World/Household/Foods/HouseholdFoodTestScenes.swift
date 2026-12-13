// HouseholdFoodTestScenes.swift
// Fernlet
//
// DEBUG test scenes for the products and foods screens in a household (step 2e), one a drawing, so each can be drawn on a
// simulator without a second phone. `FERNLET_UI_TEST_HOUSEHOLD_FOODS=<scene>` names one; ``HouseholdFoodTestSceneHost`` opens
// the app's own screen on a store in memory, with the drawing's foods in it and the household staged. Nothing real is read,
// asked or kept. The buttons act on the staged foods (``HouseholdFoodSceneKitchen``).
//
// Scenes: `f_book`, `f_bookoff` (no household), `f_shelf`, `f_empty`, `f_long`, `f_rae`, `f_mine`, `f_just`, `f_left`,
// `f_scan1`, `f_scan2`, `f_scanmine`, `f_scanoff`, `f_search`, `f_version` (v1), `f_later` (v2), `f_change1`, `f_change2`
// (v3), `f_gone`, `f_new`, `f_newoff`, `f_web`, `f_edit`, `f_granola` (r1), `f_putin`, `f_putinfoods` (no recipes), `f_putmore`, `f_wait1`, `f_wait2`,
// `f_wait3`, `f_pause`, `f_newer`, `f_unread`, `f_own`. The questions (`un`, `de1`, `de2`, `nw1`, `rep`) and Just you open
// with a tap.
//
// The whole file is DEBUG only: none of it is in a shipping build.

#if DEBUG
import AppServices
import DiaryStore
import FernletDomainModel
import FernletHousehold
import FernletUI
import FoodCatalog
import SwiftUI

/// What a scene opens.
enum HouseholdFoodSceneScreen {
    case book, shelf, newFood, webProduct, recipeSearch
    case food(UUID)
    case scan(FoodScan)
    case edit(HouseholdFoodEditing)
    case recipe(UUID)
    case putIn(HouseholdPutInSheet.Kind)
    /// Asked after joining, with no recipe to put in.
    case putInFoods
}

/// One scene: the screen, and the household's foods behind it.
struct HouseholdFoodScene {
    let screen: HouseholdFoodSceneScreen
    let board: HouseholdFoodBoard
}

/// The products and foods screens' DEBUG test scenes.
enum HouseholdFoodTestScenes {
    /// The scene asked for at launch, if any (`UITestSupport.householdFoodScene`).
    static var requested: String? { UITestSupport.householdFoodScene.flatMap { names.contains($0) ? $0 : nil } }

    /// Every scene's name.
    nonisolated static let names = [
        "f_book", "f_bookoff", "f_shelf", "f_empty", "f_long", "f_rae", "f_mine", "f_just", "f_left", "f_scan1", "f_scan2", "f_scanmine", "f_scanoff",
        "f_search", "f_version", "f_later", "f_change1", "f_change2", "f_gone", "f_new", "f_newoff", "f_web", "f_edit", "f_granola", "f_putin", "f_putinfoods", "f_putmore",
        "f_wait1", "f_wait2", "f_wait3", "f_pause", "f_newer", "f_unread", "f_own"
    ]

    typealias Fix = HouseholdFoodFixtures

    /// The scene `name`, or nil for a name no scene has.
    static func scene(named name: String) -> HouseholdFoodScene? {
        guard names.contains(name) else { return nil }
        return shelfScene(name) ?? foodScene(name) ?? scanScene(name) ?? makingScene(name)
    }

    /// The scenes of the book and the page.
    private static func shelfScene(_ name: String) -> HouseholdFoodScene? {
        var board = Fix.board()
        switch name {
        case "f_book": return HouseholdFoodScene(screen: .book, board: board)
        case "f_bookoff": return HouseholdFoodScene(screen: .book, board: HouseholdFoodBoard())
        case "f_shelf": break
        case "f_empty": board = Fix.board([])
        case "f_long":
            // R2: 130 rows, to see that a long shelf opens quickly and goes on with "more".
            board = Fix.board((0 ..< 130).map { Fix.entry(Fix.scanned(String(format: "Product %03d", $0), serving: "40 g", (4, 28, 3), code: ""), by: $0 % 2 == 0 ? Fix.rae : Fix.mike) })
        case "f_pause": board.isPaused = true
        case "f_unread": board.listing.unreadable = [HouseholdUnreadableFoods(addedBy: Fix.rae, count: 1)]
        default: return nil
        }
        return HouseholdFoodScene(screen: .shelf, board: board)
    }

    /// The scenes of one food's page.
    private static func foodScene(_ name: String) -> HouseholdFoodScene? {
        let mine = Fix.myCereal.id
        switch name {
        case "f_rae":
            var all = Fix.entries
            var version = Fix.entry(Fix.samsCereal, by: Fix.sam)
            version.versionOf = Fix.original()
            all = all.filter { $0.food.id != version.food.id } + [version]
            for index in all.indices where all[index].food.id == Fix.cereal.id { all[index].versions = [Fix.key(Fix.samsCereal, by: Fix.sam)] }
            return HouseholdFoodScene(screen: .food(Fix.cereal.id), board: Fix.board(all))
        case "f_mine": return HouseholdFoodScene(screen: .food(Fix.peanut.id), board: Fix.board())
        case "f_just": return HouseholdFoodScene(screen: .food(Fix.skyr.id), board: Fix.board())
        case "f_left":
            let gone = HouseholdAddedBy(member: Fix.sam.member, name: "Sam", isMe: false, hasLeft: true)
            return HouseholdFoodScene(screen: .food(Fix.chiliBase.id), board: Fix.board(Fix.entries.map { $0.addedBy?.member == gone.member ? Fix.entry($0.food, by: gone) : $0 }))
        case "f_later": return HouseholdFoodScene(screen: .food(mine), board: Fix.boardWithVersion())
        case "f_change1": return HouseholdFoodScene(screen: .food(mine), board: Fix.boardWithVersion(Fix.version(changed: [.protein])))
        case "f_change2": return HouseholdFoodScene(screen: .food(mine), board: Fix.boardWithVersion(Fix.version(changed: [.name, .protein, .carbs, .nutrients])))
        case "f_gone": return HouseholdFoodScene(screen: .food(mine), board: Fix.boardWithVersion(Fix.version(isThere: false)))
        default:
            guard let entry = standing(name) else { return nil }
            return HouseholdFoodScene(screen: .food(entry.food.id), board: Fix.board(Fix.entries.filter { $0.food.id != entry.food.id } + [entry]))
        }
    }

    /// Where the person's own peanut butter stands in the scenes about one's own.
    private static func standing(_ name: String) -> HouseholdFoodEntry? {
        var entry = Fix.entry(Fix.peanut, by: Fix.mike)
        entry.isWaiting = true
        switch name {
        case "f_wait1": entry.waits = .offline
        case "f_wait2": entry.waits = .noICloud
        case "f_wait3": entry.waits = .iCloudFull
        case "f_newer":
            entry.isWaiting = false
            entry.needsUpdate = true
            entry.mayEdit = false
        case "f_own":
            entry.isWaiting = false
            var before = Fix.peanut
            before.macros.protein = 7
            entry.question = HouseholdFoodQuestion(item: HouseholdItemID(uuid: Fix.peanut.id), bookID: Fix.peanut.id, theirs: before, mine: Fix.peanut)
        default: return nil
        }
        return entry
    }

    /// The scenes after a scan, and of a search.
    private static func scanScene(_ name: String) -> HouseholdFoodScene? {
        switch name {
        case "f_scan1": HouseholdFoodScene(screen: .scan(FoodScan(food: Fix.cereal, place: .household)), board: Fix.board())
        case "f_scan2": HouseholdFoodScene(screen: .scan(FoodScan(food: Fix.cereal, place: .household, others: [Fix.samsCereal])), board: Fix.board())
        case "f_scanmine":
            HouseholdFoodScene(screen: .scan(FoodScan(food: Fix.myCereal, place: .own, others: [Fix.cereal, Fix.samsCereal])), board: Fix.boardWithVersion())
        // What a scan of one's own is without a household, or after the duress code: today's sheet.
        case "f_scanoff": HouseholdFoodScene(screen: .scan(FoodScan(food: Fix.myCereal, place: .own)), board: HouseholdFoodBoard())
        case "f_search": HouseholdFoodScene(screen: .recipeSearch, board: Fix.boardWithVersion())
        default: nil
        }
    }

    /// The scenes of the editors, the naming screen, a recipe and the put-in sheets.
    private static func makingScene(_ name: String) -> HouseholdFoodScene? {
        let board = Fix.board()
        return switch name {
        case "f_version": HouseholdFoodScene(screen: .edit(.version(Fix.draft())), board: board)
        case "f_edit": HouseholdFoodScene(screen: .edit(.own(Fix.entry(Fix.peanut, by: Fix.mike), HouseholdFoodDraft(Fix.peanut))), board: board)
        case "f_new": HouseholdFoodScene(screen: .newFood, board: board)
        // Scanning Rae's cereal after the duress code: nobody has met it.
        case "f_newoff": HouseholdFoodScene(screen: .newFood, board: HouseholdFoodBoard())
        case "f_web": HouseholdFoodScene(screen: .webProduct, board: board)
        case "f_granola": HouseholdFoodScene(screen: .recipe(granola.id), board: board)
        case "f_putin": HouseholdFoodScene(screen: .putIn(.afterJoining(sharing: .mostMeals)), board: board)
        case "f_putinfoods": HouseholdFoodScene(screen: .putInFoods, board: board)
        case "f_putmore": HouseholdFoodScene(screen: .putIn(.more), board: board)
        default: nil
        }
    }

    /// Mike's granola, with the copies it took of Rae's cereal and oat milk.
    static let copies = [Fix.cereal.householdCopy(), Fix.oatMilk.householdCopy()]
    static let granola = RecipeDefinition(name: "Granola", servings: 4, ingredients: copies.map { RecipeIngredient(foodItemId: $0.id, quantity: 2, unit: "serving") },
                                          notes: "", source: "manual", createdAt: Date(), updatedAt: Date())
}

/// A store in memory with the drawing's foods, and the household staged over it.
enum HouseholdFoodSceneStore {
    static func make(_ scene: HouseholdFoodScene) -> (store: FernletStore, kitchen: HouseholdFoodSceneKitchen) {
        typealias Fix = HouseholdFoodFixtures
        // Only where there is a household of foods is there one of recipes.
        let isOn = scene.board.isOn, recipes = isOn ? HouseholdRecipeFixtures.board() : HouseholdRecipeBoard()
        let model = isOn ? HouseholdTestScenes.page(now: Date()) : HouseholdScreenModel.notInOne(device: .iPhone, canMeetPeople: true)
        let store = HouseholdRecipeSceneStore.make(HouseholdRecipeScene(screen: .book, model: model, board: recipes,
                                                                        book: HouseholdRecipeFixtures.own + [HouseholdFoodTestScenes.granola], saved: [HouseholdRecipeFixtures.matcha]))
        let own = scene.board.isOn ? scene.board.listing.entries.filter(\.isMine).map(\.food) : [Fix.peanut, Fix.skyr, Fix.bar, Fix.salsa, Fix.webMine, Fix.webBar]
        store.setBookForTesting(foodItems: HouseholdRecipeFixtures.foods + own + HouseholdFoodTestScenes.copies)
        store.household.stage(model, recipes: recipes, foods: scene.board)
        let kitchen = HouseholdFoodSceneKitchen(store)
        if isOn {
            store.household.foodActions = kitchen.actions()
            kitchen.supply()
            let known = Set(store.foodItems.map(\.id))
            store.diary.foodItemsChanged = { [weak kitchen] in kitchen?.takeInNewFoods(since: known) }
        }
        return (store, kitchen)
    }
}

/// Opens one scene on a store of its own.
struct HouseholdFoodTestSceneHost: View {
    /// The scene's name.
    let name: String
    @State private var made: (store: FernletStore, kitchen: HouseholdFoodSceneKitchen)?
    @State private var scene: HouseholdFoodScene?
    @State private var editing: RecipeDefinition?
    @State private var editingSaved: RecipeDefinition?
    @State private var showsSheet = true
    @State private var shares = true
    /// What was logged or saved last, for a UI test to read.
    @State private var said = ""

    var body: some View {
        Group {
            if let made, let scene { screen(scene, store: made.store) } else { FernletDottedPage().ignoresSafeArea() }
        }
        .overlay(alignment: .bottom) {
            if !said.isEmpty { Text(verbatim: said).font(.caption2).accessibilityIdentifier("scene.said") }
        }
        .task {
            guard made == nil, let wanted = HouseholdFoodTestScenes.scene(named: name) else { return }
            made = HouseholdFoodSceneStore.make(wanted)
            scene = wanted
        }
    }

    private var reporter: MealLogReporter {
        MealLogReporter { meals, _, _ in said = "logged " + meals.map { "\($0.name) P\($0.macros.protein)" }.joined(separator: ", ") }
    }

    @ViewBuilder
    private func screen(_ scene: HouseholdFoodScene, store: FernletStore) -> some View {
        switch scene.screen {
        case .book: pushed { book(store) }
        case .shelf: pushed { HouseholdFoodShelf(store: store, onMealsLogged: reporter, close: { said = "closed" }) }
        case .food(let id): pushed { HouseholdFoodSceneFood(store: store, first: scene.board.entry(id)?.address ?? .mine(id), reporter: reporter) { said = "closed" } }
        case .recipe(let id):
            pushed {
                if let recipe = store.recipeOnScreen(id, isSaved: false) {
                    RecipeDetailView(store: store, recipe: recipe, onEdit: {}, onSaveFork: { _ in }, onLog: { _, _, _ in }, onShare: { _ in })
                }
            }
        case .scan(let scan):
            over {
                HouseholdFoodScanStep(store: store, scan: scan, onCancel: { showsSheet = false }) { food, amount in
                    said = "logged \(food.name) P\(food.scaledMacros(by: amount.servings).protein)"
                    showsSheet = false
                }
                .fernletSheet()
            }
        case .edit(let editing): over { HouseholdFoodEditor(store: store, editing: editing) { said = "saved \($0.name)"; showsSheet = false } }
        case .newFood:
            over {
                NavigationStack {
                    BarcodeNotFoundView(store: store, barcode: HouseholdFoodFixtures.cerealCode, prefilledScan: NutritionLabelResult(protein: 4, carbs: 28, fat: 3)) { _ in showsSheet = false }
                }
                .fernletSheet()
            }
        case .webProduct:
            over {
                FoodProductReviewSheet(preview: HouseholdFoodFixtures.page, product: HouseholdFoodFixtures.read, showCalories: false, onSearchAgain: {}, onConfirm: { _ in },
                                       shareRow: HouseholdNewFoodShareRow(board: store.household.foods, isOn: $shares))
                    .fernletSheet()
            }
        case .recipeSearch: over { RecipeSheet(store: store) }
        case .putInFoods:
            over {
                HouseholdPutInSheet(kind: .afterJoining(sharing: .basics), household: "Maple Street", candidates: [], foods: store.household.foods.countsToPutIn,
                                    onPutIn: { recipes, kinds in said = "put in \(recipes.count) \(kinds.map(\.rawValue).sorted())" })
            }
        case .putIn(let kind):
            over {
                HouseholdPutInSheet(kind: kind, household: "Maple Street", candidates: HouseholdRecipeFixtures.toPutIn,
                                    alreadyIn: kind == .more ? HouseholdRecipeFixtures.putInAlready : [], foods: store.household.foods.countsToPutIn,
                                    ticked: kind == .more ? [] : Set(HouseholdRecipeFixtures.toPutIn.prefix(3).map(\.id)), kinds: kind == .more ? [.scanned] : [],
                                    onPutIn: { recipes, kinds in said = "put in \(recipes.count) \(kinds.map(\.rawValue).sorted())" })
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

    private func book(_ store: FernletStore) -> some View {
        RecipeBookSheet(store: store, editingRecipe: $editing, editingSavedRecipe: $editingSaved, isEmbeddedInNavigationStack: true, onMealsLogged: reporter)
    }
}

/// A food's page that follows the links on it, as the Products and foods page does.
private struct HouseholdFoodSceneFood: View {
    let store: FernletStore
    let first: HouseholdFoodAddress
    let reporter: MealLogReporter
    let close: () -> Void
    @State private var opened: HouseholdFoodAddress?

    var body: some View {
        let food = opened ?? first
        HouseholdFoodPage(store: store, food: food, onMealsLogged: reporter, open: { opened = $0 }, close: close).id(food)
    }
}
#endif
