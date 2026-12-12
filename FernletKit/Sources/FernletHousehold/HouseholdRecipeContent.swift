// HouseholdRecipeContent.swift
// FernletHousehold
//
// A recipe with everything it needs to be read somewhere else (household step 2d, plan section 7, "Sharing
// a recipe"): the recipe, the foods its lines point at, and a copy of each recipe it uses that is not shared
// itself. Plain values: nothing here knows of rows, stores or screens.

import FernletDomainModel
import Foundation

/// A recipe with the foods it uses.
public nonisolated struct HouseholdRecipeContent: Equatable, Sendable {
    /// The recipe.
    public var recipe: RecipeDefinition
    /// The foods the lines point at, the recipe's and its blocks', the stand-in foods of the recipes it uses
    /// among them. They belong to this recipe and to nothing else: they are never looked up by anyone else's
    /// line, and never join the person's own foods by themselves.
    public var foods: [FoodItem]
    /// The recipes this one uses that its author does not share as recipes of their own, deepest first. One
    /// that is shared travels as its own item, and its stand-in food here keeps this recipe's numbers right
    /// for whoever can't read it.
    public var blocks: [RecipeDefinition]

    /// Makes a content.
    public init(recipe: RecipeDefinition, foods: [FoodItem] = [], blocks: [RecipeDefinition] = []) {
        self.recipe = recipe
        self.foods = foods
        self.blocks = blocks
    }

    /// The most foods one content carries: what the lines of the recipe and of its blocks can point at.
    public static let maxFoods = 400

    /// Gathers `recipe` out of a book.
    ///
    /// - Parameters:
    ///   - recipe: The recipe.
    ///   - recipes: Every recipe its lines may use.
    ///   - foods: Every food the lines may point at, catalog rows and stand-in foods included.
    ///   - sharedRecipes: The recipes that are in the household as items of their own: they are not copied in.
    public init(gathering recipe: RecipeDefinition, recipes: [RecipeDefinition], foods: [FoodItem], sharedRecipes: Set<UUID>) {
        let byID = Dictionary(recipes.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let graph = RecipeNestingGraph(recipes: recipes + (byID[recipe.id] == nil ? [recipe] : []))
        var copied: Set<UUID> = []
        var frontier: [UUID] = [recipe.id]
        // R2: bounded by the levels recipes may nest to, and by the blocks one share carries.
        for _ in 0 ..< RecipeNestingLimits.maxDepth {
            var next: [UUID] = []
            for id in frontier {
                let kids = id == recipe.id ? recipe.ingredients.map(\.foodItemId) : (graph.children[id] ?? [])
                for child in kids where byID[child] != nil && child != recipe.id && !sharedRecipes.contains(child)
                    && copied.count < SharedRecipeLimits.maxSubRecipes && copied.insert(child).inserted {
                    next.append(child)
                }
            }
            frontier = next
        }
        self.recipe = recipe
        blocks = graph.makingOrder(below: recipe.id).filter { copied.contains($0) }.compactMap { byID[$0] }
        let wanted = Set(([recipe] + blocks).flatMap { $0.ingredients.map(\.foodItemId) })
        var taken: Set<UUID> = []
        self.foods = foods.filter { wanted.contains($0.id) && taken.insert($0.id).inserted }
    }

    /// This content with the copied recipes of `fuller` it does not hold itself, and their foods: a recipe that is
    /// no longer shared as its own item is copied into the recipes that use it.
    public func addingBlocks(of fuller: HouseholdRecipeContent) -> HouseholdRecipeContent {
        var out = self
        let held = Set(blocks.map(\.id)), foodsHeld = Set(foods.map(\.id))
        out.blocks = fuller.blocks.filter { !held.contains($0.id) && usedIDs.union(fuller.usedIDs).contains($0.id) } + blocks
        out.foods += fuller.foods.filter { !foodsHeld.contains($0.id) }
        return out
    }

    /// This content with each recipe inside it that `other` holds too taken from there, with its foods.
    func takingBlocks(of other: HouseholdRecipeContent) -> HouseholdRecipeContent {
        let theirs = Dictionary(other.blocks.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        guard blocks.contains(where: { theirs[$0.id] != nil }) else { return self }
        var out = self
        out.blocks = blocks.map { block in
            guard var taken = theirs[block.id] else { return block }
            // What never travels is this book's.
            taken.notes = block.notes
            taken.parentRecipeID = block.parentRecipeID
            return taken
        }
        let used = out.usedIDs, held = Set(out.foods.map(\.id))
        out.foods += other.foods.filter { used.contains($0.id) && !held.contains($0.id) }
        return out.replacing(recipes: [:], foods: [:])
    }

    /// This content without the copies of recipes that are in the household as items of their own.
    func leavingOut(_ shared: Set<UUID>) -> HouseholdRecipeContent {
        var out = self
        out.blocks.removeAll { shared.contains($0.id) }
        return out
    }

    /// The food a line points at.
    public func food(_ id: UUID) -> FoodItem? { foods.first { $0.id == id } }

    /// The ids of the foods and recipes the lines of the recipe and of its blocks point at.
    public var usedIDs: Set<UUID> {
        Set(([recipe] + blocks).flatMap { $0.ingredients.map(\.foodItemId) })
    }

    /// This content with what changed elsewhere in the person's book put in: each block that `recipes` holds
    /// in a new form, each food `foods` holds in a new form, and the stand-in foods of the blocks worked out
    /// again. The recipe itself is left alone: correcting a food, or a recipe inside another, is an act on
    /// every shared recipe that uses it, and on nothing else of them (plan section 18, rule 1).
    public func replacing(recipes: [UUID: RecipeDefinition], foods changed: [UUID: FoodItem]) -> HouseholdRecipeContent {
        var out = self
        out.blocks = blocks.map { recipes[$0.id] ?? $0 }
        let used = out.usedIDs
        var byID = Dictionary(foods.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        // R2: bounded by the lines of one recipe and its blocks.
        for id in used {
            if let food = changed[id] { byID[id] = food }
        }
        // Deepest first, so that each stand-in food reads its children's fresh numbers.
        for block in out.blocks {
            if let made = RecipeFood.make(for: block, foodItems: Array(byID.values)) { byID[block.id] = made }
        }
        out.foods = used.compactMap { byID[$0] }.sorted { $0.id.uuidString < $1.id.uuidString }
        return out
    }
}

/// Which person's recipe, by the two things that name it: the member who put it in, and the item. Two
/// people's rows with one item id are two recipes.
public nonisolated struct HouseholdRecipeKey: Hashable, Sendable, Comparable {
    /// Who put it in.
    public let author: HouseholdMemberID
    /// The item: the id the recipe was first shared under.
    public let item: HouseholdItemID

    /// Makes a key.
    public init(author: HouseholdMemberID, item: HouseholdItemID) {
        self.author = author
        self.item = item
    }

    /// By author, then item, so that every device lists alike.
    public static func < (lhs: HouseholdRecipeKey, rhs: HouseholdRecipeKey) -> Bool {
        lhs.author == rhs.author ? lhs.item < rhs.item : lhs.author < rhs.author
    }
}

extension HouseholdItemID {
    /// The id as a `UUID`: a recipe's item id is the recipe's own, so plans, cooking runs and lines point at
    /// it as they point at any recipe.
    public var uuid: UUID {
        let b = Array(bytes)
        guard b.count == Self.byteCount else { return UUID(uuid: UUID_NULL) }
        return UUID(uuid: (b[0], b[1], b[2], b[3], b[4], b[5], b[6], b[7], b[8], b[9], b[10], b[11], b[12], b[13], b[14], b[15]))
    }
}
