// HouseholdRecipeMerge.swift
// FernletHousehold
//
// THE ONE RULE for a person's own shared recipe (household step 2d). Two copies of it can differ: the book's on this
// device, and the household's. They are compared part by part (`HouseholdRecipeParts`) against the older texts the row lists and
// the one last known to be in both. The page, the editor, the totals, a log, a save, what goes up and what is kept on leaving all ask this file; none
// decides by itself. The table is in the module's landing page ("Which words stand").
//
// Pure: nothing here knows of rows, files, clocks or screens.

import FernletDomainModel
import Foundation

/// What became of two copies of one recipe.
nonisolated struct HouseholdMergedRecipe: Equatable {
    /// The recipe with its foods. What never travels (the notes, a picture's link, dates, marks) is the first copy's.
    var content: HouseholdRecipeContent
    /// The parts taken from the second copy, where the first holds something else.
    var taken: Set<HouseholdPartKey> = []
    /// The parts of the first copy that stand though the second says something else.
    var kept: [HouseholdPartEntry] = []
    /// The parts both changed where the second copy's stand: what the first said there is given up.
    var lost: [HouseholdPartEntry] = []
}

/// Puts two copies of one recipe together.
public nonisolated enum HouseholdRecipeMerge {
    /// Whose words of a part stand.
    enum Pick: Equatable {
        /// Both say the same.
        case same
        /// The first copy's: only it changed.
        case mine
        /// The second's: the first holds what both had, or an old text.
        case theirs
        /// Both changed, or nothing is known of what they had in common.
        case both
    }

    // MARK: - The book and the household

    /// What is known of the book's copy beside the household's.
    struct Known {
        /// The parts last found alike in the book and the household.
        var agreed = HouseholdRecipeParts()
        /// What parts were before, as far as the row and this device remember.
        var old: [HouseholdPartKey: [HouseholdPartDigest]] = [:]
        /// The parts whose list in the row is full: a text may have fallen off it.
        var isFull: Set<HouseholdPartKey> = []
        /// The parts as the book held them when the recipe was taken out: one that moved since was changed while it was the person's
        /// alone, and stands when it is shared again. None for a recipe that is in the household.
        var whenTakenOut = HouseholdRecipeParts()

        /// What is known of a part that was `agreed`, by what the household's side lists (`listed`) and this device remembers.
        init(agreed: HouseholdRecipeParts = HouseholdRecipeParts(), listed: [HouseholdPartEntry] = [], remembered: [HouseholdPartEntry] = []) {
            self.agreed = agreed
            for entry in listed { old[entry.key, default: []].append(entry.digest) }
            isFull = listed.count >= HouseholdRecipePolicy.maxEarlierInAll ? Set(old.keys).union(agreed.digests.keys)
                : Set(old.filter { $0.value.count >= HouseholdRecipePolicy.maxEarlierTexts }.keys)
            for entry in remembered { old[entry.key, default: []].append(entry.digest) }
        }
    }

    /// The book's copy and the household's. A part of the book's is an old copy, and gives way, when it says what the household
    /// had once, as the row lists it. What both last said is not enough where the row does not list it: that row was made by the
    /// person's other device without knowing of it (from the recipe as it was before it was taken out, say). ANYTHING ELSE IS THE PERSON'S, typed where no act could be noted: it stands, and they
    /// are asked. Only a copy that may have been written by an older Fernlet is compared without what that one drops.
    static func book(_ mine: HouseholdRecipeContent, parts: HouseholdRecipeParts, with theirs: HouseholdRecipeContent,
                     theirParts: HouseholdRecipeParts, known: Known) -> HouseholdMergedRecipe {
        var out = put(HouseholdRecipeOlderBuilds.restored(mine, from: theirs), mine, parts, theirs, theirParts, bothGoesToMine: { _ in true }) { key in
            pick(key, parts, theirParts, known: known)
        }
        // Nothing was taken: the book's copy as it is, with the catalog's and the recipes' own numbers as they are now.
        if out.taken.isEmpty, out.kept.isEmpty { out.content = mine }
        return out
    }

    /// Whose words of one part stand, of the book's copy and the household's.
    static func pick(_ key: HouseholdPartKey, _ mine: HouseholdRecipeParts, _ theirs: HouseholdRecipeParts, known: Known) -> Pick {
        guard let held = mine[key] else { return .theirs }
        guard let said = theirs[key] else { return .mine }
        if held.full == said.full { return .same }
        if mine.says(key, said) { return .theirs }
        if let out = known.whenTakenOut[key], !mine.says(key, out) { return .mine }
        if known.isFull.contains(key), let agreed = known.agreed[key], mine.says(key, agreed) { return .theirs }
        if known.old[key]?.contains(where: { mine.says(key, $0) }) == true { return .theirs }
        return known.agreed[key]?.full == said.full ? .mine : .both
    }

    // MARK: - An act and the household

    /// What an act says and what the household says now. Only the parts the act changed (`said`) are its own; of those, one the
    /// household has not changed since (`base`) is the act's, and one both changed is the later one's (`isLater`, asked for the
    /// act's).
    static func act(_ mine: HouseholdRecipeContent, said: Set<HouseholdPartKey>, base: HouseholdRecipeParts, with theirs: HouseholdRecipeContent,
                    isLater: (HouseholdPartKey) -> Bool) -> HouseholdMergedRecipe {
        let parts = HouseholdRecipeParts(mine), theirParts = HouseholdRecipeParts(theirs)
        return put(mine, mine, parts, theirs, theirParts, bothGoesToMine: isLater) { key in
            guard let held = parts[key] else { return .theirs }
            guard let now = theirParts[key] else { return .mine }
            if held.full == now.full { return .same }
            guard said.contains(key) else { return .theirs }
            return base[key]?.full == now.full ? .mine : .both
        }
    }

    /// Two rows of one recipe that both of the person's devices wrote, where `mine` is not the one that stands on the shelf.
    /// What either has among its earlier texts is old; what neither knew of is the later one's.
    static func rows(_ mine: HouseholdSharedRecipe, with theirs: HouseholdSharedRecipe) -> HouseholdMergedRecipe {
        let mineOnce = Set(mine.body.earlier), theirsOnce = Set(theirs.body.earlier)
        func isLater(_ key: HouseholdPartKey) -> Bool {
            let (here, there) = (mine.body.changedAt(key) ?? .distantPast, theirs.body.changedAt(key) ?? .distantPast)
            // In the same second both devices have to say the same.
            return here != there ? here > there : (mine.parts[key]?.full ?? "") > (theirs.parts[key]?.full ?? "")
        }
        return put(mine.content, mine.content, mine.parts, theirs.content, theirs.parts, bothGoesToMine: isLater) { key in
            guard let held = mine.parts[key] else { return .theirs }
            guard let said = theirs.parts[key] else { return .mine }
            if held.full == said.full { return .same }
            let isOld = theirsOnce.contains(HouseholdPartEntry(key: key, digest: held))
            let theirsIsOld = mineOnce.contains(HouseholdPartEntry(key: key, digest: said))
            return isOld == theirsIsOld ? .both : isOld ? .theirs : .mine
        }
    }

    /// `theirs`, with only `keys` of `mine`: what an act touches of a recipe nobody opened.
    static func only(_ keys: Set<HouseholdPartKey>, of mine: HouseholdRecipeContent, in theirs: HouseholdRecipeContent) -> HouseholdRecipeContent {
        put(mine, mine, HouseholdRecipeParts(mine), theirs, HouseholdRecipeParts(theirs), bothGoesToMine: { _ in false }) { key in
            keys.contains(key) ? .mine : .theirs
        }.content
    }

    // MARK: - Putting it together

    /// Builds the recipe the picks make. `mine` is the first copy as it is taken from (with what an older Fernlet dropped put
    /// back); `held` as it stands, for what never travels and for the parts that did not move.
    private static func put(_ mine: HouseholdRecipeContent, _ held: HouseholdRecipeContent, _ parts: HouseholdRecipeParts,
                            _ theirs: HouseholdRecipeContent, _ theirParts: HouseholdRecipeParts,
                            bothGoesToMine: (HouseholdPartKey) -> Bool, pick: (HouseholdPartKey) -> Pick) -> HouseholdMergedRecipe {
        var out = HouseholdMergedRecipe(content: HouseholdRecipeContent(recipe: held.recipe))
        /// Whether a part is the second copy's, noting what that does.
        func isTheirs(_ key: HouseholdPartKey) -> Bool {
            let picked = pick(key)
            let takes = picked == .theirs || (picked == .both && !bothGoesToMine(key))
            let mine = parts[key], said = theirParts[key]
            if takes, mine?.full != said?.full, said != nil { out.taken.insert(key) }
            if let mine, mine.full != said?.full {
                if !takes { out.kept.append(HouseholdPartEntry(key: key, digest: mine)) }
                if takes, picked == .both { out.lost.append(HouseholdPartEntry(key: key, digest: mine)) }
            }
            return takes && (said != nil || key.isOfEveryRecipe)
        }
        out.content.recipe = recipe(mine.recipe, theirs.recipe, isTheirs: isTheirs)
        let blocks = usedBlocks(out.content.recipe, mine: mine.blocks, theirs: theirs.blocks, isTheirs: isTheirs)
        out.content.blocks = blocks
        out.content.foods = foods(usedBy: [out.content.recipe] + blocks, mine: mine.foods, theirs: theirs.foods, isTheirs: isTheirs)
        // The stand-in foods of the recipes inside, from their own lines as they are now.
        out.content = out.content.replacing(recipes: [:], foods: [:])
        out.kept.sort { $0.token < $1.token }
        return out
    }

    private static func recipe(_ mine: RecipeDefinition, _ theirs: RecipeDefinition, isTheirs: (HouseholdPartKey) -> Bool) -> RecipeDefinition {
        var out = mine
        // Asked in one order, so that what is noted is the same everywhere.
        if isTheirs(.name) { out.name = theirs.name }
        if isTheirs(.servings) { out.servings = theirs.servings }
        if isTheirs(.lines) { out.ingredients = keepingNames(theirs.ingredients, of: mine.ingredients) }
        if isTheirs(.steps) { out.steps = theirs.steps }
        if isTheirs(.makes) { out.makes = theirs.makes }
        if isTheirs(.page) { out.webImport = theirs.webImport.map { keepingOwn($0, of: mine.webImport) } }
        out.updatedAt = max(mine.updatedAt, theirs.updatedAt)
        // That somebody else wrote the words is never taken off by a copy that does not say so.
        if mine.isPeerSupplied, !out.isPeerSupplied { out.source = mine.source }
        return out
    }

    /// The household's lines with the names this person's keep of recipes of a household they left.
    private static func keepingNames(_ lines: [RecipeIngredient], of mine: [RecipeIngredient]) -> [RecipeIngredient] {
        let names = Dictionary(mine.compactMap { line in line.householdRecipeName.map { (line.foodItemId, $0) } }, uniquingKeysWith: { first, _ in first })
        guard !names.isEmpty else { return lines }
        return lines.map { line in
            var line = line
            line.householdRecipeName = line.householdRecipeName ?? names[line.foodItemId]
            return line
        }
    }

    /// The household's page with what never travels of this person's: the picture's link, whether it may be fetched, where
    /// the link came from, and the link as they saved it.
    private static func keepingOwn(_ page: RecipeWebImport, of mine: RecipeWebImport?) -> RecipeWebImport {
        var out = page
        out.imageURLString = mine?.imageURLString
        out.webImageSuppressed = mine?.webImageSuppressed
        out.sourceIsPeerSupplied = mine?.sourceIsPeerSupplied
        if let link = mine?.sourceURLString, HouseholdLinkCleaning.cleaned(link) == page.sourceURLString { out.sourceURLString = link }
        return out
    }

    /// The recipes inside that the lines use, deepest first, each whole from one copy.
    private static func usedBlocks(_ top: RecipeDefinition, mine: [RecipeDefinition], theirs: [RecipeDefinition],
                                   isTheirs: (HouseholdPartKey) -> Bool) -> [RecipeDefinition] {
        let own = Dictionary(mine.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let other = Dictionary(theirs.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var chosen: [UUID: RecipeDefinition] = [:], frontier = [top]
        // R2: bounded by the levels recipes may nest to, and by the blocks one recipe carries.
        for _ in 0 ..< RecipeNestingLimits.maxDepth where !frontier.isEmpty {
            var next: [RecipeDefinition] = []
            for id in frontier.flatMap({ $0.ingredients.map(\.foodItemId) }) where chosen[id] == nil && id != top.id {
                guard let block = own[id] ?? other[id], chosen.count < SharedRecipeLimits.maxSubRecipes else { continue }
                var picked = block
                if isTheirs(.block(id)), var taken = other[id] {
                    // What never travels is this book's.
                    taken.notes = own[id]?.notes ?? ""
                    taken.parentRecipeID = own[id]?.parentRecipeID
                    picked = taken
                }
                chosen[id] = picked
                next.append(picked)
            }
            frontier = next
        }
        let graph = RecipeNestingGraph(recipes: [top] + chosen.values)
        return graph.makingOrder(below: top.id).compactMap { chosen[$0] }
    }

    /// The foods the lines point at: one of the person's own from one copy or the other; the catalog's and the recipes'
    /// stand-ins as the first copy has them, since their numbers move without anyone's doing.
    private static func foods(usedBy recipes: [RecipeDefinition], mine: [FoodItem], theirs: [FoodItem],
                              isTheirs: (HouseholdPartKey) -> Bool) -> [FoodItem] {
        let own = Dictionary(mine.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let other = Dictionary(theirs.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let used = Set(recipes.flatMap { $0.ingredients.map(\.foodItemId) }).sorted { $0.uuidString < $1.uuidString }
        // R2: bounded by the lines of one recipe and of those inside it.
        return used.compactMap { id in
            guard let food = own[id] ?? other[id] else { return nil }
            guard !food.source.isBundledReference, !food.isRecipeFood, isTheirs(.food(id)), var taken = other[id] else { return food }
            // What never travels is this book's: when its label was last looked at, and what was searched for.
            if let mine = own[id] {
                taken.lastVerified = mine.lastVerified
                taken.tags = mine.tags
                taken.sourceURL = mine.ownLink(whereSameAs: taken)
            }
            return taken
        }
    }
}

nonisolated extension HouseholdPartKey {
    /// Whether every recipe has this part, so that having none is something it says.
    var isOfEveryRecipe: Bool { Self.ofEveryRecipe.contains(self) }
}

nonisolated extension HouseholdRecipeContent {
    /// This content with a recipe in parts as the app's parts migration leaves it: the recipe and the recipes inside it, with
    /// the same ids on every device. What is compared and what goes up is always in this form.
    func inOnePiece() -> HouseholdRecipeContent {
        guard recipe.components != nil || blocks.contains(where: { $0.components != nil }) else { return self }
        var out = self
        let split = RecipePartsMigration.split(recipe)
        out.recipe = split.parent
        let pieces = blocks.map(RecipePartsMigration.split)
        out.blocks = pieces.flatMap { $0.parts + [$0.parent] } + split.parts
        return out.replacing(recipes: [:], foods: [:])
    }
}
