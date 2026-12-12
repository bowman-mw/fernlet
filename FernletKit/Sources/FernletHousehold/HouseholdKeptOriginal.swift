// HouseholdKeptOriginal.swift
// FernletHousehold
//
// What a version remembers of the recipe it was made from (household step 2d; owner, 2026-12-11, spec section 16: "The
// card says what changed, in words; so a version keeps the original's lines as they were, not only their digest").
//
// With the lines kept, three things can be told apart: the original then, the original now, and the person's version.
// So the card can say "Cumin went from 1 tsp to 2 tsp", and "Use it here too" takes what the original changed and leaves
// what the person changed themself. All of it is values: the sentences are the screens'.

import FernletCrypto
import FernletDomainModel
import Foundation

/// One ingredient line of the original, as it was.
public nonisolated struct HouseholdKeptLine: Codable, Equatable, Sendable {
    /// The food's name, or the whole line of a web recipe nobody read into amounts.
    public var name: String
    /// The amount as the recipe states it; `nil` for a line of words.
    public var quantity: Double?
    /// Its unit: a `RecipeUnit` token, or a portion word ("medium").
    public var unit: String?
    /// The food's own numbers, shortened: how a corrected food is told from the same one.
    var food: String?

    /// Short names: they are inside signed rows.
    private enum CodingKeys: String, CodingKey {
        case name = "n", quantity = "q", unit = "u", food = "f"
    }

    /// A line as an editor holds it, to compare with a kept one.
    public init(name: String, quantity: Double? = nil, unit: String? = nil) {
        self.init(name: name, quantity: quantity, unit: unit, food: nil)
    }

    init(name: String, quantity: Double?, unit: String?, food: String?) {
        self.name = name
        self.quantity = quantity
        self.unit = unit
        self.food = food
    }

    /// What makes two lines the same ingredient: the words, whatever the case.
    var sameAs: String { name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased().precomposedStringWithCanonicalMapping }

    /// Whether the amounts are the same.
    func hasSameAmount(as other: HouseholdKeptLine) -> Bool {
        guard let quantity, let theirs = other.quantity else { return quantity == nil && other.quantity == nil }
        return abs(quantity - theirs) < 0.005 && unit == other.unit
    }
}

/// The original's text as it was when a version was made from it, or last looked at. Bounded like any recipe.
public nonisolated struct HouseholdKeptOriginal: Codable, Equatable, Sendable {
    /// The recipe's name.
    public var name: String
    /// Its servings.
    public var servings: Int
    /// Its lines, in order.
    public var lines: [HouseholdKeptLine]
    /// Its steps, shortened to a digest: that they changed is said, not how.
    var steps: String
    /// What it makes, the same way.
    var makes: String

    /// Short names: they are inside signed rows.
    private enum CodingKeys: String, CodingKey {
        case name = "n", servings = "s", lines = "l", steps = "t", makes = "m"
    }

    /// Keeps what `content` says.
    public init(_ content: HouseholdRecipeContent) {
        name = String(content.recipe.name.prefix(SharedRecipeLimits.maxNameCharacters))
        servings = content.recipe.servings
        lines = Self.lines(of: content)
        steps = Self.digest((content.recipe.steps ?? []).map { Data($0.text.utf8) })
        makes = Self.digest(content.recipe.makes.map { [Data("\($0.quantity)".utf8), Data($0.unit.utf8)] } ?? [])
    }

    /// The lines of a recipe as they are kept: what a person reads ("1 tsp", "2 medium"), not the grams behind it.
    static func lines(of content: HouseholdRecipeContent) -> [HouseholdKeptLine] {
        let recipe = content.recipe
        if recipe.ingredients.isEmpty, let page = recipe.webImport {
            return page.ingredientLines.prefix(SharedRecipeLimits.maxIngredients).map {
                HouseholdKeptLine(name: String($0.prefix(SharedRecipeLimits.maxIngredientLineCharacters)))
            }
        }
        return recipe.ingredients.prefix(SharedRecipeLimits.maxIngredients).map { line in
            let food = content.food(line.foodItemId)
            var quantity = line.quantity, unit = RecipeUnit.normalized(line.unit)?.rawValue ?? line.unit
            if let measure = line.householdMeasure, measure.isValid {
                quantity = line.quantity / measure.gramsPerUnit
                unit = measure.label
            }
            return HouseholdKeptLine(
                name: String((food?.name ?? "").prefix(SharedRecipeLimits.maxIngredientNameCharacters)),
                quantity: (quantity * 1_000).rounded() / 1_000, unit: String(unit.prefix(SharedRecipeLimits.maxUnitCharacters)),
                food: food.flatMap(numbers))
        }
    }

    /// The digest of a food's numbers, for the foods whose numbers are somebody's.
    private static func numbers(_ food: FoodItem) -> String? {
        guard !food.source.isBundledReference, !food.isRecipeFood else { return nil }
        let macros = food.macros
        return digest([Data("\(food.servingSize)|\(food.servingUnit)|\(macros.protein)|\(macros.carbs)|\(macros.fat)|\(macros.alcohol)".utf8)])
    }

    private static func digest(_ parts: [Data]) -> String {
        HouseholdHex.string(HouseholdDigest.full(FernletCryptoPurpose.Hash.householdRecipeV1, [Data([0x07])] + parts).prefix(8))
    }
}

extension HouseholdKeptOriginal {
    /// What each of `lines`, a version being edited, is beside this ("Was kidney beans", "New in yours").
    public func marks(_ lines: [HouseholdKeptLine]) -> [HouseholdVersionLineMark] {
        HouseholdOriginalComparison.marks(lines, beside: self)
    }
}

// MARK: - What changed

/// One thing the original changed since the version was made from it or last looked at.
public nonisolated struct HouseholdOriginalChange: Equatable, Sendable {
    /// What changed.
    public enum Kind: Equatable, Sendable {
        /// A line that was not there.
        case added(HouseholdKeptLine)
        /// A line that is gone.
        case removed(HouseholdKeptLine)
        /// Another amount of the same thing.
        case amount(was: HouseholdKeptLine, now: HouseholdKeptLine)
        /// The same line with corrected numbers behind it.
        case numbers(HouseholdKeptLine)
        /// The steps.
        case steps
        /// The recipe's name.
        case name(was: String, now: String)
        /// Its servings.
        case servings(was: Int, now: Int)
        /// What the whole recipe makes.
        case makes
    }

    /// What changed.
    public let kind: Kind
    /// Whether "Use it here too" brings it into the version. `false` where the person changed that very thing
    /// themself: theirs stays.
    public let comesAlong: Bool
    /// For a line the person replaced: what the version has in its place ("You use black beans, so yours stays").
    public let yours: String?

    /// Makes one from its parts.
    public init(kind: Kind, comesAlong: Bool, yours: String? = nil) {
        self.kind = kind
        self.comesAlong = comesAlong
        self.yours = yours
    }
}

/// What a line of a version is, beside the original's ("Was kidney beans", "New in yours").
public nonisolated enum HouseholdVersionLineMark: Equatable, Sendable {
    /// As in the original.
    case same
    /// The same thing in another amount.
    case amount(was: HouseholdKeptLine)
    /// In the place of another ingredient.
    case insteadOf(String)
    /// Not in the original.
    case new
}

/// Compares an original then, the original now, and a version. Pure.
nonisolated struct HouseholdOriginalComparison {
    let kept: HouseholdKeptOriginal
    let now: HouseholdKeptOriginal
    let yours: HouseholdKeptOriginal

    /// The place of the line `line` names among `lines`: by its words; of two lines with the same words, by which of
    /// them it is.
    static func pairs(_ from: [HouseholdKeptLine], _ to: [HouseholdKeptLine]) -> [Int: Int] {
        var free: [String: [Int]] = [:]
        for (index, line) in to.enumerated() { free[line.sameAs, default: []].append(index) }
        var out: [Int: Int] = [:]
        for (index, line) in from.enumerated() {
            guard var places = free[line.sameAs], !places.isEmpty else { continue }
            out[index] = places.removeFirst()
            free[line.sameAs] = places
        }
        return out
    }

    /// What the original changed, in its own order, lines first.
    var changes: [HouseholdOriginalChange] {
        let moved = Self.pairs(kept.lines, now.lines), mine = Self.pairs(kept.lines, yours.lines)
        var out: [HouseholdOriginalChange] = []
        for (index, was) in kept.lines.enumerated() {
            guard let place = moved[index] else {
                let isUntouched = mine[index].map { yours.lines[$0].hasSameAmount(as: was) } ?? false
                out.append(HouseholdOriginalChange(kind: .removed(was), comesAlong: isUntouched, yours: inPlace(of: index, mine)))
                continue
            }
            let line = now.lines[place]
            let held = mine[index].map { yours.lines[$0] }
            if !line.hasSameAmount(as: was) {
                out.append(HouseholdOriginalChange(kind: .amount(was: was, now: line), comesAlong: held?.hasSameAmount(as: was) ?? false,
                                                   yours: inPlace(of: index, mine)))
            } else if line.food != was.food {
                out.append(HouseholdOriginalChange(kind: .numbers(line), comesAlong: held != nil && held?.food == was.food,
                                                   yours: inPlace(of: index, mine)))
            }
        }
        let known = Set(moved.values), have = Set(yours.lines.map(\.sameAs))
        for (index, line) in now.lines.enumerated() where !known.contains(index) {
            out.append(HouseholdOriginalChange(kind: .added(line), comesAlong: !have.contains(line.sameAs), yours: nil))
        }
        return out + wholeChanges
    }

    private var wholeChanges: [HouseholdOriginalChange] {
        var out: [HouseholdOriginalChange] = []
        func add(_ kind: HouseholdOriginalChange.Kind, _ comesAlong: Bool) {
            out.append(HouseholdOriginalChange(kind: kind, comesAlong: comesAlong, yours: nil))
        }
        if now.steps != kept.steps { add(.steps, yours.steps == kept.steps) }
        if now.name != kept.name { add(.name(was: kept.name, now: now.name), yours.name == kept.name) }
        if now.servings != kept.servings { add(.servings(was: kept.servings, now: now.servings), yours.servings == kept.servings) }
        if now.makes != kept.makes { add(.makes, yours.makes == kept.makes) }
        return out
    }

    /// What the version has where the original's line `index` was, when the person put something else there.
    private func inPlace(of index: Int, _ mine: [Int: Int]) -> String? {
        guard mine[index] == nil, yours.lines.indices.contains(index) else { return nil }
        let line = yours.lines[index]
        return kept.lines.contains { $0.sameAs == line.sameAs } ? nil : line.name
    }

    /// What each line of the version is, beside the original it was made from.
    static func marks(_ lines: [HouseholdKeptLine], beside kept: HouseholdKeptOriginal) -> [HouseholdVersionLineMark] {
        let back = pairs(lines, kept.lines), taken = Set(back.values)
        return lines.enumerated().map { index, line in
            if let place = back[index] {
                return line.hasSameAmount(as: kept.lines[place]) ? .same : .amount(was: kept.lines[place])
            }
            guard kept.lines.indices.contains(index), !taken.contains(index) else { return .new }
            return .insteadOf(kept.lines[index].name)
        }
    }
}

// MARK: - Use it here too

extension HouseholdOriginalComparison {
    /// `version` with what the original changed brought in, and everything the person changed themself left as it is.
    /// `original` is the original now. The lines that come along bring the original's foods, under its ids: whoever
    /// writes the result gives them ids of the person's own.
    static func merged(_ original: HouseholdRecipeContent, into version: HouseholdRecipeContent,
                       kept: HouseholdKeptOriginal) -> HouseholdRecipeContent {
        let now = HouseholdKeptOriginal(original), yours = HouseholdKeptOriginal(version)
        let comparison = HouseholdOriginalComparison(kept: kept, now: now, yours: yours)
        let moved = pairs(kept.lines, now.lines), mine = pairs(kept.lines, yours.lines)
        var replaced: [Int: Int] = [:], removed: Set<Int> = [], added: [Int] = []
        for change in comparison.changes where change.comesAlong {
            switch change.kind {
            case .removed(let was), .amount(let was, _), .numbers(let was):
                // The line of the original then that this is about, and where the person's is.
                guard let index = kept.lines.indices.first(where: {
                    kept.lines[$0].sameAs == was.sameAs && mine[$0] != nil && replaced[mine[$0] ?? -1] == nil && !removed.contains(mine[$0] ?? -1)
                }), let place = mine[index] else { continue }
                if let theirs = moved[index] { replaced[place] = theirs } else { removed.insert(place) }
            case .added(let line):
                if let index = now.lines.indices.first(where: { now.lines[$0] == line && !moved.values.contains($0) && !added.contains($0) }) {
                    added.append(index)
                }
            case .steps, .name, .servings, .makes: continue
            }
        }
        var out = version
        let lines = version.recipe.ingredients
        out.recipe.ingredients = lines.enumerated().compactMap { index, line in
            if removed.contains(index) { return nil }
            guard let theirs = replaced[index], original.recipe.ingredients.indices.contains(theirs) else { return line }
            var line = original.recipe.ingredients[theirs]
            line.id = lines[index].id
            return line
        } + added.filter { original.recipe.ingredients.indices.contains($0) }.map { original.recipe.ingredients[$0] }
        takeWhole(comparison, from: original, into: &out)
        let wanted = Set(out.recipe.ingredients.map(\.foodItemId)), blocksHeld = Set(out.blocks.map(\.id))
        // A recipe that came along brings the ones it uses: the original lists them deepest first.
        let brought = original.blocks.contains { wanted.contains($0.id) } ? original.blocks.filter { !blocksHeld.contains($0.id) } : []
        out.blocks = brought + out.blocks
        let used = out.usedIDs, held = Set(out.foods.map(\.id))
        out.foods += original.foods.filter { used.contains($0.id) && !held.contains($0.id) }
        return out
    }

    private static func takeWhole(_ comparison: HouseholdOriginalComparison, from original: HouseholdRecipeContent,
                                  into out: inout HouseholdRecipeContent) {
        for change in comparison.changes where change.comesAlong {
            switch change.kind {
            case .steps: out.recipe.steps = original.recipe.steps
            case .name: out.recipe.name = original.recipe.name
            case .servings: out.recipe.servings = original.recipe.servings
            case .makes: out.recipe.makes = original.recipe.makes
            case .added, .removed, .amount, .numbers: continue
            }
        }
    }
}
