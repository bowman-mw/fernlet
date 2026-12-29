//
//  WebProductAlcoholQuestion.swift
//  Fernlet
//
//  "Is this an alcoholic drink?" for a product imported from a web page (owner's decision
//  2026-12-01, Decision Desk II card ALC-1). The barcode naming screen asks it since PR #242; the
//  web import's review sheet (`FoodProductReviewSheet`) had no step at all, so a spirit page saved
//  its 0 g of protein, carbohydrate and fat and logged as nothing.
//

import Foundation
import FernletDomainModel

/// Whether "Confirm & save product" on a web-imported product asks "Is this an alcoholic drink?",
/// and how many grams of alcohol a "Yes, count the alcohol" stores.
///
/// The same rule as the barcode naming screen (``RememberProductSaveGate``): the question is asked
/// when the page's calories sit above what its protein, carbohydrate and fat add up to by an amount
/// alcohol would explain (`NutritionPlausibility.alcoholGramsExplainingEnergy`), and only the
/// person's "Yes" stores the grams. The grams are never shown. The answers are
/// "Yes, count the alcohol", "No, save as it is" (the product exactly as it was saved before the
/// question existed) and "Cancel".
///
/// Also the model tier's way past its macro-calorie check (``acceptsAsDrink(_:)``): a spirit per
/// 100 ml (231 kcal beside 0 g of each macro) failed that check and never reached the question.
enum WebProductAlcoholQuestion {
    /// The whole grams of alcohol a "Yes" would store for `product`, or nil when nothing is asked:
    /// no stated calories, a macro that is not a readable number, a product already carrying
    /// alcohol, calories that do not sit above the grams, or grams that would not fit in the
    /// serving its page states.
    static func proposedGrams(for product: ImportedFoodProduct) -> Int? {
        NutritionPlausibility.alcoholGramsExplainingEnergy(
            facts(for: product), servingMilliliters: servingMilliliters(in: product.servingSize)
        )
    }

    /// `product` with `grams` of alcohol counted in its macros (the person's "Yes"), or unchanged
    /// when `grams` is nil ("No, save as it is"). The three grams are kept as they are.
    static func counting(_ grams: Int?, in product: ImportedFoodProduct) -> ImportedFoodProduct {
        guard let grams else { return product }
        var counted = product
        let macros = product.macros
        // Through the initializer, which bounds the grams the way every stored `Macros` is bounded.
        counted.macros = Macros(protein: macros.protein, carbs: macros.carbs, fat: macros.fat, alcohol: grams, fiber: macros.fiber)
        return counted
    }

    /// Whether the model tier may believe a product whose calories its macros do not explain,
    /// because alcohol would: the gap is one ``proposedGrams(for:)`` turns into a figure. The
    /// product then reaches the review sheet, where the question is asked; nothing is counted
    /// without the person's "Yes".
    static func acceptsAsDrink(_ product: ImportedFoodProduct) -> Bool {
        proposedGrams(for: product) != nil
    }

    /// The product as the plausibility check reads it.
    ///
    /// `hasServingSize` is true because the import always carries a serving line. The carbohydrate
    /// may be a European declaration (a retailer page does not say which convention it follows), so
    /// both are tried and the gap is measured from the higher target, as for an Open Food Facts
    /// record whose total is not stated.
    static func facts(for product: ImportedFoodProduct) -> NutritionFacts {
        let micros = product.micronutrients
        return NutritionFacts(
            calories: product.calories.map(Double.init),
            protein: Double(product.macros.protein),
            carbs: Double(product.macros.carbs),
            fat: Double(product.macros.fat),
            saturatedFat: micros.saturatedFat,
            fiber: micros.fiber,
            sugar: micros.sugar,
            sodium: micros.sodium,
            cholesterol: micros.cholesterol,
            hasServingSize: true,
            carbsMayExcludeFiber: true,
            alcohol: Double(product.macros.alcohol)
        )
    }

    /// The serving's size in millilitres when its line states one ("1.5 fl oz (44 ml)", "100ml",
    /// "25 cl", "1 l"), or a weight counted gram for millilitre ("100 g"), the rule all of the
    /// alcohol arithmetic uses. The first amount with one of those units wins. Nil for a line with
    /// no such amount ("1 serving", "1 bottle"): the fit is then not tested.
    static func servingMilliliters(in servingLine: String) -> Double? {
        let pattern = #"(?i)(\d+(?:[.,]\d+)?)\s*(fl\.?\s*oz|ml|cl|g|l)(?![a-z])"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        let text = servingLine as NSString
        guard let match = regex.firstMatch(in: servingLine, range: NSRange(location: 0, length: text.length)),
              match.numberOfRanges == 3 else { return nil }
        let number = text.substring(with: match.range(at: 1)).replacingOccurrences(of: ",", with: ".")
        let unit = text.substring(with: match.range(at: 2)).lowercased().replacingOccurrences(of: " ", with: "")
        guard let amount = Double(number), amount.isFinite, amount > 0 else { return nil }
        switch unit {
        case "ml", "g": return amount
        case "cl": return amount * 10
        case "l": return amount * 1000
        default: return amount * millilitersPerFluidOunce
        }
    }

    /// One US fluid ounce in millilitres.
    static let millilitersPerFluidOunce = 29.5735
}
