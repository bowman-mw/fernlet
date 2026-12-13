// HouseholdFoodDraft.swift
// Fernlet
//
// What the editor of a product or food holds while it is open (household step 2e): the name, the serving and the grams in
// one serving, for editing one's own and for "The label looks different" or "My version" of somebody else's. Nothing is
// saved until the person says so (`HouseholdFoodActions.save` and `saveVersion`).

import AppServices
import FernletDomainModel
import FernletHousehold
import Foundation

/// The editor's contents, made from the food it opened with.
struct HouseholdFoodDraft: Equatable {
    /// Its name.
    var name: String
    /// The serving in words: "50 g", "2 tbsp", "2 cookies (30 g)".
    var serving: String
    /// Grams of protein in one serving.
    var protein: Double
    /// Grams of carbohydrate in one serving.
    var carbs: Double
    /// Grams of fat in one serving.
    var fat: Double
    /// The food the editor opened with.
    let start: FoodItem
    /// The vitamins and the rest, when a label was scanned here; `nil` keeps the food's.
    private var scanned: Micronutrients?
    /// How ``serving`` read when the editor opened: left like that, the serving stays what it was to the letter.
    private let servingAtStart: String

    /// Opens with `food`.
    init(_ food: FoodItem) {
        start = food
        name = food.name
        servingAtStart = Self.servingWords(of: food)
        serving = servingAtStart
        let grams = food.exactMacros
        (protein, carbs, fat) = (grams.protein, grams.carbs, grams.fat)
    }

    /// Takes the numbers of a label scanned from the editor. What the label did not say stays as it was.
    mutating func take(_ label: NutritionLabelResult) {
        if let read = label.protein { protein = Double(read) }
        if let read = label.carbs { carbs = Double(read) }
        if let read = label.fat { fat = Double(read) }
        if let read = label.servingSize, !read.isEmpty { serving = read }
        let micros = label.micronutrients()
        if micros.hasAnyValue { scanned = micros }
    }

    /// The food as it would be saved, under the id it opened with; `nil` while it has no name, or its serving can't be read
    /// as an amount where the food counts in one (a recipe adds up by it).
    var food: FoodItem? {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, let measured = servingSaid, [protein, carbs, fat].allSatisfy({ $0.isFinite && $0 >= 0 }) else { return nil }
        let grams = PreciseMacros(protein: protein, carbs: carbs, fat: fat)
        var out = FoodItem(
            id: start.id, name: name, brandSource: start.brandSource, servingSize: measured.size, servingUnit: measured.unit,
            macros: start.macros.replacingGrams(protein: grams.rounded.protein, carbs: grams.rounded.carbs, fat: grams.rounded.fat),
            micronutrients: scanned ?? start.micronutrients, category: start.category, source: start.source, dataType: start.dataType,
            sourceURL: start.sourceURL, servingDescription: measured.words, verificationPolicyDays: start.verificationPolicyDays,
            lastVerified: start.lastVerified, tags: start.tags, portions: start.portions, barcode: start.barcode, preciseMacros: grams)
        // Numbers the person corrected are theirs: the Open Food Facts credit goes, as when a label is scanned over them.
        if start.source == .openFoodFacts, !out.hasSameNumbers(as: start) || scanned != nil { out.source = .manual }
        return out
    }

    /// Whether what is typed as the serving can't be read as an amount, where the food counts in one: the editor says how to
    /// write it, since Save waits for it.
    var servingIsNoAmount: Bool { servingSaid == nil }

    /// The serving as it would be saved.
    private var servingSaid: (size: Double, unit: String, words: String?)? {
        let words = serving.trimmingCharacters(in: .whitespacesAndNewlines)
        if words == servingAtStart { return (start.servingSize, start.servingUnit, start.servingDescription) }
        guard !words.isEmpty else { return nil }
        // One serving in the label's own words.
        if Self.countsServings(start) { return (1, RecipeUnit.serving.rawValue, words) }
        guard let cut = words.firstIndex(where: \.isLetter),
              let size = AmountNumber.parse(String(words[..<cut])), size > 0,
              let unit = RecipeUnit.normalized(String(words[cut...])) else { return nil }
        return (size, unit.rawValue, nil)
    }

    /// Whether a food is counted by the serving, whose size only its label's words say.
    private static func countsServings(_ food: FoodItem) -> Bool {
        food.servingSize == 1 && (RecipeUnit.normalized(food.servingUnit) ?? .serving) == .serving
    }

    /// The serving in words, as the editor opens with it.
    private static func servingWords(of food: FoodItem) -> String {
        if let words = food.servingDescription?.trimmingCharacters(in: .whitespacesAndNewlines), !words.isEmpty { return words }
        guard !countsServings(food) else { return "" }
        let unit = RecipeUnit.normalized(food.servingUnit)
        return unit.map { AmountText.measure(food.servingSize, unit: $0) } ?? "\(AmountNumber.display(food.servingSize)) \(food.servingUnit)"
    }
}

/// What the editor opens with for a version of somebody else's food.
struct HouseholdFoodVersionDraft: Identifiable {
    /// Which food it is a version of: one editor at a time.
    var id: HouseholdFoodKey { original }
    /// Somebody else's, that the person started from.
    let original: HouseholdFoodKey
    /// Whose and what it is called ("From Rae's Oat crunch cereal"); `nil` when it went meanwhile.
    let source: HouseholdFoodEntry?
    /// The link the saved version gets: the first one as it was when the editor opened.
    let link: HouseholdFoodLink
    /// The editor's contents. Its name is empty where Fernlet hides the original's.
    var draft: HouseholdFoodDraft
}
