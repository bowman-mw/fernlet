// RecipeLinkPlan.swift
// AIProviders
//
// A recipe in several pictures (owner picks 2026-11-30, build spec lane 2): the recipes a
// ``RecipePartsReading`` makes, in the order they are saved. Sub-recipes come first, a sub-recipe
// another one uses before its user, and the dish last, so each recipe exists before a row is bound to
// it. Every part that is not its own recipe is merged into the one dish, ingredients and steps in
// picture order.
//
// Each sub-recipe carries a proposed "Makes" amount (owner pick 5A), which the editor shows marked to
// check: the amount the part states for itself ("Makes about 1 litre"), else the sum of its own
// ingredients measured the same way (volume or mass) as the line that uses it, in the sub-recipe's OWN
// unit: the unit those ingredients are written in, and where they differ the one that carries most of
// the sum. A chilli oil made from 250 ml of oil makes "250 ml" whether the dish takes "2 tbsp" of it
// or "30 ml", and the dish's row is the same share either way. The sum is rounded to a figure a person
// would write (`RecipeUnit.tidyAmount`). When the using recipe takes about all of that sum (90 % or
// more) it takes the whole batch and Makes is the amount it uses, as its line states it. A sub-recipe
// with nothing to sum has no Makes and is used whole.
//
// The plan is a pure function of the reading and is valid whatever the person edited. A link is
// honoured only when it is on, its line is in a part that is kept, and it points at another part that
// is its own recipe; a link that would close a loop, or nest recipes deeper than
// `RecipeNestingLimits.maxDepth`, is passed over and its line stays an ordinary line. A sub-recipe no
// honoured line uses gets a whole-batch row at the end of the dish. When every part was switched to
// its own recipe, the last one is the dish, so there is always exactly one.

import Foundation
import FernletDomainModel

/// One row of a planned recipe that is another planned recipe: the app binds it to the saved
/// sub-recipe instead of searching the food catalog.
public nonisolated struct PlannedRecipeUse: Equatable, Sendable {
    /// The row: an index into the using recipe's `draft.ingredients`.
    public var ingredientIndex: Int
    /// The sub-recipe the row uses (``PlannedRecipe/id``).
    public var recipeID: Int
    /// The reading's line the row came from, or nil for the whole-batch row the plan adds for a
    /// sub-recipe that no line uses.
    public var lineID: Int?
    /// How much of the sub-recipe the row uses, in the unit of its proposed ``PlannedRecipe/makes``
    /// ("2 tbsp" of a recipe that makes 250 ml is 29.5736 ml); nil when the row uses the whole batch.
    public var amount: RecipeYield?
    /// Whether the link behind the row was a plain match (``RecipePartLink/isSure``).
    public var isSure: Bool

    public init(ingredientIndex: Int, recipeID: Int, lineID: Int?, amount: RecipeYield? = nil, isSure: Bool = true) {
        self.ingredientIndex = ingredientIndex
        self.recipeID = recipeID
        self.lineID = lineID
        self.amount = amount
        self.isSure = isSure
    }

    /// Whether the row uses the whole batch.
    public var usesWholeBatch: Bool { amount == nil }

    /// The servings of the sub-recipe this row uses, the number a recipe line is saved in: the whole
    /// batch (`servings`) when there is no amount or no usable Makes, else `servings × used ÷ makes`.
    /// Pass the saved sub-recipe's servings and the Makes the person confirmed in the editor.
    public func servings(ofBatchServings servings: Int, makes: RecipeYield?) -> Double {
        let whole = Double(max(servings, 1))
        guard let amount = amount?.validated, let makes = makes?.validated,
              let from = amount.recipeUnit, let to = makes.recipeUnit,
              let used = RecipeMakesProposer.converted(amount.quantity, from: from, to: to) else { return whole }
        return whole * used / makes.quantity
    }
}

/// One recipe the plan makes: a sub-recipe or the dish.
public nonisolated struct PlannedRecipe: Identifiable, Equatable, Sendable {
    /// The part's id for a sub-recipe; ``RecipeLinkPlan/dishID`` for the dish.
    public let id: Int
    /// Whether this is the dish: the last recipe of the plan.
    public var isDish: Bool
    /// What the recipe editor opens with: name (empty when the part has no title; the app names it),
    /// servings, ingredient lines, steps and notes. Bind its lines with
    /// ``PastedRecipeReader/rows(for:catalog:)``, then re-bind the rows in ``uses``.
    public var draft: PastedRecipeDraft
    /// The proposed "Makes" for a sub-recipe, to show marked to check; nil when there is none (and
    /// always for the dish).
    public var makes: RecipeYield?
    /// The rows of ``draft`` that are another planned recipe.
    public var uses: [PlannedRecipeUse]
    /// The parts merged into this recipe, in order.
    public var partIDs: [Int]
    /// The pictures those parts were read from, in order.
    public var pictureIndexes: [Int]

    public init(
        id: Int, isDish: Bool, draft: PastedRecipeDraft, makes: RecipeYield? = nil,
        uses: [PlannedRecipeUse] = [], partIDs: [Int] = [], pictureIndexes: [Int] = []
    ) {
        self.id = id
        self.isDish = isDish
        self.draft = draft
        self.makes = makes
        self.uses = uses
        self.partIDs = partIDs
        self.pictureIndexes = pictureIndexes
    }
}

/// The recipes a reading makes, in saving order. See the file header.
public nonisolated struct RecipeLinkPlan: Equatable, Sendable {
    /// The dish's ``PlannedRecipe/id``: never a part's id (those count up from zero).
    public static let dishID = -1

    /// Sub-recipes first (one that another uses before its user), the dish last. Empty when every
    /// part was left out.
    public var recipes: [PlannedRecipe]

    /// The plan for `reading` as it stands.
    public init(reading: RecipePartsReading) {
        recipes = RecipeLinkPlanner.recipes(for: reading)
    }

    /// The dish, or nil for an empty plan.
    public var dish: PlannedRecipe? { recipes.last { $0.isDish } }
    /// The sub-recipes, in saving order.
    public var subRecipes: [PlannedRecipe] { recipes.filter { !$0.isDish } }

    /// The planned recipe with `id`, or nil.
    public func recipe(_ id: Int) -> PlannedRecipe? {
        recipes.first { $0.id == id }
    }
}

/// Builds a ``RecipeLinkPlan``'s recipes. Internal: the plan's initializer is the entry point.
nonisolated enum RecipeLinkPlanner {
    /// Most parts planned (R2/R3): one per shared picture.
    static let maxParts = RecipePartsReader.maxBlocks

    /// A link the plan honours.
    struct Honoured: Equatable {
        let lineID: Int
        /// The recipe whose line it is: a sub-recipe's part id, or the dish.
        let user: Int
        /// The sub-recipe it uses.
        let target: Int
        let isSure: Bool
    }

    static func recipes(for reading: RecipePartsReading) -> [PlannedRecipe] {
        let kept = Array(reading.parts.filter { !$0.isLeftOut }.prefix(maxParts))
        guard !kept.isEmpty else { return [] }
        var subIDs = kept.filter { reading.role(of: $0.id) == .ownRecipe }.map(\.id)
        if subIDs.count == kept.count { subIDs.removeLast() }
        let subs = Set(subIDs)
        let honoured = honouredLinks(reading.links, parts: kept, subs: subs)
        let depthBelow = chainLengths(subIDs, honoured: honoured).below
        let ordered = kept.filter { subs.contains($0.id) }.enumerated().sorted { left, right in
            let (a, b) = (depthBelow[left.element.id] ?? 1, depthBelow[right.element.id] ?? 1)
            return a == b ? left.offset < right.offset : a < b
        }.map(\.element)

        var planned = ordered.map { subRecipe($0, honoured: honoured) }
        let used = Set(honoured.map(\.target))
        planned.append(dishRecipe(
            reading, parts: kept.filter { !subs.contains($0.id) }, honoured: honoured,
            unusedSubs: kept.filter { subs.contains($0.id) && !used.contains($0.id) }))
        // Every recipe of a translated reading says so in its review, and quotes the same words.
        for index in planned.indices { planned[index].draft.translation = reading.translation }
        return withMakes(planned, parts: kept)
    }

    // MARK: - Which links hold

    /// The links the plan honours, taken in reading order: on, from a kept line, to a sub-recipe that
    /// is not the line's own recipe, closing no loop and nesting no deeper than recipes may.
    static func honouredLinks(_ links: [RecipePartLink], parts: [RecipePart], subs: Set<Int>) -> [Honoured] {
        let byLine = Dictionary(links.map { ($0.lineID, $0) }, uniquingKeysWith: { first, _ in first })
        var honoured: [Honoured] = []
        for part in parts {
            let user = subs.contains(part.id) ? part.id : RecipeLinkPlan.dishID
            for line in part.lines.prefix(RecipeWebImporter.maxImportedIngredients) {
                guard let link = byLine[line.id], link.isOn, subs.contains(link.partID), link.partID != user else { continue }
                let candidate = Honoured(lineID: line.id, user: user, target: link.partID, isSure: link.isSure)
                if user == RecipeLinkPlan.dishID || nests(candidate, among: honoured, subs: subs) {
                    honoured.append(candidate)
                }
            }
        }
        return honoured
    }

    /// Whether one sub-recipe may use another given the links already honoured: no loop, and the
    /// longest chain through the new link, plus the dish above it, within `RecipeNestingLimits.maxDepth`.
    static func nests(_ candidate: Honoured, among honoured: [Honoured], subs: Set<Int>) -> Bool {
        guard !reaches(from: candidate.target, to: candidate.user, honoured: honoured) else { return false }
        let lengths = chainLengths(Array(subs), honoured: honoured)
        let above = lengths.above[candidate.user] ?? 1
        let below = lengths.below[candidate.target] ?? 1
        return above + below + 1 <= RecipeNestingLimits.maxDepth
    }

    /// Whether `start` already uses `goal`, directly or through other sub-recipes. A bounded walk over
    /// an explicit work list (R1/R2).
    static func reaches(from start: Int, to goal: Int, honoured: [Honoured]) -> Bool {
        var work = [start]
        var seen: Set<Int> = [start]
        var budget = maxParts * maxParts
        while let node = work.popLast(), budget > 0 {
            budget -= 1
            if node == goal { return true }
            for link in honoured where link.user == node && seen.insert(link.target).inserted {
                work.append(link.target)
            }
        }
        return false
    }

    /// For each sub-recipe, the longest chain of sub-recipes hanging below it and standing above it,
    /// itself counted. One relaxing pass per sub-recipe is enough for a loop-free graph (R2).
    static func chainLengths(_ subIDs: [Int], honoured: [Honoured]) -> (below: [Int: Int], above: [Int: Int]) {
        var below = Dictionary(subIDs.map { ($0, 1) }, uniquingKeysWith: { first, _ in first })
        var above = below
        let edges = honoured.filter { $0.user != RecipeLinkPlan.dishID }
        for _ in subIDs.prefix(maxParts) {
            for edge in edges {
                below[edge.user] = max(below[edge.user] ?? 1, (below[edge.target] ?? 1) + 1)
                above[edge.target] = max(above[edge.target] ?? 1, (above[edge.user] ?? 1) + 1)
            }
        }
        return (below, above)
    }

    // MARK: - The recipes

    /// A sub-recipe from its part.
    static func subRecipe(_ part: RecipePart, honoured: [Honoured]) -> PlannedRecipe {
        let lines = Array(part.lines.prefix(RecipeWebImporter.maxImportedIngredients))
        let uses = honoured.filter { $0.user == part.id }.compactMap { link -> PlannedRecipeUse? in
            guard let index = lines.firstIndex(where: { $0.id == link.lineID }) else { return nil }
            return PlannedRecipeUse(ingredientIndex: index, recipeID: link.target, lineID: link.lineID, isSure: link.isSure)
        }
        let draft = PastedRecipeDraft(
            name: part.title ?? "", servings: part.servings ?? 1, ingredients: lines.map(\.line),
            steps: Array(part.steps.prefix(RecipeWebImporter.maxImportedSteps)),
            reader: part.reader, notes: part.notes, wasShortened: part.wasShortened, helperMiss: part.helperMiss)
        return PlannedRecipe(
            id: part.id, isDish: false, draft: draft, uses: uses,
            partIDs: [part.id], pictureIndexes: part.pictureIndexes)
    }

    /// The dish: every part that is not a sub-recipe merged in order, then a whole-batch row for each
    /// sub-recipe no line uses.
    static func dishRecipe(
        _ reading: RecipePartsReading, parts: [RecipePart], honoured: [Honoured], unusedSubs: [RecipePart]
    ) -> PlannedRecipe {
        let byLine = Dictionary(
            honoured.filter { $0.user == RecipeLinkPlan.dishID }.map { ($0.lineID, $0) },
            uniquingKeysWith: { first, _ in first })
        let room = max(RecipeWebImporter.maxImportedIngredients - unusedSubs.count, 0)
        var ingredients: [PastedIngredientLine] = []
        var uses: [PlannedRecipeUse] = []
        for line in parts.flatMap(\.lines).prefix(room) {
            if let link = byLine[line.id] {
                uses.append(PlannedRecipeUse(
                    ingredientIndex: ingredients.count, recipeID: link.target, lineID: line.id, isSure: link.isSure))
            }
            ingredients.append(line.line)
        }
        for sub in unusedSubs.prefix(RecipeWebImporter.maxImportedIngredients) {
            uses.append(PlannedRecipeUse(ingredientIndex: ingredients.count, recipeID: sub.id, lineID: nil))
            let name = sub.title ?? ""
            ingredients.append(PastedIngredientLine(original: name, quantity: nil, unit: nil, food: name))
        }
        let steps = parts.flatMap(\.steps) + reading.dishSteps
        let notes = ([reading.dishNotes] + parts.map(\.notes)).filter { !$0.isEmpty }.joined(separator: "\n")
        let name = reading.dishTitle ?? parts.first { $0.title != nil }?.title ?? ""
        let servings = reading.dishServings ?? parts.first { $0.servings != nil }?.servings ?? 1
        let draft = PastedRecipeDraft(
            name: name, servings: servings, ingredients: ingredients,
            steps: Array(steps.prefix(RecipeWebImporter.maxImportedSteps)),
            reader: mergedReader(of: parts),
            notes: String(notes.prefix(PastedRecipeReader.maxNoteCharacters)),
            wasShortened: parts.contains(where: \.wasShortened),
            helperMiss: parts.lazy.compactMap(\.helperMiss).first)
        return PlannedRecipe(
            id: RecipeLinkPlan.dishID, isDish: true, draft: draft, uses: uses,
            partIDs: parts.map(\.id), pictureIndexes: parts.flatMap(\.pictureIndexes))
    }

    /// Who read the merged dish: the model when it read any part, the page's own data when that is
    /// where every part came from, else the line-by-line reader.
    static func mergedReader(of parts: [RecipePart]) -> PastedRecipeDraft.Reader {
        if parts.contains(where: { $0.reader == .model }) { return .model }
        return !parts.isEmpty && parts.allSatisfy { $0.reader == .pageData } ? .pageData : .lineByLine
    }

    // MARK: - Makes

    /// `planned` with each sub-recipe's proposed Makes and each using row's amount filled in.
    static func withMakes(_ planned: [PlannedRecipe], parts: [RecipePart]) -> [PlannedRecipe] {
        var proposals: [Int: RecipeMakesProposer.Proposal] = [:]
        for sub in planned where !sub.isDish {
            let users = planned.flatMap { recipe in
                recipe.uses.compactMap { use -> RecipeMakesProposer.UsingLine? in
                    guard use.recipeID == sub.id, let lineID = use.lineID,
                          recipe.draft.ingredients.indices.contains(use.ingredientIndex) else { return nil }
                    return RecipeMakesProposer.UsingLine(lineID: lineID, line: recipe.draft.ingredients[use.ingredientIndex])
                }
            }
            proposals[sub.id] = RecipeMakesProposer.proposal(
                stated: parts.first { $0.id == sub.id }?.statedMakes,
                ingredients: sub.draft.ingredients, users: users)
        }
        return planned.map { recipe in
            var filled = recipe
            filled.makes = proposals[recipe.id]?.makes
            filled.uses = recipe.uses.map { use in
                var use = use
                if let lineID = use.lineID { use.amount = proposals[use.recipeID]?.amounts[lineID] }
                return use
            }
            return filled
        }
    }
}

/// Proposes a sub-recipe's "Makes" amount and how much of it each using line takes (owner pick 5A).
/// See the file header for the rule.
nonisolated enum RecipeMakesProposer {
    /// A using recipe that takes at least this share of what a sub-recipe makes takes all of it.
    static let wholeBatchShare = 0.9

    /// One line that uses the sub-recipe.
    struct UsingLine: Equatable {
        let lineID: Int
        let line: PastedIngredientLine
    }

    /// What is proposed: the Makes amount, and each using line's amount in its unit. A line with no
    /// entry in `amounts` uses the whole batch.
    struct Proposal: Equatable {
        var makes: RecipeYield?
        var amounts: [Int: RecipeYield] = [:]
    }

    static func proposal(stated: RecipeYield?, ingredients: [PastedIngredientLine], users: [UsingLine]) -> Proposal {
        if let stated = stated?.validated, let unit = stated.recipeUnit {
            var amounts = usedAmounts(users, in: unit)
            if users.count == 1, total(amounts) >= wholeBatchShare * stated.quantity { amounts = [:] }
            return Proposal(makes: stated, amounts: amounts)
        }
        guard let lineUnit = users.lazy.compactMap({ measured($0.line)?.unit }).first,
              let own = ownMeasure(of: ingredients, like: lineUnit) else { return Proposal() }
        guard total(usedAmounts(users, in: own.unit)) >= wholeBatchShare * own.sum else {
            // Part of it: Makes is the sum, in the sub-recipe's own unit, and each line its share of that.
            guard let makes = RecipeYield(quantity: own.unit.tidyAmount(own.sum), unit: own.unit.rawValue).validated else {
                return Proposal()
            }
            return Proposal(makes: makes, amounts: usedAmounts(users, in: own.unit))
        }
        // About all of it: Makes is the amount the using lines state, in the first one's unit.
        var amounts = usedAmounts(users, in: lineUnit)
        guard let makes = RecipeYield(quantity: rounded(total(amounts)), unit: lineUnit.rawValue).validated else {
            return Proposal()
        }
        if users.count == 1 { amounts = [:] }
        return Proposal(makes: makes, amounts: amounts)
    }

    /// What the sub-recipe's own ingredients of `unit`'s kind (mass or volume) add up to, in the unit
    /// they are written in: where they are written in several, the one that carries the largest share
    /// of the sum, the first written winning a tie. Nil when there is nothing of that kind to sum.
    static func ownMeasure(of ingredients: [PastedIngredientLine], like unit: RecipeUnit) -> (unit: RecipeUnit, sum: Double)? {
        var shares: [(unit: RecipeUnit, base: Double)] = []
        for line in ingredients.prefix(RecipeWebImporter.maxImportedIngredients) {
            guard let amount = measured(line), amount.unit.dimension == unit.dimension,
                  let base = amount.unit.baseAmount(for: amount.quantity) else { continue }
            if let index = shares.firstIndex(where: { $0.unit == amount.unit }) {
                shares[index].base += base
            } else {
                shares.append((amount.unit, base))
            }
        }
        var largest: (unit: RecipeUnit, base: Double)?
        for share in shares where share.base > (largest?.base ?? 0) { largest = share }
        let whole = shares.reduce(0) { $0 + $1.base }
        guard let own = largest?.unit, let one = own.baseAmount(for: 1), one > 0, whole > 0 else { return nil }
        return (own, whole / one)
    }

    /// Each using line's amount in `unit`, for the lines that state a mass or volume of its kind.
    static func usedAmounts(_ users: [UsingLine], in unit: RecipeUnit) -> [Int: RecipeYield] {
        var amounts: [Int: RecipeYield] = [:]
        for user in users.prefix(RecipeWebImporter.maxImportedIngredients) {
            guard let amount = measured(user.line),
                  let same = converted(amount.quantity, from: amount.unit, to: unit),
                  let yield = RecipeYield(quantity: rounded(same, places: 4), unit: unit.rawValue).validated else { continue }
            amounts[user.lineID] = yield
        }
        return amounts
    }

    static func total(_ amounts: [Int: RecipeYield]) -> Double {
        amounts.values.reduce(0) { $0 + $1.quantity }
    }

    /// A line's amount when it is a mass or a volume.
    static func measured(_ line: PastedIngredientLine) -> (quantity: Double, unit: RecipeUnit)? {
        guard let quantity = line.quantity, quantity.isFinite, quantity > 0,
              let token = line.unit, let unit = RecipeUnit.normalized(token),
              unit.dimension == .mass || unit.dimension == .volume else { return nil }
        return (quantity, unit)
    }

    /// `quantity` of `source` in `destination`, through `RecipeUnit`'s own gram and millilitre factors;
    /// nil unless both are masses or both are volumes.
    static func converted(_ quantity: Double, from source: RecipeUnit, to destination: RecipeUnit) -> Double? {
        guard quantity.isFinite, quantity > 0, let dimension = source.dimension, dimension != .count,
              dimension == destination.dimension else { return nil }
        if source == destination { return quantity }
        guard let sourceOne = source.baseAmount(for: 1), let destinationOne = destination.baseAmount(for: 1),
              destinationOne > 0 else { return nil }
        return quantity * sourceOne / destinationOne
    }

    /// An amount to `places` decimal places: a sum of converted amounts is not shown to the thousandth,
    /// while a small amount in a large unit (5 ml of a litre) keeps the digits that carry it.
    static func rounded(_ quantity: Double, places: Int = 2) -> Double {
        let scale = pow(10, Double(min(max(places, 0), 6)))
        return (quantity * scale).rounded() / scale
    }
}
