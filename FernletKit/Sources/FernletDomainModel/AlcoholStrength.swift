import Foundation

/// Turns the strength printed on a bottle or can ("5 % vol") into the grams of alcohol a hand-made
/// food carries (owner decision 2026-11-30, the "Alcohol %" row).
///
/// A person knows the percent on the label and the size of the drink; nobody knows the grams. So the
/// recipe editor's hand-typed row and the custom food editor ask for the percent, and this type works
/// out the grams that ``ManualRecipeIngredientInput/alcohol`` stores:
///
///     grams = millilitres × percent ÷ 100 × 0.789
///
/// The grams are never shown, here or anywhere: alcohol is not a line of its own in Fernlet
/// (``Macros/alcohol``). They only add 7 kcal each to the food's calories. The percent is not stored
/// either. Whole grams drift (a 40 % shot saved as 14 g would read back as 40.3 %), so a row that
/// carries alcohol says so and never shows a number.
///
/// Pure and stateless: no display strings, no locale state. The two editors' views hold the typed text.
public nonisolated enum AlcoholStrength {
    /// Grams in one millilitre of pure alcohol (ethanol, at room temperature): what turns a strength
    /// by volume into a weight.
    public static let ethanolGramsPerMilliliter = 0.789

    /// The strongest drink accepted, in percent by volume: rectified spirit is sold at 95 to 96 %, and
    /// nothing drinkable is stronger, so a larger number is a typing slip.
    public static let maxPercent = 96.0

    /// The weakest strength the field can spell: a tenth of a percent, the precision a typed number is
    /// read at (``MacroGramEntry``).
    public static let minPercent = 0.1

    /// The smallest drink size the custom food editor reads, in its own unit: a tenth, the precision a
    /// typed number is read at.
    public static let minDrinkSize = 0.1

    /// The largest drink size the custom food editor reads, in its own unit. The real ceiling is
    /// ``RecipeConversionLimits/maxGrams`` millilitres, applied by ``milliliters(quantity:unit:)``.
    public static let maxDrinkSize = RecipeConversionLimits.maxGrams

    /// The two units the custom food editor offers for "Drink size", millilitres first.
    public static let drinkSizeUnits: [RecipeUnit] = [.milliliter, .fluidOunce]

    /// What one editor row shows about alcohol, worked out by ``rowState(carriesAlcohol:canMeasure:isTypingPercent:)``.
    public enum RowState: Equatable, Sendable {
        /// Nothing: the row carries none and its amount is not a volume or a weight, so a percent
        /// would have nothing to multiply.
        case hidden
        /// The small "Add alcohol %" link.
        case offer
        /// The percent field with its line of explanation.
        case typing
        /// "Alcohol counted" with "Remove", and "Change" when `canChange` (the amount can be measured).
        case counted(canChange: Bool)
    }

    /// True for a strength the editors accept: above 0 and no more than ``maxPercent``.
    public static func isValid(percent: Double) -> Bool {
        percent.isFinite && percent > 0 && percent <= maxPercent
    }

    /// The percent `text` spells, to a tenth, or `nil` when it is empty, not a number, 0, or above
    /// ``maxPercent``. Read by the rule the gram fields beside it use (``MacroGramEntry``), so "4,5"
    /// typed on a Spanish decimal pad is 4.5.
    public static func percent(typed text: String, locale: Locale = .current) -> Double? {
        MacroGramEntry.parse(text, in: minPercent...maxPercent, locale: locale)
    }

    /// The drink size `text` spells, to a tenth, in whichever unit the person chose, or `nil` when it
    /// is not a usable size. Same reading rule as ``percent(typed:locale:)``.
    public static func drinkSize(typed text: String, locale: Locale = .current) -> Double? {
        MacroGramEntry.parse(text, in: minDrinkSize...maxDrinkSize, locale: locale)
    }

    /// Grams of alcohol in `milliliters` of a drink at `percent` by volume, at the tenth of a gram a
    /// row's grams are stored at. 0 when the percent is not one ``isValid(percent:)`` accepts or the
    /// volume is not a positive number, so a caller can never count alcohol from half an answer.
    public static func grams(percent: Double, milliliters: Double) -> Double {
        guard isValid(percent: percent), milliliters.isFinite, milliliters > 0 else { return 0 }
        return MacroGramEntry.quantized(milliliters * percent / 100 * ethanolGramsPerMilliliter)
    }

    /// The millilitres `quantity` of `unit` counts as for alcohol, or `nil` when the amount is not a
    /// volume or a weight (a serving, a slice, "each"), or is outside what a recipe amount converts
    /// (``RecipeUnit/baseAmount(for:)``, the one unit table).
    ///
    /// A weight counts as the same number of millilitres (100 g is 100 ml): a drink weighs about what
    /// water does, and a label's percent is by volume. The reading runs a little low, by about 1 % for
    /// wine and 5 % for a 40 % spirit (alcohol is lighter than water), which is under a gram on a
    /// glass or a shot.
    public static func milliliters(quantity: Double, unit: RecipeUnit) -> Double? {
        guard unit.dimension == .volume || unit.dimension == .mass else { return nil }
        return unit.baseAmount(for: quantity)
    }

    /// ``milliliters(quantity:unit:)`` for a row's stored unit token (``ManualRecipeIngredientInput/unit``).
    /// A unit no table reads ("clove", an imported line's own word) is not a volume or a weight.
    public static func milliliters(quantity: Double, unitToken: String) -> Double? {
        guard let known = RecipeUnit.normalized(unitToken) else { return nil }
        return milliliters(quantity: quantity, unit: known)
    }

    /// Grams of alcohol for the custom food editor, which is fixed at one serving and so asks the
    /// drink's size beside its strength. 0 until BOTH typed values are usable: a percent alone says
    /// nothing about how much was drunk.
    public static func grams(typedPercent: String, typedDrinkSize: String, unit: RecipeUnit,
                             locale: Locale = .current) -> Double {
        guard let strength = Self.percent(typed: typedPercent, locale: locale),
              let size = Self.drinkSize(typed: typedDrinkSize, locale: locale),
              let volume = Self.milliliters(quantity: size, unit: unit) else { return 0 }
        return Self.grams(percent: strength, milliliters: volume)
    }

    /// The unit "Drink size" starts in: fluid ounces where the region measures in US units (a US can
    /// reads "12 FL OZ"), millilitres everywhere else. The person can switch either way.
    public static func defaultDrinkSizeUnit(locale: Locale = .current) -> RecipeUnit {
        locale.measurementSystem == .us ? .fluidOunce : .milliliter
    }

    /// What a row shows, from the three things that decide it. The percent field shows only while it
    /// can still do something (`canMeasure`); a row that carries alcohol and is not being typed into
    /// says so; a row with none offers the link only when a percent could be worked out.
    public static func rowState(carriesAlcohol: Bool, canMeasure: Bool, isTypingPercent: Bool) -> RowState {
        if isTypingPercent && canMeasure { return .typing }
        if carriesAlcohol { return .counted(canChange: canMeasure) }
        return canMeasure ? .offer : .hidden
    }
}

extension ManualRecipeIngredientInput {
    /// The millilitres this row's amount counts as for alcohol (``AlcoholStrength/milliliters(quantity:unitToken:)``),
    /// or `nil` when the amount is not a volume or a weight, or the row is bound to a catalog food: a
    /// bound row reads its food's own alcohol and carries none.
    public var alcoholMilliliters: Double? {
        guard selectedFoodItemId == nil else { return nil }
        return AlcoholStrength.milliliters(quantity: quantity, unitToken: unit)
    }

    /// True when a typed percent can be turned into grams for this row: it is hand-typed (unbound)
    /// and its amount is a volume or a weight.
    public var canMeasureAlcohol: Bool {
        alcoholMilliliters != nil
    }

    /// True when the row's ``alcohol`` adds to its calories, at the tenth of a gram ``preciseMacros``
    /// counts it at.
    public var carriesAlcohol: Bool {
        preciseMacros.alcohol > 0
    }

    /// Sets ``alcohol`` to the grams `percent` by volume makes of the row's amount, and says whether
    /// it did. An unusable percent, or an amount that is not a volume or a weight, leaves the row as
    /// it was: the grams it had stay.
    @discardableResult
    public mutating func setAlcohol(percent: Double) -> Bool {
        guard AlcoholStrength.isValid(percent: percent), let volume = alcoholMilliliters else { return false }
        alcohol = AlcoholStrength.grams(percent: percent, milliliters: volume)
        return true
    }

    /// Stops counting alcohol on this row ("Remove"). The three typed grams stay.
    public mutating func removeAlcohol() {
        alcohol = 0
    }

    /// What the row shows about alcohol (``AlcoholStrength/RowState``), given whether its percent
    /// field is open.
    public func alcoholRowState(isTypingPercent: Bool) -> AlcoholStrength.RowState {
        AlcoholStrength.rowState(carriesAlcohol: carriesAlcohol, canMeasure: canMeasureAlcohol,
                                 isTypingPercent: isTypingPercent)
    }
}
