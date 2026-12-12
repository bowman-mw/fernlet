import FernletDomainModel
import Foundation
import Testing
@testable import FernletHousehold

/// A person's own recipes on one device, as the household's recipe logic asks for them: the book, the saved web
/// recipes, the foods, the photos and the deletion marks. It writes as the app's store does: the row is put into
/// the book first where that is what the person sees, then the save, then the act.
@MainActor
final class SimBook: HouseholdRecipeBookReading {
    var recipes: [RecipeDefinition] = []
    var saved: [RecipeDefinition] = []
    var foodItems: [FoodItem] = []
    var photos: [UUID: Data] = [:]
    var deletedIDs: Set<UUID> = []
    /// The recipes planned for dinner.
    var plans: [UUID] = []
    /// How many times anything wrote into the book.
    private(set) var writes = 0
    private(set) var savedRecipesWereReadAgain = 0

    func ownRecipe(_ id: UUID) -> RecipeDefinition? { (recipes + saved).first { $0.id == id } }
    func isSavedWebRecipe(_ id: UUID) -> Bool { !recipes.contains { $0.id == id } && saved.contains { $0.id == id } }
    var ownFoods: [FoodItem] { foodItems }
    var ownRecipeIDs: Set<UUID> { Set((recipes + saved).map(\.id)) }
    func content(of id: UUID, sharedRecipes: Set<UUID>) -> HouseholdRecipeContent? {
        ownRecipe(id).map {
            HouseholdRecipeContent(gathering: $0, recipes: recipes + saved, foods: foodItems, sharedRecipes: sharedRecipes.subtracting([id]))
        }
    }
    func foods(_ ids: Set<UUID>) -> [UUID: FoodItem] {
        Dictionary(foodItems.filter { ids.contains($0.id) }.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    }
    func photoToShare(of id: UUID) -> Data? { photos[id] }
    func readSavedRecipesAgain() { savedRecipesWereReadAgain += 1 }

    /// Writes a recipe in, in place or at the top. Also what a sync does: no act.
    func write(_ recipe: RecipeDefinition) {
        writes += 1
        if let index = saved.firstIndex(where: { $0.id == recipe.id }) {
            saved[index] = recipe
        } else if let index = recipes.firstIndex(where: { $0.id == recipe.id }) {
            recipes[index] = recipe
        } else {
            recipes.insert(recipe, at: 0)
        }
    }

    func write(food: FoodItem) {
        writes += 1
        foodItems.removeAll { $0.id == food.id }
        foodItems.append(food)
    }

    /// Keeps the stand-in foods of used recipes up to date, as the store does after every change.
    func syncRecipeFoods() {
        foodItems = RecipeFoodSync.synced(foodItems: foodItems, recipes: recipes + saved)
    }

    /// Puts a copy from the household in, as the store writes one: what is there already is left alone.
    func add(_ copy: HouseholdBookCopy) {
        for recipe in copy.children + [copy.recipe] where ownRecipe(recipe.id) == nil { write(recipe) }
        for food in copy.foods where !foodItems.contains(where: { $0.id == food.id }) { write(food: food) }
        syncRecipeFoods()
    }

    /// Writes the copies of a person who is out, as the store does in one save.
    func keep(_ copies: HouseholdLeavingCopies) {
        for copy in copies.copies + copies.returned { add(copy) }
        for content in copies.brought { bring(content) }
        let used = Set(recipes.flatMap { $0.ingredients.map(\.foodItemId) })
        for (id, food) in copies.standIns where used.contains(id) { write(food: food) }
        recipes = recipes.map(copies.following)
        plans = plans.map { copies.renames[$0] ?? $0 }
        syncRecipeFoods()
    }

    /// Puts the household's copy of an own recipe over the book's.
    func bring(_ content: HouseholdRecipeContent) {
        for block in content.blocks where ownRecipe(block.id) == nil { write(block) }
        for food in content.foods where !food.isRecipeFood && !food.source.isBundledReference { write(food: food) }
        write(content.recipe)
        syncRecipeFoods()
    }
}

/// A household with each device's own book and desk, over the core's simulated house.
@MainActor
final class SimKitchen {
    let house = SimHouse()
    private(set) var desks: [String: HouseholdRecipeDesk] = [:]
    private(set) var books: [String: SimBook] = [:]
    private(set) var filings: [String: HouseholdRecipeMemoryFiling] = [:]
    private(set) var now = Date(timeIntervalSince1970: 1_800_000_000)

    /// Mike, and Rae with a phone and an iPad, each with an empty book, settled. `pad` is Rae's; `out` is a device of
    /// Rae's that is outside the household: it has a book and no desk.
    static func make(_ labels: [String] = ["mike", "rae"], pad: Bool = true) async throws -> SimKitchen {
        let kitchen = SimKitchen()
        try await kitchen.house.foundHousehold(labels)
        if pad { try await kitchen.house.join("pad", host: "rae", as: await kitchen.house.phone("rae").member) }
        await kitchen.house.refreshAll(rounds: 3)
        for label in labels + (pad ? ["pad"] : []) { await kitchen.open(label) }
        kitchen.books["out"] = SimBook()
        await kitchen.refresh()
        return kitchen
    }

    /// Opens (or opens again, as after a restart) one device's desk over the book and the files it has.
    func open(_ label: String, drawer: HouseholdDrawerSession? = nil) async {
        let book = books[label] ?? SimBook()
        let filing = filings[label] ?? HouseholdRecipeMemoryFiling()
        books[label] = book
        filings[label] = filing
        let session = await house.phone(label).session
        let desk = HouseholdRecipeDesk(session: session, replica: await session.replica, book: book, filing: filing,
                                       drawer: drawer, now: { [weak self] in self?.now ?? .distantPast })
        desks[label] = desk
        await desk.settled()
    }

    func desk(_ label: String) -> HouseholdRecipeDesk {
        guard let desk = desks[label] else { preconditionFailure("no desk \(label)") }
        return desk
    }

    func book(_ label: String) -> SimBook {
        guard let book = books[label] else { preconditionFailure("no book \(label)") }
        return book
    }

    func advance(_ seconds: TimeInterval) async {
        now += seconds
        await house.advance(seconds)
    }

    var all: [String] { desks.keys.sorted() }

    /// One opening of each device: read, put, send.
    func refresh(_ labels: [String]? = nil, rounds: Int = 2) async {
        for _ in 0 ..< rounds {
            for label in labels ?? all {
                await house.refresh([label])
                desk(label).refreshFinished()
                await desk(label).settled()
                _ = await house.phone(label).session.send(now: now)
                desk(label).householdChanged()
                await desk(label).settled()
            }
        }
    }

    // MARK: - What a person does on a device

    /// An editor's save: what the person sees is in the book first, then the change, then the act.
    func save(_ label: String, _ id: UUID, _ change: (inout RecipeDefinition) -> Void) async {
        let book = book(label)
        takeWords(label)
        guard var recipe = book.ownRecipe(id) else { return }
        change(&recipe)
        recipe.updatedAt = now
        book.write(recipe)
        book.syncRecipeFoods()
        desks[label]?.recipeSaved(id)
        await desks[label]?.settled()
    }

    /// What the app's store does before any save of the person's (`takeHouseholdWords`).
    func takeWords(_ label: String) {
        for shown in desks[label]?.bookBeforeAnySave() ?? [] { book(label).bring(shown) }
    }

    /// A food corrected on a device: typed again, scanned or looked up.
    func correct(_ label: String, _ food: FoodItem) async {
        takeWords(label)
        book(label).write(food: food)
        book(label).syncRecipeFoods()
        desks[label]?.foodsCorrected([food.id])
        await desks[label]?.settled()
    }

    /// The switch turned off on a device.
    func stopSharing(_ label: String, _ id: UUID) async {
        takeWords(label)
        desks[label]?.stopSharing(id)
        await desks[label]?.settled()
    }

    /// A recipe made on a device, with the foods it needs.
    @discardableResult
    func make(_ label: String, _ recipe: RecipeDefinition, foods: [FoodItem] = [], shares: Bool? = true) async -> UUID {
        takeWords(label)
        let book = book(label)
        for food in foods { book.write(food: food) }
        book.write(recipe)
        book.syncRecipeFoods()
        desks[label]?.recipeCreated(recipe.id, shares: shares)
        await desks[label]?.settled()
        return recipe.id
    }

    /// The person deletes a recipe on a device: a mark stays.
    func delete(_ label: String, _ id: UUID) async {
        takeWords(label)
        let book = book(label)
        // As `DiaryStore.deleteRecipe`: each recipe that uses it gets its steps.
        let gone = book.ownRecipe(id)
        let parents = book.recipes.filter { $0.ingredients.contains { $0.foodItemId == id } }
        for parent in parents {
            if let gone { book.write(RecipeFoodSync.parent(parent, afterDeleting: gone, allRecipes: book.recipes, maxSteps: SharedRecipeLimits.maxSteps)) }
        }
        book.recipes.removeAll { $0.id == id }
        book.saved.removeAll { $0.id == id }
        book.deletedIDs.insert(id)
        book.syncRecipeFoods()
        desks[label]?.recipeDeleted(id, rewritten: parents.map(\.id))
        await desks[label]?.settled()
    }

    /// The person's own sync brings everything of one device's book to another: no act anywhere.
    func sync(_ from: String, to label: String) {
        let source = book(from), target = book(label)
        target.recipes = source.recipes
        target.saved = source.saved
        target.foodItems = source.foodItems
        target.deletedIDs.formUnion(source.deletedIDs)
    }

    /// The same from a device with an older Fernlet, which writes back what it knows.
    func syncFromAnOlderFernlet(_ from: String, to label: String) {
        sync(from, to: label)
        let target = book(label)
        target.recipes = target.recipes.map(Self.asAnOlderFernletWrites)
        target.foodItems = target.foodItems.map { food in
            FoodItem(id: food.id, name: food.name, brandSource: food.brandSource, servingSize: food.servingSize,
                     servingUnit: food.servingUnit,
                     macros: Macros(protein: food.macros.protein, carbs: food.macros.carbs, fat: food.macros.fat),
                     micronutrients: food.micronutrients, category: food.category, source: food.source, tags: food.tags)
        }
    }

    nonisolated static func asAnOlderFernletWrites(_ recipe: RecipeDefinition) -> RecipeDefinition {
        var recipe = recipe
        recipe.steps = nil
        recipe.makes = nil
        recipe.parentRecipeID = nil
        recipe.ingredients = recipe.ingredients.map { RecipeIngredient(id: $0.id, foodItemId: $0.foodItemId, quantity: $0.quantity, unit: $0.unit) }
        return recipe
    }

    // MARK: - What a device shows

    /// The name a device shows for a recipe, wherever it comes from.
    func name(_ label: String, _ id: UUID) -> String? { desk(label).resolver?.recipe(id)?.recipe.name }

    /// The names Mike reads off the household, sorted.
    func householdNames(_ label: String = "mike") -> [String] {
        desk(label).shelf.recipes.values.map(\.content.recipe.name).sorted()
    }

    /// The household's copy of an own recipe, as `label` reads it.
    func row(_ id: UUID, _ label: String = "mike") -> HouseholdSharedRecipe? { desk(label).shelf.recipe(withID: id) }
}

/// Recipes and foods the tests cook with.
enum KitchenFixtures {
    static let date = Date(timeIntervalSince1970: 1_799_000_000)

    static func food(_ name: String, protein: Int = 3, carbs: Int = 20, fat: Int = 1, alcohol: Int = 0,
                     barcode: String? = nil) -> FoodItem {
        FoodItem(name: name, brandSource: "Custom ingredient", servingSize: 100, servingUnit: "g",
                 macros: Macros(protein: protein, carbs: carbs, fat: fat, alcohol: alcohol), micronutrients: Micronutrients(),
                 category: "custom ingredient", source: .manual, lastVerified: date, tags: ["recipe", "custom"],
                 portions: [FoodPortion(amount: 1, unit: "cup", gramWeight: 120)], barcode: barcode)
    }

    static func recipe(_ name: String, _ foods: [FoodItem], steps: [String] = ["Mix.", "Bake."], notes: String = "") -> RecipeDefinition {
        RecipeDefinition(name: name, servings: 4, ingredients: foods.map { RecipeIngredient(foodItemId: $0.id, quantity: 200, unit: "g") },
                         notes: notes, source: "manual", createdAt: date, updatedAt: date,
                         steps: steps.map { RecipeStep(text: $0, method: .mix) },
                         makes: RecipeYield(quantity: 2, unit: "cup"))
    }

    static func webRecipe(_ name: String, picture: String? = "https://example.com/soup.jpg") -> RecipeDefinition {
        RecipeDefinition(name: name, servings: 2, ingredients: [], source: "web", createdAt: date, updatedAt: date,
                         webImport: RecipeWebImport(sourceURLString: "https://example.com/soup", ingredientLines: ["1 leek", "2 potatoes"],
                                                    macros: Macros(protein: 9, carbs: 40, fat: 5), imageURLString: picture))
    }
}
