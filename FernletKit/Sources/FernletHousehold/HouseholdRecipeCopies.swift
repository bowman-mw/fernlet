// HouseholdRecipeCopies.swift
// FernletHousehold
//
// Household recipes that become the person's own (household step 2d): My version, a recipe put back in the book,
// and the copies made when the person went out (plan sections 7 and 18, rule 8 and "Copies on leaving"). Values
// only: the store writes them, in an act of the person's or once they are out.
//
// IDS. A copy made when the person goes out has ids worked out from the household and the record, so that both of
// the person's devices make the same recipes and their plans point the same way. A recipe whose id has a deletion
// mark comes back under an id worked out from the deleted one: a deleted id is never used again. A version has a
// fresh id.

import FernletCrypto
import FernletDomainModel
import Foundation

/// Recipes to write into the person's own book, with the foods their lines need.
public nonisolated struct HouseholdBookCopy: Equatable, Sendable {
    /// The recipe itself.
    public var recipe: RecipeDefinition
    /// The recipes it uses, deepest first: each a recipe of the person's own from now on.
    public var children: [RecipeDefinition]
    /// The foods to add to the person's own. Never a catalog row, and never the stand-in of a recipe: those are
    /// looked up and made again.
    public var foods: [FoodItem]
    /// The digest its photo is kept under in the household, when there is one to copy.
    public var photoDigest: Data?
}

/// Whose ids a copy gets.
nonisolated struct HouseholdCopyIDs {
    /// A recipe's new id.
    var recipe: (UUID) -> UUID
    /// A food's new id.
    var food: (FoodItem) -> UUID

    /// Fresh ones, the same for one id within one copy.
    static func fresh(_ content: HouseholdRecipeContent) -> HouseholdCopyIDs {
        let ids = [content.recipe.id] + content.blocks.map(\.id)
        let recipes = Dictionary(ids.map { ($0, UUID()) }, uniquingKeysWith: { first, _ in first })
        let foods = Dictionary(content.foods.map { ($0.id, UUID()) }, uniquingKeysWith: { first, _ in first })
        return HouseholdCopyIDs(recipe: { recipes[$0] ?? $0 }, food: { foods[$0.id] ?? $0.id })
    }
}

/// Makes copies of household recipes.
public nonisolated enum HouseholdRecipeCopies {
    /// The id a copy of the record `name` gets in the person's own book, the same on every device.
    static func copyID(household: HouseholdID, recordName name: String, block: UUID? = nil) -> UUID {
        let part = block.map { HouseholdItemID(uuid: $0).bytes } ?? Data()
        return derived([Data([0x04]), household.bytes, Data(name.utf8), part])
    }

    /// The id a recipe comes back under when its own has a deletion mark: worked out from the deleted id, the same
    /// on every device. With no mark it keeps its own, or turning sync on would make two.
    static func returnID(of id: UUID, deleted: Set<UUID>) -> UUID {
        var id = id
        // R2: bounded at as many returns as anyone makes of one recipe.
        for _ in 0 ..< 32 where deleted.contains(id) {
            id = derived([Data([0x05]), HouseholdItemID(uuid: id).bytes])
        }
        return id
    }

    /// A food's id in a copy made when the person goes out: by what it is, so that ten recipes with one flour
    /// bring one flour.
    static func foodID(household: HouseholdID, food: FoodItem) -> UUID {
        var food = food
        food.id = UUID(uuid: UUID_NULL)
        food.lastVerified = nil
        food.tags = []
        let bytes = (try? HouseholdRecipeCoding.encoder().encode(food)) ?? Data(food.name.utf8)
        return derived([Data([0x06]), household.bytes, bytes])
    }

    private static func derived(_ parts: [Data]) -> UUID {
        var bytes = HouseholdDigest.sixteen(FernletCryptoPurpose.Hash.householdRecipeV1, parts)
        bytes[6] = (bytes[6] & 0x0F) | 0x50
        bytes[8] = (bytes[8] & 0x3F) | 0x80
        return HouseholdItemID(unchecked: bytes).uuid
    }

    // MARK: - Making one

    /// `shared` with the recipes it uses that travel as items of their own put in as blocks, so that it stands by
    /// itself. One this device can't read stays out: its line keeps the stand-in food's numbers.
    static func standingAlone(_ shared: HouseholdSharedRecipe, in shelf: HouseholdRecipeShelf) -> HouseholdRecipeContent {
        var content = shared.content
        var known = Set(content.blocks.map(\.id)).union([content.recipe.id])
        var foods = Set(content.foods.map(\.id))
        // R2: bounded by the levels recipes may nest to, and by the recipes one share carries.
        for _ in 0 ..< RecipeNestingLimits.maxDepth {
            var added: [RecipeDefinition] = []
            for id in content.usedIDs.subtracting(known).sorted(by: { $0.uuidString < $1.uuidString })
            where content.blocks.count + added.count < SharedRecipeLimits.maxSubRecipes {
                let key = HouseholdRecipeKey(author: shared.key.author, item: HouseholdItemID(uuid: id))
                guard let child = shelf.recipes[key]?.content else { continue }
                known.insert(id)
                added += child.blocks.filter { known.insert($0.id).inserted } + [child.recipe]
                content.foods += child.foods.filter { foods.insert($0.id).inserted }
            }
            guard !added.isEmpty else { break }
            content.blocks = added + content.blocks
        }
        return content
    }

    /// The copy of a content under new ids. `photoDigest` is the household's photo to take along. `isTheirs` keeps the mark
    /// that somebody else wrote the words (`RecipeDefinition.isPeerSupplied`), for AI and for screening, and marks the foods
    /// as ones only a recipe asked for (`FoodItem.householdCopy(id:)`): the others' products stay behind (owner, 2026-12-12),
    /// so a scan does not find one of them because a recipe brought it.
    static func copy(_ content: HouseholdRecipeContent, ids: HouseholdCopyIDs, photoDigest: Data?, isTheirs: Bool,
                     now: Date) -> HouseholdBookCopy {
        let recipes = Dictionary(([content.recipe] + content.blocks).map { ($0.id, ids.recipe($0.id)) },
                                 uniquingKeysWith: { first, _ in first })
        var mapped = recipes
        var foods: [FoodItem] = []
        // R2: bounded by the foods one content carries.
        for food in content.foods where recipes[food.id] == nil && !food.source.isBundledReference {
            // The stand-in of a recipe that did not come along becomes a food of its own, with its numbers.
            var own = food.isRecipeFood ? RecipeFoodSync.frozen(food) : food
            own = isTheirs ? own.householdCopy(id: ids.food(food)) : own
            own.id = ids.food(food)
            mapped[food.id] = own.id
            if !foods.contains(where: { $0.id == own.id }) { foods.append(own) }
        }
        func own(_ recipe: RecipeDefinition) -> RecipeDefinition {
            var copy = recipe
            copy.id = recipes[recipe.id] ?? recipe.id
            copy.ingredients = recipe.ingredients.map { line in
                var line = line
                line.foodItemId = mapped[line.foodItemId] ?? line.foodItemId
                line.householdRecipeName = nil
                return line
            }
            if isTheirs { copy.markFromAHousehold() }
            copy.parentRecipeID = nil
            copy.createdAt = now
            copy.updatedAt = now
            return copy
        }
        let made = withoutLoops([own(content.recipe)] + content.blocks.map(own))
        return HouseholdBookCopy(recipe: made[0], children: Array(made.dropFirst()), foods: foods, photoDigest: photoDigest)
    }

    /// `recipes` without the lines that would make one of them, through others, an ingredient of itself. In a household two
    /// recipes can come to use each other, or be written so; in a book of one's own nothing may (its numbers would grow at
    /// every save). Looked at in the order they come, so every device drops the same line.
    static func withoutLoops(_ recipes: [RecipeDefinition]) -> [RecipeDefinition] {
        let ids = Set(recipes.map(\.id))
        var uses: [UUID: Set<UUID>] = [:]
        return recipes.map { recipe in
            var out = recipe
            out.ingredients = recipe.ingredients.filter { line in
                guard ids.contains(line.foodItemId) else { return true }
                guard line.foodItemId != recipe.id, !reaches(recipe.id, from: line.foodItemId, uses) else { return false }
                uses[recipe.id, default: []].insert(line.foodItemId)
                return true
            }
            return out
        }
    }

    /// Whether following `uses` from `start` comes to `target`.
    private static func reaches(_ target: UUID, from start: UUID, _ uses: [UUID: Set<UUID>]) -> Bool {
        var seen: Set<UUID> = [start], waiting = [start]
        // R2: each recipe is looked at once.
        while let next = waiting.popLast() {
            if next == target { return true }
            for id in uses[next] ?? [] where seen.insert(id).inserted { waiting.append(id) }
        }
        return false
    }

    /// `copies` with the loops among all of them dropped, and those through `own`, the person's recipes: of such a one a copy's
    /// line goes, never a line of theirs.
    static func withoutLoops(_ copies: [HouseholdBookCopy], besides own: [RecipeDefinition] = []) -> [HouseholdBookCopy] {
        var all: [UUID: RecipeDefinition] = [:], order: [UUID] = []
        for recipe in own where all.updateValue(recipe, forKey: recipe.id) == nil { order.append(recipe.id) }
        for recipe in copies.flatMap({ $0.children + [$0.recipe] }) where all.updateValue(recipe, forKey: recipe.id) == nil { order.append(recipe.id) }
        let clean = Dictionary(withoutLoops(order.compactMap { all[$0] }).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return copies.map { copy in
            var copy = copy
            copy.recipe = clean[copy.recipe.id] ?? copy.recipe
            copy.children = copy.children.map { clean[$0.id] ?? $0 }
            return copy
        }
    }
}

extension HouseholdRecipeCopies {
    /// A version after it took what its original changed, for the store to write: the foods and recipes that came along
    /// get ids of the person's own, everything the version `held` keeps its own.
    static func bringingNew(_ merged: HouseholdRecipeContent, held: HouseholdRecipeContent) -> HouseholdBookCopy {
        let foodsHeld = Set(held.foods.map(\.id)), blocksHeld = Set(held.blocks.map(\.id)).union([held.recipe.id])
        var ids: [UUID: UUID] = [:]
        var foods: [FoodItem] = []
        let blocks = merged.blocks.filter { !blocksHeld.contains($0.id) }
        for block in blocks { ids[block.id] = UUID() }
        // R2: bounded by the foods one content carries.
        for food in merged.foods where !foodsHeld.contains(food.id) && ids[food.id] == nil && !food.source.isBundledReference {
            var own = food.isRecipeFood ? RecipeFoodSync.frozen(food) : food
            // Somebody else's, that the recipe alone asked for.
            own = own.householdCopy()
            ids[food.id] = own.id
            foods.append(own)
        }
        func own(_ recipe: RecipeDefinition) -> RecipeDefinition {
            var copy = recipe
            copy.id = ids[recipe.id] ?? recipe.id
            for index in copy.ingredients.indices {
                copy.ingredients[index].foodItemId = ids[copy.ingredients[index].foodItemId] ?? copy.ingredients[index].foodItemId
            }
            return copy
        }
        return HouseholdBookCopy(recipe: own(merged.recipe), children: blocks.map(own), foods: foods, photoDigest: nil)
    }
}

// MARK: - When the person goes out

/// What to do about the copies, on one device, at one moment.
public nonisolated enum HouseholdCopiesDecision: Equatable, Sendable {
    /// Nothing to do: the person is in on some device, or the copies were made.
    case nothing
    /// Not yet: the person's other device may have made them, and their own sync has not brought anything since
    /// this device learned of it.
    case waitForSync
    /// Make them now.
    case make
}

/// What the decision is made from.
public nonisolated struct HouseholdCopiesInputs: Equatable, Sendable {
    /// Whether the roster shows the person out on every device of theirs. One device out is never the person out.
    public var personIsOut: Bool
    /// Whether the person left here, on this device.
    public var leftHere: Bool
    /// Whether the person had another device in when they went.
    public var hadAnotherDevice: Bool
    /// Whether this device began to make the copies before, and was stopped before they were saved.
    public var begunHere: Bool
    /// Whether the person's own iCloud sync is on here.
    public var syncIsOn: Bool
    /// When this device learned that the person was out.
    public var learnedAt: Date?
    /// When their own sync last finished bringing changes down.
    public var lastImportAt: Date?
    /// Whether this device made the copies already.
    public var alreadyMade: Bool
    /// Whether any of them is in the person's own recipes.
    public var someAreInTheBook: Bool

    /// Makes inputs.
    public init(personIsOut: Bool, leftHere: Bool, hadAnotherDevice: Bool, begunHere: Bool = false, syncIsOn: Bool, learnedAt: Date?, lastImportAt: Date?,
                alreadyMade: Bool, someAreInTheBook: Bool) {
        self.personIsOut = personIsOut
        self.leftHere = leftHere
        self.hadAnotherDevice = hadAnotherDevice
        self.begunHere = begunHere
        self.syncIsOn = syncIsOn
        self.learnedAt = learnedAt
        self.lastImportAt = lastImportAt
        self.alreadyMade = alreadyMade
        self.someAreInTheBook = someAreInTheBook
    }

    /// The decision (plan section 18, "Copies on leaving"): the device the person left on makes them; another one
    /// waits for an import and adds nothing if any of them is in the book; with sync off it makes its own.
    public var decision: HouseholdCopiesDecision {
        guard personIsOut, !alreadyMade else { return .nothing }
        if leftHere || begunHere || !hadAnotherDevice || !syncIsOn { return .make }
        if someAreInTheBook { return .nothing }
        guard let learnedAt, let lastImportAt, lastImportAt > learnedAt else { return .waitForSync }
        return .make
    }
}

/// Every copy made when the person goes out.
public nonisolated struct HouseholdLeavingCopies: Equatable, Sendable {
    /// The copies of the others' recipes, under ids every device of the person works out alike.
    public var copies: [HouseholdBookCopy] = []
    /// This person's own shared recipes that the book does not hold: put back.
    public var returned: [HouseholdBookCopy] = []
    /// This person's own shared recipes the book holds an older copy of: as the household had them.
    public var brought: [HouseholdRecipeContent] = []
    /// Whose each copy was.
    public var tags: [UUID: HouseholdMemberID] = [:]
    /// What to point at from now on, for each id of the household's that the person's own recipes' lines and planned dinners
    /// may hold. Written with the copies, in one save.
    public var renames: [UUID: UUID] = [:]
    /// The food a line points at instead, where there is no copy.
    public var standIns: [UUID: FoodItem] = [:]

    /// `recipe`, of the person's own, with its lines pointing at the copies. The same recipe when none did.
    public func following(_ recipe: RecipeDefinition) -> RecipeDefinition {
        var out = recipe
        for index in out.ingredients.indices {
            guard let to = renames[out.ingredients[index].foodItemId] ?? standIns[out.ingredients[index].foodItemId]?.id else { continue }
            out.ingredients[index].foodItemId = to
            out.ingredients[index].householdRecipeName = nil
        }
        return out
    }

    /// The ids of the copies of the others' recipes.
    public var copyIDs: Set<UUID> { Set(copies.map(\.recipe.id)) }
}
