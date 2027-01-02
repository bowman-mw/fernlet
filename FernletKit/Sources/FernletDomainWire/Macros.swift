// Macros.swift
// FernletDomainWire
//
// Whole grams of protein, carbohydrate and fat, as stored and as a shared recipe's line carries them.
// The scaling, adding and per-serving members stay in FernletDomainModel (NutritionModels.swift).

import Foundation

/// Protein/carb/fat grams, plus the alcohol grams a drink carries and the fibre inside the
/// carbohydrate; `calories` derives via the 4/4/9 kcal-per-gram rule, with 7 kcal per gram of alcohol
/// and 2 (not 4) per gram of that fibre.
///
/// ``alcohol`` is the fourth energy-bearing number (the owner's decision, 2026-11-30): calories used to
/// count protein, carbohydrate and fat alone, so table wine showed 12 kcal per 100 g where USDA
/// publishes 83 and vodka showed 0. It is carried so ``calories`` is right, and is never shown as a
/// line of its own, has no target and is never spoken about. Only bundled catalog drinks set it today
/// (`BundledAlcohol` in FoodCatalog); a typed, scanned or imported food has none.
///
/// ``fiber`` is the fibre that ``carbs`` already includes (the owner's decision, 2026-12-04): a gram
/// of it counts 2 kcal and not the 4 of other carbohydrate, so cocoa is 364 kcal per 100 g and not 438.
/// It is there only to make ``calories`` right. The fibre a screen shows and the fibre target read
/// ``Micronutrients/fiber``, and ``carbs`` stays the whole carbohydrate. A ``FoodItem`` sets it from
/// the fibre its row states; a European label, which leaves fibre out of the carbohydrate, sets none
/// (``fiberInsideCarbs(stated:of:statedCalories:)``).
///
/// Anything that builds one `Macros` out of another must carry ``alcohol`` and ``fiber`` across: use
/// ``scaled(by:)``, ``adding(_:)``, ``dividedPerServing(by:)`` or ``replacingGrams(protein:carbs:fat:)``
/// rather than rebuilding from the three gram fields, which silently drops both.
///
/// **Storage.** ``alcohol`` and ``fiber`` are additive optional keys, written only when not zero: every
/// value without them encodes byte for byte as it did before the fields existed, and a build that
/// predates one reads the three grams it always read (re-saving there drops the key, which falls back
/// to the old 4/4/9 figure and corrupts nothing). **An absent `fiber` means "counted at 4"**: that is
/// what keeps every meal logged before the rule at the calories it was logged with, though its
/// micronutrients state fibre. Never fill it in for a stored meal.
///
/// ``goodProteinThreshold`` is the single source of truth for the per-serving protein level that
/// rates a meal `.good` rather than `.ok` (WI-Q) — referenced by MealBuilder, the correction and
/// review paths, DiaryStore, and FoodView.
public nonisolated struct Macros: Codable, Equatable, Sendable {
    public var protein: Int
    public var carbs: Int
    public var fat: Int
    /// Grams of alcohol (ethanol); 0 for everything that is not an alcoholic drink or made with one.
    public var alcohol: Int
    /// Whole grams of fibre inside ``carbs``, counted at ``kcalPerGramFiber``; 0 when none is stated.
    /// Never more than ``carbs`` once it has been through an initializer.
    public var fiber: Int

    /// Kilocalories per gram of fibre: the factor Regulation (EU) No 1169/2011, Annex XIV, gives it
    /// (2 kcal, 8 kJ), which FAO/WHO also recommends. Other carbohydrate counts 4.
    public static let kcalPerGramFiber = 2

    /// Kilocalories per gram of alcohol: the general factor (USDA and Health Canada publish 6.93 to
    /// 7.07 by drink; measured 2026-11-30, 4/4/9 plus 7 per gram lands within 1 % of the published
    /// energy at the median of the bundled drinks).
    public static let kcalPerGramAlcohol = 7

    /// Persisted keys. Frozen tokens: every build reads the first three; `alcohol` and `fiber` are read
    /// by every build that counts them.
    private enum CodingKeys: String, CodingKey {
        case protein, carbs, fat, alcohol, fiber
    }

    /// Per-serving protein (grams) at or above which a meal is rated `.good` rather than `.ok`. The
    /// single source of truth for this threshold — referenced by MealBuilder, the facade's meal
    /// correction/review paths, DiaryStore, and FoodView (WI-Q, Docs/Security-Hardening-Plan-2026-06-27.md).
    public static let goodProteinThreshold = 25

    public init(protein: Int, carbs: Int, fat: Int, alcohol: Int = 0, fiber: Int = 0) {
        self.protein = protein
        self.carbs = carbs
        self.fat = fat
        self.alcohol = Self.boundedAlcohol(alcohol)
        self.fiber = Self.boundedFiber(fiber, carbs: carbs)
    }

    /// Fibre grams as stored: never negative, and never more than the carbohydrate they are part of, so
    /// a row whose carbohydrate is missing (0 g beside 4 g of fibre) never takes calories off another.
    private static func boundedFiber(_ grams: Int, carbs: Int) -> Int {
        min(max(grams, 0), max(carbs, 0))
    }

    /// Alcohol grams as stored: never negative (it can never subtract calories) and never past the
    /// range every other macro conversion clamps to, so ``calories`` cannot trap on it.
    private static func boundedAlcohol(_ grams: Int) -> Int {
        min(max(grams, 0), Int(Int32.max))
    }

    /// Reads the three grams as every build has, and ``alcohol`` and ``fiber`` when there. Absent means 0,
    /// and so does a value this build cannot read as whole grams (a later build's, or foreign bytes):
    /// the meal or food still loads, at the figure it had before the field existed.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        protein = try container.decode(Int.self, forKey: .protein)
        carbs = try container.decode(Int.self, forKey: .carbs)
        fat = try container.decode(Int.self, forKey: .fat)
        let stored = (try? container.decodeIfPresent(Int.self, forKey: .alcohol)) ?? nil
        alcohol = Self.boundedAlcohol(stored ?? 0)
        let storedFiber = (try? container.decodeIfPresent(Int.self, forKey: .fiber)) ?? nil
        fiber = Self.boundedFiber(storedFiber ?? 0, carbs: carbs)
    }

    /// Writes the three grams, and ``alcohol`` and ``fiber`` only when not zero (the type's "Storage").
    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(protein, forKey: .protein)
        try container.encode(carbs, forKey: .carbs)
        try container.encode(fat, forKey: .fat)
        if alcohol != 0 { try container.encode(alcohol, forKey: .alcohol) }
        if fiber != 0 { try container.encode(fiber, forKey: .fiber) }
    }

    /// Derived kilocalories, by ``kilocalories(protein:carbs:fat:alcohol:fiber:)``. `Meal.calories`,
    /// `FoodItem.calories`, `MacroTotals.calories`, and the app-target call sites all route through here.
    public var calories: Int {
        Self.clampedInt(Self.kilocalories(protein: Double(protein), carbs: Double(carbs), fat: Double(fat),
                                          alcohol: Double(alcohol), fiber: Double(fiber)))
    }

    /// THE formula for what was eaten: 4 per gram of protein and of carbohydrate, 9 per gram of fat,
    /// ``kcalPerGramAlcohol`` per gram of alcohol, and ``kcalPerGramFiber`` instead of 4 for each gram of
    /// `carbs` that is `fiber`. ``calories`` and ``PreciseMacros/calories`` are its two readers.
    ///
    /// (Targets keep their own three-term arithmetic: a target has no alcohol, and nobody knows
    /// beforehand how much of its carbohydrate will be fibre. The label check asks whether a label adds
    /// up by the rules labels follow, `NutritionPlausibility.energyTargets(for:)`.)
    public static func kilocalories(protein: Double, carbs: Double, fat: Double, alcohol: Double, fiber: Double) -> Double {
        let fiberInCarbs = min(max(fiber, 0), max(carbs, 0))
        return protein * 4 + (carbs - fiberInCarbs) * 4 + fiberInCarbs * Double(kcalPerGramFiber)
            + fat * 9 + alcohol * Double(kcalPerGramAlcohol)
    }

    /// The fibre of a record that does not say whether its carbohydrate includes it, as ``fiber``: a US
    /// panel's does, a European one's does not (Regulation (EU) No 1169/2011, Annex I). An Open Food
    /// Facts product and a web page are such records.
    ///
    /// The record's own calories tell: a European label adds 2 kcal per gram of fibre to the 4/4/9 of its
    /// grams, a US one adds nothing or takes some off. So the fibre is inside up to halfway between the
    /// two, and outside above it. Outside, or with no stated calories to tell by, it is 0: the grams count
    /// as they always have, and nothing is taken off a carbohydrate figure that never held the fibre.
    public static func fiberInsideCarbs(stated: Double?, of macros: Macros, statedCalories: Double?) -> Int {
        guard let stated, stated.isFinite, stated > 0, let statedCalories, statedCalories.isFinite else { return 0 }
        let general = kilocalories(protein: Double(macros.protein), carbs: Double(macros.carbs), fat: Double(macros.fat),
                                   alcohol: Double(macros.alcohol), fiber: 0)
        guard statedCalories <= general + stated * Double(kcalPerGramFiber) / 2 else { return 0 }
        return boundedFiber(clampedInt(stated), carbs: macros.carbs)
    }
}

extension Macros {
    /// True when the three gram fields equal `other`'s, whatever either carries as ``alcohol`` or ``fiber``: the
    /// comparison an editor that shows only those three makes to tell whether its fields were changed.
    public func hasSameGrams(as other: Macros) -> Bool {
        protein == other.protein && carbs == other.carbs && fat == other.fat
    }

    /// A total-conversion from `Double` to `Int`: non-finite becomes 0 and the magnitude is clamped
    /// well inside `Int`'s range, so no macro arithmetic can trap.
    public static func clampedInt(_ value: Double) -> Int {
        guard value.isFinite else { return 0 }
        return Int(min(max(value, 0), Double(Int32.max)).rounded())
    }
}
