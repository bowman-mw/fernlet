// HouseholdRecipeTestFixtures.swift
// Fernlet
//
// The recipes, people and store behind the recipe screens' DEBUG test scenes (`HouseholdRecipeTestScenes`): the approved
// drawings' samples. Maple Street; Mike holds the device, Rae and Sam share recipes with him. DEBUG only.

#if DEBUG
import AIProviders
import CloudKitSync
import DiaryStore
import FernletDomainModel
import FernletHousehold
import FernletPersistence
import FoodCatalog
import LocalPersistence
import StoreCore
import SwiftUI
import UIKit

/// The drawings' recipes and the household they are in.
enum HouseholdRecipeFixtures {
    static let mike = HouseholdAddedBy(member: HouseholdTestScenes.mike, name: "Mike", isMe: true, hasLeft: false)
    static let rae = HouseholdAddedBy(member: HouseholdTestScenes.rae, name: "Rae", isMe: false, hasLeft: false)
    static let sam = HouseholdAddedBy(member: HouseholdTestScenes.sam, name: "Sam", isMe: false, hasLeft: false)

    // MARK: - Foods

    private static func food(_ name: String, _ protein: Int, _ carbs: Int, _ fat: Int) -> FoodItem {
        FoodItem(name: name, brandSource: "Custom ingredient", servingSize: 100, servingUnit: "g",
                 macros: Macros(protein: protein, carbs: carbs, fat: fat), micronutrients: Micronutrients(),
                 category: "custom ingredient", source: .manual, lastVerified: nil, tags: ["recipe", "custom"],
                 portions: [FoodPortion(amount: 1, unit: "cup", gramWeight: 240), FoodPortion(amount: 1, unit: "can", gramWeight: 425),
                            FoodPortion(amount: 1, unit: "tsp", gramWeight: 3), FoodPortion(amount: 1, unit: "medium", gramWeight: 60)])
    }

    static let turkey = food("Ground turkey", 20, 0, 8), kidney = food("Kidney beans", 8, 22, 1), black = food("Black beans", 8, 23, 1)
    static let tomato = food("Crushed tomatoes", 2, 7, 0), cumin = food("Cumin", 18, 44, 22), carrot = food("Carrot", 1, 10, 0)
    static let oat = food("Oats", 13, 67, 7), flour = food("Flour", 10, 76, 1), rawRice = food("Rice", 3, 28, 0)
    static let chicken = food("Chicken breast", 31, 0, 4), pasta = food("Pasta", 6, 30, 1), milk = food("Milk", 3, 5, 3)
    static let foods = [turkey, kidney, black, tomato, cumin, carrot, oat, flour, rawRice, chicken, pasta, milk]

    // MARK: - Recipes

    private static func recipe(_ name: String, _ lines: [(FoodItem, Double, String)], steps: [RecipeStep] = [], notes: String = "") -> RecipeDefinition {
        RecipeDefinition(name: name, servings: 4, ingredients: lines.map { RecipeIngredient(foodItemId: $0.0.id, quantity: $0.1, unit: $0.2) },
                         notes: notes, source: "manual", createdAt: Date().addingTimeInterval(-86_400), updatedAt: Date().addingTimeInterval(-86_400),
                         steps: steps.isEmpty ? nil : steps)
    }

    private static let chiliSteps = [RecipeStep(text: "Brown the turkey, then add the beans and tomatoes."),
                                     RecipeStep(text: "Simmer until thick.", durationSeconds: 2_400, method: .simmer)]
    static let chili = recipe("Turkey chili", [(turkey, 1, "lb"), (kidney, 1, "can"), (tomato, 2, "cup"), (cumin, 1, "tsp")], steps: chiliSteps)
    static let milder = recipe("Turkey chili, milder", [(turkey, 1, "lb"), (black, 1, "can"), (tomato, 2, "cup"), (carrot, 2, "medium"), (cumin, 1, "tsp")],
                               steps: chiliSteps)
    static let noBeans = recipe("Turkey chili, no beans", [(turkey, 1, "lb"), (tomato, 2, "cup")])
    static let banana = recipe("Banana bread", [(flour, 300, "g"), (milk, 1, "cup")], steps: [RecipeStep(text: "Mix and bake.")])
    static let twin = recipe("Banana bread", [(flour, 250, "g"), (milk, 1, "cup")])
    static let garlic = recipe("Garlic bread", [(flour, 300, "g")]), lentil = recipe("Lentil soup", [(kidney, 2, "can"), (carrot, 2, "medium")])
    static let rice = recipe("Chicken rice bowl", [(chicken, 400, "g"), (rawRice, 600, "g")], steps: chiliSteps, notes: "Less spicy for Sam. Freeze half.")
    static let latte = recipe("Iced latte", [(milk, 2, "cup")]), oats = recipe("Overnight oats", [(oat, 200, "g"), (milk, 1, "cup")])
    static let pesto = recipe("Pesto pasta", [(pasta, 400, "g")])

    private static func web(_ name: String, lines: [String], macros: Macros) -> RecipeDefinition {
        RecipeDefinition(name: name, servings: 2, ingredients: [], notes: "", source: "web", createdAt: Date(), updatedAt: Date(),
                         webImport: RecipeWebImport(sourceURLString: "https://example.com/recipe", ingredientLines: lines, macros: macros, imageURLString: nil))
    }

    static let matcha = web("Matcha latte", lines: ["1 tsp matcha", "1 cup milk"], macros: Macros(protein: 6, carbs: 12, fat: 6))
    static let curry = web("Thai green curry", lines: ["1 lb chicken breast", "1 can coconut milk", "1 cup basil"], macros: Macros(protein: 34, carbs: 18, fat: 22))
    static let own = [rice, latte, oats, pesto, milder]

    // MARK: - The household

    static func key(_ recipe: RecipeDefinition, by person: HouseholdAddedBy) -> HouseholdRecipeKey {
        HouseholdRecipeKey(author: person.member, item: HouseholdItemID(uuid: recipe.id))
    }

    static func original(isThere: Bool = true) -> HouseholdOriginal {
        HouseholdOriginal(key: key(chili, by: rae), name: "Turkey chili", addedBy: rae, isThere: isThere)
    }

    /// `recipe` as `person`'s in the household.
    static func entry(_ recipe: RecipeDefinition, by person: HouseholdAddedBy, isVersion: Bool = false) -> (HouseholdRecipeEntry, RecipeDefinition) {
        (HouseholdRecipeEntry(key: key(recipe, by: person), recipeID: recipe.id, name: recipe.name, nameIsScreened: false, addedBy: person,
                              versionOf: isVersion ? original() : nil, mayEdit: person.isMe, isInTheBook: person.isMe,
                              mayRemoveForEveryone: person.hasLeft), recipe)
    }

    /// Maple Street's recipes: Rae's, Sam's, and the three Mike shares.
    static func board(samHasLeft: Bool = false, extra: [(HouseholdRecipeEntry, RecipeDefinition)] = []) -> HouseholdRecipeBoard {
        let sam = HouseholdAddedBy(member: sam.member, name: "Sam", isMe: false, hasLeft: samHasLeft)
        let all = [entry(banana, by: sam), entry(garlic, by: rae), entry(lentil, by: rae), entry(chili, by: rae), entry(curry, by: rae),
                   entry(noBeans, by: sam, isVersion: true), entry(rice, by: mike), entry(pesto, by: mike), entry(milder, by: mike, isVersion: true)] + extra
        var board = HouseholdRecipeBoard()
        board.household = "Maple Street"
        board.device = HouseholdScreenModel.notInOne(device: .iPhone, canMeetPeople: true).thisWord
        board.listing.isOn = true
        board.listing.newRecipesStartShared = true
        board.listing.me = mike
        board.listing.entries = all.map(\.0).sorted { $0.name < $1.name }
        board.listing.people = [(mike, 3), (rae, 4), (sam, 2)].map { HouseholdRecipePerson(addedBy: $0.0, count: $0.1) }
        for (entry, recipe) in all {
            let isMine = entry.addedBy.isMe
            let photo: HouseholdRecipePhoto = recipe.id == chili.id ? .household(photoDigest) : isMine ? .own(recipe.id) : .none
            board.shown[recipe.id] = HouseholdResolvedRecipe(
                place: isMine ? .book : .household, content: HouseholdRecipeContent(recipe: recipe, foods: foods), key: entry.key,
                addedBy: entry.addedBy.member, mayEdit: isMine, isPeerSupplied: !isMine, photo: photo)
            guard isMine else { continue }
            var standing = HouseholdOwnRecipeStanding()
            standing.isShared = true
            standing.versionOf = entry.versionOf
            board.listing.own[recipe.id] = standing
        }
        board.listing.newest = [(chili, rae), (oats, nil), (banana, sam)].map { HouseholdNewestRecipe(id: $0.0.id, name: $0.0.name, addedBy: $0.1, madeAt: Date()) }
        board.looks = [mike.member: .standard, rae.member: look("#D98A9A"), sam.member: look("#E8B83A")]
        return board
    }

    private static func look(_ hex: String) -> CompanionAppearance {
        var look = CompanionAppearance.standard
        look.bodyCustomColorHex = hex
        return look
    }

    /// What Rae changed in her chili.
    static func offer(one: Bool) -> HouseholdVersionOffer {
        func line(_ name: String, _ quantity: Double, _ unit: String) -> HouseholdKeptLine { HouseholdKeptLine(name: name, quantity: quantity, unit: unit) }
        let cumin = HouseholdOriginalChange(kind: .amount(was: line("Cumin", 1, "tsp"), now: line("Cumin", 2, "tsp")), comesAlong: true, yours: nil)
        let more = [HouseholdOriginalChange(kind: .added(line("Lime", 1, "medium")), comesAlong: true, yours: nil),
                    HouseholdOriginalChange(kind: .amount(was: line("Kidney beans", 1, "can"), now: line("Kidney beans", 2, "can")), comesAlong: false, yours: "Black beans")]
        return HouseholdVersionOffer(bookID: milder.id, original: key(chili, by: rae), changes: one ? [cumin] : [cumin] + more)
    }

    static func gone(_ names: [String], deleted: Bool) -> [HouseholdRecipeQuestion] {
        names.map { HouseholdRecipeQuestion(item: HouseholdItemID(uuid: UUID()), bookID: UUID(), name: $0, kind: .goneFromTheBook(personDeletedIt: deleted)) }
    }

    static let toPutIn = ["Banana bread", "Chicken rice bowl", "Pesto pasta", "Iced latte", "Overnight oats", "Lentil soup", "Garlic bread", "Granola"]
        .map { HouseholdPutInCandidate(id: UUID(), name: $0, isSavedWebRecipe: false) }
    static let putInAlready = [rice, pesto, milder].map { HouseholdPutInCandidate(id: $0.id, name: $0.name, isSavedWebRecipe: false) }

    /// My version of Rae's chili, half changed; or of her web curry, read from its page.
    static func draft(isPage: Bool) -> HouseholdVersionDraft {
        let from = isPage ? curry : chili
        let rows = isPage ? [(chicken, 1.0, "lb"), (milk, 1, "can")] : [(turkey, 1.0, "lb"), (black, 1, "can"), (tomato, 2, "cup"), (carrot, 2, "medium"), (cumin, 1, "tsp")]
        let read = PastedRecipeDraft(name: isPage ? from.name : milder.name, servings: from.servings, ingredients: [], steps: [], reader: .pageData)
        let seed = PastedRecipeSeed(draft: read, rows: rows.map { food, quantity, unit in
            PastedIngredientRow(input: ManualRecipeIngredientInput(name: food.name, selectedFoodItemId: food.id, quantity: quantity, unit: unit),
                                match: .confident, original: food.name)
        })
        // A page's lines are kept as the amounts they were read into.
        var original = from
        if isPage { original.ingredients = rows.map { RecipeIngredient(foodItemId: $0.0.id, quantity: $0.1, unit: $0.2) } }
        let content = HouseholdRecipeContent(recipe: original, foods: foods)
        let kept = HouseholdKeptOriginal(content)
        return HouseholdVersionDraft(original: key(from, by: rae), source: HouseholdOriginal(key: key(from, by: rae), name: from.name, addedBy: rae, isThere: true),
                                     link: HouseholdVersionLink(original: key(from, by: rae), basedOn: HouseholdTextDigest(full: content), kept: kept),
                                     seed: seed, isReadFromAPage: isPage)
    }

    // MARK: - A photo

    static let photoDigest = Data(repeating: 9, count: 32)

    /// A stand-in photo: a bowl's colours.
    @MainActor static func photo() -> Data? {
        let size = CGSize(width: 240, height: 240)
        let image = UIGraphicsImageRenderer(size: size).image { context in
            UIColor(red: 0.86, green: 0.55, blue: 0.36, alpha: 1).setFill()
            context.fill(CGRect(origin: .zero, size: size))
            UIColor(red: 0.62, green: 0.25, blue: 0.16, alpha: 1).setFill()
            context.cgContext.fillEllipse(in: CGRect(x: 40, y: 50, width: 160, height: 150))
        }
        return image.jpegData(compressionQuality: 0.8)
    }
}

extension HouseholdState {
    /// The recipe `key` goes from a staged household, as after its person took it out, or was blocked.
    func takeOutForTesting(_ key: HouseholdRecipeKey) {
        var board = recipes
        board.listing.entries.removeAll { $0.key == key }
        board.shown = board.shown.filter { $0.value.key != key }
        showRecipes(board)
    }
}

/// A store in memory with a scene's recipes, and the household staged over it.
enum HouseholdRecipeSceneStore {
    static func make(_ scene: HouseholdRecipeScene) -> FernletStore {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("household-scene-\(UUID().uuidString)", isDirectory: true)
        let legacy = folder.appendingPathComponent("none.json")
        let controller = PersistenceController(inMemory: true)
        let defaults = UserDefaults(suiteName: "fernlet.household.scene") ?? .standard
        let store = FernletStore(
            repository: CoreDataFernletRepository(controller: controller, legacyRepository: LocalFernletRepository(fileURL: legacy)),
            savedRecipeRepository: SavedRecipeRepository(controller: controller, legacyRepository: LegacySavedRecipeJSONRepository(fileURL: legacy)),
            customItemRepository: CustomItemRepository(controller: controller), coinLedgerRepository: CoinLedgerRepository(controller: controller),
            milestoneLedgerRepository: MilestoneLedgerRepository(controller: controller), sensitiveVisibilityDefaults: defaults,
            appGroupDirectory: folder, sharedRecipeImportQueueFileURL: folder.appendingPathComponent("queue.json"),
            photoDocumentsDirectory: folder, proximitySupportDirectory: folder, aiQuotaDefaults: defaults, foodSearchCorrectionDefaults: defaults)
        store.settings.aiStatus = .off
        store.setBookForTesting(recipes: scene.book, foodItems: HouseholdRecipeFixtures.foods)
        for recipe in scene.saved { store.addSavedRecipe(recipe) }
        store.syncRecipeFoods()
        for entry in scene.planned { store.diary.planRecipe(entry.recipeID, date: store.todayKey, householdRecipeName: entry.householdRecipeName) }
        if let photo = HouseholdRecipeFixtures.photo(), scene.book.contains(where: { $0.id == HouseholdRecipeFixtures.rice.id }) {
            _ = store.saveRecipePhoto(data: photo, for: HouseholdRecipeFixtures.rice.id)
        }
        store.household.stage(scene.model, recipes: scene.board)
        var actions = HouseholdRecipeActions.inert
        actions.recipe = { [weak store] id in store?.household.recipes.shown[id] ?? store?.recipeShown(id) }
        // As the household does once its person is blocked: the recipe goes.
        actions.report = { [weak store] key, _ in store?.household.takeOutForTesting(key) }
        actions.photo = { digest in digest == HouseholdRecipeFixtures.photoDigest ? HouseholdRecipeFixtures.photo() : nil }
        actions.versionDraft = { _ in HouseholdRecipeFixtures.draft(isPage: false) }
        store.household.recipeActions = actions
        return store
    }
}
#endif
